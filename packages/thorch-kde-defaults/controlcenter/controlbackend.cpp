// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "controlbackend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTime>
#include <QUrl>

#include <algorithm>
#include <cmath>

namespace
{
QProcessEnvironment cleanChildEnvironment()
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    return env;
}

bool startCleanDetached(const QString &program, const QStringList &args)
{
    QProcess proc;
    proc.setProgram(program);
    proc.setArguments(args);
    proc.setProcessEnvironment(cleanChildEnvironment());
    return proc.startDetached();
}

QString readFirstLine(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(file.readLine()).trimmed();
}

int readIntFile(const QString &path, int fallback = 0)
{
    bool ok = false;
    const int val = readFirstLine(path).toInt(&ok);
    return ok ? val : fallback;
}

quint64 readUint64File(const QString &path, quint64 fallback = 0)
{
    bool ok = false;
    const quint64 val = readFirstLine(path).toULongLong(&ok);
    return ok ? val : fallback;
}

QColor parseRgbTriplet(const QString &raw)
{
    const QStringList parts = raw.split(QLatin1Char(','));
    if (parts.size() < 3) {
        return {};
    }
    bool okR = false;
    bool okG = false;
    bool okB = false;
    const int r = parts[0].trimmed().toInt(&okR);
    const int g = parts[1].trimmed().toInt(&okG);
    const int b = parts[2].trimmed().toInt(&okB);
    if (!okR || !okG || !okB || r < 0 || r > 255 || g < 0 || g > 255 || b < 0 || b > 255) {
        return {};
    }
    return QColor(r, g, b);
}

QColor contrastingTextFor(const QColor &bg)
{
    const double lum = (0.299 * bg.red() + 0.587 * bg.green() + 0.114 * bg.blue()) / 255.0;
    return lum > 0.62 ? QColor(QStringLiteral("#0F141C")) : QColor(QStringLiteral("#FFFFFF"));
}

QString formatNetRate(double bytesPerSec)
{
    if (bytesPerSec < 0.0 || !std::isfinite(bytesPerSec)) {
        return QStringLiteral("0 KB/s");
    }
    if (bytesPerSec >= 1024.0 * 1024.0) {
        return QString::number(bytesPerSec / (1024.0 * 1024.0), 'f', 1) + QStringLiteral(" MB/s");
    }
    const double kbps = bytesPerSec / 1024.0;
    return QString::number(kbps, 'f', kbps < 10.0 ? 1 : 0) + QStringLiteral(" KB/s");
}

int readBacklightPercent(const QString &dirPath)
{
    const int cur = readIntFile(dirPath + QStringLiteral("/brightness"), 0);
    const int max = readIntFile(dirPath + QStringLiteral("/max_brightness"), 0);
    if (max <= 0) {
        return 100;
    }
    return qBound(1, static_cast<int>(std::lround((cur * 100.0) / max)), 100);
}

void writeBacklightPercent(const QString &targetName, int percent)
{
    const int bounded = qBound(1, percent, 100);
    const QString sysfsPath = (targetName == QLatin1String("top"))
        ? QStringLiteral("/sys/class/backlight/ae96000.dsi.0")
        : QStringLiteral("/sys/class/backlight/ae94000.dsi.0");
    const int max = readIntFile(sysfsPath + QStringLiteral("/max_brightness"), 0);
    if (max > 0) {
        const int raw = qBound(1, static_cast<int>(std::lround((max * bounded) / 100.0)), max);
        startCleanDetached(QStringLiteral("/usr/bin/thorch-backlight"),
                           {QStringLiteral("set"), targetName, QString::number(raw)});
    }
}

QString resolveIconUrl(const QString &iconName, bool isLightTheme)
{
    if (iconName.isEmpty()) {
        return {};
    }
    if (iconName.startsWith(QLatin1Char('/'))) {
        return QFileInfo::exists(iconName) ? QUrl::fromLocalFile(iconName).toString() : QString{};
    }

    const QString home = QDir::homePath();
    const QString breezeTheme = isLightTheme ? QStringLiteral("breeze") : QStringLiteral("breeze-dark");
    const QString breezeAlt = isLightTheme ? QStringLiteral("breeze-dark") : QStringLiteral("breeze");
    const QStringList searchDirs = {
        home + QStringLiteral("/.local/share/icons/hicolor/256x256/apps"),
        home + QStringLiteral("/.local/share/icons/hicolor/128x128/apps"),
        home + QStringLiteral("/.local/share/icons/hicolor/scalable/apps"),
        home + QStringLiteral("/.local/share/flatpak/exports/share/icons/hicolor/scalable/apps"),
        home + QStringLiteral("/.local/share/flatpak/exports/share/icons/hicolor/128x128/apps"),
        QStringLiteral("/var/lib/flatpak/exports/share/icons/hicolor/scalable/apps"),
        QStringLiteral("/var/lib/flatpak/exports/share/icons/hicolor/128x128/apps"),
        QStringLiteral("/var/lib/flatpak/exports/share/icons/hicolor/256x256/apps"),
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/apps/48"),
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/apps/64"),
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/preferences/32"),
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/devices/64"),
        QStringLiteral("/usr/share/icons/") + breezeAlt + QStringLiteral("/apps/48"),
        QStringLiteral("/usr/share/icons/hicolor/scalable/apps"),
        QStringLiteral("/usr/share/icons/hicolor/256x256/apps"),
        QStringLiteral("/usr/share/icons/hicolor/128x128/apps"),
        QStringLiteral("/usr/share/icons/hicolor/64x64/apps"),
        QStringLiteral("/usr/share/icons/hicolor/48x48/apps"),
        QStringLiteral("/usr/share/pixmaps"),
    };
    static const QStringList exts = {
        QStringLiteral(".svg"),
        QStringLiteral(".png"),
        QStringLiteral(".svgz"),
    };
    for (const QString &dir : searchDirs) {
        for (const QString &ext : exts) {
            const QString candidate = dir + QLatin1Char('/') + iconName + ext;
            if (QFileInfo::exists(candidate)) {
                return QUrl::fromLocalFile(candidate).toString();
            }
        }
    }
    return {};
}

QStringList parseDesktopExec(const QString &execLine)
{
    QStringList tokens = QProcess::splitCommand(execLine);
    QStringList out;
    out.reserve(tokens.size());
    for (const QString &tok : tokens) {
        if (tok.size() == 2 && tok.startsWith(QLatin1Char('%'))) {
            continue;
        }
        out.append(tok);
    }
    return out;
}

QString pinnedAppsConfigPath()
{
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    return cfgDir + QStringLiteral("/thorch/pinned-apps.conf");
}

QStringList defaultPinnedAppIds()
{
    return {
        QStringLiteral("firefox"),
        QStringLiteral("org.kde.konsole"),
        QStringLiteral("org.kde.dolphin"),
        QStringLiteral("thorch-steam-arm64"),
        QStringLiteral("io.github.kolunmi.bazaar"),
        QStringLiteral("thorch-tools"),
        QStringLiteral("thorch-heroic"),
        QStringLiteral("systemsettings"),
        QStringLiteral("kcm_thorch_hardware"),
    };
}

QStringList loadPinnedAppIds()
{
    const QString path = pinnedAppsConfigPath();
    QFile f(path);
    if (!f.exists()) {
        return defaultPinnedAppIds();
    }
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return defaultPinnedAppIds();
    }
    QStringList out;
    const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QString id = line.trimmed();
        if (!id.isEmpty() && !id.startsWith(QLatin1Char('#')) && !out.contains(id)) {
            out.append(id);
        }
    }
    return out;
}

void savePinnedAppIds(const QStringList &ids)
{
    const QString path = pinnedAppsConfigPath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        for (const QString &id : ids) {
            f.write(id.toUtf8());
            f.write("\n");
        }
    }
}

int pinnedRankForId(const QString &id, const QStringList &pinnedList)
{
    const QString low = id.toLower();
    for (int i = 0; i < pinnedList.size(); ++i) {
        if (pinnedList[i].toLower() == low) {
            return i + 1;
        }
    }
    return 999;
}

QString classifyCategory(const QString &categories)
{
    const QString low = categories.toLower();
    if (low.contains(QLatin1String("game"))) {
        return QStringLiteral("Games");
    }
    if (low.contains(QLatin1String("network")) || low.contains(QLatin1String("webbrowser"))) {
        return QStringLiteral("Web");
    }
    if (low.contains(QLatin1String("system")) || low.contains(QLatin1String("settings"))) {
        return QStringLiteral("System");
    }
    return QStringLiteral("Apps");
}
} // namespace

ControlBackend::ControlBackend(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, [this]() {
        pollFastTelemetry();
        m_slowTickCounter = (m_slowTickCounter + 1) % 3;
        if (m_slowTickCounter == 0) {
            pollSlowStatus();
        }
    });

    setupThemeWatcher();
    reloadThemeFromKdeglobals();
    pollFastTelemetry();
    pollSlowStatus();
    refreshApps();
    updateTimer();
}

void ControlBackend::setupThemeWatcher()
{
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    m_kdeglobalsPath = cfgDir + QStringLiteral("/kdeglobals");

    m_themeReloadTimer.setSingleShot(true);
    m_themeReloadTimer.setInterval(60);
    connect(&m_themeReloadTimer, &QTimer::timeout, this, &ControlBackend::reloadThemeFromKdeglobals);

    if (QDir(cfgDir).exists()) {
        m_themeWatcher.addPath(cfgDir);
    }
    if (QFile::exists(m_kdeglobalsPath)) {
        m_themeWatcher.addPath(m_kdeglobalsPath);
    }

    connect(&m_themeWatcher, &QFileSystemWatcher::fileChanged, this, [this]() {
        m_themeReloadTimer.start();
    });
    connect(&m_themeWatcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
        m_themeReloadTimer.start();
    });
}

void ControlBackend::reloadThemeFromKdeglobals()
{
    if (!m_kdeglobalsPath.isEmpty() && QFile::exists(m_kdeglobalsPath)
        && !m_themeWatcher.files().contains(m_kdeglobalsPath)) {
        m_themeWatcher.addPath(m_kdeglobalsPath);
    }

    QString colorScheme;
    QColor winBg;
    QColor accent;
    QColor selectionBg;

    QFile file(m_kdeglobalsPath);
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QString section;
        while (!file.atEnd()) {
            const QString line = QString::fromUtf8(file.readLine()).trimmed();
            if (line.isEmpty() || line.startsWith(QLatin1Char('#')) || line.startsWith(QLatin1Char(';'))) {
                continue;
            }
            if (line.startsWith(QLatin1Char('[')) && line.endsWith(QLatin1Char(']'))) {
                section = line;
                continue;
            }
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq <= 0) {
                continue;
            }
            const QString key = line.left(eq).trimmed();
            const QString val = line.mid(eq + 1).trimmed();
            if (section == QLatin1String("[General]")) {
                if (key == QLatin1String("ColorScheme")) {
                    colorScheme = val;
                } else if (key == QLatin1String("Name") && colorScheme.isEmpty()) {
                    colorScheme = val;
                } else if (key == QLatin1String("AccentColor")) {
                    accent = parseRgbTriplet(val);
                }
            } else if (section == QLatin1String("[Colors:Window]") && key == QLatin1String("BackgroundNormal")) {
                winBg = parseRgbTriplet(val);
            } else if (section == QLatin1String("[Colors:Selection]") && key == QLatin1String("BackgroundNormal")) {
                selectionBg = parseRgbTriplet(val);
            }
        }
    }

    QString nextThemeId = QStringLiteral("slate-dark");
    const QString lowerScheme = colorScheme.toLower().remove(QLatin1Char(' '));
    if (lowerScheme == QLatin1String("thorchpaperlight") || lowerScheme.contains(QLatin1String("light"))) {
        nextThemeId = QStringLiteral("paper-light");
    } else if (lowerScheme == QLatin1String("thorcholed") || lowerScheme.contains(QLatin1String("oled"))) {
        nextThemeId = QStringLiteral("oled-black");
    } else if (lowerScheme == QLatin1String("thorchslatedark")) {
        nextThemeId = QStringLiteral("slate-dark");
    } else if (winBg.isValid()) {
        const double lum = 0.299 * winBg.red() + 0.587 * winBg.green() + 0.114 * winBg.blue();
        if (lum > 140.0) {
            nextThemeId = QStringLiteral("paper-light");
        } else if (qMax(winBg.red(), qMax(winBg.green(), winBg.blue())) <= 6) {
            nextThemeId = QStringLiteral("oled-black");
        }
    }

    const bool nextLight = (nextThemeId == QLatin1String("paper-light"));
    QColor nextCanvas;
    QColor nextCard;
    QColor nextElevated;
    QColor nextBorder;
    QColor nextPrimary;
    QColor nextMuted;
    QColor defaultAccent;

    if (nextThemeId == QLatin1String("paper-light")) {
        nextCanvas = QColor(QStringLiteral("#F2F5F9"));
        nextCard = QColor(QStringLiteral("#FFFFFF"));
        nextElevated = QColor(QStringLiteral("#E8EDF4"));
        nextBorder = QColor(QStringLiteral("#DCE3EC"));
        nextPrimary = QColor(QStringLiteral("#141921"));
        nextMuted = QColor(QStringLiteral("#5A6577"));
        defaultAccent = QColor(QStringLiteral("#0284C7"));
    } else if (nextThemeId == QLatin1String("oled-black")) {
        nextCanvas = QColor(QStringLiteral("#000000"));
        nextCard = QColor(QStringLiteral("#111418"));
        nextElevated = QColor(QStringLiteral("#1A1F26"));
        nextBorder = QColor(QStringLiteral("#242B33"));
        nextPrimary = QColor(QStringLiteral("#F6FAFC"));
        nextMuted = QColor(QStringLiteral("#899499"));
        defaultAccent = QColor(QStringLiteral("#00D2FF"));
    } else {
        nextCanvas = QColor(QStringLiteral("#13161B"));
        nextCard = QColor(QStringLiteral("#1B2028"));
        nextElevated = QColor(QStringLiteral("#242B35"));
        nextBorder = QColor(QStringLiteral("#2E3745"));
        nextPrimary = QColor(QStringLiteral("#F2F5F9"));
        nextMuted = QColor(QStringLiteral("#9AA4B2"));
        defaultAccent = QColor(QStringLiteral("#3B82F6"));
    }

    QColor nextAccent = accent.isValid() ? accent : (selectionBg.isValid() ? selectionBg : defaultAccent);
    QColor nextSoft = nextAccent;
    nextSoft.setAlpha(nextLight ? 36 : 48);
    const QColor nextAccentText = contrastingTextFor(nextAccent);

    const bool lightChanged = (m_isLightTheme != nextLight);
    if (m_themeId != nextThemeId
        || lightChanged
        || m_surfaceCanvas != nextCanvas
        || m_surfaceCard != nextCard
        || m_surfaceElevated != nextElevated
        || m_borderHairline != nextBorder
        || m_textPrimary != nextPrimary
        || m_textMuted != nextMuted
        || m_accentColor != nextAccent
        || m_accentSoftColor != nextSoft
        || m_accentTextColor != nextAccentText) {
        m_themeId = nextThemeId;
        m_isLightTheme = nextLight;
        m_surfaceCanvas = nextCanvas;
        m_surfaceCard = nextCard;
        m_surfaceElevated = nextElevated;
        m_borderHairline = nextBorder;
        m_textPrimary = nextPrimary;
        m_textMuted = nextMuted;
        m_accentColor = nextAccent;
        m_accentSoftColor = nextSoft;
        m_accentTextColor = nextAccentText;
        Q_EMIT themeChanged();
        if (lightChanged) {
            refreshApps();
        }
    }
}

void ControlBackend::updateTimer()
{
    if (m_active) {
        m_timer.setInterval(1000);
        if (!m_timer.isActive()) {
            m_timer.start();
        }
    } else if (m_idleIntervalMs > 0) {
        m_timer.setInterval(m_idleIntervalMs);
        if (!m_timer.isActive()) {
            m_timer.start();
        }
    } else {
        m_timer.stop();
    }
}

void ControlBackend::setActive(bool active)
{
    if (m_active == active) {
        return;
    }
    m_active = active;
    if (m_active) {
        refreshNow();
    }
    updateTimer();
    Q_EMIT activeChanged();
}

void ControlBackend::setIdleIntervalMs(int ms)
{
    const int normalized = ms > 0 ? ms : 0;
    if (m_idleIntervalMs == normalized) {
        return;
    }
    m_idleIntervalMs = normalized;
    updateTimer();
}

void ControlBackend::setWindowListJson(const QString &json)
{
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8());
    if (!doc.isArray()) {
        return;
    }
    QVariantList next;
    for (const QJsonValue &val : doc.array()) {
        if (!val.isObject()) {
            continue;
        }
        const QJsonObject obj = val.toObject();
        QVariantMap item;
        item.insert(QStringLiteral("id"), obj.value(QStringLiteral("id")).toString());
        item.insert(QStringLiteral("title"), obj.value(QStringLiteral("title")).toString());
        item.insert(QStringLiteral("app"), obj.value(QStringLiteral("app")).toString());
        item.insert(QStringLiteral("output"), obj.value(QStringLiteral("output")).toString());
        item.insert(QStringLiteral("minimized"), obj.value(QStringLiteral("minimized")).toBool());
        item.insert(QStringLiteral("active"), obj.value(QStringLiteral("active")).toBool());
        next.append(item);
    }
    m_openWindows = next;
    Q_EMIT windowsChanged();
}

void ControlBackend::refreshNow()
{
    pollFastTelemetry();
    pollSlowStatus();
    reloadThemeFromKdeglobals();
}

void ControlBackend::scheduleDelayedRefresh(int ms)
{
    QTimer::singleShot(ms, this, [this]() {
        refreshNow();
    });
}

void ControlBackend::runDetached(const QString &program, const QStringList &args, bool refreshAfter)
{
    if (startCleanDetached(program, args) && refreshAfter) {
        scheduleDelayedRefresh(250);
    }
}

void ControlBackend::launchRouted(const QString &program, const QStringList &args, bool onBottom)
{
    auto *routeProc = new QProcess(this);
    routeProc->setProcessEnvironment(cleanChildEnvironment());
    const QString routeCmd = onBottom ? QStringLiteral("watch-next-bottom") : QStringLiteral("watch-next-top");

    auto launchTarget = [program, args]() {
        startCleanDetached(program, args);
    };
    connect(routeProc, &QProcess::errorOccurred, this, [routeProc, launchTarget](QProcess::ProcessError) {
        routeProc->deleteLater();
        launchTarget();
    });
    connect(routeProc, &QProcess::finished, this, [routeProc, launchTarget](int, QProcess::ExitStatus) {
        routeProc->deleteLater();
        launchTarget();
    });
    routeProc->start(QStringLiteral("/usr/bin/thorch-windowctl"), {routeCmd});
}

void ControlBackend::pollFastTelemetry()
{
    m_clockText = QTime::currentTime().toString(QStringLiteral("HH:mm"));

    // CPU peak active clock (policy0, policy3, policy4, policy7)
    int peakKhz = 0;
    for (const QString &p : {QStringLiteral("policy0"), QStringLiteral("policy3"), QStringLiteral("policy4"), QStringLiteral("policy7")}) {
        const int cur = readIntFile(QStringLiteral("/sys/devices/system/cpu/cpufreq/%1/scaling_cur_freq").arg(p), 0);
        if (cur > peakKhz) {
            peakKhz = cur;
        }
    }
    m_cpuFreqGhz = peakKhz > 0 ? (peakKhz / 1000000.0) : 0.0;

    // CPU aggregate utilization from /proc/stat
    {
        const QString line = readFirstLine(QStringLiteral("/proc/stat"));
        if (line.startsWith(QLatin1String("cpu "))) {
            const QStringList parts = line.split(QLatin1Char(' '), Qt::SkipEmptyParts);
            if (parts.size() >= 8) {
                quint64 total = 0;
                for (int i = 1; i < parts.size(); ++i) {
                    total += parts[i].toULongLong();
                }
                const quint64 idle = parts[4].toULongLong() + parts[5].toULongLong();
                if (m_prevCpuTotal > 0 && total > m_prevCpuTotal) {
                    const quint64 dTotal = total - m_prevCpuTotal;
                    const quint64 dIdle = (idle >= m_prevCpuIdle) ? (idle - m_prevCpuIdle) : 0;
                    m_cpuUtilRatio = qBound(0.0, static_cast<double>(dTotal - dIdle) / static_cast<double>(dTotal), 1.0);
                }
                m_prevCpuTotal = total;
                m_prevCpuIdle = idle;
            }
        }
    }

    // GPU cur_freq / max_freq
    {
        const QString gpuDir = QStringLiteral("/sys/class/devfreq/3d00000.gpu");
        const quint64 curHz = readUint64File(gpuDir + QStringLiteral("/cur_freq"), 0);
        const quint64 maxHz = readUint64File(gpuDir + QStringLiteral("/max_freq"), 680000000ULL);
        m_gpuFreqMhz = static_cast<int>(std::lround(curHz / 1000000.0));
        m_gpuMaxMhz = qMax(100, static_cast<int>(std::lround(maxHz / 1000000.0)));
    }

    // SoC max temperature (matching thorch-fancontrol sensor filter)
    {
        QDir thermalDir(QStringLiteral("/sys/devices/virtual/thermal"));
        const QStringList zones = thermalDir.entryList({QStringLiteral("thermal_zone*")}, QDir::Dirs);
        int maxTempMc = 0;
        for (const QString &zone : zones) {
            const QString type = readFirstLine(thermalDir.filePath(zone + QStringLiteral("/type")));
            if (type == QLatin1String("pm8550-thermal")
                || type == QLatin1String("pm8550b-thermal")
                || type == QLatin1String("pm8550ve-thermal")
                || type == QLatin1String("battery")) {
                continue;
            }
            const int mc = readIntFile(thermalDir.filePath(zone + QStringLiteral("/temp")), 0);
            if (mc > maxTempMc && mc < 150000) {
                maxTempMc = mc;
            }
        }
        m_tempCelsius = static_cast<int>(std::lround(maxTempMc / 1000.0));
    }

    // Fan PWM + RPM
    {
        QDir hwmonDir(QStringLiteral("/sys/class/hwmon"));
        const QStringList entries = hwmonDir.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        int foundPwm = -1;
        int foundRpm = 0;
        for (const QString &entry : entries) {
            const QString pwmPath = hwmonDir.filePath(entry + QStringLiteral("/pwm1"));
            if (!QFile::exists(pwmPath)) {
                continue;
            }
            const QString name = readFirstLine(hwmonDir.filePath(entry + QStringLiteral("/name")));
            if (name.contains(QLatin1String("fan")) || foundPwm < 0) {
                foundPwm = readIntFile(pwmPath, 0);
                foundRpm = readIntFile(hwmonDir.filePath(entry + QStringLiteral("/fan1_input")), 0);
                if (name.contains(QLatin1String("fan"))) {
                    break;
                }
            }
        }
        m_fanPercent = foundPwm >= 0 ? qBound(0, static_cast<int>(std::lround((foundPwm * 100.0) / 255.0)), 100) : 0;
        m_fanRpm = foundRpm;
    }

    // Battery & instantaneous power (V * I)
    {
        const QString batDir = QStringLiteral("/sys/class/power_supply/battery");
        m_batteryPercent = qBound(0, readIntFile(batDir + QStringLiteral("/capacity"), m_batteryPercent), 100);
        const QString status = readFirstLine(batDir + QStringLiteral("/status"));
        m_batteryCharging = (status == QLatin1String("Charging") || status == QLatin1String("Full"));
        const double voltageUv = static_cast<double>(readIntFile(batDir + QStringLiteral("/voltage_now"), 0));
        const double currentUa = static_cast<double>(readIntFile(batDir + QStringLiteral("/current_now"), 0));
        m_powerWatts = (voltageUv * currentUa) / 1e12;
    }

    // RAM usage from /proc/meminfo (readAll avoids QFile::atEnd() == true on 0-byte procfs files)
    {
        QFile meminfo(QStringLiteral("/proc/meminfo"));
        if (meminfo.open(QIODevice::ReadOnly | QIODevice::Text)) {
            quint64 totalKb = 0;
            quint64 availKb = 0;
            const QStringList lines = QString::fromUtf8(meminfo.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                if (line.startsWith(QLatin1String("MemTotal:"))) {
                    totalKb = line.split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                } else if (line.startsWith(QLatin1String("MemAvailable:"))) {
                    availKb = line.split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                }
                if (totalKb > 0 && availKb > 0) {
                    break;
                }
            }
            if (totalKb > 0) {
                m_ramTotalGb = totalKb / (1024.0 * 1024.0);
                m_ramUsedGb = (totalKb > availKb ? (totalKb - availKb) : 0) / (1024.0 * 1024.0);
            }
        }
    }

    // Network throughput from /proc/net/dev
    {
        QFile netDev(QStringLiteral("/proc/net/dev"));
        if (netDev.open(QIODevice::ReadOnly | QIODevice::Text)) {
            quint64 totalBytes = 0;
            const QStringList lines = QString::fromUtf8(netDev.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &rawLine : lines) {
                const QString line = rawLine.trimmed();
                const int colon = line.indexOf(QLatin1Char(':'));
                if (colon <= 0) {
                    continue;
                }
                const QString iface = line.left(colon).trimmed();
                if (iface == QLatin1String("lo")) {
                    continue;
                }
                const QStringList nums = line.mid(colon + 1).split(QLatin1Char(' '), Qt::SkipEmptyParts);
                if (nums.size() >= 9) {
                    totalBytes += nums[0].toULongLong() + nums[8].toULongLong();
                }
            }
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
            if (m_prevNetMs > 0 && nowMs > m_prevNetMs && totalBytes >= m_prevNetBytes) {
                const double sec = (nowMs - m_prevNetMs) / 1000.0;
                m_netRateText = formatNetRate((totalBytes - m_prevNetBytes) / sec);
            }
            m_prevNetBytes = totalBytes;
            m_prevNetMs = nowMs;
        }
    }

    // Controller mouse state & backlight live values (single-file reads)
    {
        const QString rawMouse = readFirstLine(QStringLiteral("/run/thorch/controller-mouse.state"));
        const bool mouseNext = (rawMouse != QLatin1String("off") && rawMouse != QLatin1String("0"));
        const int topNext = readBacklightPercent(QStringLiteral("/sys/class/backlight/ae96000.dsi.0"));
        const int botNext = readBacklightPercent(QStringLiteral("/sys/class/backlight/ae94000.dsi.0"));
        if (mouseNext != m_controllerMouseEnabled || topNext != m_topBrightnessPercent || botNext != m_bottomBrightnessPercent) {
            m_controllerMouseEnabled = mouseNext;
            m_topBrightnessPercent = topNext;
            m_bottomBrightnessPercent = botNext;
            Q_EMIT controlsChanged();
        }
    }

    Q_EMIT telemetryChanged();
}

void ControlBackend::pollSlowStatus()
{
    reloadThemeFromKdeglobals();
    bool changed = false;

    // Parse /etc/thorch/hardware.conf without subprocess overhead
    QFile hwConf(QStringLiteral("/etc/thorch/hardware.conf"));
    if (hwConf.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!hwConf.atEnd()) {
            const QString line = QString::fromUtf8(hwConf.readLine()).split(QLatin1Char('#')).first().trimmed();
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq <= 0) {
                continue;
            }
            const QString k = line.left(eq).trimmed();
            const QString v = line.mid(eq + 1).trimmed();
            if (k == QLatin1String("THORCH_PERF_PROFILE") && m_perfProfile != v) {
                m_perfProfile = v;
                changed = true;
            } else if (k == QLatin1String("THORCH_FAN_PROFILE") && m_fanProfile != v) {
                m_fanProfile = v;
                changed = true;
            } else if (k == QLatin1String("THORCH_RGB_MODE") && m_rgbMode != v) {
                m_rgbMode = v;
                changed = true;
            }
        }
    }

    // RFKill state for Wi-Fi and Bluetooth
    {
        QDir rfkillDir(QStringLiteral("/sys/class/rfkill"));
        const QStringList nodes = rfkillDir.entryList({QStringLiteral("rfkill*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        bool seenWlan = false;
        bool wlanOn = false;
        bool seenBt = false;
        bool btOn = false;
        for (const QString &node : nodes) {
            const QString type = readFirstLine(rfkillDir.filePath(node + QStringLiteral("/type")));
            const int soft = readIntFile(rfkillDir.filePath(node + QStringLiteral("/soft")), 1);
            if (type == QLatin1String("wlan")) {
                seenWlan = true;
                if (soft == 0) {
                    wlanOn = true;
                }
            } else if (type == QLatin1String("bluetooth")) {
                seenBt = true;
                if (soft == 0) {
                    btOn = true;
                }
            }
        }
        if (seenWlan && m_wifiEnabled != wlanOn) {
            m_wifiEnabled = wlanOn;
            changed = true;
        }
        if (seenBt && m_bluetoothEnabled != btOn) {
            m_bluetoothEnabled = btOn;
            changed = true;
        }
    }

    // Actual Wi-Fi link association state via sysfs operstate/carrier
    {
        QDir netDir(QStringLiteral("/sys/class/net"));
        const QStringList ifaces = netDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        bool linked = false;
        for (const QString &iface : ifaces) {
            const QString ifacePath = netDir.filePath(iface);
            if (!QFileInfo::exists(ifacePath + QStringLiteral("/wireless"))
                && !QFileInfo::exists(ifacePath + QStringLiteral("/phy80211"))) {
                continue;
            }
            const QString oper = readFirstLine(ifacePath + QStringLiteral("/operstate"));
            const int carrier = readIntFile(ifacePath + QStringLiteral("/carrier"), 0);
            if (oper == QLatin1String("up") && carrier == 1) {
                linked = true;
                break;
            }
        }
        if (!m_wifiEnabled) {
            linked = false;
        }
        if (m_wifiConnected != linked) {
            m_wifiConnected = linked;
            changed = true;
        }
        if (!linked && !m_wifiSsid.isEmpty()) {
            m_wifiSsid.clear();
            changed = true;
        }
    }

    if (changed) {
        Q_EMIT controlsChanged();
    }

    // Async active Wi-Fi SSID lookup
    if (m_wifiConnected && !m_ssidQueryInFlight) {
        m_ssidQueryInFlight = true;
        auto *proc = new QProcess(this);
        proc->setProcessEnvironment(cleanChildEnvironment());
        connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
            m_ssidQueryInFlight = false;
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            proc->deleteLater();
            if (exitStatus != QProcess::NormalExit || exitCode != 0) {
                return;
            }
            QString found;
            const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                if (line.startsWith(QLatin1String("802-11-wireless:"))) {
                    found = line.mid(16).trimmed();
                    break;
                }
            }
            if (m_wifiSsid != found) {
                m_wifiSsid = found;
                Q_EMIT controlsChanged();
            }
        });
        proc->start(QStringLiteral("nmcli"), {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("TYPE,NAME"), QStringLiteral("con"), QStringLiteral("show"), QStringLiteral("--active")});
    }

    // Async LAVD check
    if (!m_lavdQueryInFlight) {
        m_lavdQueryInFlight = true;
        auto *proc = new QProcess(this);
        proc->setProcessEnvironment(cleanChildEnvironment());
        connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
            m_lavdQueryInFlight = false;
            proc->deleteLater();
            const bool next = (exitStatus == QProcess::NormalExit && exitCode == 0);
            if (m_lavdEnabled != next) {
                m_lavdEnabled = next;
                Q_EMIT controlsChanged();
            }
        });
        proc->start(QStringLiteral("systemctl"), {QStringLiteral("is-enabled"), QStringLiteral("--quiet"), QStringLiteral("thorch-lavd.service")});
    }

    // Async volume check (pactl)
    if (!m_volumeQueryInFlight) {
        m_volumeQueryInFlight = true;
        auto *proc = new QProcess(this);
        proc->setProcessEnvironment(cleanChildEnvironment());
        connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
            m_volumeQueryInFlight = false;
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            proc->deleteLater();
            if (exitStatus != QProcess::NormalExit || exitCode != 0) {
                return;
            }
            const QRegularExpression re(QStringLiteral("(\\d+)%"));
            const auto m = re.match(out);
            if (m.hasMatch()) {
                const int vol = qBound(0, m.captured(1).toInt(), 100);
                if (m_volumePercent != vol) {
                    m_volumePercent = vol;
                    Q_EMIT controlsChanged();
                }
            }
        });
        proc->start(QStringLiteral("pactl"), {QStringLiteral("get-sink-volume"), QStringLiteral("@DEFAULT_SINK@")});
    }
}

void ControlBackend::refreshApps()
{
    const QString home = QDir::homePath();
    const QStringList appDirs = {
        home + QStringLiteral("/.local/share/applications"),
        home + QStringLiteral("/.local/share/flatpak/exports/share/applications"),
        QStringLiteral("/var/lib/flatpak/exports/share/applications"),
        QStringLiteral("/usr/share/applications"),
    };

    const QStringList pinnedIds = loadPinnedAppIds();
    QSet<QString> seenIds;
    struct AppEntry {
        QString id;
        QString name;
        QString exec;
        QString iconUrl;
        QString category;
        int rank = 999;
    };
    QList<AppEntry> entries;

    for (const QString &dirPath : appDirs) {
        QDir dir(dirPath);
        if (!dir.exists()) {
            continue;
        }
        const QFileInfoList files = dir.entryInfoList({QStringLiteral("*.desktop")}, QDir::Files, QDir::Name);
        for (const QFileInfo &fi : files) {
            const QString id = fi.completeBaseName();
            if (seenIds.contains(id)) {
                continue;
            }
            const QString lowId = id.toLower();
            if (lowId.contains(QLatin1String("plasma-keyboard"))
                || lowId.contains(QLatin1String("bottomshell"))
                || lowId.contains(QLatin1String("thorch-firstboot"))) {
                continue;
            }
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
                continue;
            }
            bool inMain = false;
            bool noDisplay = false;
            bool hidden = false;
            bool isApp = false;
            QString name;
            QString exec;
            QString icon;
            QString categories;
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
                    continue;
                }
                if (line.startsWith(QLatin1Char('['))) {
                    inMain = (line == QLatin1String("[Desktop Entry]"));
                    continue;
                }
                if (!inMain) {
                    continue;
                }
                const int eq = line.indexOf(QLatin1Char('='));
                if (eq <= 0) {
                    continue;
                }
                const QString k = line.left(eq).trimmed();
                const QString v = line.mid(eq + 1).trimmed();
                if (k == QLatin1String("Type")) {
                    isApp = (v == QLatin1String("Application"));
                } else if (k == QLatin1String("NoDisplay")) {
                    noDisplay = (v.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
                } else if (k == QLatin1String("Hidden")) {
                    hidden = (v.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
                } else if (k == QLatin1String("Name") && name.isEmpty()) {
                    name = v;
                } else if (k == QLatin1String("Exec")) {
                    exec = v;
                } else if (k == QLatin1String("Icon")) {
                    icon = v;
                } else if (k == QLatin1String("Categories")) {
                    categories = v;
                }
            }
            if (!isApp || noDisplay || hidden || name.isEmpty() || exec.isEmpty()) {
                continue;
            }
            seenIds.insert(id);
            AppEntry e;
            e.id = id;
            e.name = name;
            e.exec = exec;
            e.iconUrl = resolveIconUrl(icon, m_isLightTheme);
            e.category = classifyCategory(categories);
            e.rank = pinnedRankForId(id, pinnedIds);
            entries.append(e);
        }
    }

    std::sort(entries.begin(), entries.end(), [](const AppEntry &a, const AppEntry &b) {
        if (a.rank != b.rank) {
            return a.rank < b.rank;
        }
        return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
    });

    QVariantList out;
    out.reserve(entries.size());
    for (const AppEntry &e : entries) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), e.id);
        m.insert(QStringLiteral("name"), e.name);
        m.insert(QStringLiteral("exec"), e.exec);
        m.insert(QStringLiteral("iconUrl"), e.iconUrl);
        m.insert(QStringLiteral("category"), e.category);
        m.insert(QStringLiteral("pinned"), e.rank < 999);
        out.append(m);
    }
    m_installedApps = out;
    Q_EMIT appsChanged();
}

void ControlBackend::togglePinApp(const QString &appId)
{
    if (appId.isEmpty()) {
        return;
    }
    QStringList ids = loadPinnedAppIds();
    int existingIdx = -1;
    for (int i = 0; i < ids.size(); ++i) {
        if (ids[i].compare(appId, Qt::CaseInsensitive) == 0) {
            existingIdx = i;
            break;
        }
    }
    if (existingIdx >= 0) {
        ids.removeAt(existingIdx);
    } else {
        ids.append(appId);
    }
    savePinnedAppIds(ids);
    refreshApps();
}

void ControlBackend::refreshWindows()
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {QStringLiteral("list-windows")}, false);
}

void ControlBackend::focusWindow(const QString &id)
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {QStringLiteral("focus-id"), id}, false);
    QTimer::singleShot(250, this, &ControlBackend::refreshWindows);
}

void ControlBackend::moveWindow(const QString &id)
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {QStringLiteral("move-id"), id}, false);
    QTimer::singleShot(250, this, &ControlBackend::refreshWindows);
}

void ControlBackend::closeWindow(const QString &id)
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {QStringLiteral("close-id"), id}, false);
    QTimer::singleShot(350, this, &ControlBackend::refreshWindows);
}

void ControlBackend::cyclePerfProfile()
{
    static const QStringList order{
        QStringLiteral("eco"),
        QStringLiteral("balanced"),
        QStringLiteral("performance"),
        QStringLiteral("max"),
    };
    const int idx = order.indexOf(m_perfProfile);
    const QString next = order[(idx >= 0 ? idx + 1 : 1) % order.size()];
    setPerfProfile(next);
}

void ControlBackend::setPerfProfile(const QString &profile)
{
    m_perfProfile = profile;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("profile"), profile});
}

void ControlBackend::cycleFanProfile()
{
    static const QStringList order{
        QStringLiteral("quiet"),
        QStringLiteral("moderate"),
        QStringLiteral("aggressive"),
    };
    const QString cur = (m_fanProfile == QLatin1String("auto")) ? QStringLiteral("moderate") : m_fanProfile;
    const int idx = order.indexOf(cur);
    const QString next = order[(idx >= 0 ? idx + 1 : 1) % order.size()];
    setFanProfile(next);
}

void ControlBackend::setFanProfile(const QString &profile)
{
    m_fanProfile = profile;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("fan-profile"), profile});
}

void ControlBackend::toggleWifi()
{
    const bool next = !m_wifiEnabled;
    m_wifiEnabled = next;
    Q_EMIT controlsChanged();
    if (next) {
        startCleanDetached(QStringLiteral("rfkill"), {QStringLiteral("unblock"), QStringLiteral("wifi")});
        runDetached(QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi"), QStringLiteral("on")});
    } else {
        startCleanDetached(QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi"), QStringLiteral("off")});
        runDetached(QStringLiteral("rfkill"), {QStringLiteral("block"), QStringLiteral("wifi")});
    }
}

void ControlBackend::toggleBluetooth()
{
    const bool next = !m_bluetoothEnabled;
    m_bluetoothEnabled = next;
    Q_EMIT controlsChanged();
    if (next) {
        startCleanDetached(QStringLiteral("rfkill"), {QStringLiteral("unblock"), QStringLiteral("bluetooth")});
        runDetached(QStringLiteral("bluetoothctl"), {QStringLiteral("power"), QStringLiteral("on")});
    } else {
        startCleanDetached(QStringLiteral("bluetoothctl"), {QStringLiteral("power"), QStringLiteral("off")});
        runDetached(QStringLiteral("rfkill"), {QStringLiteral("block"), QStringLiteral("bluetooth")});
    }
}

void ControlBackend::toggleRgb()
{
    const QString next = (m_rgbMode == QLatin1String("off")) ? QStringLiteral("battery") : QStringLiteral("off");
    m_rgbMode = next;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("rgb-mode"), next});
}

void ControlBackend::toggleLavd()
{
    const bool next = !m_lavdEnabled;
    m_lavdEnabled = next;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("scheduler"), next ? QStringLiteral("lavd") : QStringLiteral("regular")});
}

void ControlBackend::toggleControllerMouse()
{
    m_controllerMouseEnabled = !m_controllerMouseEnabled;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("/usr/bin/thorch-mousectl"), {QStringLiteral("toggle")});
}

void ControlBackend::toggleKeyboard()
{
    QDBusMessage getCall = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/VirtualKeyboard"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get"));
    getCall << QStringLiteral("org.kde.kwin.VirtualKeyboard") << QStringLiteral("active");

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(getCall), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [watcher]() {
        watcher->deleteLater();
        const QDBusReply<QDBusVariant> reply(watcher->reply());
        const bool isActive = reply.isValid() && reply.value().variant().toBool();
        if (isActive) {
            QDBusMessage setCall = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.KWin"),
                QStringLiteral("/VirtualKeyboard"),
                QStringLiteral("org.freedesktop.DBus.Properties"),
                QStringLiteral("Set"));
            setCall << QStringLiteral("org.kde.kwin.VirtualKeyboard")
                    << QStringLiteral("active")
                    << QVariant::fromValue(QDBusVariant(false));
            QDBusConnection::sessionBus().asyncCall(setCall);
        } else {
            QDBusMessage activateCall = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.KWin"),
                QStringLiteral("/VirtualKeyboard"),
                QStringLiteral("org.kde.kwin.VirtualKeyboard"),
                QStringLiteral("forceActivate"));
            QDBusConnection::sessionBus().asyncCall(activateCall);
        }
    });
}

void ControlBackend::setTopBrightness(int percent)
{
    m_topBrightnessPercent = qBound(1, percent, 100);
    Q_EMIT controlsChanged();
    writeBacklightPercent(QStringLiteral("top"), m_topBrightnessPercent);
}

void ControlBackend::setBottomBrightness(int percent)
{
    m_bottomBrightnessPercent = qBound(1, percent, 100);
    Q_EMIT controlsChanged();
    writeBacklightPercent(QStringLiteral("bottom"), m_bottomBrightnessPercent);
}

void ControlBackend::setVolume(int percent)
{
    m_volumePercent = qBound(0, percent, 100);
    Q_EMIT controlsChanged();
    startCleanDetached(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), QStringLiteral("@DEFAULT_SINK@"), QStringLiteral("0")});
    runDetached(QStringLiteral("pactl"), {QStringLiteral("set-sink-volume"), QStringLiteral("@DEFAULT_SINK@"), QString::number(m_volumePercent) + QLatin1Char('%')}, false);
}

void ControlBackend::toggleMute()
{
    m_volumeMuted = !m_volumeMuted;
    Q_EMIT controlsChanged();
    runDetached(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), QStringLiteral("@DEFAULT_SINK@"), QStringLiteral("toggle")});
}

void ControlBackend::windowAction(const QString &cmd)
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {cmd}, false);
}

void ControlBackend::openOverview()
{
    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/kwin"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("invokeShortcut"));
    call << QStringLiteral("Overview");
    QDBusConnection::sessionBus().asyncCall(call);
}

void ControlBackend::launchApp(const QString &appId)
{
    launchAppOnScreen(appId, true);
}

void ControlBackend::launchAppOnScreen(const QString &appIdOrExec, bool onBottom)
{
    if (appIdOrExec == QLatin1String("thorch-tools")) {
        launchRouted(QStringLiteral("/usr/bin/thorch-tools"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("thorch-hardware-settings")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_thorch_hardware")}, onBottom);
    } else if (appIdOrExec == QLatin1String("bazaar")) {
        launchRouted(QStringLiteral("/usr/bin/bazaar"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("steam")) {
        launchRouted(QStringLiteral("/usr/bin/thorch-start-steam-arm64"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("heroic")) {
        launchRouted(QStringLiteral("/usr/bin/thorch-start-heroic"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("konsole")) {
        launchRouted(QStringLiteral("/usr/bin/konsole"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("dolphin")) {
        launchRouted(QStringLiteral("/usr/bin/dolphin"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("firefox")) {
        launchRouted(QStringLiteral("/usr/bin/firefox"), {}, onBottom);
    } else if (appIdOrExec == QLatin1String("systemsettings")) {
        launchRouted(QStringLiteral("systemsettings"), {}, onBottom);
    } else {
        const QStringList cmd = parseDesktopExec(appIdOrExec);
        if (!cmd.isEmpty()) {
            launchRouted(cmd.first(), cmd.mid(1), onBottom);
        }
    }
}

void ControlBackend::openToggleSettings(const QString &target)
{
    if (target == QLatin1String("wifi")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_networkmanagement")}, true);
    } else if (target == QLatin1String("bluetooth")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_bluetooth")}, true);
    } else if (target == QLatin1String("mouse")) {
        launchRouted(QStringLiteral("/usr/bin/thorch-tools"), {QStringLiteral("--page"), QStringLiteral("controller")}, true);
    } else if (target == QLatin1String("keyboard")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_plasmakeyboard")}, true);
    } else if (target == QLatin1String("fan") || target == QLatin1String("perf") || target == QLatin1String("rgb")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_thorch_hardware")}, true);
    } else if (target == QLatin1String("theme")) {
        launchRouted(QStringLiteral("/usr/bin/thorch-tools"), {QStringLiteral("--page"), QStringLiteral("overview")}, true);
    } else if (target == QLatin1String("audio")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_pulseaudio")}, true);
    } else if (target == QLatin1String("display")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_kscreen")}, true);
    } else {
        launchRouted(QStringLiteral("systemsettings"), {}, true);
    }
}

void ControlBackend::toggleBottomOverlay()
{
    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.thorch.BottomShell"),
        QStringLiteral("/BottomShell"),
        QStringLiteral("org.thorch.BottomShell"),
        QStringLiteral("toggle"));
    QDBusConnection::sessionBus().asyncCall(call);
}

void ControlBackend::cycleTheme()
{
    static const QStringList order{
        QStringLiteral("slate-dark"),
        QStringLiteral("paper-light"),
        QStringLiteral("oled-black"),
    };
    const int idx = order.indexOf(m_themeId);
    const QString next = order[(idx >= 0 ? idx + 1 : 0) % order.size()];
    setTheme(next);
}

void ControlBackend::setTheme(const QString &themeId)
{
    runDetached(QStringLiteral("/usr/bin/thorch-themectl"), {QStringLiteral("set-theme"), themeId}, true);
}

void ControlBackend::reloadTheme()
{
    reloadThemeFromKdeglobals();
}

void ControlBackend::suspendSystem()
{
    runDetached(QStringLiteral("systemctl"), {QStringLiteral("suspend")}, false);
}

void ControlBackend::rebootSystem()
{
    runDetached(QStringLiteral("systemctl"), {QStringLiteral("reboot")}, false);
}

void ControlBackend::poweroffSystem()
{
    runDetached(QStringLiteral("systemctl"), {QStringLiteral("poweroff")}, false);
}
