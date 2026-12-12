// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "virtualinput.h"

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <fstream>
#include <linux/input-event-codes.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <sys/ioctl.h>
#include <unistd.h>

namespace
{
uint16_t pointerButtonCode(int button)
{
    switch (button) {
    case 0:
        return BTN_LEFT;
    case 1:
        return BTN_RIGHT;
    case 2:
        return BTN_MIDDLE;
    default:
        return 0;
    }
}
} // namespace

VirtualInput::VirtualInput()
{
    if (const char *logEnv = std::getenv("THORCH_VIRTUAL_INPUT_TEST_LOG"); logEnv && logEnv[0] != '\0') {
        m_testLogPath = logEnv;
        m_uinputAccessible = true;
    } else {
        m_uinputAccessible = (::access("/dev/uinput", W_OK) == 0);
    }
}

VirtualInput::~VirtualInput()
{
    releaseAll();
    destroyDevices();
}

bool VirtualInput::isAvailable() const
{
    if (!m_testLogPath.empty()) {
        return true;
    }
    if (m_pointerFd >= 0 || m_keyboardFd >= 0) {
        return true;
    }
    return m_uinputAccessible;
}

bool VirtualInput::ensurePointerReady()
{
    if (!m_testLogPath.empty() || m_pointerFd >= 0) {
        return true;
    }
    const auto now = std::chrono::steady_clock::now();
    if (m_hasPointerRetry && (now - m_lastPointerRetry) < std::chrono::seconds(5)) {
        return false;
    }
    m_hasPointerRetry = true;
    m_lastPointerRetry = now;
    const bool ok = openPointerDevice();
    m_uinputAccessible = ok || (m_keyboardFd >= 0);
    return ok;
}

bool VirtualInput::ensureKeyboardReady()
{
    if (!m_testLogPath.empty() || m_keyboardFd >= 0) {
        return true;
    }
    const auto now = std::chrono::steady_clock::now();
    if (m_hasKeyboardRetry && (now - m_lastKeyboardRetry) < std::chrono::seconds(5)) {
        return false;
    }
    m_hasKeyboardRetry = true;
    m_lastKeyboardRetry = now;
    const bool ok = openKeyboardDevice();
    m_uinputAccessible = ok || (m_pointerFd >= 0);
    return ok;
}

bool VirtualInput::ensureReady()
{
    const bool p = ensurePointerReady();
    const bool k = ensureKeyboardReady();
    return p || k;
}

bool VirtualInput::openPointerDevice()
{
    const int fd = ::open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        return false;
    }

    bool ok = ::ioctl(fd, UI_SET_EVBIT, EV_SYN) >= 0
        && ::ioctl(fd, UI_SET_EVBIT, EV_KEY) >= 0
        && ::ioctl(fd, UI_SET_EVBIT, EV_REL) >= 0;

    for (const int btn : {BTN_LEFT, BTN_RIGHT, BTN_MIDDLE}) {
        ok = ok && ::ioctl(fd, UI_SET_KEYBIT, btn) >= 0;
    }
    for (const int rel : {REL_X, REL_Y, REL_WHEEL, REL_HWHEEL, REL_WHEEL_HI_RES, REL_HWHEEL_HI_RES}) {
        ok = ok && ::ioctl(fd, UI_SET_RELBIT, rel) >= 0;
    }

    if (ok) {
        uinput_setup setup{};
        setup.id.bustype = BUS_VIRTUAL;
        setup.id.vendor = 0x1d6b;
        setup.id.product = 0x0105;
        setup.id.version = 1;
        std::strncpy(setup.name, "Thorch Virtual Trackpad", sizeof(setup.name) - 1);
        ok = ::ioctl(fd, UI_DEV_SETUP, &setup) >= 0 && ::ioctl(fd, UI_DEV_CREATE) >= 0;
    }

    if (!ok) {
        ::close(fd);
        return false;
    }

    m_pointerFd = fd;
    return true;
}

bool VirtualInput::openKeyboardDevice()
{
    const int fd = ::open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        return false;
    }

    bool ok = ::ioctl(fd, UI_SET_EVBIT, EV_SYN) >= 0
        && ::ioctl(fd, UI_SET_EVBIT, EV_KEY) >= 0;

    // Register standard PC keyboard scancodes (ESC..COMPOSE + modifiers/nav/F-keys).
    for (int key = KEY_ESC; key <= KEY_COMPOSE && ok; ++key) {
        ok = ::ioctl(fd, UI_SET_KEYBIT, key) >= 0;
    }

    if (ok) {
        uinput_setup setup{};
        setup.id.bustype = BUS_VIRTUAL;
        setup.id.vendor = 0x1d6b;
        setup.id.product = 0x0106;
        setup.id.version = 1;
        std::strncpy(setup.name, "Thorch Virtual Keyboard", sizeof(setup.name) - 1);
        ok = ::ioctl(fd, UI_DEV_SETUP, &setup) >= 0 && ::ioctl(fd, UI_DEV_CREATE) >= 0;
    }

    if (!ok) {
        ::close(fd);
        return false;
    }

    m_keyboardFd = fd;
    return true;
}

void VirtualInput::destroyDevices()
{
    if (m_pointerFd >= 0) {
        ::ioctl(m_pointerFd, UI_DEV_DESTROY);
        ::close(m_pointerFd);
        m_pointerFd = -1;
    }
    if (m_keyboardFd >= 0) {
        ::ioctl(m_keyboardFd, UI_DEV_DESTROY);
        ::close(m_keyboardFd);
        m_keyboardFd = -1;
    }
}

void VirtualInput::emitRawBatch(int fd, const input_event *events, size_t count)
{
    if (fd < 0 || !events || count == 0) {
        return;
    }
    const auto *ptr = reinterpret_cast<const char *>(events);
    size_t remaining = count * sizeof(input_event);
    while (remaining > 0) {
        const ssize_t written = ::write(fd, ptr, remaining);
        if (written > 0) {
            ptr += written;
            remaining -= static_cast<size_t>(written);
        } else if (written < 0 && errno == EINTR) {
            continue;
        } else {
            break;
        }
    }
}

void VirtualInput::logTestEvent(const std::string &line)
{
    if (m_testLogPath.empty()) {
        return;
    }
    std::ofstream out(m_testLogPath, std::ios::app);
    if (out.is_open()) {
        out << line << '\n';
    }
}

void VirtualInput::movePointer(double dx, double dy, double speedMultiplier)
{
    if (!std::isfinite(dx) || !std::isfinite(dy)) {
        return;
    }
    if (!ensurePointerReady()) {
        return;
    }

    const double speed = std::clamp(speedMultiplier, 0.4, 3.0);
    const double dist = std::hypot(dx, dy);
    // Gentle laptop-trackpad acceleration: precise at slow speeds, effortless
    // full-screen sweep on brisk flicks across the 1920x1080 top panel.
    const double accel = 0.85 + 0.95 * std::clamp(dist / 16.0, 0.0, 1.8);
    const double gain = 1.45 * speed * accel;

    m_accumX += dx * gain;
    m_accumY += dy * gain;

    const int32_t stepX = static_cast<int32_t>(std::trunc(m_accumX));
    const int32_t stepY = static_cast<int32_t>(std::trunc(m_accumY));
    m_accumX -= static_cast<double>(stepX);
    m_accumY -= static_cast<double>(stepY);

    if (stepX == 0 && stepY == 0) {
        return;
    }

    if (!m_testLogPath.empty()) {
        logTestEvent("move " + std::to_string(stepX) + " " + std::to_string(stepY));
        return;
    }

    input_event batch[3] = {};
    size_t n = 0;
    if (stepX != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_X;
        batch[n].value = stepX;
        ++n;
    }
    if (stepY != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_Y;
        batch[n].value = stepY;
        ++n;
    }
    batch[n].type = EV_SYN;
    batch[n].code = SYN_REPORT;
    batch[n].value = 0;
    ++n;
    emitRawBatch(m_pointerFd, batch, n);
}

int VirtualInput::scrollPointer(double dx, double dy, bool naturalScroll)
{
    if (!std::isfinite(dx) || !std::isfinite(dy)) {
        return 0;
    }
    if (!ensurePointerReady()) {
        return 0;
    }

    // In Linux evdev: positive REL_WHEEL scrolls up, positive REL_HWHEEL scrolls right.
    // Natural scroll (drag fingers up -> content moves up -> wheel down / negative)
    // matches modern laptops & touchscreens.
    const double sign = naturalScroll ? 1.0 : -1.0;
    constexpr double kHiResPerPx = 7.5; // ~16 logical px per standard 120-unit notch
    m_accumScrollV += dy * kHiResPerPx * sign;
    m_accumScrollH += -dx * kHiResPerPx * sign;

    const int32_t vHi = static_cast<int32_t>(std::trunc(m_accumScrollV));
    const int32_t hHi = static_cast<int32_t>(std::trunc(m_accumScrollH));
    m_accumScrollV -= static_cast<double>(vHi);
    m_accumScrollH -= static_cast<double>(hHi);

    if (vHi == 0 && hHi == 0) {
        return 0;
    }

    m_accumDetentV += vHi;
    m_accumDetentH += hHi;
    const int32_t vDetent = m_accumDetentV / 120;
    const int32_t hDetent = m_accumDetentH / 120;
    m_accumDetentV %= 120;
    m_accumDetentH %= 120;

    if (!m_testLogPath.empty()) {
        logTestEvent("scroll " + std::to_string(hHi) + " " + std::to_string(vHi)
                     + " " + std::to_string(hDetent) + " " + std::to_string(vDetent));
        return std::abs(vDetent) + std::abs(hDetent);
    }

    input_event batch[5] = {};
    size_t n = 0;
    if (vHi != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_WHEEL_HI_RES;
        batch[n].value = vHi;
        ++n;
    }
    if (vDetent != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_WHEEL;
        batch[n].value = vDetent;
        ++n;
    }
    if (hHi != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_HWHEEL_HI_RES;
        batch[n].value = hHi;
        ++n;
    }
    if (hDetent != 0) {
        batch[n].type = EV_REL;
        batch[n].code = REL_HWHEEL;
        batch[n].value = hDetent;
        ++n;
    }
    batch[n].type = EV_SYN;
    batch[n].code = SYN_REPORT;
    batch[n].value = 0;
    ++n;
    emitRawBatch(m_pointerFd, batch, n);

    return std::abs(vDetent) + std::abs(hDetent);
}

void VirtualInput::setPointerButton(int button, bool pressed)
{
    if (button < 0 || button > 2) {
        return;
    }
    if (m_btnState[button] == pressed) {
        return;
    }
    if (pressed && !ensurePointerReady()) {
        return;
    }
    m_btnState[button] = pressed;

    if (!m_testLogPath.empty()) {
        logTestEvent("btn " + std::to_string(button) + " " + (pressed ? "1" : "0"));
        return;
    }

    const uint16_t code = pointerButtonCode(button);
    if (code == 0 || m_pointerFd < 0) {
        return;
    }
    input_event batch[2] = {};
    batch[0].type = EV_KEY;
    batch[0].code = code;
    batch[0].value = pressed ? 1 : 0;
    batch[1].type = EV_SYN;
    batch[1].code = SYN_REPORT;
    batch[1].value = 0;
    emitRawBatch(m_pointerFd, batch, 2);
}

void VirtualInput::clickPointerButton(int button)
{
    if (button < 0 || button > 2) {
        return;
    }
    // Do not break an actively held physical/virtual trackpad button press.
    if (m_btnState[button]) {
        return;
    }
    if (!ensurePointerReady()) {
        return;
    }
    if (!m_testLogPath.empty()) {
        logTestEvent("click " + std::to_string(button));
        return;
    }
    const uint16_t code = pointerButtonCode(button);
    if (code == 0 || m_pointerFd < 0) {
        return;
    }
    input_event batch[4] = {};
    batch[0].type = EV_KEY;
    batch[0].code = code;
    batch[0].value = 1;
    batch[1].type = EV_SYN;
    batch[1].code = SYN_REPORT;
    batch[1].value = 0;
    batch[2].type = EV_KEY;
    batch[2].code = code;
    batch[2].value = 0;
    batch[3].type = EV_SYN;
    batch[3].code = SYN_REPORT;
    batch[3].value = 0;
    emitRawBatch(m_pointerFd, batch, 4);
}

VirtualInput::KeySpec VirtualInput::resolveKeyName(const QString &keyName)
{
    if (keyName.isEmpty()) {
        return {};
    }

    if (keyName.size() == 1) {
        const char ch = keyName.at(0).toLatin1();
        switch (ch) {
        case 'a': case 'A': return {KEY_A, ch == 'A'};
        case 'b': case 'B': return {KEY_B, ch == 'B'};
        case 'c': case 'C': return {KEY_C, ch == 'C'};
        case 'd': case 'D': return {KEY_D, ch == 'D'};
        case 'e': case 'E': return {KEY_E, ch == 'E'};
        case 'f': case 'F': return {KEY_F, ch == 'F'};
        case 'g': case 'G': return {KEY_G, ch == 'G'};
        case 'h': case 'H': return {KEY_H, ch == 'H'};
        case 'i': case 'I': return {KEY_I, ch == 'I'};
        case 'j': case 'J': return {KEY_J, ch == 'J'};
        case 'k': case 'K': return {KEY_K, ch == 'K'};
        case 'l': case 'L': return {KEY_L, ch == 'L'};
        case 'm': case 'M': return {KEY_M, ch == 'M'};
        case 'n': case 'N': return {KEY_N, ch == 'N'};
        case 'o': case 'O': return {KEY_O, ch == 'O'};
        case 'p': case 'P': return {KEY_P, ch == 'P'};
        case 'q': case 'Q': return {KEY_Q, ch == 'Q'};
        case 'r': case 'R': return {KEY_R, ch == 'R'};
        case 's': case 'S': return {KEY_S, ch == 'S'};
        case 't': case 'T': return {KEY_T, ch == 'T'};
        case 'u': case 'U': return {KEY_U, ch == 'U'};
        case 'v': case 'V': return {KEY_V, ch == 'V'};
        case 'w': case 'W': return {KEY_W, ch == 'W'};
        case 'x': case 'X': return {KEY_X, ch == 'X'};
        case 'y': case 'Y': return {KEY_Y, ch == 'Y'};
        case 'z': case 'Z': return {KEY_Z, ch == 'Z'};
        case '1': return {KEY_1, false};
        case '2': return {KEY_2, false};
        case '3': return {KEY_3, false};
        case '4': return {KEY_4, false};
        case '5': return {KEY_5, false};
        case '6': return {KEY_6, false};
        case '7': return {KEY_7, false};
        case '8': return {KEY_8, false};
        case '9': return {KEY_9, false};
        case '0': return {KEY_0, false};
        case '!': return {KEY_1, true};
        case '@': return {KEY_2, true};
        case '#': return {KEY_3, true};
        case '$': return {KEY_4, true};
        case '%': return {KEY_5, true};
        case '^': return {KEY_6, true};
        case '&': return {KEY_7, true};
        case '*': return {KEY_8, true};
        case '(': return {KEY_9, true};
        case ')': return {KEY_0, true};
        case '-': return {KEY_MINUS, false};
        case '_': return {KEY_MINUS, true};
        case '=': return {KEY_EQUAL, false};
        case '+': return {KEY_EQUAL, true};
        case '[': return {KEY_LEFTBRACE, false};
        case '{': return {KEY_LEFTBRACE, true};
        case ']': return {KEY_RIGHTBRACE, false};
        case '}': return {KEY_RIGHTBRACE, true};
        case '\\': return {KEY_BACKSLASH, false};
        case '|': return {KEY_BACKSLASH, true};
        case ';': return {KEY_SEMICOLON, false};
        case ':': return {KEY_SEMICOLON, true};
        case '\'': return {KEY_APOSTROPHE, false};
        case '"': return {KEY_APOSTROPHE, true};
        case '`': return {KEY_GRAVE, false};
        case '~': return {KEY_GRAVE, true};
        case ',': return {KEY_COMMA, false};
        case '<': return {KEY_COMMA, true};
        case '.': return {KEY_DOT, false};
        case '>': return {KEY_DOT, true};
        case '/': return {KEY_SLASH, false};
        case '?': return {KEY_SLASH, true};
        case ' ': return {KEY_SPACE, false};
        default: break;
        }
    }

    const QString low = keyName.toLower();
    if (low == QLatin1String("enter") || low == QLatin1String("return")) return {KEY_ENTER, false};
    if (low == QLatin1String("backspace")) return {KEY_BACKSPACE, false};
    if (low == QLatin1String("tab")) return {KEY_TAB, false};
    if (low == QLatin1String("space")) return {KEY_SPACE, false};
    if (low == QLatin1String("esc") || low == QLatin1String("escape")) return {KEY_ESC, false};
    if (low == QLatin1String("up")) return {KEY_UP, false};
    if (low == QLatin1String("down")) return {KEY_DOWN, false};
    if (low == QLatin1String("left")) return {KEY_LEFT, false};
    if (low == QLatin1String("right")) return {KEY_RIGHT, false};
    if (low == QLatin1String("home")) return {KEY_HOME, false};
    if (low == QLatin1String("end")) return {KEY_END, false};
    if (low == QLatin1String("pgup") || low == QLatin1String("pageup")) return {KEY_PAGEUP, false};
    if (low == QLatin1String("pgdn") || low == QLatin1String("pagedown")) return {KEY_PAGEDOWN, false};
    if (low == QLatin1String("ins") || low == QLatin1String("insert")) return {KEY_INSERT, false};
    if (low == QLatin1String("del") || low == QLatin1String("delete")) return {KEY_DELETE, false};
    if (low == QLatin1String("super") || low == QLatin1String("meta")) return {KEY_LEFTMETA, false};
    if (low == QLatin1String("menu")) return {KEY_COMPOSE, false};
    if (low == QLatin1String("f1")) return {KEY_F1, false};
    if (low == QLatin1String("f2")) return {KEY_F2, false};
    if (low == QLatin1String("f3")) return {KEY_F3, false};
    if (low == QLatin1String("f4")) return {KEY_F4, false};
    if (low == QLatin1String("f5")) return {KEY_F5, false};
    if (low == QLatin1String("f6")) return {KEY_F6, false};
    if (low == QLatin1String("f7")) return {KEY_F7, false};
    if (low == QLatin1String("f8")) return {KEY_F8, false};
    if (low == QLatin1String("f9")) return {KEY_F9, false};
    if (low == QLatin1String("f10")) return {KEY_F10, false};
    if (low == QLatin1String("f11")) return {KEY_F11, false};
    if (low == QLatin1String("f12")) return {KEY_F12, false};
    return {};
}

void VirtualInput::tapKey(uint16_t linuxKeyCode, int modifiersMask)
{
    if (linuxKeyCode == 0) {
        return;
    }
    if (!ensureKeyboardReady()) {
        return;
    }

    if (!m_testLogPath.empty()) {
        logTestEvent("key " + std::to_string(linuxKeyCode) + " " + std::to_string(modifiersMask));
        return;
    }

    if (m_keyboardFd < 0) {
        return;
    }

    uint16_t modCodes[4] = {};
    int modCount = 0;
    if ((modifiersMask & ModCtrl) != 0 && linuxKeyCode != KEY_LEFTCTRL) {
        modCodes[modCount++] = KEY_LEFTCTRL;
    }
    if ((modifiersMask & ModAlt) != 0 && linuxKeyCode != KEY_LEFTALT) {
        modCodes[modCount++] = KEY_LEFTALT;
    }
    if ((modifiersMask & ModSuper) != 0 && linuxKeyCode != KEY_LEFTMETA) {
        modCodes[modCount++] = KEY_LEFTMETA;
    }
    if ((modifiersMask & ModShift) != 0 && linuxKeyCode != KEY_LEFTSHIFT) {
        modCodes[modCount++] = KEY_LEFTSHIFT;
    }

    input_event batch[16] = {};
    size_t n = 0;
    const auto push = [&](uint16_t type, uint16_t code, int32_t value) {
        batch[n].type = type;
        batch[n].code = code;
        batch[n].value = value;
        ++n;
    };

    if (modCount > 0) {
        for (int i = 0; i < modCount; ++i) {
            push(EV_KEY, modCodes[i], 1);
            m_heldKeys.insert(modCodes[i]);
        }
        push(EV_SYN, SYN_REPORT, 0);
    }

    push(EV_KEY, linuxKeyCode, 1);
    push(EV_SYN, SYN_REPORT, 0);
    push(EV_KEY, linuxKeyCode, 0);
    push(EV_SYN, SYN_REPORT, 0);

    if (modCount > 0) {
        for (int i = modCount - 1; i >= 0; --i) {
            push(EV_KEY, modCodes[i], 0);
            m_heldKeys.remove(modCodes[i]);
        }
        push(EV_SYN, SYN_REPORT, 0);
    }
    emitRawBatch(m_keyboardFd, batch, n);
}

bool VirtualInput::tapNamedKey(const QString &keyName, int modifiersMask)
{
    const KeySpec spec = resolveKeyName(keyName);
    if (spec.code == 0) {
        return false;
    }
    const int effectiveMods = modifiersMask | (spec.implicitShift ? ModShift : 0);
    tapKey(spec.code, effectiveMods);
    return true;
}

void VirtualInput::sendChord(const QString &chordName)
{
    if (chordName == QLatin1String("cut")) {
        tapKey(KEY_X, ModCtrl);
    } else if (chordName == QLatin1String("copy")) {
        tapKey(KEY_C, ModCtrl);
    } else if (chordName == QLatin1String("paste")) {
        tapKey(KEY_V, ModCtrl);
    } else if (chordName == QLatin1String("undo")) {
        tapKey(KEY_Z, ModCtrl);
    } else if (chordName == QLatin1String("redo")) {
        tapKey(KEY_Z, ModCtrl | ModShift);
    } else if (chordName == QLatin1String("select-all")) {
        tapKey(KEY_A, ModCtrl);
    } else if (chordName == QLatin1String("alt-tab")) {
        tapKey(KEY_TAB, ModAlt);
    }
}

void VirtualInput::releaseAll()
{
    for (int b = 0; b < 3; ++b) {
        if (m_btnState[b]) {
            setPointerButton(b, false);
        }
    }
    if (!m_heldKeys.isEmpty() && m_keyboardFd >= 0) {
        input_event batch[32] = {};
        size_t n = 0;
        for (const uint16_t code : std::as_const(m_heldKeys)) {
            if (n < 31) {
                batch[n].type = EV_KEY;
                batch[n].code = code;
                batch[n].value = 0;
                ++n;
            }
        }
        batch[n].type = EV_SYN;
        batch[n].code = SYN_REPORT;
        batch[n].value = 0;
        ++n;
        emitRawBatch(m_keyboardFd, batch, n);
    }
    m_heldKeys.clear();
    m_accumX = 0.0;
    m_accumY = 0.0;
    m_accumScrollV = 0.0;
    m_accumScrollH = 0.0;
    m_accumDetentV = 0;
    m_accumDetentH = 0;
}
