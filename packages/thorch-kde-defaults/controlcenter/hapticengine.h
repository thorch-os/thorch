// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QString>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>

class HapticEngine
{
public:
    enum class PulseKind {
        Click,
        HeavyClick,
        Tick,
        KeyTap,
        KeySpecial,
    };

    enum class Strength {
        Light,
        Medium,
        Strong,
    };

    HapticEngine();
    ~HapticEngine();

    HapticEngine(const HapticEngine &) = delete;
    HapticEngine &operator=(const HapticEngine &) = delete;

    static Strength parseStrength(const QString &value);
    static QString strengthName(Strength strength);

    void trigger(PulseKind kind, Strength strength, int customDurationMs = 0);
    bool isAvailable() const;

private:
    struct PulseSpec {
        PulseKind kind = PulseKind::Click;
        uint16_t durationMs = 14;
        int16_t level = 0x5600;
    };

    static PulseSpec computePulse(PulseKind kind, Strength strength, int customDurationMs);
    static std::string discoverHapticsDevice();
    void workerLoop();

    std::string m_testLogPath;
    std::atomic<bool> m_available{false};
    std::chrono::steady_clock::time_point m_lastClick{};
    std::chrono::steady_clock::time_point m_lastTick{};
    std::chrono::steady_clock::time_point m_lastKey{};

    std::mutex m_mutex;
    std::condition_variable m_cv;
    bool m_stop = false;
    bool m_hasPending = false;
    PulseSpec m_pending{};
    std::thread m_worker;
};
