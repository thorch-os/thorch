// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "hapticengine.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <fstream>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <unistd.h>

namespace
{
bool ffBitSupported(const unsigned char (&bits)[16], unsigned int code)
{
    const unsigned int idx = code / 8;
    const unsigned int bit = code % 8;
    return idx < sizeof(bits) && (bits[idx] & (1U << bit)) != 0;
}

const char *kindLabel(HapticEngine::PulseKind kind)
{
    switch (kind) {
    case HapticEngine::PulseKind::Click:
        return "click";
    case HapticEngine::PulseKind::HeavyClick:
        return "heavy";
    case HapticEngine::PulseKind::Tick:
        return "tick";
    case HapticEngine::PulseKind::KeyTap:
        return "key";
    case HapticEngine::PulseKind::KeySpecial:
        return "key-special";
    }
    return "click";
}
} // namespace

HapticEngine::HapticEngine()
{
    const auto now = std::chrono::steady_clock::now();
    m_lastClick = now - std::chrono::seconds(1);
    m_lastTick = now - std::chrono::seconds(1);
    m_lastKey = now - std::chrono::seconds(1);

    if (const char *logEnv = std::getenv("THORCH_HAPTICS_TEST_LOG"); logEnv && logEnv[0] != '\0') {
        m_testLogPath = logEnv;
        m_available.store(true, std::memory_order_relaxed);
    } else {
        m_available.store(!discoverHapticsDevice().empty(), std::memory_order_relaxed);
    }
}

HapticEngine::~HapticEngine()
{
    if (m_worker.joinable()) {
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            m_stop = true;
        }
        m_cv.notify_one();
        m_worker.join();
    }
}

HapticEngine::Strength HapticEngine::parseStrength(const QString &value)
{
    if (value.compare(QLatin1String("light"), Qt::CaseInsensitive) == 0) {
        return Strength::Light;
    }
    if (value.compare(QLatin1String("strong"), Qt::CaseInsensitive) == 0) {
        return Strength::Strong;
    }
    return Strength::Medium;
}

QString HapticEngine::strengthName(Strength strength)
{
    switch (strength) {
    case Strength::Light:
        return QStringLiteral("light");
    case Strength::Strong:
        return QStringLiteral("strong");
    case Strength::Medium:
        return QStringLiteral("medium");
    }
    return QStringLiteral("medium");
}

bool HapticEngine::isAvailable() const
{
    return m_available.load(std::memory_order_relaxed);
}

HapticEngine::PulseSpec HapticEngine::computePulse(PulseKind kind, Strength strength, int customDurationMs)
{
    double factor = 0.80;
    int durDelta = 0;
    if (strength == Strength::Light) {
        factor = 0.56;
        durDelta = -2;
    } else if (strength == Strength::Strong) {
        factor = 1.0;
        durDelta = 2;
    }

    int baseDur = 14;
    double baseAmp = 0.78;
    switch (kind) {
    case PulseKind::Click:
        baseDur = 14 + durDelta;
        baseAmp = 0.78;
        break;
    case PulseKind::HeavyClick:
        baseDur = 22 + durDelta;
        baseAmp = 0.98;
        break;
    case PulseKind::Tick:
        baseDur = 8 + (strength == Strength::Strong ? 2 : 0);
        baseAmp = 0.50;
        break;
    case PulseKind::KeyTap:
        baseDur = (customDurationMs > 0 ? std::clamp(customDurationMs, 6, 40) : 12);
        baseAmp = 0.72;
        break;
    case PulseKind::KeySpecial:
        baseDur = (customDurationMs > 0 ? std::clamp(customDurationMs, 6, 40) : 12) + 3;
        baseAmp = 0.90;
        break;
    }

    const uint16_t durationMs = static_cast<uint16_t>(std::clamp(baseDur, 6, 45));
    const double amp = std::clamp(baseAmp * factor, 0.24, 1.0);
    const int16_t level = static_cast<int16_t>(std::clamp<int>(static_cast<int>(amp * 0x7fff), 0x1800, 0x7fff));
    return PulseSpec{kind, durationMs, level};
}

std::string HapticEngine::discoverHapticsDevice()
{
    if (const char *overrideEnv = std::getenv("THORCH_HAPTICS_DEVICE"); overrideEnv && overrideEnv[0] != '\0') {
        if (::access(overrideEnv, R_OK | W_OK) == 0) {
            return overrideEnv;
        }
        return {};
    }

    static constexpr const char *kSymlink = "/dev/input/thorch-haptics";
    if (::access(kSymlink, R_OK | W_OK) == 0) {
        return kSymlink;
    }

    std::string fallback;
    for (int i = 0; i < 64; ++i) {
        const std::string namePath = "/sys/class/input/event" + std::to_string(i) + "/device/name";
        std::ifstream f(namePath);
        if (!f.is_open()) {
            continue;
        }
        std::string name;
        std::getline(f, name);
        if (name.empty()) {
            continue;
        }
        const std::string devPath = "/dev/input/event" + std::to_string(i);
        if (::access(devPath.c_str(), R_OK | W_OK) != 0) {
            continue;
        }
        if (name == "qcom-hv-haptics") {
            return devPath;
        }
        if (fallback.empty() && name.find("haptics") != std::string::npos) {
            fallback = devPath;
        }
    }
    return fallback;
}

void HapticEngine::trigger(PulseKind kind, Strength strength, int customDurationMs)
{
    const auto now = std::chrono::steady_clock::now();
    switch (kind) {
    case PulseKind::Click:
    case PulseKind::HeavyClick:
        if (now - m_lastClick < std::chrono::milliseconds(24)) {
            return;
        }
        m_lastClick = now;
        break;
    case PulseKind::Tick:
        if (now - m_lastTick < std::chrono::milliseconds(42)) {
            return;
        }
        m_lastTick = now;
        break;
    case PulseKind::KeyTap:
    case PulseKind::KeySpecial:
        if (now - m_lastKey < std::chrono::milliseconds(14)) {
            return;
        }
        m_lastKey = now;
        break;
    }

    if (!m_worker.joinable()) {
        m_worker = std::thread(&HapticEngine::workerLoop, this);
    }

    const PulseSpec spec = computePulse(kind, strength, customDurationMs);
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_pending = spec;
        m_hasPending = true;
    }
    m_cv.notify_one();
}

void HapticEngine::workerLoop()
{
    std::string devicePath;
    bool capChecked = false;
    bool useConstant = true;
    bool hasProbeAttempt = false;
    std::chrono::steady_clock::time_point lastProbe{};

    for (;;) {
        PulseSpec spec{};
        {
            std::unique_lock<std::mutex> lock(m_mutex);
            m_cv.wait(lock, [this] {
                return m_stop || m_hasPending;
            });
            if (m_stop) {
                return;
            }
            m_hasPending = false;
            spec = m_pending;
        }

        if (!m_testLogPath.empty()) {
            std::ofstream out(m_testLogPath, std::ios::app);
            if (out.is_open()) {
                out << kindLabel(spec.kind) << ' ' << spec.durationMs << ' ' << spec.level << '\n';
            }
            continue;
        }

        if (devicePath.empty()) {
            const auto now = std::chrono::steady_clock::now();
            if (hasProbeAttempt && (now - lastProbe) < std::chrono::seconds(5)) {
                continue;
            }
            hasProbeAttempt = true;
            lastProbe = now;
            devicePath = discoverHapticsDevice();
            capChecked = false;
            m_available.store(!devicePath.empty(), std::memory_order_relaxed);
            if (devicePath.empty()) {
                continue;
            }
        }

        // Open, upload, play, wait for pulse completion, erase, and close so we
        // never occupy qcom-hv-haptics's single FF slot (max_effects == 1) while idle.
        const int fd = ::open(devicePath.c_str(), O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            devicePath.clear();
            capChecked = false;
            m_available.store(false, std::memory_order_relaxed);
            continue;
        }

        if (!capChecked) {
            unsigned char ffBits[16] = {};
            const bool gotBits = ::ioctl(fd, EVIOCGBIT(EV_FF, sizeof(ffBits)), ffBits) >= 0;
            useConstant = !gotBits || ffBitSupported(ffBits, FF_CONSTANT);
            const bool hasRumble = !gotBits || ffBitSupported(ffBits, FF_RUMBLE);
            capChecked = true;
            if (!useConstant && !hasRumble) {
                ::close(fd);
                devicePath.clear();
                capChecked = false;
                m_available.store(false, std::memory_order_relaxed);
                continue;
            }
        }

        ff_effect eff{};
        eff.id = -1;
        eff.replay.length = spec.durationMs;
        eff.replay.delay = 0;

        if (useConstant) {
            eff.type = FF_CONSTANT;
            eff.u.constant.level = spec.level;
        } else {
            eff.type = FF_RUMBLE;
            const uint16_t mag = static_cast<uint16_t>(std::min<int>(static_cast<int>(spec.level) * 2, 0xffff));
            eff.u.rumble.strong_magnitude = static_cast<uint16_t>(mag / 2);
            eff.u.rumble.weak_magnitude = mag;
        }

        if (::ioctl(fd, EVIOCSFF, &eff) == 0) {
            input_event play{};
            play.type = EV_FF;
            play.code = static_cast<uint16_t>(eff.id);
            play.value = 1;
            const ssize_t written = ::write(fd, &play, sizeof(play));
            if (written == static_cast<ssize_t>(sizeof(play))) {
                // Wait for the full pulse + closed-loop braking window before erasing
                // so qcom-hv-haptics never hits HPWR_DISABLED mid-brake.
                const auto totalWait = std::chrono::milliseconds(spec.durationMs + 18);
                std::unique_lock<std::mutex> lock(m_mutex);
                m_cv.wait_for(lock, totalWait, [this] {
                    return m_stop;
                });
            }

            ::ioctl(fd, EVIOCRMFF, eff.id);
        }
        ::close(fd);
    }
}
