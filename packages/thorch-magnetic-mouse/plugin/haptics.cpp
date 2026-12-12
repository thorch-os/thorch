// SPDX-License-Identifier: GPL-2.0-or-later
#include "haptics.h"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstring>
#include <fcntl.h>
#include <fstream>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace Thorch
{

namespace
{
bool ffBitSupported(const unsigned char (&bits)[16], unsigned int code)
{
    const unsigned int idx = code / 8;
    const unsigned int bit = code % 8;
    return idx < sizeof(bits) && (bits[idx] & (1U << bit)) != 0;
}

std::string trimAscii(std::string s)
{
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t' || s.front() == '"' || s.front() == '\'')) {
        s.erase(s.begin());
    }
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t' || s.back() == '\r' || s.back() == '\n' ||
                          s.back() == '"' || s.back() == '\'')) {
        s.pop_back();
    }
    return s;
}
} // namespace

HapticClickWorker::HapticClickWorker()
{
    m_thread = std::thread(&HapticClickWorker::runLoop, this);
}

HapticClickWorker::~HapticClickWorker()
{
    if (m_thread.joinable()) {
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            m_stop = true;
        }
        m_cv.notify_one();
        m_thread.join();
    }
}

bool HapticClickWorker::isAvailable() const
{
    return m_available.load(std::memory_order_relaxed);
}

void HapticClickWorker::triggerTick(int16_t level, uint16_t durationMs)
{
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_level = static_cast<int16_t>(std::clamp<int>(level, 0, 0x7fff));
        m_durationMs = static_cast<uint16_t>(std::clamp<int>(durationMs, 2, 40));
        m_pending = true;
    }
    m_cv.notify_one();
}

std::string HapticClickWorker::findHapticsEventDevice()
{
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

void HapticClickWorker::refreshHardwarePolicy(bool &clicksAllowed, double &strengthScale)
{
    static constexpr const char *kHardwareConf = "/etc/thorch/hardware.conf";
    struct stat st{};
    static time_t lastMtime = 0;
    static bool cachedClicks = true;
    static double cachedScale = 1.0;

    if (::stat(kHardwareConf, &st) != 0) {
        clicksAllowed = true;
        strengthScale = 1.0;
        return;
    }
    if (st.st_mtime != lastMtime) {
        lastMtime = st.st_mtime;
        bool clicks = true;
        double scale = 1.0;
        std::ifstream f(kHardwareConf);
        std::string line;
        while (std::getline(f, line)) {
            if (line.empty() || line[0] == '#') {
                continue;
            }
            const size_t eq = line.find('=');
            if (eq == std::string::npos) {
                continue;
            }
            const std::string key = trimAscii(line.substr(0, eq));
            const std::string val = trimAscii(line.substr(eq + 1));
            if (key == "THORCH_HAPTICS_CLICKS") {
                clicks = (val != "0" && val != "false" && val != "off");
            } else if (key == "THORCH_HAPTICS_STRENGTH") {
                if (val == "off" || val == "0") {
                    clicks = false;
                } else if (val == "light") {
                    scale = 0.62;
                } else if (val == "medium") {
                    scale = 0.82;
                } else {
                    scale = 1.0;
                }
            }
        }
        cachedClicks = clicks;
        cachedScale = scale;
    }
    clicksAllowed = cachedClicks;
    strengthScale = cachedScale;
}

void HapticClickWorker::runLoop()
{
    m_devicePath = findHapticsEventDevice();
    m_available.store(!m_devicePath.empty(), std::memory_order_relaxed);
    auto lastDiscovery = std::chrono::steady_clock::now();
    auto lastTick = std::chrono::steady_clock::now() - std::chrono::seconds(1);

    for (;;) {
        int16_t level = 0x3800;
        uint16_t durationMs = 9;
        {
            std::unique_lock<std::mutex> lock(m_mutex);
            m_cv.wait(lock, [this] {
                return m_stop || m_pending;
            });
            if (m_stop) {
                return;
            }
            m_pending = false;
            level = m_level;
            durationMs = m_durationMs;
        }

        const auto now = std::chrono::steady_clock::now();
        if (m_devicePath.empty()) {
            if (now - lastDiscovery < std::chrono::seconds(5)) {
                continue;
            }
            lastDiscovery = now;
            m_devicePath = findHapticsEventDevice();
            m_available.store(!m_devicePath.empty(), std::memory_order_relaxed);
            if (m_devicePath.empty()) {
                continue;
            }
        }

        // Respect global Thorch hardware haptics policy (/etc/thorch/hardware.conf)
        bool clicksAllowed = true;
        double strengthScale = 1.0;
        refreshHardwarePolicy(clicksAllowed, strengthScale);
        if (!clicksAllowed || level <= 0) {
            continue;
        }

        // Wait out remaining cooldown rather than silently dropping a click tick after a lock tick
        const auto nextAllowed = lastTick + std::chrono::milliseconds(22);
        if (now < nextAllowed) {
            std::unique_lock<std::mutex> lock(m_mutex);
            if (m_cv.wait_until(lock, nextAllowed, [this] { return m_stop; })) {
                return;
            }
        }

        const int16_t scaledLevel = static_cast<int16_t>(
            std::clamp<int>(static_cast<int>(level * strengthScale), 0x1000, 0x7fff));

        // Open, upload, play, wait for pulse + PM8550B braking completion, erase, and close so
        // we never occupy qcom-hv-haptics's single FF slot (max_effects == 1) when games need it.
        const int fd = ::open(m_devicePath.c_str(), O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            if (errno == ENODEV || errno == ENOENT) {
                m_devicePath.clear();
                m_available.store(false, std::memory_order_relaxed);
                lastDiscovery = std::chrono::steady_clock::now();
            }
            continue;
        }

        unsigned char ffBits[16] = {};
        const bool gotBits = ::ioctl(fd, EVIOCGBIT(EV_FF, sizeof(ffBits)), ffBits) >= 0;
        const bool useConstant = !gotBits || ffBitSupported(ffBits, FF_CONSTANT);

        ff_effect eff{};
        eff.id = -1;
        eff.replay.length = durationMs;
        eff.replay.delay = 0;

        if (useConstant) {
            eff.type = FF_CONSTANT;
            eff.u.constant.level = scaledLevel;
        } else if (ffBitSupported(ffBits, FF_RUMBLE)) {
            eff.type = FF_RUMBLE;
            const uint16_t mag = static_cast<uint16_t>(std::min<int>(static_cast<int>(scaledLevel) * 2, 0xffff));
            eff.u.rumble.strong_magnitude = static_cast<uint16_t>(mag / 2);
            eff.u.rumble.weak_magnitude = mag;
        } else {
            ::close(fd);
            continue;
        }

        if (::ioctl(fd, EVIOCSFF, &eff) == 0) {
            input_event play{};
            play.type = EV_FF;
            play.code = static_cast<uint16_t>(eff.id);
            play.value = 1;
            const ssize_t written = ::write(fd, &play, sizeof(play));
            if (written == static_cast<ssize_t>(sizeof(play))) {
                // Match thorch-inputd and HapticEngine's +18ms closed-loop braking window so
                // EVIOCRMFF never fires mid-brake and trips PM8550B HPWR_DISABLED.
                std::unique_lock<std::mutex> lock(m_mutex);
                m_cv.wait_for(lock, std::chrono::milliseconds(durationMs + 18), [this] {
                    return m_stop;
                });
            }
            ::ioctl(fd, EVIOCRMFF, eff.id);
            lastTick = std::chrono::steady_clock::now();
        }
        ::close(fd);
    }
}

} // namespace Thorch
