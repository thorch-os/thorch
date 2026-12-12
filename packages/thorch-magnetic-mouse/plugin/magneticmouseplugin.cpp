// SPDX-License-Identifier: GPL-2.0-or-later
#include "magneticmouseplugin.h"

#include <core/inputdevice.h>
#include <core/output.h>
#include <cursor.h>
#include <cursorsource.h>
#include <effect/globals.h>
#include <input.h>
#include <main.h>
#include <pointer_input.h>
#include <scene/borderoutline.h>
#include <scene/borderradius.h>
#include <scene/outlinedborderitem.h>
#include <scene/workspacescene.h>
#include <wayland/surface.h>
#include <wayland_server.h>
#include <window.h>
#include <workspace.h>

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>

#include <algorithm>
#include <charconv>
#include <cmath>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

Q_LOGGING_CATEGORY(THORCH_MAGNETIC_MOUSE, "thorch.magneticmouse", QtInfoMsg)

namespace Thorch
{

namespace
{

constexpr int kKindTextEntry = 1;
constexpr int kKindSlider = 2;
constexpr int kKindWrappedLink = 5;

constexpr qsizetype kMaxRxBufferBytes = 256 * 1024;
constexpr int kMaxParseTargets = 320;
constexpr qint64 kMaxOutboundBytes = 8192;

constexpr double kMinScrollAccelTau = 0.02;
constexpr double kMaxScrollAccelTau = 0.45;
constexpr double kMinScrollDecelTau = 0.04;
constexpr double kMaxScrollDecelTau = 0.80;

double clampDouble(double v, double lo, double hi)
{
    if (!std::isfinite(v)) {
        return lo;
    }
    return std::max(lo, std::min(hi, v));
}

bool parseIntView(QByteArrayView view, int &out)
{
    if (view.isEmpty()) {
        return false;
    }
    int val = 0;
    const char *begin = view.data();
    const char *end = begin + view.size();
    const auto res = std::from_chars(begin, end, val);
    if (res.ec != std::errc{} || res.ptr != end) {
        return false;
    }
    out = val;
    return true;
}

bool parseUint64View(QByteArrayView view, quint64 &out)
{
    if (view.isEmpty()) {
        return false;
    }
    quint64 val = 0;
    const char *begin = view.data();
    const char *end = begin + view.size();
    const auto res = std::from_chars(begin, end, val);
    if (res.ec != std::errc{} || res.ptr != end) {
        return false;
    }
    out = val;
    return true;
}

bool parseUint32View(QByteArrayView view, quint32 &out)
{
    if (view.isEmpty()) {
        return false;
    }
    quint32 val = 0;
    const char *begin = view.data();
    const char *end = begin + view.size();
    const auto res = std::from_chars(begin, end, val);
    if (res.ec != std::errc{} || res.ptr != end) {
        return false;
    }
    out = val;
    return true;
}

bool validateRuntimeDirPath(const QByteArray &dirPath)
{
    if (dirPath.isEmpty()) {
        return false;
    }
    struct stat st{};
    if (::lstat(dirPath.constData(), &st) != 0) {
        return false;
    }
    return S_ISDIR(st.st_mode) && st.st_uid == ::getuid() && ((st.st_mode & 0777) == 0700);
}

QPointF closestPointInRect(const QPointF &p, const QRectF &r)
{
    return QPointF(clampDouble(p.x(), r.left(), r.right()),
                   clampDouble(p.y(), r.top(), r.bottom()));
}

double distanceToRect(const QPointF &p, const QRectF &r)
{
    const QPointF cp = closestPointInRect(p, r);
    return std::hypot(p.x() - cp.x(), p.y() - cp.y());
}

QRectF targetCoreRect(const QRectF &r)
{
    if (r.width() <= 140.0 && r.height() <= 90.0) {
        const QPointF c = r.center();
        return QRectF(c.x(), c.y(), 0.0, 0.0);
    }
    const double insetY = r.height() * 0.48;
    const double insetX = std::min(r.width() * 0.35, 36.0);
    QRectF core = r.adjusted(insetX, insetY, -insetX, -insetY);
    if (core.width() < 1.0) {
        core.setLeft(r.center().x());
        core.setRight(r.center().x());
    }
    if (core.height() < 1.0) {
        core.setTop(r.center().y());
        core.setBottom(r.center().y());
    }
    return core;
}

struct TargetHit {
    QRectF rect;
    int kind = 0;
    int priority = 10;
    const QString *role = nullptr;
    bool synthetic = false;
};

bool sameRectApprox(const QRectF &a, const QRectF &b)
{
    return std::abs(a.x() - b.x()) <= 3.0 &&
           std::abs(a.y() - b.y()) <= 3.0 &&
           std::abs(a.width() - b.width()) <= 4.0 &&
           std::abs(a.height() - b.height()) <= 4.0;
}

GlobalTarget materializeTarget(const TargetHit &h)
{
    GlobalTarget gt;
    gt.rect = h.rect;
    gt.kind = h.kind;
    gt.priority = h.priority;
    gt.role = h.role ? *h.role : QString();
    gt.synthetic = h.synthetic;
    return gt;
}

std::chrono::microseconds steadyNowMicros()
{
    return std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch());
}

QString stripDigits(const QString &s)
{
    QString out;
    out.reserve(s.size());
    for (QChar ch : s) {
        if (!ch.isDigit()) {
            out.append(ch);
        }
    }
    return out;
}

bool isKnownGameOrEmulatorToken(const QString &raw)
{
    if (raw.isEmpty()) {
        return false;
    }
    const QString lower = raw.toLower();
    if (lower.startsWith(QLatin1String("steam_app_")) ||
        lower.endsWith(QLatin1String(".exe")) ||
        lower.contains(QLatin1String("gamescope")) ||
        lower.contains(QLatin1String("dolphin-emu")) ||
        lower.contains(QLatin1String("melonds")) ||
        lower.contains(QLatin1String("azahar")) ||
        lower.contains(QLatin1String("citra")) ||
        lower.contains(QLatin1String("duckstation")) ||
        lower.contains(QLatin1String("pcsx2")) ||
        lower.contains(QLatin1String("rpcs3")) ||
        lower.contains(QLatin1String("cemu")) ||
        lower.contains(QLatin1String("retroarch")) ||
        lower.contains(QLatin1String("ppsspp")) ||
        lower.contains(QLatin1String("ryujinx")) ||
        lower.contains(QLatin1String("yuzu")) ||
        lower.contains(QLatin1String("eden")) ||
        lower.contains(QLatin1String("suyu")) ||
        lower.contains(QLatin1String("xemu")) ||
        lower.contains(QLatin1String("flycast")) ||
        lower.contains(QLatin1String("vita3k")) ||
        lower.contains(QLatin1String("shadps4")) ||
        lower.contains(QLatin1String("scummvm")) ||
        lower.contains(QLatin1String("dosbox")) ||
        lower.contains(QLatin1String("mgba")) ||
        lower.contains(QLatin1String("mupen64"))) {
        return true;
    }
    return false;
}

bool isKnownGameOrEmulatorWindow(KWin::Window *win)
{
    if (!win || win->isDeleted()) {
        return false;
    }
    return isKnownGameOrEmulatorToken(win->resourceClass()) ||
           isKnownGameOrEmulatorToken(win->resourceName()) ||
           isKnownGameOrEmulatorToken(win->desktopFileName());
}

} // namespace

MagneticMousePlugin::MagneticMousePlugin()
    : m_accentColor(loadAccentColor())
{
    qCInfo(THORCH_MAGNETIC_MOUSE) << "Initializing Thorch Magnetic Controller Mouse plugin";

    loadConfig();

    m_scrollClock.start();
    m_portalCooldown.start();
    m_lockTickCooldown.start();
    m_lastCaptionQueryTime.start();

    // Debounced config persistence so D-Bus tuning never calls fsync() on KWin's hot path
    m_saveConfigTimer.setSingleShot(true);
    m_saveConfigTimer.setInterval(300);
    connect(&m_saveConfigTimer, &QTimer::timeout, this, &MagneticMousePlugin::flushConfigSave);

    // Watch kdeglobals for accent-color changes instead of reading KConfig during motion events
    m_kdeglobalsWatcher = KConfigWatcher::create(KSharedConfig::openConfig(QStringLiteral("kdeglobals")));
    connect(m_kdeglobalsWatcher.data(), &KConfigWatcher::configChanged, this,
            [this](const KConfigGroup &group, const QByteArrayList & /*names*/) {
                if (group.name() == QLatin1String("General")) {
                    m_accentColor = loadAccentColor();
                }
            });

    m_haloFadeTimer.setSingleShot(true);
    m_haloFadeTimer.setInterval(1800);
    connect(&m_haloFadeTimer, &QTimer::timeout, this, &MagneticMousePlugin::onHaloFadeTimeout);

    m_scrollTimer.setInterval(8);
    m_scrollTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_scrollTimer, &QTimer::timeout, this, &MagneticMousePlugin::onScrollTick);

    // Smooth spring-glide settle when the right stick stops near or off-center on a button.
    // Skips text entries, sliders, multi-line wrapped links, bypassed/game windows, and external mouse/touch motion.
    m_settleDelayTimer.setSingleShot(true);
    m_settleDelayTimer.setInterval(38);
    connect(&m_settleDelayTimer, &QTimer::timeout, this, [this]() {
        if (!m_enabled || !m_settleEnabled || !m_movedSinceSettle || !hasHookedDevice()) {
            return;
        }
        auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
        if (!ptr || ptr->isConstrained() || ptr->areButtonsPressed() || m_scrollTimer.isActive()) {
            return;
        }
        KWin::Window *win = ptr->hover();
        if (!win || win->isDeleted() || isBypassedWindow(win)) {
            return;
        }
        // Abort if an external mouse/touchscreen moved the cursor since the right stick stopped
        const QPointF pos = ptr->pos();
        if (std::hypot(pos.x() - m_settleExpectedPos.x(), pos.y() - m_settleExpectedPos.y()) > 1.5) {
            m_movedSinceSettle = false;
            return;
        }
        const QByteArray shape = currentCursorShapeName();
        if (isTextCursorShape(shape) || isResizeCursorShape(shape)) {
            return;
        }

        bool hasInside = false;
        TargetHit bestInside{};
        double bestInsideArea = 1e18;

        forEachGlobalTarget(win, [&](const TargetHit &t) {
            if (t.kind == kKindWrappedLink) {
                return;
            }
            if (t.rect.contains(pos)) {
                const double area = t.rect.width() * t.rect.height() / (1.0 + 0.08 * t.priority);
                if (area < bestInsideArea) {
                    bestInsideArea = area;
                    bestInside = t;
                    hasInside = true;
                }
            }
        });

        if (hasInside) {
            if (bestInside.kind == kKindTextEntry || bestInside.kind == kKindSlider) {
                return;
            }
            const QPointF corePt = closestPointInRect(pos, targetCoreRect(bestInside.rect));
            const double dCore = std::hypot(corePt.x() - pos.x(), corePt.y() - pos.y());
            if (dCore >= 2.5 && dCore <= 42.0) {
                m_movedSinceSettle = false;
                scheduleSettle(corePt, win);
            }
            return;
        }

        // If cursor is already on a clickable cursor-shape (e.g. a wrapped prose link),
        // do NOT pull it away onto a nearby button.
        if (isClickableCursorShape(shape)) {
            return;
        }

        double bestDist = 22.0;
        bool hasNear = false;
        TargetHit bestNear{};
        QPointF bestDest;

        forEachGlobalTarget(win, [&](const TargetHit &t) {
            if (t.kind == kKindTextEntry || t.kind == kKindSlider || t.kind == kKindWrappedLink) {
                return;
            }
            if (t.rect.width() > 320.0 || t.rect.height() > 120.0) {
                return;
            }
            const double d = distanceToRect(pos, t.rect);
            if (d > 0.5 && d < bestDist) {
                const QPointF corePt = closestPointInRect(pos, targetCoreRect(t.rect));
                const QPointF toTarget = corePt - pos;
                const double len = std::hypot(toTarget.x(), toTarget.y());
                if (len > 1.0) {
                    const double dot = (toTarget.x() * m_lastMoveDir.x() + toTarget.y() * m_lastMoveDir.y()) / len;
                    if (d <= 10.0 || dot > 0.05) {
                        bestDist = d;
                        bestNear = t;
                        bestDest = corePt;
                        hasNear = true;
                    }
                }
            }
        });

        if (hasNear) {
            m_movedSinceSettle = false;
            m_lockedTarget = materializeTarget(bestNear);
            m_hasLockedTarget = true;
            m_lockedInside = true;
            m_escapeAccum = QPointF(0.0, 0.0);
            emitTargetLockTick(0x3a00, 9);
            scheduleSettle(bestDest, win);
        }
    });

    m_settleStepTimer.setInterval(8);
    connect(&m_settleStepTimer, &QTimer::timeout, this, &MagneticMousePlugin::onSettleStep);

    m_reindexTimer.setSingleShot(true);
    m_reindexTimer.setInterval(120);
    connect(&m_reindexTimer, &QTimer::timeout, this, &MagneticMousePlugin::onReindexTimer);

    setupSocketServer();

    if (auto *inp = KWin::input()) {
        for (KWin::InputDevice *dev : inp->devices()) {
            if (isTargetControllerMouse(dev)) {
                attachDevice(dev);
            }
        }
        connect(inp, &KWin::InputRedirection::deviceAdded, this, &MagneticMousePlugin::onDeviceAdded);
        connect(inp, &KWin::InputRedirection::deviceRemoved, this, &MagneticMousePlugin::onDeviceRemoved);
    }

    if (auto *ws = KWin::Workspace::self()) {
        connect(ws, &KWin::Workspace::windowActivated, this, &MagneticMousePlugin::onActiveWindowChanged);
    }

    // Listen to InputPlumber DBusDevice events for Left Stick scrolling
    if (!QDBusConnection::systemBus().connect(
            QStringLiteral("org.shadowblip.InputPlumber"),
            QString(),
            QStringLiteral("org.shadowblip.Input.DBusDevice"),
            QStringLiteral("InputEvent"),
            this,
            SLOT(onInputPlumberDbusEvent(QString,double)))) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Failed to connect to InputPlumber DBusDevice InputEvent signal";
    }

    // Reset stuck scroll/settle state cleanly across s2idle suspend/resume
    if (!QDBusConnection::systemBus().connect(
            QStringLiteral("org.freedesktop.login1"),
            QStringLiteral("/org/freedesktop/login1"),
            QStringLiteral("org.freedesktop.login1.Manager"),
            QStringLiteral("PrepareForSleep"),
            this,
            SLOT(onPrepareForSleep(bool)))) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Failed to connect to login1 PrepareForSleep signal";
    }

    // Failsafe: if InputPlumber restarts or crashes mid-scroll, immediately clear latched scroll axes
    m_inputPlumberWatcher = std::make_unique<QDBusServiceWatcher>(
        QStringLiteral("org.shadowblip.InputPlumber"),
        QDBusConnection::systemBus(),
        QDBusServiceWatcher::WatchForOwnerChange);
    connect(m_inputPlumberWatcher.get(), &QDBusServiceWatcher::serviceOwnerChanged,
            this, &MagneticMousePlugin::onInputPlumberOwnerChanged);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerService(QStringLiteral("org.thorch.MagneticMouse"))) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Failed to register org.thorch.MagneticMouse D-Bus service";
    }
    if (!bus.registerObject(QStringLiteral("/MagneticMouse"), this, QDBusConnection::ExportScriptableSlots)) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Failed to register /MagneticMouse D-Bus object";
    }
}

MagneticMousePlugin::~MagneticMousePlugin()
{
    qCInfo(THORCH_MAGNETIC_MOUSE) << "Unloading Thorch Magnetic Controller Mouse plugin";

    flushConfigSave();
    resetScrollState();
    cancelSettle();
    hideHalo();
    m_haloItem.reset();

    QDBusConnection::systemBus().disconnect(
        QStringLiteral("org.shadowblip.InputPlumber"),
        QString(),
        QStringLiteral("org.shadowblip.Input.DBusDevice"),
        QStringLiteral("InputEvent"),
        this,
        SLOT(onInputPlumberDbusEvent(QString,double)));

    QDBusConnection::systemBus().disconnect(
        QStringLiteral("org.freedesktop.login1"),
        QStringLiteral("/org/freedesktop/login1"),
        QStringLiteral("org.freedesktop.login1.Manager"),
        QStringLiteral("PrepareForSleep"),
        this,
        SLOT(onPrepareForSleep(bool)));

    m_inputPlumberWatcher.reset();

    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.unregisterObject(QStringLiteral("/MagneticMouse"));
    bus.unregisterService(QStringLiteral("org.thorch.MagneticMouse"));

    const auto devicesCopy = m_hookedDevices;
    for (const auto &dev : devicesCopy) {
        if (dev) {
            detachDevice(dev.data(), true);
        }
    }
    m_hookedDevices.clear();

    if (QLocalSocket *client = m_indexerClient.data()) {
        m_indexerClient.clear();
        client->disconnect(this);
        client->write("E 0\n");
        client->flush();
        client->disconnectFromServer();
        client->deleteLater();
    }
    if (m_server) {
        m_server->close();
        m_server.reset();
    }
}

void MagneticMousePlugin::loadConfig()
{
    const KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("thorch-magnetic-mouserc"));
    const KConfigGroup g = cfg->group(QStringLiteral("General"));

    m_preset = g.readEntry(QStringLiteral("Preset"), QStringLiteral("balanced")).toLower();
    applyPresetValues(m_preset);

    if (m_preset == QLatin1String("custom")) {
        m_enabled = g.readEntry(QStringLiteral("Enabled"), true);
        m_snapRadius = clampDouble(g.readEntry(QStringLiteral("SnapRadius"), 36.0), 0.0, 96.0);
        m_insideFriction = clampDouble(g.readEntry(QStringLiteral("InsideFriction"), 0.28), 0.12, 1.0);
        m_approachPull = clampDouble(g.readEntry(QStringLiteral("ApproachPull"), 0.72), 0.0, 1.5);
        m_centerPull = clampDouble(g.readEntry(QStringLiteral("CenterPull"), 0.45), 0.0, 1.2);
        m_cursorShapeFriction = clampDouble(g.readEntry(QStringLiteral("CursorShapeFriction"), 0.34), 0.15, 1.0);
    }

    m_visualHalo = g.readEntry(QStringLiteral("VisualHalo"), false);
    m_haptics = g.readEntry(QStringLiteral("Haptics"), true);
    m_clickHaptics = g.readEntry(QStringLiteral("ClickHaptics"), true);
    m_clickStabilize = g.readEntry(QStringLiteral("ClickStabilize"), true);
    m_dualScreenPortal = g.readEntry(QStringLiteral("DualScreenPortal"), true);
    m_settleEnabled = g.readEntry(QStringLiteral("SettleEnabled"), true);

    m_scrollEnabled = g.readEntry(QStringLiteral("ScrollEnabled"), true);
    m_scrollInverted = g.readEntry(QStringLiteral("ScrollInverted"), false);
    m_scrollSpeedScale = clampDouble(g.readEntry(QStringLiteral("ScrollSpeedScale"), 1.0), 0.25, 3.0);
    m_scrollAccelTau = clampDouble(g.readEntry(QStringLiteral("ScrollAccelTau"), 0.20),
                                   kMinScrollAccelTau, kMaxScrollAccelTau);
    m_scrollDecelTau = clampDouble(g.readEntry(QStringLiteral("ScrollDecelTau"), 0.16),
                                   kMinScrollDecelTau, kMaxScrollDecelTau);
}

void MagneticMousePlugin::scheduleConfigSave()
{
    m_configDirty = true;
    m_saveConfigTimer.start();
}

void MagneticMousePlugin::flushConfigSave()
{
    m_saveConfigTimer.stop();
    if (!m_configDirty) {
        return;
    }
    m_configDirty = false;
    const KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("thorch-magnetic-mouserc"));
    KConfigGroup g = cfg->group(QStringLiteral("General"));
    g.writeEntry(QStringLiteral("Preset"), m_preset);
    g.writeEntry(QStringLiteral("Enabled"), m_enabled);
    g.writeEntry(QStringLiteral("VisualHalo"), m_visualHalo);
    g.writeEntry(QStringLiteral("Haptics"), m_haptics);
    g.writeEntry(QStringLiteral("ClickHaptics"), m_clickHaptics);
    g.writeEntry(QStringLiteral("ClickStabilize"), m_clickStabilize);
    g.writeEntry(QStringLiteral("DualScreenPortal"), m_dualScreenPortal);
    g.writeEntry(QStringLiteral("SettleEnabled"), m_settleEnabled);
    g.writeEntry(QStringLiteral("SnapRadius"), m_snapRadius);
    g.writeEntry(QStringLiteral("InsideFriction"), m_insideFriction);
    g.writeEntry(QStringLiteral("ApproachPull"), m_approachPull);
    g.writeEntry(QStringLiteral("CenterPull"), m_centerPull);
    g.writeEntry(QStringLiteral("CursorShapeFriction"), m_cursorShapeFriction);
    g.writeEntry(QStringLiteral("ScrollEnabled"), m_scrollEnabled);
    g.writeEntry(QStringLiteral("ScrollInverted"), m_scrollInverted);
    g.writeEntry(QStringLiteral("ScrollSpeedScale"), m_scrollSpeedScale);
    g.writeEntry(QStringLiteral("ScrollAccelTau"), m_scrollAccelTau);
    g.writeEntry(QStringLiteral("ScrollDecelTau"), m_scrollDecelTau);
    cfg->sync();
}

void MagneticMousePlugin::applyPresetValues(const QString &preset)
{
    if (preset == QLatin1String("off")) {
        m_preset = QStringLiteral("off");
        m_enabled = false;
    } else if (preset == QLatin1String("subtle")) {
        m_preset = QStringLiteral("subtle");
        m_enabled = true;
        m_snapRadius = 24.0;
        m_insideFriction = 0.44;
        m_approachPull = 0.44;
        m_centerPull = 0.28;
        m_cursorShapeFriction = 0.50;
    } else if (preset == QLatin1String("strong")) {
        m_preset = QStringLiteral("strong");
        m_enabled = true;
        m_snapRadius = 46.0;
        m_insideFriction = 0.20;
        m_approachPull = 0.92;
        m_centerPull = 0.62;
        m_cursorShapeFriction = 0.24;
    } else if (preset == QLatin1String("custom")) {
        m_preset = QStringLiteral("custom");
        m_enabled = true;
    } else {
        m_preset = QStringLiteral("balanced");
        m_enabled = true;
        m_snapRadius = 36.0;
        m_insideFriction = 0.28;
        m_approachPull = 0.72;
        m_centerPull = 0.45;
        m_cursorShapeFriction = 0.34;
    }
}

void MagneticMousePlugin::emitTargetLockTick(int16_t level, uint16_t durationMs)
{
    if (!m_haptics) {
        return;
    }
    if (m_lockTickCooldown.isValid() && m_lockTickCooldown.elapsed() < 95) {
        return;
    }
    m_lockTickCooldown.restart();
    m_hapticWorker.triggerTick(level, durationMs);
}

bool MagneticMousePlugin::enabled() const
{
    return m_enabled;
}

void MagneticMousePlugin::setEnabled(bool enabled)
{
    if (m_enabled == enabled) {
        return;
    }
    m_enabled = enabled;
    if (!m_enabled) {
        m_preset = QStringLiteral("off");
        clearTargetState();
        cancelSettle();
    } else {
        if (m_preset == QLatin1String("off")) {
            applyPresetValues(QStringLiteral("balanced"));
        }
        if (hasHookedDevice()) {
            if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
                requestIndexForWindow(ptr->hover(), true);
            }
        }
    }
    updateIndexerActiveState();
    scheduleConfigSave();
}

QString MagneticMousePlugin::preset() const
{
    return m_enabled ? m_preset : QStringLiteral("off");
}

void MagneticMousePlugin::setPreset(const QString &preset)
{
    const QString norm = preset.trimmed().toLower();
    if (norm != QLatin1String("off") &&
        norm != QLatin1String("subtle") &&
        norm != QLatin1String("balanced") &&
        norm != QLatin1String("strong")) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Ignoring invalid preset:" << preset;
        return;
    }
    applyPresetValues(norm);
    cancelSettle();
    if (!m_enabled) {
        clearTargetState();
    } else if (hasHookedDevice()) {
        if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
            requestIndexForWindow(ptr->hover(), true);
        }
    }
    updateIndexerActiveState();
    scheduleConfigSave();
}

bool MagneticMousePlugin::visualHalo() const
{
    return m_visualHalo;
}

void MagneticMousePlugin::setVisualHalo(bool enabled)
{
    m_visualHalo = enabled;
    if (!m_visualHalo) {
        hideHalo();
    }
    scheduleConfigSave();
}

bool MagneticMousePlugin::haptics() const
{
    return m_haptics;
}

void MagneticMousePlugin::setHaptics(bool enabled)
{
    m_haptics = enabled;
    scheduleConfigSave();
}

bool MagneticMousePlugin::clickHaptics() const
{
    return m_clickHaptics;
}

void MagneticMousePlugin::setClickHaptics(bool enabled)
{
    m_clickHaptics = enabled;
    scheduleConfigSave();
}

bool MagneticMousePlugin::clickStabilize() const
{
    return m_clickStabilize;
}

void MagneticMousePlugin::setClickStabilize(bool enabled)
{
    m_clickStabilize = enabled;
    if (!m_clickStabilize) {
        m_clickStabilizeActive = false;
    }
    scheduleConfigSave();
}

bool MagneticMousePlugin::dualScreenPortal() const
{
    return m_dualScreenPortal;
}

void MagneticMousePlugin::setDualScreenPortal(bool enabled)
{
    m_dualScreenPortal = enabled;
    scheduleConfigSave();
}

bool MagneticMousePlugin::settleEnabled() const
{
    return m_settleEnabled;
}

void MagneticMousePlugin::setSettleEnabled(bool enabled)
{
    m_settleEnabled = enabled;
    if (!m_settleEnabled) {
        cancelSettle();
    }
    scheduleConfigSave();
}

bool MagneticMousePlugin::scrollEnabled() const
{
    return m_scrollEnabled;
}

void MagneticMousePlugin::setScrollEnabled(bool enabled)
{
    m_scrollEnabled = enabled;
    if (!m_scrollEnabled) {
        resetScrollState();
    }
    scheduleConfigSave();
}

bool MagneticMousePlugin::scrollInverted() const
{
    return m_scrollInverted;
}

void MagneticMousePlugin::setScrollInverted(bool inverted)
{
    m_scrollInverted = inverted;
    scheduleConfigSave();
}

void MagneticMousePlugin::setScrollTuning(double speedScale, double accelTau, double decelTau)
{
    if (!std::isfinite(speedScale) || !std::isfinite(accelTau) || !std::isfinite(decelTau)) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Ignoring non-finite setScrollTuning arguments";
        return;
    }
    m_scrollSpeedScale = clampDouble(speedScale, 0.25, 3.0);
    m_scrollAccelTau = clampDouble(accelTau, kMinScrollAccelTau, kMaxScrollAccelTau);
    m_scrollDecelTau = clampDouble(decelTau, kMinScrollDecelTau, kMaxScrollDecelTau);
    scheduleConfigSave();
}

void MagneticMousePlugin::setTuning(double snapRadius,
                                    double insideFriction,
                                    double approachPull,
                                    double centerPull,
                                    double cursorShapeFriction)
{
    if (!std::isfinite(snapRadius) || !std::isfinite(insideFriction) ||
        !std::isfinite(approachPull) || !std::isfinite(centerPull) ||
        !std::isfinite(cursorShapeFriction)) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Ignoring non-finite setTuning arguments";
        return;
    }
    const bool wasEnabled = m_enabled;
    m_preset = QStringLiteral("custom");
    m_enabled = true;
    m_snapRadius = clampDouble(snapRadius, 0.0, 96.0);
    m_insideFriction = clampDouble(insideFriction, 0.12, 1.0);
    m_approachPull = clampDouble(approachPull, 0.0, 1.5);
    m_centerPull = clampDouble(centerPull, 0.0, 1.2);
    m_cursorShapeFriction = clampDouble(cursorShapeFriction, 0.15, 1.0);
    cancelSettle();
    updateIndexerActiveState();
    if (!wasEnabled && hasHookedDevice()) {
        if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
            requestIndexForWindow(ptr->hover(), true);
        }
    }
    scheduleConfigSave();
}

bool MagneticMousePlugin::jumpDirection(double dx, double dy)
{
    if (!m_enabled || !hasHookedDevice() || !std::isfinite(dx) || !std::isfinite(dy)) {
        return false;
    }
    const double dirLen = std::hypot(dx, dy);
    if (!std::isfinite(dirLen) || dirLen < 1e-4) {
        return false;
    }
    const QPointF dir(dx / dirLen, dy / dirLen);

    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (!ptr || ptr->isConstrained()) {
        return false;
    }

    KWin::Window *win = ptr->hover();
    if ((!win || win->isDeleted()) && KWin::Workspace::self()) {
        win = KWin::Workspace::self()->activeWindow();
    }
    if (!win || win->isDeleted() || isBypassedWindow(win)) {
        return false;
    }

    const QPointF pos = ptr->pos();
    double bestScore = 1e18;
    bool foundBest = false;
    TargetHit best{};

    forEachGlobalTarget(win, [&](const TargetHit &t) {
        if (t.kind == kKindWrappedLink || t.rect.contains(pos)) {
            return;
        }
        const QPointF center = t.rect.center();
        const QPointF v = center - pos;
        const double dist = std::hypot(v.x(), v.y());
        if (dist < 6.0) {
            return;
        }
        const double proj = (v.x() * dir.x() + v.y() * dir.y()) / dist;
        if (proj < 0.45) {
            return;
        }
        const double perp = std::abs(v.x() * (-dir.y()) + v.y() * dir.x());
        const double score = dist + perp * 2.2;
        if (score < bestScore) {
            bestScore = score;
            best = t;
            foundBest = true;
        }
    });

    if (!foundBest) {
        return false;
    }

    cancelSettle();
    ptr->warp(best.rect.center());
    m_lockedTarget = materializeTarget(best);
    m_hasLockedTarget = true;
    m_lockedInside = true;
    m_escapeAccum = QPointF(0.0, 0.0);
    m_movedSinceSettle = false;
    if (m_visualHalo) {
        updateHalo(best.rect, true);
    }
    emitTargetLockTick(0x4200, 10);
    return true;
}

void MagneticMousePlugin::reindexNow()
{
    if (!m_enabled || !hasHookedDevice()) {
        return;
    }
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    KWin::Window *win = ptr ? ptr->hover() : nullptr;
    if ((!win || win->isDeleted()) && KWin::Workspace::self()) {
        win = KWin::Workspace::self()->activeWindow();
    }
    if (win && !win->isDeleted() && !isBypassedWindow(win)) {
        requestIndexForWindow(win, true);
    }
}

QString MagneticMousePlugin::statusJson() const
{
    int liveHooked = 0;
    for (const auto &dev : m_hookedDevices) {
        if (!dev.isNull()) {
            liveHooked++;
        }
    }

    QJsonObject obj;
    obj.insert(QStringLiteral("enabled"), m_enabled);
    obj.insert(QStringLiteral("preset"), preset());
    obj.insert(QStringLiteral("visualHalo"), m_visualHalo);
    obj.insert(QStringLiteral("haptics"), m_haptics);
    obj.insert(QStringLiteral("clickHaptics"), m_clickHaptics);
    obj.insert(QStringLiteral("clickStabilize"), m_clickStabilize);
    obj.insert(QStringLiteral("dualScreenPortal"), m_dualScreenPortal);
    obj.insert(QStringLiteral("hapticsAvailable"), m_hapticWorker.isAvailable());
    obj.insert(QStringLiteral("settleEnabled"), m_settleEnabled);
    obj.insert(QStringLiteral("indexerConnected"), m_indexerClient && m_indexerClient->state() == QLocalSocket::ConnectedState);
    obj.insert(QStringLiteral("indexerActive"), m_indexerSentEnabled);
    obj.insert(QStringLiteral("hookedDevices"), liveHooked);
    obj.insert(QStringLiteral("cachedPid"), static_cast<qint64>(m_cachedPid));
    obj.insert(QStringLiteral("cachedTargets"), static_cast<int>(m_cachedTargets.size()));
    obj.insert(QStringLiteral("cursorShape"), QString::fromLatin1(currentCursorShapeName()));
    obj.insert(QStringLiteral("motionCount"), static_cast<qint64>(m_motionCount));
    obj.insert(QStringLiteral("lastRawSpeedPps"), std::round(m_lastRawSpeedPps));
    obj.insert(QStringLiteral("lastAccelSpeedPps"), std::round(m_lastAccelSpeedPps));

    QJsonObject scroll;
    scroll.insert(QStringLiteral("enabled"), m_scrollEnabled);
    scroll.insert(QStringLiteral("inverted"), m_scrollInverted);
    scroll.insert(QStringLiteral("speedScale"), m_scrollSpeedScale);
    scroll.insert(QStringLiteral("accelTau"), m_scrollAccelTau);
    scroll.insert(QStringLiteral("decelTau"), m_scrollDecelTau);
    scroll.insert(QStringLiteral("velX"), std::round(m_scrollVelX));
    scroll.insert(QStringLiteral("velY"), std::round(m_scrollVelY));
    scroll.insert(QStringLiteral("stickX"), desiredScrollStickX());
    scroll.insert(QStringLiteral("stickY"), desiredScrollStickY());
    scroll.insert(QStringLiteral("events"), static_cast<qint64>(m_scrollEventCount));
    obj.insert(QStringLiteral("scroll"), scroll);

    if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
        KWin::Window *hover = ptr->hover();
        obj.insert(QStringLiteral("bypassed"), isBypassedWindow(hover));
        if (hover && !hover->isDeleted()) {
            obj.insert(QStringLiteral("hoverPid"), static_cast<qint64>(hover->pid()));
            const auto cg = hover->clientGeometry();
            obj.insert(QStringLiteral("hoverGeom"), QStringLiteral("%1,%2 %3x%4")
                                                        .arg(cg.x(), 0, 'f', 0)
                                                        .arg(cg.y(), 0, 'f', 0)
                                                        .arg(cg.width(), 0, 'f', 0)
                                                        .arg(cg.height(), 0, 'f', 0));
        }
    }

    QJsonObject tuning;
    tuning.insert(QStringLiteral("snapRadius"), m_snapRadius);
    tuning.insert(QStringLiteral("insideFriction"), m_insideFriction);
    tuning.insert(QStringLiteral("approachPull"), m_approachPull);
    tuning.insert(QStringLiteral("centerPull"), m_centerPull);
    tuning.insert(QStringLiteral("cursorShapeFriction"), m_cursorShapeFriction);
    obj.insert(QStringLiteral("tuning"), tuning);

    if (m_hasLockedTarget) {
        QJsonObject lock;
        lock.insert(QStringLiteral("inside"), m_lockedInside);
        lock.insert(QStringLiteral("role"), m_lockedTarget.role);
        obj.insert(QStringLiteral("lockedTarget"), lock);
    }

    return QString::fromUtf8(QJsonDocument(obj).toJson(QJsonDocument::Compact));
}

bool MagneticMousePlugin::isTargetControllerMouse(KWin::InputDevice *device) const
{
    if (!device || !device->isPointer()) {
        return false;
    }
    const QString name = device->name();
    return name.contains(QStringLiteral("InputPlumber Mouse"), Qt::CaseInsensitive) ||
           name.contains(QStringLiteral("Thorch Controller Mouse"), Qt::CaseInsensitive);
}

void MagneticMousePlugin::pruneHookedDevices()
{
    m_hookedDevices.removeIf([](const QPointer<KWin::InputDevice> &p) {
        return p.isNull();
    });
}

bool MagneticMousePlugin::hasHookedDevice() const
{
    for (const auto &dev : m_hookedDevices) {
        if (!dev.isNull()) {
            return true;
        }
    }
    return false;
}

KWin::InputDevice *MagneticMousePlugin::primaryHookedDevice() const
{
    for (const auto &dev : m_hookedDevices) {
        if (!dev.isNull()) {
            return dev.data();
        }
    }
    return nullptr;
}

void MagneticMousePlugin::attachDevice(KWin::InputDevice *device)
{
    if (!device || !KWin::input() || !KWin::input()->pointer()) {
        return;
    }
    pruneHookedDevices();
    for (const auto &existing : m_hookedDevices) {
        if (existing.data() == device) {
            return;
        }
    }

    auto *ptr = KWin::input()->pointer();
    QObject::disconnect(device, &KWin::InputDevice::pointerMotion, ptr, nullptr);
    connect(device, &KWin::InputDevice::pointerMotion, this, &MagneticMousePlugin::onControllerPointerMotion);
    connect(device, &KWin::InputDevice::pointerButtonChanged, this, &MagneticMousePlugin::onControllerPointerButton);
    connect(device, &KWin::InputDevice::pointerAxisChanged, this, &MagneticMousePlugin::onControllerPointerAxis);
    connect(device, &QObject::destroyed, this, [this]() {
        pruneHookedDevices();
        if (!hasHookedDevice()) {
            resetScrollState();
            cancelSettle();
            m_clickStabilizeActive = false;
            m_pressedButtons = 0;
            clearTargetState();
            updateIndexerActiveState();
        }
    });

    m_hookedDevices.push_back(device);
    updateIndexerActiveState();
    qCInfo(THORCH_MAGNETIC_MOUSE) << "Hooked controller mouse device:" << device->name();
}

void MagneticMousePlugin::detachDevice(KWin::InputDevice *device, bool restoreToKWin)
{
    if (!device) {
        return;
    }
    disconnect(device, &KWin::InputDevice::pointerMotion, this, &MagneticMousePlugin::onControllerPointerMotion);
    disconnect(device, &KWin::InputDevice::pointerButtonChanged, this, &MagneticMousePlugin::onControllerPointerButton);
    disconnect(device, &KWin::InputDevice::pointerAxisChanged, this, &MagneticMousePlugin::onControllerPointerAxis);

    if (restoreToKWin && KWin::input() && KWin::input()->pointer()) {
        connect(device, &KWin::InputDevice::pointerMotion,
                KWin::input()->pointer(), &KWin::PointerInputRedirection::processMotion,
                Qt::UniqueConnection);
    }
    m_hookedDevices.removeIf([device](const QPointer<KWin::InputDevice> &p) {
        return p.isNull() || p.data() == device;
    });
}

void MagneticMousePlugin::onDeviceAdded(KWin::InputDevice *device)
{
    if (isTargetControllerMouse(device)) {
        attachDevice(device);
    }
}

void MagneticMousePlugin::onDeviceRemoved(KWin::InputDevice *device)
{
    bool wasHooked = false;
    for (const auto &existing : m_hookedDevices) {
        if (existing.data() == device) {
            wasHooked = true;
            detachDevice(device, false);
            break;
        }
    }
    pruneHookedDevices();
    if (wasHooked && !hasHookedDevice()) {
        resetScrollState();
        cancelSettle();
        m_clickStabilizeActive = false;
        m_pressedButtons = 0;
        clearTargetState();
        updateIndexerActiveState();
    }
}

bool MagneticMousePlugin::isBypassedWindow(KWin::Window *win) const
{
    if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
        if (ptr->isConstrained()) {
            return true;
        }
    }
    if (auto *ws = KWin::waylandServer()) {
        if (ws->isScreenLocked()) {
            return true;
        }
    }
    if (auto *work = KWin::Workspace::self()) {
        if (work->moveResizeWindow() != nullptr) {
            return true;
        }
    }
    if (auto *cursors = KWin::Cursors::self()) {
        if (auto *mouse = cursors->mouse()) {
            if (auto *src = mouse->source(); src && src->isBlank()) {
                return true;
            }
        }
    }
    if (win && !win->isDeleted()) {
        if (win->isFullScreen()) {
            return true;
        }
        if (auto *surf = win->surface()) {
            if (surf->contentType() == KWin::ContentType::Game ||
                surf->presentationModeHint() == KWin::PresentationModeHint::Async) {
                return true;
            }
        }
        if (isKnownGameOrEmulatorWindow(win)) {
            return true;
        }
    }
    return false;
}

void MagneticMousePlugin::clearTargetState()
{
    m_hasLockedTarget = false;
    m_lockedInside = false;
    m_wasClickableShape = false;
    m_escapeAccum = QPointF(0.0, 0.0);
    hideHalo();
}

void MagneticMousePlugin::onActiveWindowChanged()
{
    cancelSettle();
    clearTargetState();
    KWin::Window *active = KWin::Workspace::self() ? KWin::Workspace::self()->activeWindow() : nullptr;
    updateIndexerActiveState(active);
    if (!m_enabled || !hasHookedDevice() || isBypassedWindow(active)) {
        return;
    }
    m_reindexTimer.start(100);
}

void MagneticMousePlugin::onPrepareForSleep(bool /*sleeping*/)
{
    resetScrollState();
    cancelSettle();
    m_clickStabilizeActive = false;
    m_pressedButtons = 0;
    clearTargetState();
}

void MagneticMousePlugin::onInputPlumberOwnerChanged(const QString & /*service*/,
                                                     const QString & /*oldOwner*/,
                                                     const QString & /*newOwner*/)
{
    resetScrollState();
    cancelSettle();
}

void MagneticMousePlugin::onControllerPointerButton(quint32 /*button*/,
                                                    KWin::PointerButtonState state,
                                                    std::chrono::microseconds /*time*/,
                                                    KWin::InputDevice * /*device*/)
{
    cancelSettle();
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    KWin::Window *hover = ptr ? ptr->hover() : nullptr;
    const bool bypassed = isBypassedWindow(hover);

    if (state == KWin::PointerButtonState::Pressed) {
        const bool firstButton = (m_pressedButtons == 0);
        m_pressedButtons++;

        // Always stop any active or coasting inertial scroll immediately on click
        if (m_scrollTimer.isActive()) {
            resetScrollState();
        }
        hideHalo();

        if (bypassed) {
            m_clickStabilizeActive = false;
            return;
        }

        // Anti-drift click stabilization on the initial button press only (so pressing a second
        // mouse button while already dragging/panning never freezes camera movement).
        if (m_clickStabilize && firstButton) {
            m_clickStabilizeActive = true;
            m_clickPressTimer.restart();
            m_clickDriftAccum = QPointF(0.0, 0.0);
        }
    } else {
        m_pressedButtons = std::max(0, m_pressedButtons - 1);
        if (m_pressedButtons == 0) {
            m_clickStabilizeActive = false;
        }
        if (bypassed) {
            return;
        }
        // Subtle mechanical release click (thorch-inputd owns the primary press pulse on
        // InputPlumber Mouse, so firing only on release avoids slot-0 double-buzz contention).
        if (m_clickHaptics) {
            m_hapticWorker.triggerTick(0x2400, 6);
        }
        if (m_enabled && hasHookedDevice()) {
            m_reindexTimer.start(120);
        }
    }
}

void MagneticMousePlugin::onControllerPointerAxis(KWin::PointerAxis /*axis*/,
                                                  qreal /*delta*/,
                                                  qint32 /*deltaV120*/,
                                                  KWin::PointerAxisSource /*source*/,
                                                  bool /*inverted*/,
                                                  bool /*autoscroll*/,
                                                  std::chrono::microseconds /*time*/,
                                                  KWin::InputDevice * /*device*/)
{
    cancelSettle();
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (m_enabled && hasHookedDevice() && !isBypassedWindow(ptr ? ptr->hover() : nullptr)) {
        m_reindexTimer.start(140);
    }
}

double MagneticMousePlugin::desiredScrollStickY() const
{
    const double down = m_scrollDown ? 1.0 : 0.0;
    const double up = m_scrollUp ? 1.0 : 0.0;
    return down - up;
}

double MagneticMousePlugin::desiredScrollStickX() const
{
    const double right = m_scrollRight ? 1.0 : 0.0;
    const double left = m_scrollLeft ? 1.0 : 0.0;
    return right - left;
}

void MagneticMousePlugin::resetScrollState()
{
    m_scrollTimer.stop();
    m_scrollUp = false;
    m_scrollDown = false;
    m_scrollLeft = false;
    m_scrollRight = false;
    m_scrollVelX = 0.0;
    m_scrollVelY = 0.0;
    m_scrollRemX = 0.0;
    m_scrollRemY = 0.0;
    m_scrollHoldSec = 0.0;
}

void MagneticMousePlugin::onInputPlumberDbusEvent(const QString &event, double value)
{
    KWin::InputDevice *dev = primaryHookedDevice();
    if (!dev) {
        return;
    }
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (!ptr || isBypassedWindow(ptr->hover())) {
        resetScrollState();
        return;
    }

    const bool active = (value > 0.5);
    const double prevSx = desiredScrollStickX();
    const double prevSy = desiredScrollStickY();
    bool matched = true;

    if (event == QLatin1String("ui_up")) {
        m_scrollUp = active;
    } else if (event == QLatin1String("ui_down")) {
        m_scrollDown = active;
    } else if (event == QLatin1String("ui_left")) {
        m_scrollLeft = active;
    } else if (event == QLatin1String("ui_right")) {
        m_scrollRight = active;
    } else {
        matched = false;
    }

    if (!matched) {
        return;
    }

    m_scrollEventCount++;

    const double sx = desiredScrollStickX();
    const double sy = desiredScrollStickY();
    const double dirSign = m_scrollInverted ? -1.0 : 1.0;

    if (sx != 0.0 || sy != 0.0) {
        cancelSettle();
        clearTargetState();
    }

    // Fallback when Smooth Inertial Scroll is toggled OFF: emit a single crisp standard
    // discrete wheel click on stick deflection so the Left Stick remains useful for scrolling.
    if (!m_scrollEnabled) {
        if (active) {
            const auto now = steadyNowMicros();
            bool emitted = false;
            if (sy != 0.0 && sy != prevSy) {
                const qint32 step = static_cast<qint32>(120.0 * sy * dirSign);
                ptr->processAxis(KWin::PointerAxis::Vertical, 15.0 * sy * dirSign, step,
                                 KWin::PointerAxisSource::Wheel, false, false, now, dev);
                emitted = true;
            } else if (sx != 0.0 && sx != prevSx && std::abs(sy) < 0.01) {
                const qint32 step = static_cast<qint32>(120.0 * sx * dirSign);
                ptr->processAxis(KWin::PointerAxis::Horizontal, 15.0 * sx * dirSign, step,
                                 KWin::PointerAxisSource::Wheel, false, false, now, dev);
                emitted = true;
            }
            if (emitted) {
                ptr->processFrame(dev);
                if (m_enabled) {
                    m_reindexTimer.start(140);
                }
            }
        }
        return;
    }

    // Immediate crisp response on fresh deflection in high-resolution v120 units/sec (120 = 1 notch).
    if (sy != 0.0 && sy != prevSy) {
        const double sign = (sy > 0.0 ? 1.0 : -1.0) * dirSign;
        if (m_scrollVelY * sign < 220.0) {
            m_scrollVelY = 340.0 * m_scrollSpeedScale * sign;
        }
        if (m_scrollRemY * sign < 10.0) {
            m_scrollRemY = 10.0 * sign;
        }
    }
    if (sx != 0.0 && sx != prevSx && std::abs(sy) < 0.01) {
        const double sign = (sx > 0.0 ? 1.0 : -1.0) * dirSign;
        if (m_scrollVelX * sign < 180.0) {
            m_scrollVelX = 280.0 * m_scrollSpeedScale * sign;
        }
        if (m_scrollRemX * sign < 10.0) {
            m_scrollRemX = 10.0 * sign;
        }
    }

    if ((sx != 0.0 || sy != 0.0 || std::abs(m_scrollVelX) > 1.0 || std::abs(m_scrollVelY) > 1.0) &&
        !m_scrollTimer.isActive()) {
        m_lastScrollNs = m_scrollClock.nsecsElapsed();
        m_scrollTimer.start();
    }
}

void MagneticMousePlugin::onScrollTick()
{
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    KWin::InputDevice *dev = primaryHookedDevice();
    if (!ptr || !dev || !m_scrollEnabled || isBypassedWindow(ptr->hover())) {
        resetScrollState();
        return;
    }

    const qint64 nowNs = m_scrollClock.nsecsElapsed();
    const double dt = clampDouble(static_cast<double>(nowNs - m_lastScrollNs) * 1e-9, 0.002, 0.040);
    m_lastScrollNs = nowNs;

    double sx = desiredScrollStickX();
    const double sy = desiredScrollStickY();
    const double dirSign = m_scrollInverted ? -1.0 : 1.0;

    // Suppress accidental diagonal horizontal scrolling whenever vertical scrolling is active
    if (std::abs(sy) > 0.01) {
        sx = 0.0;
    }

    // Continuous progressive hold-turbo:
    // - Brief nudge (60-150ms): gentle reading scroll (~1-2 wheel notches)
    // - Normal hold (0.25-0.5s): smooth acceleration to cruise (~1850 v120/s)
    // - Long hold (>0.40s -> 1.20s): ramps cleanly up to 2.0x (~3700 v120/s)
    if (std::abs(sy) > 0.01 || std::abs(sx) > 0.01) {
        m_scrollHoldSec = std::min(m_scrollHoldSec + dt, 2.5);
    } else {
        m_scrollHoldSec = std::max(0.0, m_scrollHoldSec - dt * 5.0);
    }
    const double turboBoost = 1.0 + 1.0 * clampDouble((m_scrollHoldSec - 0.40) / 0.80, 0.0, 1.0);

    const double targetVy = (sy != 0.0) ? (sy * 1850.0 * m_scrollSpeedScale * turboBoost * dirSign) : 0.0;
    const double targetVx = (sx != 0.0) ? (sx * 1450.0 * m_scrollSpeedScale * turboBoost * dirSign) : 0.0;

    auto updateAxisVelocity = [this, dt](double &vel, double target) {
        if (std::abs(target) > 1e-3) {
            const bool reversing = (vel * target < 0.0);
            const double tau = reversing ? 0.020 : m_scrollAccelTau;
            const double alpha = 1.0 - std::exp(-dt / tau);
            vel += (target - vel) * alpha;
        } else {
            vel *= std::exp(-dt / m_scrollDecelTau);
            if (std::abs(vel) < 55.0) {
                vel = 0.0;
            }
        }
    };

    updateAxisVelocity(m_scrollVelY, targetVy);
    updateAxisVelocity(m_scrollVelX, targetVx);

    if (m_scrollRemY * m_scrollVelY < 0.0) {
        m_scrollRemY = 0.0;
    }
    if (m_scrollRemX * m_scrollVelX < 0.0) {
        m_scrollRemX = 0.0;
    }

    m_scrollRemY += m_scrollVelY * dt;
    m_scrollRemX += m_scrollVelX * dt;

    // Minimum 12-unit v120 quantum clears GTK4 GtkListBase (GtkGridView/GtkListView) frame truncation
    constexpr double kMinV120Step = 12.0;
    qint32 v120Y = 0;
    qint32 v120X = 0;
    if (std::abs(m_scrollRemY) >= kMinV120Step) {
        v120Y = static_cast<qint32>(std::trunc(m_scrollRemY));
        m_scrollRemY -= static_cast<double>(v120Y);
    }
    if (std::abs(m_scrollRemX) >= kMinV120Step) {
        v120X = static_cast<qint32>(std::trunc(m_scrollRemX));
        m_scrollRemX -= static_cast<double>(v120X);
    }

    const auto now = steadyNowMicros();
    bool emitted = false;

    if (v120Y != 0) {
        const double deltaY = static_cast<double>(v120Y) * (15.0 / 120.0);
        ptr->processAxis(KWin::PointerAxis::Vertical, deltaY, v120Y, KWin::PointerAxisSource::Wheel, false, false, now, dev);
        emitted = true;
    }
    if (v120X != 0) {
        const double deltaX = static_cast<double>(v120X) * (15.0 / 120.0);
        ptr->processAxis(KWin::PointerAxis::Horizontal, deltaX, v120X, KWin::PointerAxisSource::Wheel, false, false, now, dev);
        emitted = true;
    }

    if (emitted) {
        ptr->processFrame(dev);
    }

    if (sx == 0.0 && sy == 0.0 && m_scrollVelX == 0.0 && m_scrollVelY == 0.0) {
        m_scrollRemX = 0.0;
        m_scrollRemY = 0.0;
        m_scrollHoldSec = 0.0;
        m_scrollTimer.stop();
        if (m_enabled) {
            m_reindexTimer.start(90);
        }
    }
}

bool MagneticMousePlugin::tryDualScreenPortal(const QPointF &pos, const QPointF &delta)
{
    if (!m_dualScreenPortal || !KWin::Workspace::self() || !KWin::input() || !KWin::input()->pointer()) {
        return false;
    }
    if (m_portalCooldown.isValid() && m_portalCooldown.elapsed() < 160) {
        return false;
    }
    if (std::abs(delta.y()) < 0.6) {
        return false;
    }

    const auto outputs = KWin::Workspace::self()->outputOrder();
    if (outputs.size() < 2) {
        return false;
    }

    QRectF curRect;
    bool foundCur = false;
    for (const KWin::LogicalOutput *out : outputs) {
        if (!out) {
            continue;
        }
        const auto g = out->geometry();
        const QRectF r(g.x(), g.y(), g.width(), g.height());
        if (r.contains(pos)) {
            curRect = r;
            foundCur = true;
            break;
        }
    }
    if (!foundCur) {
        double bestDist = 1e18;
        for (const KWin::LogicalOutput *out : outputs) {
            if (!out) {
                continue;
            }
            const auto g = out->geometry();
            const QRectF r(g.x(), g.y(), g.width(), g.height());
            const double d = distanceToRect(pos, r);
            if (d < bestDist) {
                bestDist = d;
                curRect = r;
                foundCur = true;
            }
        }
    }
    if (!foundCur) {
        return false;
    }

    const bool pushingDown = (delta.y() > 0.6 && pos.y() >= curRect.bottom() - 2.5);
    const bool pushingUp = (delta.y() < -0.6 && pos.y() <= curRect.top() + 2.5);
    if (!pushingDown && !pushingUp) {
        return false;
    }

    QRectF bestOther;
    double bestHorizDist = 1e18;
    bool foundOther = false;

    for (const KWin::LogicalOutput *out : outputs) {
        if (!out) {
            continue;
        }
        const auto g = out->geometry();
        const QRectF other(g.x(), g.y(), g.width(), g.height());
        if (other.width() < 24.0 || other.height() < 16.0) {
            continue;
        }
        const bool adjacent = pushingDown ? (std::abs(other.top() - curRect.bottom()) <= 4.0)
                                          : (std::abs(other.bottom() - curRect.top()) <= 4.0);
        if (!adjacent) {
            continue;
        }
        // Only funnel when strictly outside the adjacent output's horizontal overlap
        if (pos.x() < other.left() || pos.x() > other.right()) {
            const double dx = (pos.x() < other.left()) ? (other.left() - pos.x()) : (pos.x() - other.right());
            if (dx < bestHorizDist) {
                bestHorizDist = dx;
                bestOther = other;
                foundOther = true;
            }
        }
    }

    if (!foundOther) {
        return false;
    }

    const double nx = clampDouble(pos.x(), bestOther.left() + 10.0, bestOther.right() - 10.0);
    const double ny = pushingDown ? (bestOther.top() + 3.0) : (bestOther.bottom() - 3.0);
    m_portalCooldown.restart();
    clearTargetState();
    cancelSettle();
    KWin::input()->pointer()->warp(QPointF(nx, ny));
    return true;
}

void MagneticMousePlugin::onControllerPointerMotion(const QPointF &delta,
                                                    const QPointF &deltaNonAccelerated,
                                                    std::chrono::microseconds time,
                                                    KWin::InputDevice *device)
{
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (!ptr) {
        return;
    }

    cancelSettle();
    m_motionCount++;

    KWin::Window *hoverWin = ptr->hover();

    // Complete, zero-overhead passthrough for fullscreen/game/emulator/pointer-locked/lockscreen windows
    if (isBypassedWindow(hoverWin)) {
        m_clickStabilizeActive = false;
        clearTargetState();
        updateIndexerActiveState(hoverWin);
        ptr->processMotion(delta, deltaNonAccelerated, time, device);
        return;
    }

    // Anti-drift click stabilization: absorb tiny involuntary thumbstick twitch for ~95ms
    // right as the user squeezes R2/L2, unless they deliberately drag (>10px).
    if (ptr->areButtonsPressed()) {
        clearTargetState();
        if (m_clickStabilize && m_clickStabilizeActive) {
            m_clickDriftAccum += delta;
            const double drift = std::hypot(m_clickDriftAccum.x(), m_clickDriftAccum.y());
            if (m_clickPressTimer.elapsed() < 95 && drift < 10.0) {
                return;
            }
            m_clickStabilizeActive = false;
        }
        ptr->processMotion(delta, deltaNonAccelerated, time, device);
        return;
    }
    m_clickStabilizeActive = false;

    const QPointF pos = ptr->pos();

    // Dual-screen seam portal (desktop windows only; bypassed in fullscreen/games above)
    if (tryDualScreenPortal(pos, delta)) {
        return;
    }

    // When target assist is OFF, pass raw pointer motion cleanly through
    if (!m_enabled) {
        clearTargetState();
        ptr->processMotion(delta, deltaNonAccelerated, time, device);
        return;
    }

    const double stepLen = std::hypot(delta.x(), delta.y());
    if (stepLen < 1e-6) {
        ptr->processMotion(delta, deltaNonAccelerated, time, device);
        return;
    }

    double dt = 0.008;
    if (m_lastMotionTime.count() > 0 && time > m_lastMotionTime) {
        const double rawDt = static_cast<double>((time - m_lastMotionTime).count()) * 1e-6;
        dt = clampDouble(rawDt, 0.002, 0.050);
    }
    m_lastMotionTime = time;

    const double rawLen = std::hypot(deltaNonAccelerated.x(), deltaNonAccelerated.y());
    const double rawSpeedPps = (rawLen > 1e-6 ? rawLen : stepLen) / dt;
    const double accelSpeedPps = stepLen / dt;
    m_lastRawSpeedPps = rawSpeedPps;
    m_lastAccelSpeedPps = accelSpeedPps;

    const QPointF moveDir(delta.x() / stepLen, delta.y() / stepLen);
    m_lastMoveDir = moveDir;
    m_movedSinceSettle = true;

    updateIndexerActiveState(hoverWin);
    if (hoverWin && !hoverWin->isDeleted()) {
        requestIndexForWindow(hoverWin, false);
    }

    const QByteArray shape = currentCursorShapeName();
    const bool clickableShape = isClickableCursorShape(shape) || isResizeCursorShape(shape);
    QPointF adjusted = delta;

    bool hasInside = false;
    TargetHit bestInside{};
    double bestInsideArea = 1e18;

    bool hasNear = false;
    TargetHit bestNear{};
    double bestNearScore = 1e18;
    double bestNearDist = 1e18;

    const double effectiveRadius = m_snapRadius;

    // Zero-allocation hot-path target scan directly over cached local targets + SSD titlebar
    forEachGlobalTarget(hoverWin, [&](const TargetHit &t) {
        if (t.kind == kKindWrappedLink) {
            return;
        }
        if (t.rect.contains(pos)) {
            const double area = t.rect.width() * t.rect.height();
            const double weightedArea = area / (1.0 + 0.08 * t.priority);
            if (weightedArea < bestInsideArea) {
                bestInsideArea = weightedArea;
                bestInside = t;
                hasInside = true;
            }
            return;
        }

        const double d = distanceToRect(pos, t.rect);
        if (d <= effectiveRadius && effectiveRadius > 0.5) {
            const QPointF corePt = closestPointInRect(pos, targetCoreRect(t.rect));
            const QPointF toTarget = corePt - pos;
            const double len = std::hypot(toTarget.x(), toTarget.y());
            if (len > 1e-3) {
                const double dot = (toTarget.x() * moveDir.x() + toTarget.y() * moveDir.y()) / len;
                const bool isExisting = m_hasLockedTarget && sameRectApprox(t.rect, m_lockedTarget.rect);
                if (dot > 0.10 || (isExisting && dot > -0.15)) {
                    const double score = d * (1.25 - 0.60 * std::max(0.0, dot)) - (isExisting ? 6.0 : 0.0);
                    if (score < bestNearScore) {
                        bestNearScore = score;
                        bestNearDist = d;
                        bestNear = t;
                        hasNear = true;
                    }
                }
            }
        }
    });

    const double fullStickFactor = clampDouble((rawSpeedPps - 850.0) / 700.0, 0.0, 0.55);

    if (hasInside) {
        const bool newlyAcquired = !m_hasLockedTarget || !m_lockedInside || !sameRectApprox(bestInside.rect, m_lockedTarget.rect);
        if (newlyAcquired) {
            m_escapeAccum = QPointF(0.0, 0.0);
            m_lockedTarget = materializeTarget(bestInside);
            emitTargetLockTick(0x3a00, 9);
        } else {
            m_lockedTarget.rect = bestInside.rect;
        }
        m_hasLockedTarget = true;
        m_lockedInside = true;

        m_escapeAccum += delta;
        const double escapeMag = std::hypot(m_escapeAccum.x(), m_escapeAccum.y());
        const double breakout = clampDouble((escapeMag - 38.0) / 48.0, 0.0, 1.0);

        double baseFriction = m_insideFriction;
        if (bestInside.kind == kKindTextEntry || bestInside.kind == kKindSlider) {
            baseFriction = std::max(baseFriction, 0.52);
        }
        const double friction = baseFriction + (1.0 - baseFriction) * breakout;
        adjusted = delta * friction;

        if (bestInside.kind != kKindTextEntry && bestInside.kind != kKindSlider &&
            breakout < 0.70 && m_centerPull > 0.001) {
            const QPointF corePt = closestPointInRect(pos, targetCoreRect(bestInside.rect));
            const QPointF toCore = corePt - pos;
            const double distCore = std::hypot(toCore.x(), toCore.y());
            if (distCore > 1.2) {
                const double dotCore = (toCore.x() * moveDir.x() + toCore.y() * moveDir.y()) / distCore;
                if (dotCore > -0.35) {
                    const double pullStrength = (0.35 + 0.65 * std::max(0.0, dotCore + 0.35)) * (1.0 - breakout);
                    const double pullAmt = std::min(distCore * 0.45, stepLen * m_centerPull * pullStrength);
                    adjusted += (toCore / distCore) * pullAmt;
                }
            }
        }

        if (m_visualHalo) {
            updateHalo(bestInside.rect, true);
        }
    } else if (clickableShape) {
        // Tier-1 exact cursor-shape aim-assist (takes priority over bestNear so hovering
        // a wrapped prose link isn't yanked away onto a neighboring button!)
        if (m_hasLockedTarget) {
            m_hasLockedTarget = false;
            m_lockedInside = false;
            hideHalo();
        }
        if (!m_wasClickableShape) {
            emitTargetLockTick(0x3000, 8);
        }
        const double f = m_cursorShapeFriction + (1.0 - m_cursorShapeFriction) * (fullStickFactor * 0.65);
        adjusted = delta * f;
    } else if (hasNear) {
        if (!m_hasLockedTarget || m_lockedInside || !sameRectApprox(bestNear.rect, m_lockedTarget.rect)) {
            m_lockedTarget = materializeTarget(bestNear);
        } else {
            m_lockedTarget.rect = bestNear.rect;
        }
        m_hasLockedTarget = true;
        m_lockedInside = false;
        m_escapeAccum = QPointF(0.0, 0.0);

        const QPointF corePt = closestPointInRect(pos, targetCoreRect(bestNear.rect));
        const QPointF toCore = corePt - pos;
        const double distCore = std::hypot(toCore.x(), toCore.y());
        if (distCore > 1e-3) {
            const QPointF dirToCore = toCore / distCore;
            const double dot = std::max(0.0, dirToCore.x() * moveDir.x() + dirToCore.y() * moveDir.y());
            const double falloff = clampDouble(1.0 - (bestNearDist / effectiveRadius), 0.0, 1.0);
            const double shaped = falloff * (0.45 + 0.55 * falloff);
            const double weight = shaped * dot * (1.0 - fullStickFactor);

            const double approachDamp = 1.0 - 0.42 * weight;
            const double pullLen = std::min(distCore * 0.68, stepLen * m_approachPull * weight);
            adjusted = delta * approachDamp + dirToCore * pullLen;
        }

        if (m_visualHalo) {
            updateHalo(bestNear.rect, false);
        }
    } else {
        if (m_hasLockedTarget) {
            m_hasLockedTarget = false;
            m_lockedInside = false;
            hideHalo();
        }
    }
    m_wasClickableShape = clickableShape;

    ptr->processMotion(adjusted, deltaNonAccelerated, time, device);

    if (m_settleEnabled) {
        m_settleExpectedPos = ptr->pos();
        m_settleDelayTimer.start();
    }
}

void MagneticMousePlugin::setupSocketServer()
{
    const QByteArray runtimeDirBytes = qgetenv("XDG_RUNTIME_DIR");
    if (!validateRuntimeDirPath(runtimeDirBytes)) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "XDG_RUNTIME_DIR missing or insecure; indexer socket disabled";
        return;
    }
    const QString sockPath = QString::fromLocal8Bit(runtimeDirBytes) + QStringLiteral("/thorch-magnetic-mouse.sock");
    QLocalServer::removeServer(sockPath);

    m_server = std::make_unique<QLocalServer>();
    m_server->setSocketOptions(QLocalServer::UserAccessOption);
    if (!m_server->listen(sockPath)) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Failed to listen on" << sockPath << m_server->errorString();
        m_server.reset();
        return;
    }
    connect(m_server.get(), &QLocalServer::newConnection, this, &MagneticMousePlugin::onIndexerConnected);
    qCInfo(THORCH_MAGNETIC_MOUSE) << "Listening for AT-SPI2 indexer on" << sockPath;
}

void MagneticMousePlugin::onIndexerConnected()
{
    while (m_server && m_server->hasPendingConnections()) {
        QLocalSocket *sock = m_server->nextPendingConnection();
        if (!sock) {
            continue;
        }

        // Verify peer UID via SO_PEERCRED before accepting the connection
        ucred cred{};
        socklen_t credLen = sizeof(cred);
        const qintptr fd = sock->socketDescriptor();
        if (fd < 0 ||
            ::getsockopt(static_cast<int>(fd), SOL_SOCKET, SO_PEERCRED, &cred, &credLen) != 0 ||
            cred.uid != ::getuid()) {
            qCWarning(THORCH_MAGNETIC_MOUSE) << "Rejected unauthorized indexer socket peer";
            sock->disconnectFromServer();
            sock->deleteLater();
            continue;
        }

        // Detach old client cleanly BEFORE disconnecting so synchronous disconnected()
        // cannot clear m_indexerClient or delete the newly accepted socket.
        if (QLocalSocket *old = m_indexerClient.data()) {
            m_indexerClient.clear();
            old->disconnect(this);
            old->disconnectFromServer();
            old->deleteLater();
        }

        m_indexerClient = sock;
        m_rxBuffer.clear();
        m_parsingBatch = false;
        m_parseTargets.clear();
        m_indexerEnabledKnown = false;

        connect(sock, &QLocalSocket::readyRead, this, &MagneticMousePlugin::onIndexerReadyRead);
        connect(sock, &QLocalSocket::disconnected, this, &MagneticMousePlugin::onIndexerDisconnected);
        qCInfo(THORCH_MAGNETIC_MOUSE) << "AT-SPI2 indexer connected (pid" << cred.pid << ")";

        updateIndexerActiveState();
        if (m_indexerSentEnabled) {
            if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
                requestIndexForWindow(ptr->hover(), true);
            }
        }
    }
}

void MagneticMousePlugin::onIndexerDisconnected()
{
    if (sender() != m_indexerClient.data()) {
        return;
    }
    if (QLocalSocket *client = m_indexerClient.data()) {
        m_indexerClient.clear();
        client->deleteLater();
    }
    m_rxBuffer.clear();
    m_parsingBatch = false;
    m_parseTargets.clear();
    m_indexerSentEnabled = false;
    m_indexerEnabledKnown = false;
}

void MagneticMousePlugin::onIndexerReadyRead()
{
    if (sender() != m_indexerClient.data() || !m_indexerClient) {
        return;
    }
    const QByteArray chunk = m_indexerClient->readAll();
    if (m_rxBuffer.size() + chunk.size() > kMaxRxBufferBytes) {
        qCWarning(THORCH_MAGNETIC_MOUSE) << "Indexer rx buffer exceeded limit; dropping client";
        QLocalSocket *client = m_indexerClient.data();
        m_indexerClient.clear();
        client->disconnect(this);
        client->disconnectFromServer();
        client->deleteLater();
        m_rxBuffer.clear();
        m_parsingBatch = false;
        m_parseTargets.clear();
        return;
    }
    m_rxBuffer.append(chunk);

    // Single-pass offset scan avoids O(N^2) memmove on KWin's compositor thread
    qsizetype offset = 0;
    while (offset < m_rxBuffer.size()) {
        const qsizetype nl = m_rxBuffer.indexOf('\n', offset);
        if (nl < 0) {
            break;
        }
        qsizetype len = nl - offset;
        if (len > 0 && m_rxBuffer[offset + len - 1] == '\r') {
            len--;
        }
        handleIndexerLine(QByteArrayView(m_rxBuffer.constData() + offset, len));
        offset = nl + 1;
    }
    if (offset > 0) {
        m_rxBuffer.remove(0, offset);
    }
}

void MagneticMousePlugin::updateIndexerActiveState(KWin::Window *contextWin)
{
    KWin::Window *win = contextWin;
    if (!win) {
        if (auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr) {
            win = ptr->hover();
        }
        if ((!win || win->isDeleted()) && KWin::Workspace::self()) {
            win = KWin::Workspace::self()->activeWindow();
        }
    }
    const bool wantActive = m_enabled && hasHookedDevice() && !isBypassedWindow(win);
    if (!m_indexerEnabledKnown || wantActive != m_indexerSentEnabled) {
        sendIndexerEnabled(wantActive);
    }
}

void MagneticMousePlugin::sendIndexerEnabled(bool enabled)
{
    m_indexerSentEnabled = enabled;
    m_indexerEnabledKnown = true;
    if (!m_indexerClient || m_indexerClient->state() != QLocalSocket::ConnectedState) {
        return;
    }
    if (m_indexerClient->bytesToWrite() > kMaxOutboundBytes) {
        return;
    }
    m_indexerClient->write(enabled ? "E 1\n" : "E 0\n");
}

void MagneticMousePlugin::requestIndexForWindow(KWin::Window *win, bool force)
{
    if (!win || win->isDeleted() || !m_enabled || !hasHookedDevice() || isBypassedWindow(win)) {
        return;
    }
    const auto cg = win->clientGeometry();
    const QSizeF sz(cg.width(), cg.height());
    const QString caption = win->caption();
    const bool sameWin = (m_trackedWindow.data() == win);
    const bool sizeChanged = std::abs(sz.width() - m_lastQueriedSize.width()) > 4.0 ||
                             std::abs(sz.height() - m_lastQueriedSize.height()) > 4.0;

    bool captionChanged = false;
    if (sameWin && caption != m_lastQueriedCaption) {
        // Ignore live FPS/clock/download-counter titlebar churn and rate-limit caption re-queries
        if (stripDigits(caption) != stripDigits(m_lastQueriedCaption) &&
            (!m_lastCaptionQueryTime.isValid() || m_lastCaptionQueryTime.elapsed() >= 1000)) {
            captionChanged = true;
        }
    }

    if (!force && sameWin && !sizeChanged && !captionChanged) {
        return;
    }

    m_trackedWindow = win;
    m_lastQueriedSize = sz;
    m_lastQueriedCaption = caption;
    if (captionChanged || !sameWin) {
        m_lastCaptionQueryTime.restart();
    }

    if (!sameWin) {
        m_cachedTargets.clear();
        m_cachedPid = 0;
        clearTargetState();
    }

    if (!m_indexerClient || m_indexerClient->state() != QLocalSocket::ConnectedState) {
        return;
    }
    if (m_indexerClient->bytesToWrite() > kMaxOutboundBytes) {
        return;
    }

    const quint32 pid = static_cast<quint32>(std::max<pid_t>(0, win->pid()));
    if (pid == 0) {
        return;
    }

    QString cleanCaption = caption;
    cleanCaption.replace(QLatin1Char('\n'), QLatin1Char(' '));
    cleanCaption.replace(QLatin1Char('\r'), QLatin1Char(' '));
    if (cleanCaption.size() > 80) {
        cleanCaption.truncate(80);
    }

    m_lastSentSeq = m_nextSeq++;
    const int isX11 = win->inherits("KWin::X11Window") ? 1 : 0;
    const QByteArray msg = QStringLiteral("Q %1 %2 %3 %4 %5 %6\n")
                               .arg(m_lastSentSeq)
                               .arg(pid)
                               .arg(static_cast<int>(std::lround(sz.width())))
                               .arg(static_cast<int>(std::lround(sz.height())))
                               .arg(isX11)
                               .arg(cleanCaption)
                               .toUtf8();
    m_indexerClient->write(msg);
}

void MagneticMousePlugin::handleIndexerLine(QByteArrayView line)
{
    if (line.isEmpty()) {
        return;
    }
    if (line.startsWith("T ")) {
        qsizetype pos = 2;
        QByteArrayView fields[6];
        for (int k = 0; k < 6; ++k) {
            const qsizetype sp = (k < 5) ? line.indexOf(' ', pos) : line.size();
            if (sp < 0 || sp <= pos) {
                return;
            }
            fields[k] = line.sliced(pos, sp - pos);
            pos = sp + 1;
        }
        quint64 seq = 0;
        quint32 pid = 0;
        int fw = 0, fh = 0, cm = 0, count = 0;
        if (!parseUint64View(fields[0], seq) ||
            !parseUint32View(fields[1], pid) ||
            !parseIntView(fields[2], fw) ||
            !parseIntView(fields[3], fh) ||
            !parseIntView(fields[4], cm) ||
            !parseIntView(fields[5], count)) {
            return;
        }
        m_parsingBatch = true;
        m_parseSeq = seq;
        m_parsePid = pid;
        m_parseFrameW = fw;
        m_parseFrameH = fh;
        m_parseCoordMode = (cm == 1) ? 1 : 0;
        m_parseTargets.clear();
        m_parseTargets.reserve(std::clamp(count, 0, kMaxParseTargets));
        return;
    }
    if (line.startsWith("R ") && m_parsingBatch) {
        if (m_parseTargets.size() >= kMaxParseTargets) {
            return;
        }
        qsizetype pos = 2;
        int vals[6] = {0, 0, 0, 0, 0, 0};
        for (int k = 0; k < 6; ++k) {
            const qsizetype sp = line.indexOf(' ', pos);
            if (sp < 0 || sp <= pos) {
                return;
            }
            if (!parseIntView(line.sliced(pos, sp - pos), vals[k])) {
                return;
            }
            pos = sp + 1;
        }
        const qsizetype roleSp = line.indexOf(' ', pos);
        const QByteArrayView roleView = (roleSp < 0) ? line.sliced(pos) : line.sliced(pos, roleSp - pos);

        if (vals[2] >= 6 && vals[3] >= 6 && vals[2] <= 8192 && vals[3] <= 8192) {
            LocalTarget lt;
            lt.localRect = QRectF(vals[0], vals[1], vals[2], vals[3]);
            lt.kind = std::clamp(vals[4], 0, kKindWrappedLink);
            lt.priority = std::clamp(vals[5], 0, 100);
            lt.role = QString::fromUtf8(roleView);
            m_parseTargets.push_back(std::move(lt));
        }
        return;
    }
    if (line == "END" && m_parsingBatch) {
        m_parsingBatch = false;
        if (m_trackedWindow && !m_trackedWindow->isDeleted() &&
            !isBypassedWindow(m_trackedWindow) &&
            m_parseSeq == m_lastSentSeq &&
            static_cast<quint32>(std::max<pid_t>(0, m_trackedWindow->pid())) == m_parsePid) {
            m_cachedPid = m_parsePid;
            m_cachedFrameW = m_parseFrameW;
            m_cachedFrameH = m_parseFrameH;
            m_cachedCoordMode = m_parseCoordMode;
            m_cachedTargets = std::move(m_parseTargets);
        }
        m_parseTargets.clear();
    }
}

void MagneticMousePlugin::onReindexTimer()
{
    if (!m_enabled || !hasHookedDevice()) {
        return;
    }
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    KWin::Window *win = ptr ? ptr->hover() : nullptr;
    if ((!win || win->isDeleted()) && KWin::Workspace::self()) {
        win = KWin::Workspace::self()->activeWindow();
    }
    if (win && !win->isDeleted() && !isBypassedWindow(win)) {
        requestIndexForWindow(win, true);
    }
}

template <typename Fn>
void MagneticMousePlugin::forEachGlobalTarget(KWin::Window *win, Fn &&fn) const
{
    if (!win || win->isDeleted()) {
        return;
    }

    const auto cg = win->clientGeometry();
    const QRectF clientRect(cg.x(), cg.y(), cg.width(), cg.height());
    const auto fg = win->frameGeometry();
    const QRectF frameRect(fg.x(), fg.y(), fg.width(), fg.height());

    if (win->decoration() != nullptr) {
        const double titleH = clientRect.top() - frameRect.top();
        if (titleH >= 16.0 && titleH <= 64.0 && frameRect.width() >= 140.0) {
            static const QString kTitlebarRole = QStringLiteral("titlebar_button");
            const double btnSize = std::min(titleH - 4.0, 26.0);
            const double btnY = frameRect.top() + (titleH - btnSize) * 0.5;
            const double rightEdge = frameRect.right() - 6.0;
            const bool present[3] = {win->isCloseable(), win->isMaximizable(), win->isMinimizable()};
            int slot = 0;
            for (int i = 0; i < 3; ++i) {
                if (!present[i]) {
                    continue;
                }
                const double bx = rightEdge - (slot + 1) * btnSize - slot * 4.0;
                slot++;
                if (bx > frameRect.left() + 40.0) {
                    TargetHit th;
                    th.rect = QRectF(bx, btnY, btnSize, btnSize);
                    th.kind = 0;
                    th.priority = 22;
                    th.role = &kTitlebarRole;
                    th.synthetic = true;
                    fn(th);
                }
            }
        }
    }

    if (m_trackedWindow.data() == win &&
        m_cachedPid == static_cast<quint32>(std::max<pid_t>(0, win->pid())) &&
        !m_cachedTargets.isEmpty()) {
        const QPointF origin = (m_cachedCoordMode == 0) ? clientRect.topLeft() : QPointF(0.0, 0.0);
        const QRectF clipBounds = clientRect.adjusted(-4.0, -4.0, 4.0, 4.0);
        for (const auto &lt : m_cachedTargets) {
            const QRectF clipped = lt.localRect.translated(origin).intersected(clipBounds);
            if (clipped.width() < 6.0 || clipped.height() < 6.0) {
                continue;
            }
            TargetHit th;
            th.rect = clipped;
            th.kind = lt.kind;
            th.priority = lt.priority;
            th.role = &lt.role;
            th.synthetic = false;
            fn(th);
        }
    }
}

QByteArray MagneticMousePlugin::currentCursorShapeName() const
{
    auto *cursors = KWin::Cursors::self();
    if (!cursors || !cursors->mouse()) {
        return {};
    }
    auto *src = cursors->mouse()->source();
    if (auto *shapeSrc = qobject_cast<KWin::ShapeCursorSource *>(src)) {
        return shapeSrc->shape();
    }
    return {};
}

bool MagneticMousePlugin::isClickableCursorShape(const QByteArray &shape) const
{
    return shape == "pointer" || shape == "hand1" || shape == "hand2" ||
           shape == "pointing_hand" || shape == "openhand" || shape == "grab";
}

bool MagneticMousePlugin::isTextCursorShape(const QByteArray &shape) const
{
    return shape == "text" || shape == "xterm" || shape == "ibeam" || shape == "vertical-text";
}

bool MagneticMousePlugin::isResizeCursorShape(const QByteArray &shape) const
{
    return shape.contains("resize") || shape.startsWith("size_") ||
           shape == "sb_h_double_arrow" || shape == "sb_v_double_arrow" ||
           shape == "col-resize" || shape == "row-resize";
}

QColor MagneticMousePlugin::loadAccentColor() const
{
    const KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
    const KConfigGroup general = cfg->group(QStringLiteral("General"));
    const QString accentStr = general.readEntry(QStringLiteral("AccentColor"), QString());
    if (!accentStr.isEmpty()) {
        const auto parts = accentStr.split(QLatin1Char(','));
        if (parts.size() >= 3) {
            QColor c(parts[0].toInt(), parts[1].toInt(), parts[2].toInt());
            if (c.isValid()) {
                return c;
            }
        } else {
            QColor c(accentStr);
            if (c.isValid()) {
                return c;
            }
        }
    }
    return QColor(88, 166, 255);
}

void MagneticMousePlugin::ensureHaloItem()
{
    if (m_haloItem) {
        return;
    }
    auto *app = KWin::kwinApp();
    if (!app || !app->scene() || !app->scene()->overlayItem()) {
        return;
    }
    KWin::BorderOutline outline(2.0, m_accentColor, KWin::BorderRadius(6.0));
    m_haloItem = std::make_unique<KWin::OutlinedBorderItem>(
        KWin::RectF(0, 0, 10, 10),
        outline,
        app->scene()->overlayItem());
    m_haloItem->setZ(900);
    m_haloItem->setVisible(false);
}

void MagneticMousePlugin::updateHalo(const QRectF &rect, bool lockedInside)
{
    ensureHaloItem();
    if (!m_haloItem) {
        return;
    }

    const bool rectChanged = std::abs(rect.x() - m_lastHaloRect.x()) > 0.5 ||
                             std::abs(rect.y() - m_lastHaloRect.y()) > 0.5 ||
                             std::abs(rect.width() - m_lastHaloRect.width()) > 0.5 ||
                             std::abs(rect.height() - m_lastHaloRect.height()) > 0.5;

    if (rectChanged || lockedInside != m_lastHaloLocked || !m_haloItem->explicitVisible()) {
        m_lastHaloRect = rect;
        m_lastHaloLocked = lockedInside;

        QColor col = m_accentColor;
        col.setAlphaF(lockedInside ? 0.90 : 0.45);
        const double thickness = lockedInside ? 2.4 : 1.5;
        const double radius = clampDouble(std::min(rect.width(), rect.height()) * 0.25, 4.0, 9.0);
        const double pad = lockedInside ? 1.5 : 2.5;

        m_haloItem->setInnerRect(KWin::RectF(rect.x() - pad, rect.y() - pad,
                                             rect.width() + pad * 2.0, rect.height() + pad * 2.0));
        m_haloItem->setOutline(KWin::BorderOutline(thickness, col, KWin::BorderRadius(radius)));
        m_haloItem->setVisible(true);
    }

    m_haloFadeTimer.start();
}

void MagneticMousePlugin::hideHalo()
{
    m_haloFadeTimer.stop();
    if (m_haloItem && m_haloItem->explicitVisible()) {
        m_haloItem->setVisible(false);
    }
}

void MagneticMousePlugin::onHaloFadeTimeout()
{
    hideHalo();
}

void MagneticMousePlugin::cancelSettle()
{
    m_settleDelayTimer.stop();
    m_settleStepTimer.stop();
    m_settleStepsRemaining = 0;
    m_settleWindow.clear();
}

void MagneticMousePlugin::scheduleSettle(const QPointF &targetPt, KWin::Window *win)
{
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (!ptr || !win || win->isDeleted()) {
        return;
    }
    m_settleDestination = targetPt;
    m_settleExpectedPos = ptr->pos();
    m_settleWindow = win;
    const auto cg = win->clientGeometry();
    m_settleWindowOrigin = QPointF(cg.x(), cg.y());
    m_settleStepsRemaining = 10;
    m_settleStepTimer.start();
}

void MagneticMousePlugin::onSettleStep()
{
    if (m_settleStepsRemaining <= 0 || !m_enabled || !hasHookedDevice()) {
        cancelSettle();
        return;
    }
    auto *ptr = KWin::input() ? KWin::input()->pointer() : nullptr;
    if (!ptr || ptr->isConstrained() || ptr->areButtonsPressed() || m_scrollTimer.isActive()) {
        cancelSettle();
        return;
    }
    KWin::Window *hover = ptr->hover();
    if (!m_settleWindow || m_settleWindow->isDeleted() || hover != m_settleWindow.data() ||
        isBypassedWindow(hover)) {
        cancelSettle();
        return;
    }
    const auto cg = m_settleWindow->clientGeometry();
    if (std::abs(cg.x() - m_settleWindowOrigin.x()) > 1.5 ||
        std::abs(cg.y() - m_settleWindowOrigin.y()) > 1.5) {
        cancelSettle();
        return;
    }

    // Abort immediately if an external USB/BT mouse or touchscreen moved the cursor
    const QPointF pos = ptr->pos();
    if (std::hypot(pos.x() - m_settleExpectedPos.x(), pos.y() - m_settleExpectedPos.y()) > 1.5) {
        cancelSettle();
        return;
    }

    const QPointF rem = m_settleDestination - pos;
    if (std::hypot(rem.x(), rem.y()) < 0.75 || m_settleStepsRemaining == 1) {
        ptr->warp(m_settleDestination);
        cancelSettle();
        return;
    }
    const QPointF nextPos = pos + rem * 0.30;
    ptr->warp(nextPos);
    m_settleExpectedPos = ptr->pos();
    m_settleStepsRemaining--;
}

} // namespace Thorch
