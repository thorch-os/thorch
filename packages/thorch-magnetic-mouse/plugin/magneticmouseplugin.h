// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "haptics.h"

#include <plugin.h>

#include <KConfigWatcher>

#include <QByteArray>
#include <QColor>
#include <QDBusServiceWatcher>
#include <QElapsedTimer>
#include <QLocalServer>
#include <QLocalSocket>
#include <QPointF>
#include <QPointer>
#include <QRectF>
#include <QString>
#include <QTimer>
#include <QVector>

#include <chrono>
#include <memory>

namespace KWin
{
class InputDevice;
class OutlinedBorderItem;
class Window;
enum class PointerAxis;
enum class PointerAxisSource;
enum class PointerButtonState;
} // namespace KWin

namespace Thorch
{

struct LocalTarget {
    QRectF localRect;
    int kind = 0; // 0=button, 1=text_entry, 2=slider, 3=list_item, 4=tab_or_menu, 5=wrapped_link
    int priority = 10;
    QString role;
};

struct GlobalTarget {
    QRectF rect;
    int kind = 0;
    int priority = 10;
    QString role;
    bool synthetic = false;
};

class MagneticMousePlugin : public KWin::Plugin
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.thorch.MagneticMouse")

public:
    explicit MagneticMousePlugin();
    ~MagneticMousePlugin() override;

public Q_SLOTS:
    Q_SCRIPTABLE bool enabled() const;
    Q_SCRIPTABLE void setEnabled(bool enabled);

    Q_SCRIPTABLE QString preset() const;
    Q_SCRIPTABLE void setPreset(const QString &preset);

    Q_SCRIPTABLE bool visualHalo() const;
    Q_SCRIPTABLE void setVisualHalo(bool enabled);

    Q_SCRIPTABLE bool haptics() const;
    Q_SCRIPTABLE void setHaptics(bool enabled);

    Q_SCRIPTABLE bool clickHaptics() const;
    Q_SCRIPTABLE void setClickHaptics(bool enabled);

    Q_SCRIPTABLE bool clickStabilize() const;
    Q_SCRIPTABLE void setClickStabilize(bool enabled);

    Q_SCRIPTABLE bool dualScreenPortal() const;
    Q_SCRIPTABLE void setDualScreenPortal(bool enabled);

    Q_SCRIPTABLE bool settleEnabled() const;
    Q_SCRIPTABLE void setSettleEnabled(bool enabled);

    Q_SCRIPTABLE bool scrollEnabled() const;
    Q_SCRIPTABLE void setScrollEnabled(bool enabled);

    Q_SCRIPTABLE bool scrollInverted() const;
    Q_SCRIPTABLE void setScrollInverted(bool inverted);

    Q_SCRIPTABLE void setScrollTuning(double speedScale, double accelTau, double decelTau);

    Q_SCRIPTABLE void setTuning(double snapRadius,
                                double insideFriction,
                                double approachPull,
                                double centerPull,
                                double cursorShapeFriction);

    Q_SCRIPTABLE bool jumpDirection(double dx, double dy);
    Q_SCRIPTABLE void reindexNow();
    Q_SCRIPTABLE QString statusJson() const;

private Q_SLOTS:
    void onDeviceAdded(KWin::InputDevice *device);
    void onDeviceRemoved(KWin::InputDevice *device);
    void onControllerPointerMotion(const QPointF &delta,
                                   const QPointF &deltaNonAccelerated,
                                   std::chrono::microseconds time,
                                   KWin::InputDevice *device);
    void onControllerPointerButton(quint32 button,
                                   KWin::PointerButtonState state,
                                   std::chrono::microseconds time,
                                   KWin::InputDevice *device);
    void onControllerPointerAxis(KWin::PointerAxis axis,
                                 qreal delta,
                                 qint32 deltaV120,
                                 KWin::PointerAxisSource source,
                                 bool inverted,
                                 bool autoscroll,
                                 std::chrono::microseconds time,
                                 KWin::InputDevice *device);
    void onInputPlumberDbusEvent(const QString &event, double value);
    void onPrepareForSleep(bool sleeping);
    void onInputPlumberOwnerChanged(const QString &service,
                                    const QString &oldOwner,
                                    const QString &newOwner);
    void onScrollTick();
    void onIndexerConnected();
    void onIndexerReadyRead();
    void onIndexerDisconnected();
    void onHaloFadeTimeout();
    void onSettleStep();
    void onReindexTimer();
    void onActiveWindowChanged();
    void flushConfigSave();

private:
    void loadConfig();
    void scheduleConfigSave();
    void applyPresetValues(const QString &preset);
    bool tryDualScreenPortal(const QPointF &pos, const QPointF &delta);
    void emitTargetLockTick(int16_t level = 0x3a00, uint16_t durationMs = 9);

    bool isTargetControllerMouse(KWin::InputDevice *device) const;
    void attachDevice(KWin::InputDevice *device);
    void detachDevice(KWin::InputDevice *device, bool restoreToKWin);
    void pruneHookedDevices();
    bool hasHookedDevice() const;
    KWin::InputDevice *primaryHookedDevice() const;

    bool isBypassedWindow(KWin::Window *win) const;
    void clearTargetState();

    void resetScrollState();
    double desiredScrollStickY() const;
    double desiredScrollStickX() const;

    void setupSocketServer();
    void updateIndexerActiveState(KWin::Window *contextWin = nullptr);
    void sendIndexerEnabled(bool enabled);
    void requestIndexForWindow(KWin::Window *win, bool force = false);
    void handleIndexerLine(QByteArrayView line);

    template <typename Fn>
    void forEachGlobalTarget(KWin::Window *win, Fn &&fn) const;

    QByteArray currentCursorShapeName() const;
    bool isClickableCursorShape(const QByteArray &shape) const;
    bool isTextCursorShape(const QByteArray &shape) const;
    bool isResizeCursorShape(const QByteArray &shape) const;

    void ensureHaloItem();
    void updateHalo(const QRectF &rect, bool lockedInside);
    void hideHalo();
    QColor loadAccentColor() const;

    void cancelSettle();
    void scheduleSettle(const QPointF &targetPt, KWin::Window *win);

    // Persisted configuration & defaults
    bool m_enabled = true;                       // Target assist ON (Balanced) by default
    QString m_preset = QStringLiteral("balanced");
    bool m_visualHalo = false;                   // Seamless by default
    bool m_haptics = true;                       // Target-lock LRA ticks
    bool m_clickHaptics = true;                  // Subtle mechanical release click (press owned by thorch-inputd)
    bool m_clickStabilize = true;                // Anti-drift freeze on initial trigger press
    bool m_dualScreenPortal = true;              // Seamless DSI-2 <-> DSI-1 seam funnel (bypassed in games)
    bool m_settleEnabled = true;

    double m_snapRadius = 36.0;
    double m_insideFriction = 0.28;
    double m_approachPull = 0.72;
    double m_centerPull = 0.45;
    double m_cursorShapeFriction = 0.34;

    // Debounced config persistence (avoids blocking fsync on KWin's compositor thread)
    QTimer m_saveConfigTimer;
    bool m_configDirty = false;

    // Inertial natural scrolling configuration & state (Left Stick via InputPlumber DBusDevice)
    bool m_scrollEnabled = true;                 // Smooth Left Stick scroll ON by default
    bool m_scrollInverted = false;
    double m_scrollSpeedScale = 1.0;
    double m_scrollAccelTau = 0.20;
    double m_scrollDecelTau = 0.16;

    bool m_scrollUp = false;
    bool m_scrollDown = false;
    bool m_scrollLeft = false;
    bool m_scrollRight = false;
    double m_scrollVelX = 0.0;
    double m_scrollVelY = 0.0;
    double m_scrollRemX = 0.0; // sub-unit v120 accumulator (120 = 1 wheel notch)
    double m_scrollRemY = 0.0;
    double m_scrollHoldSec = 0.0;
    QTimer m_scrollTimer;
    QElapsedTimer m_scrollClock;
    qint64 m_lastScrollNs = 0;
    quint64 m_scrollEventCount = 0;
    std::unique_ptr<QDBusServiceWatcher> m_inputPlumberWatcher;

    // Anti-drift click stabilization state
    bool m_clickStabilizeActive = false;
    int m_pressedButtons = 0;
    QElapsedTimer m_clickPressTimer;
    QPointF m_clickDriftAccum;

    // Dual-screen seam portal cooldown
    QElapsedTimer m_portalCooldown;

    // Target-lock haptic cooldown
    QElapsedTimer m_lockTickCooldown;

    // Hooked virtual mouse device(s)
    QVector<QPointer<KWin::InputDevice>> m_hookedDevices;

    // Out-of-process AT-SPI2 indexer IPC
    std::unique_ptr<QLocalServer> m_server;
    QPointer<QLocalSocket> m_indexerClient;
    QByteArray m_rxBuffer;
    quint64 m_nextSeq = 1;
    quint64 m_lastSentSeq = 0;
    bool m_indexerSentEnabled = false;
    bool m_indexerEnabledKnown = false;

    // Streaming parse state
    bool m_parsingBatch = false;
    quint64 m_parseSeq = 0;
    quint32 m_parsePid = 0;
    int m_parseFrameW = 0;
    int m_parseFrameH = 0;
    int m_parseCoordMode = 0;
    QVector<LocalTarget> m_parseTargets;

    // Active cached target set for current hovered window
    QPointer<KWin::Window> m_trackedWindow;
    quint32 m_cachedPid = 0;
    int m_cachedFrameW = 0;
    int m_cachedFrameH = 0;
    int m_cachedCoordMode = 0;
    QVector<LocalTarget> m_cachedTargets;
    QSizeF m_lastQueriedSize;
    QString m_lastQueriedCaption;
    QElapsedTimer m_lastCaptionQueryTime;

    // Physics / lock state
    bool m_hasLockedTarget = false;
    bool m_lockedInside = false;
    GlobalTarget m_lockedTarget;
    QPointF m_escapeAccum;
    std::chrono::microseconds m_lastMotionTime{0};
    QPointF m_lastMoveDir;
    bool m_movedSinceSettle = false;
    bool m_wasClickableShape = false;

    // Telemetry for tuning
    quint64 m_motionCount = 0;
    double m_lastRawSpeedPps = 0.0;
    double m_lastAccelSpeedPps = 0.0;

    // Smooth spring-glide settle state (guarded against external mouse/touch & window changes)
    QTimer m_settleDelayTimer;
    QTimer m_settleStepTimer;
    QPointF m_settleDestination;
    QPointF m_settleExpectedPos;
    QPointer<KWin::Window> m_settleWindow;
    QPointF m_settleWindowOrigin;
    int m_settleStepsRemaining = 0;

    // Optional visual overlay halo (off by default)
    std::unique_ptr<KWin::OutlinedBorderItem> m_haloItem;
    QColor m_accentColor;
    KConfigWatcher::Ptr m_kdeglobalsWatcher;
    QTimer m_haloFadeTimer;
    QRectF m_lastHaloRect;
    bool m_lastHaloLocked = false;

    // Re-index debounce
    QTimer m_reindexTimer;

    // Non-blocking LRA haptics worker
    HapticClickWorker m_hapticWorker;
};

} // namespace Thorch
