// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QSet>
#include <QString>

#include <chrono>
#include <cstdint>
#include <string>

class VirtualInput
{
public:
    enum ModifierFlag : int {
        ModNone = 0,
        ModShift = 1 << 0,
        ModCtrl = 1 << 1,
        ModAlt = 1 << 2,
        ModSuper = 1 << 3,
    };

    struct KeySpec {
        uint16_t code = 0;
        bool implicitShift = false;
    };

    VirtualInput();
    ~VirtualInput();

    VirtualInput(const VirtualInput &) = delete;
    VirtualInput &operator=(const VirtualInput &) = delete;

    static KeySpec resolveKeyName(const QString &keyName);

    bool ensureReady();
    bool isAvailable() const;

    void movePointer(double dx, double dy, double speedMultiplier);
    // Returns the number of discrete scroll detents crossed (for subtle haptic ticks).
    int scrollPointer(double dx, double dy, bool naturalScroll);
    void setPointerButton(int button, bool pressed);
    void clickPointerButton(int button);

    void tapKey(uint16_t linuxKeyCode, int modifiersMask);
    bool tapNamedKey(const QString &keyName, int modifiersMask);
    void sendChord(const QString &chordName);

    void releaseAll();

private:
    bool ensurePointerReady();
    bool ensureKeyboardReady();
    bool openPointerDevice();
    bool openKeyboardDevice();
    void destroyDevices();
    void emitRawBatch(int fd, const struct input_event *events, size_t count);
    void logTestEvent(const std::string &line);

    std::string m_testLogPath;
    int m_pointerFd = -1;
    int m_keyboardFd = -1;
    bool m_uinputAccessible = false;
    bool m_hasPointerRetry = false;
    bool m_hasKeyboardRetry = false;
    std::chrono::steady_clock::time_point m_lastPointerRetry{};
    std::chrono::steady_clock::time_point m_lastKeyboardRetry{};

    bool m_btnState[3] = {false, false, false};
    QSet<uint16_t> m_heldKeys;

    double m_accumX = 0.0;
    double m_accumY = 0.0;
    double m_accumScrollV = 0.0;
    double m_accumScrollH = 0.0;
    int m_accumDetentV = 0;
    int m_accumDetentH = 0;
};
