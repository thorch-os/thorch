// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>

namespace Thorch
{

// Background worker that emits crisp LRA haptic detents on qcom-hv-haptics
// (using FF_CONSTANT matching Thorch's HapticEngine) without ever blocking KWin.
class HapticClickWorker
{
public:
    HapticClickWorker();
    ~HapticClickWorker();

    HapticClickWorker(const HapticClickWorker &) = delete;
    HapticClickWorker &operator=(const HapticClickWorker &) = delete;

    // Request a crisp micro-detent (rate-limited; safe to call from KWin main thread).
    // level is clamped to [0, 0x7fff] (FF_CONSTANT amplitude), durationMs to [2, 40].
    void triggerTick(int16_t level = 0x3800, uint16_t durationMs = 9);
    bool isAvailable() const;

private:
    void runLoop();
    static std::string findHapticsEventDevice();
    void refreshHardwarePolicy(bool &clicksAllowed, double &strengthScale);

    std::string m_devicePath;
    std::atomic<bool> m_available{false};
    std::mutex m_mutex;
    std::condition_variable m_cv;
    bool m_stop = false;
    bool m_pending = false;
    int16_t m_level = 0x3800;
    uint16_t m_durationMs = 9;
    std::thread m_thread;
};

} // namespace Thorch
