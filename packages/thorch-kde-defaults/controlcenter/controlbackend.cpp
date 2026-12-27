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
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QScreen>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTime>
#include <QUrl>

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <unistd.h>

#include <algorithm>
#include <cmath>

namespace
{
constexpr qint64 kUserEditHoldMs = 700;

QProcessEnvironment cleanChildEnvironment()
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    return env;
}

void pushHistorySample(QVariantList &list, double normalized, int maxSamples = 36)
{
    const double clamped = qBound(0.0, std::isfinite(normalized) ? normalized : 0.0, 1.0);
    list.append(clamped);
    while (list.size() > maxSamples) {
        list.removeFirst();
    }
}

QString formatDurationHm(double totalSeconds)
{
    if (!std::isfinite(totalSeconds) || totalSeconds < 60.0) {
        return QStringLiteral("<1m");
    }
    const qint64 mins = static_cast<qint64>(totalSeconds / 60.0);
    const qint64 days = mins / (60 * 24);
    const qint64 hrs = (mins % (60 * 24)) / 60;
    const qint64 remMins = mins % 60;
    if (days > 0) {
        return QStringLiteral("%1d %2h").arg(days).arg(hrs);
    }
    if (hrs > 0) {
        return QStringLiteral("%1h %2m").arg(hrs).arg(remMins);
    }
    return QStringLiteral("%1m").arg(remMins);
}

QString normalizeOskOutput(const QString &value)
{
    const QString trimmed = value.trimmed();
    if (trimmed.compare(QLatin1String("auto"), Qt::CaseInsensitive) == 0) {
        return QStringLiteral("auto");
    }
    if (trimmed.compare(QLatin1String("opposite"), Qt::CaseInsensitive) == 0) {
        return QStringLiteral("opposite");
    }
    if (trimmed == QLatin1String("DSI-2")) {
        return QStringLiteral("DSI-2");
    }
    return QStringLiteral("DSI-1");
}

void writeRuntimeVkbdOutput(const QString &output)
{
    const QString runtimeDir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtimeDir.isEmpty()) {
        return;
    }
    QDir().mkpath(runtimeDir);
    QFile file(runtimeDir + QStringLiteral("/thorch-vkbd-output"));
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        file.write(output.toUtf8() + '\n');
    }
}

void queryPrimaryIpv4(QString &ifaceOut, QString &ipOut)
{
    ifaceOut.clear();
    ipOut.clear();
    ifaddrs *ifaddr = nullptr;
    if (::getifaddrs(&ifaddr) != 0 || !ifaddr) {
        return;
    }
    QString fallbackIface;
    QString fallbackIp;
    for (ifaddrs *ifa = ifaddr; ifa != nullptr; ifa = ifa->ifa_next) {
        if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) {
            continue;
        }
        if ((ifa->ifa_flags & IFF_UP) == 0 || (ifa->ifa_flags & IFF_LOOPBACK) != 0) {
            continue;
        }
        char buf[INET_ADDRSTRLEN] = {};
        const auto *sa = reinterpret_cast<const sockaddr_in *>(ifa->ifa_addr);
        if (!::inet_ntop(AF_INET, &sa->sin_addr, buf, sizeof(buf))) {
            continue;
        }
        const QString name = QString::fromLatin1(ifa->ifa_name);
        const QString ip = QString::fromLatin1(buf);
        if (name.startsWith(QLatin1String("wl")) || name.startsWith(QLatin1String("en")) || name.startsWith(QLatin1String("eth"))) {
            ifaceOut = name;
            ipOut = ip;
            break;
        }
        if (fallbackIp.isEmpty() && !name.startsWith(QLatin1String("docker")) && !name.startsWith(QLatin1String("virbr"))) {
            fallbackIface = name;
            fallbackIp = ip;
        }
    }
    ::freeifaddrs(ifaddr);
    if (ipOut.isEmpty()) {
        ifaceOut = fallbackIface;
        ipOut = fallbackIp;
    }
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

int readBacklightPercent(const QString &dirPath, int &cachedMax)
{
    if (cachedMax <= 0) {
        cachedMax = readIntFile(dirPath + QStringLiteral("/max_brightness"), 0);
    }
    if (cachedMax <= 0) {
        return 100;
    }
    const int cur = readIntFile(dirPath + QStringLiteral("/brightness"), 0);
    return qBound(1, static_cast<int>(std::lround((cur * 100.0) / cachedMax)), 100);
}

void writeBacklightPercent(const QString &targetName, int percent)
{
    const int bounded = qBound(1, percent, 100);
    const QString sysfsPath = (targetName == QLatin1String("top"))
        ? QStringLiteral("/sys/class/backlight/ae96000.dsi.0")
        : QStringLiteral("/sys/class/backlight/ae94000.dsi.0");
    const int max = readIntFile(sysfsPath + QStringLiteral("/max_brightness"), 0);
    if (max <= 0) {
        return;
    }
    const int raw = qBound(1, static_cast<int>(std::lround((max * bounded) / 100.0)), max);
    QFile f(sysfsPath + QStringLiteral("/brightness"));
    if (f.open(QIODevice::WriteOnly | QIODevice::Text)) {
        const QByteArray payload = QByteArray::number(raw) + "\n";
        if (f.write(payload) == payload.size() && f.flush()) {
            return;
        }
    }
    startCleanDetached(QStringLiteral("/usr/bin/thorch-backlight"),
                       {QStringLiteral("set"), targetName, QString::number(raw)});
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
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/actions/32"),
        QStringLiteral("/usr/share/icons/") + breezeTheme + QStringLiteral("/actions/24"),
        QStringLiteral("/usr/share/icons/") + breezeAlt + QStringLiteral("/apps/48"),
        QStringLiteral("/usr/share/icons/") + breezeAlt + QStringLiteral("/actions/32"),
        QStringLiteral("/usr/share/icons/") + breezeAlt + QStringLiteral("/actions/24"),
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
        if ((tok.size() == 2 && tok.startsWith(QLatin1Char('%')))
            || tok == QLatin1String("@@")
            || tok == QLatin1String("@@u")) {
            continue;
        }
        out.append(tok);
    }
    return out;
}

bool desktopEnvListContainsKde(const QString &value)
{
    const QStringList parts = value.split(QLatin1Char(';'), Qt::SkipEmptyParts);
    for (const QString &part : parts) {
        if (part.trimmed().compare(QLatin1String("KDE"), Qt::CaseInsensitive) == 0) {
            return true;
        }
    }
    return false;
}

bool executableExists(const QString &tryExec)
{
    if (tryExec.isEmpty()) {
        return true;
    }
    if (tryExec.startsWith(QLatin1Char('/'))) {
        const QFileInfo fi(tryExec);
        return fi.exists() && fi.isExecutable();
    }
    return !QStandardPaths::findExecutable(tryExec).isEmpty();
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
        QStringLiteral("thorch-gamepad-tester"),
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

QString hardwareConfigPath()
{
    const QString envPath = qEnvironmentVariable("THORCH_HARDWARE_CONFIG");
    return envPath.isEmpty() ? QStringLiteral("/etc/thorch/hardware.conf") : envPath;
}

QString normalizeHapticStrength(const QString &value)
{
    if (value.compare(QLatin1String("light"), Qt::CaseInsensitive) == 0) {
        return QStringLiteral("light");
    }
    if (value.compare(QLatin1String("strong"), Qt::CaseInsensitive) == 0) {
        return QStringLiteral("strong");
    }
    return QStringLiteral("medium");
}

QString normalizeRgbEffect(const QString &value)
{
    if (value == QLatin1String("rainbow") || value == QLatin1String("wave") || value == QLatin1String("spiral")) {
        return value;
    }
    return QStringLiteral("breathing");
}

bool parseBoolToken(const QString &value, bool fallback)
{
    const QString low = value.trimmed().toLower();
    if (low == QLatin1String("1") || low == QLatin1String("true")
        || low == QLatin1String("yes") || low == QLatin1String("on")) {
        return true;
    }
    if (low == QLatin1String("0") || low == QLatin1String("false")
        || low == QLatin1String("no") || low == QLatin1String("off")) {
        return false;
    }
    return fallback;
}

bool readKeyboardOnTopState()
{
    QString runtimeDir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtimeDir.isEmpty()) {
        runtimeDir = QStringLiteral("/run/user/%1").arg(static_cast<qulonglong>(::getuid()));
    }
    const QString rtFile = runtimeDir + QStringLiteral("/thorch-vkbd-output");
    const QString rtVal = readFirstLine(rtFile);
    if (!rtVal.isEmpty()) {
        return rtVal == QLatin1String("DSI-2");
    }
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    QFile f(cfgDir + QStringLiteral("/plasmakeyboardrc"));
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!f.atEnd()) {
            const QString line = QString::fromUtf8(f.readLine()).trimmed();
            if (line.startsWith(QLatin1String("panelOutput="))) {
                return line.mid(12).trimmed() == QLatin1String("DSI-2");
            }
        }
    }
    return false;
}
} // namespace

ControlBackend::ControlBackend(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(5000);
    connect(&m_timer, &QTimer::timeout, this, [this]() {
        pollFastTelemetry();
        m_slowTickCounter = (m_slowTickCounter + 1) % 3;
        if (m_slowTickCounter == 0) {
            pollSlowStatus(m_active);
        }
    });

    m_topBrightTimer.setSingleShot(true);
    m_topBrightTimer.setInterval(40);
    connect(&m_topBrightTimer, &QTimer::timeout, this, [this]() {
        writeBacklightPercent(QStringLiteral("top"), m_topBrightnessPercent);
    });

    m_botBrightTimer.setSingleShot(true);
    m_botBrightTimer.setInterval(40);
    connect(&m_botBrightTimer, &QTimer::timeout, this, [this]() {
        writeBacklightPercent(QStringLiteral("bottom"), m_bottomBrightnessPercent);
    });

    m_volumeTimer.setSingleShot(true);
    m_volumeTimer.setInterval(45);
    connect(&m_volumeTimer, &QTimer::timeout, this, [this]() {
        const QString cmd = QStringLiteral("pactl set-sink-mute @DEFAULT_SINK@ 0 >/dev/null 2>&1; pactl set-sink-volume @DEFAULT_SINK@ %1% >/dev/null 2>&1")
                                .arg(m_volumePercent);
        startCleanDetached(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), cmd});
    });

    m_dismissOskTimer.setSingleShot(true);
    m_dismissOskTimer.setInterval(120);
    connect(&m_dismissOskTimer, &QTimer::timeout, this, [this]() {
        QDBusMessage getCall = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.KWin"),
            QStringLiteral("/VirtualKeyboard"),
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("Get"));
        getCall << QStringLiteral("org.kde.kwin.VirtualKeyboard") << QStringLiteral("active");
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(getCall), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
            watcher->deleteLater();
            const QDBusReply<QDBusVariant> reply(watcher->reply());
            if (reply.isValid() && reply.value().variant().toBool()) {
                dismissSystemKeyboard();
            }
        });
    });

    if (auto *guiApp = qobject_cast<QGuiApplication *>(QCoreApplication::instance())) {
        connect(guiApp, &QGuiApplication::screenAdded, this, [this](QScreen *) {
            syncTopRefreshFromScreens();
        });
        connect(guiApp, &QGuiApplication::screenRemoved, this, [this](QScreen *) {
            syncTopRefreshFromScreens();
        });
    }

    setupThemeWatcher();
    setupVirtualKeyboardWatcher();
    reloadThemeFromKdeglobals(true);
    reloadKeyboardHapticsConfig(true);
    loadLaptopConfig();
    syncTopRefreshFromScreens();
    pollFastTelemetry();
    pollSlowStatus(true);
    updateTimer();
}

ControlBackend::~ControlBackend()
{
    m_virtualInput.releaseAll();
    releaseCaffeineInhibits();
}

void ControlBackend::setupThemeWatcher()
{
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    m_kdeglobalsPath = cfgDir + QStringLiteral("/kdeglobals");
    m_keyboardRcPath = cfgDir + QStringLiteral("/plasmakeyboardrc");
    m_bottomShellConfigPath = cfgDir + QStringLiteral("/thorch/bottom-shell.conf");

    m_themeReloadTimer.setSingleShot(true);
    m_themeReloadTimer.setInterval(60);
    connect(&m_themeReloadTimer, &QTimer::timeout, this, [this]() {
        reloadThemeFromKdeglobals();
        reloadKeyboardHapticsConfig();
    });

    if (QDir(cfgDir).exists()) {
        m_themeWatcher.addPath(cfgDir);
    }
    if (QFile::exists(m_kdeglobalsPath)) {
        m_themeWatcher.addPath(m_kdeglobalsPath);
    }
    if (QFile::exists(m_keyboardRcPath)) {
        m_themeWatcher.addPath(m_keyboardRcPath);
    }

    connect(&m_themeWatcher, &QFileSystemWatcher::fileChanged, this, [this]() {
        m_themeReloadTimer.start();
    });
    connect(&m_themeWatcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
        m_themeReloadTimer.start();
    });
}

void ControlBackend::reloadThemeFromKdeglobals(bool force)
{
    if (!m_kdeglobalsPath.isEmpty() && QFile::exists(m_kdeglobalsPath)
        && !m_themeWatcher.files().contains(m_kdeglobalsPath)) {
        m_themeWatcher.addPath(m_kdeglobalsPath);
    }

    const QFileInfo fi(m_kdeglobalsPath);
    const qint64 mtime = fi.exists() ? fi.lastModified().toMSecsSinceEpoch() : -1;
    const qint64 sz = fi.exists() ? fi.size() : -1;
    if (!force && mtime == m_kdeglobalsMtime && sz == m_kdeglobalsSize) {
        return;
    }
    m_kdeglobalsMtime = mtime;
    m_kdeglobalsSize = sz;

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
        defaultAccent = QColor(QStringLiteral("#4C82FB"));
    } else if (nextThemeId == QLatin1String("oled-black")) {
        nextCanvas = QColor(QStringLiteral("#000000"));
        nextCard = QColor(QStringLiteral("#111418"));
        nextElevated = QColor(QStringLiteral("#1A1F26"));
        nextBorder = QColor(QStringLiteral("#242B33"));
        nextPrimary = QColor(QStringLiteral("#F6FAFC"));
        nextMuted = QColor(QStringLiteral("#899499"));
        defaultAccent = QColor(QStringLiteral("#12B59A"));
    } else {
        nextCanvas = QColor(QStringLiteral("#13161B"));
        nextCard = QColor(QStringLiteral("#1B2028"));
        nextElevated = QColor(QStringLiteral("#242B35"));
        nextBorder = QColor(QStringLiteral("#2E3745"));
        nextPrimary = QColor(QStringLiteral("#F2F5F9"));
        nextMuted = QColor(QStringLiteral("#9AA4B2"));
        defaultAccent = QColor(QStringLiteral("#4C82FB"));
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
    if (m_vitalsActive || m_active) {
        m_timer.setInterval(1500);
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

void ControlBackend::setVitalsActive(bool active)
{
    if (m_vitalsActive == active) {
        return;
    }
    m_vitalsActive = active;
    if (m_vitalsActive) {
        pollFastTelemetry();
        if (m_wifiConnected && m_wifiSsid.isEmpty()) {
            pollSlowStatus(true);
        }
    }
    updateTimer();
}

void ControlBackend::setControlsActive(bool active)
{
    if (m_controlsActive == active) {
        return;
    }
    m_controlsActive = active;
    if (m_controlsActive) {
        pollFastTelemetry();
        pollSlowStatus(true);
    }
}

void ControlBackend::onTopRefreshRateChanged(qreal rate)
{
    const int nextHz = qRound(rate);
    if (nextHz > 0 && nextHz != m_topRefreshHz) {
        m_topRefreshHz = nextHz;
        Q_EMIT controlsChanged();
    }
}

void ControlBackend::syncTopRefreshFromScreens()
{
    const QList<QScreen *> screens = QGuiApplication::screens();
    for (QScreen *screen : screens) {
        if (screen && screen->name() == QLatin1String("DSI-2")) {
            onTopRefreshRateChanged(screen->refreshRate());
            connect(screen, &QScreen::refreshRateChanged, this, &ControlBackend::onTopRefreshRateChanged, Qt::UniqueConnection);
            return;
        }
    }
}

void ControlBackend::ensureTelemetryPathsCached()
{
    if (m_telemetryPathsCached) {
        return;
    }
    m_telemetryPathsCached = true;

    m_socThermalPaths.clear();
    QDir thermalDir(QStringLiteral("/sys/devices/virtual/thermal"));
    const QStringList zones = thermalDir.entryList({QStringLiteral("thermal_zone*")}, QDir::Dirs);
    for (const QString &zone : zones) {
        const QString type = readFirstLine(thermalDir.filePath(zone + QStringLiteral("/type")));
        if (type == QLatin1String("battery")
            || type.startsWith(QLatin1String("qcom-battmgr-"))
            || (type.startsWith(QLatin1String("pm")) && type.endsWith(QLatin1String("-thermal")))) {
            continue;
        }
        const QString tempPath = thermalDir.filePath(zone + QStringLiteral("/temp"));
        if (QFile::exists(tempPath)) {
            m_socThermalPaths.append(tempPath);
        }
    }

    m_fanPwmPath.clear();
    m_fanRpmPath.clear();
    QDir hwmonDir(QStringLiteral("/sys/class/hwmon"));
    const QStringList entries = hwmonDir.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &entry : entries) {
        const QString pwmPath = hwmonDir.filePath(entry + QStringLiteral("/pwm1"));
        if (!QFile::exists(pwmPath)) {
            continue;
        }
        const QString name = readFirstLine(hwmonDir.filePath(entry + QStringLiteral("/name")));
        if (name.contains(QLatin1String("fan")) || m_fanPwmPath.isEmpty()) {
            m_fanPwmPath = pwmPath;
            m_fanRpmPath = hwmonDir.filePath(entry + QStringLiteral("/fan1_input"));
            if (name.contains(QLatin1String("fan"))) {
                break;
            }
        }
    }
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
    pollSlowStatus(true);
    reloadThemeFromKdeglobals(false);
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
        scheduleDelayedRefresh(300);
    }
}

void ControlBackend::runCommandAndRefresh(const QString &program, const QStringList &args)
{
    auto *proc = new QProcess(this);
    proc->setProcessEnvironment(cleanChildEnvironment());
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        scheduleDelayedRefresh(150);
    });
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        proc->deleteLater();
        refreshNow();
    });
    proc->start(program, args);
}

void ControlBackend::runChainedCommands(const QString &prog1, const QStringList &args1,
                                        const QString &prog2, const QStringList &args2)
{
    auto *first = new QProcess(this);
    first->setProcessEnvironment(cleanChildEnvironment());
    auto runSecond = [this, prog2, args2]() {
        runCommandAndRefresh(prog2, args2);
    };
    connect(first, &QProcess::errorOccurred, this, [first, runSecond](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        first->deleteLater();
        runSecond();
    });
    connect(first, &QProcess::finished, this, [first, runSecond](int, QProcess::ExitStatus) {
        first->deleteLater();
        runSecond();
    });
    first->start(prog1, args1);
}

void ControlBackend::launchRouted(const QString &program, const QStringList &args, bool onBottom)
{
    auto *routeProc = new QProcess(this);
    routeProc->setProcessEnvironment(cleanChildEnvironment());
    const QString routeCmd = onBottom ? QStringLiteral("watch-next-bottom") : QStringLiteral("watch-next-top");

    auto launchTarget = [program, args]() {
        startCleanDetached(program, args);
    };
    connect(routeProc, &QProcess::errorOccurred, this, [routeProc, launchTarget](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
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
    ensureTelemetryPathsCached();
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const bool fullVitals = m_vitalsActive;
    bool statusBarChanged = false;

    const QString nextClock = QTime::currentTime().toString(QStringLiteral("HH:mm"));
    if (nextClock != m_clockText) {
        m_clockText = nextClock;
        statusBarChanged = true;
    }

    // SoC max temperature (using cached thermal zone paths — zero directory scans)
    {
        int maxTempMc = 0;
        for (const QString &tempPath : std::as_const(m_socThermalPaths)) {
            const int mc = readIntFile(tempPath, 0);
            if (mc > maxTempMc && mc < 150000) {
                maxTempMc = mc;
            }
        }
        const int nextTemp = static_cast<int>(std::lround(maxTempMc / 1000.0));
        if (nextTemp != m_tempCelsius) {
            m_tempCelsius = nextTemp;
            statusBarChanged = true;
        }
    }

    // RAM (& ZRAM/Swap when Vitals is open) from /proc/meminfo
    // Note: /proc files report size=0 so QFile::atEnd() is true before reading; readAll() + scan!
    {
        QFile meminfo(QStringLiteral("/proc/meminfo"));
        if (meminfo.open(QIODevice::ReadOnly | QIODevice::Text)) {
            quint64 totalKb = 0;
            quint64 availKb = 0;
            quint64 swapTotalKb = 0;
            quint64 swapFreeKb = 0;
            bool gotTotal = false;
            bool gotAvail = false;
            const QByteArray rawAll = meminfo.readAll();
            int pos = 0;
            while (pos < rawAll.size()) {
                int nl = rawAll.indexOf('\n', pos);
                if (nl < 0) {
                    nl = rawAll.size();
                }
                const QByteArrayView line(rawAll.constData() + pos, nl - pos);
                pos = nl + 1;
                if (line.startsWith("MemTotal:")) {
                    totalKb = QString::fromLatin1(line).split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                    gotTotal = true;
                } else if (line.startsWith("MemAvailable:")) {
                    availKb = QString::fromLatin1(line).split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                    gotAvail = true;
                } else if (fullVitals && line.startsWith("SwapTotal:")) {
                    swapTotalKb = QString::fromLatin1(line).split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                } else if (fullVitals && line.startsWith("SwapFree:")) {
                    swapFreeKb = QString::fromLatin1(line).split(QLatin1Char(' '), Qt::SkipEmptyParts).value(1).toULongLong();
                }
                if (!fullVitals && gotTotal && gotAvail) {
                    break;
                }
            }
            if (totalKb > 0) {
                const double nextTotal = totalKb / (1024.0 * 1024.0);
                const double nextUsed = (totalKb > availKb ? (totalKb - availKb) : 0) / (1024.0 * 1024.0);
                if (std::abs(nextUsed - m_ramUsedGb) >= 0.05 || std::abs(nextTotal - m_ramTotalGb) >= 0.05) {
                    m_ramTotalGb = nextTotal;
                    m_ramUsedGb = nextUsed;
                    statusBarChanged = true;
                }
            }
            if (fullVitals) {
                m_swapTotalGb = swapTotalKb / (1024.0 * 1024.0);
                m_swapUsedGb = (swapTotalKb > swapFreeKb ? (swapTotalKb - swapFreeKb) : 0) / (1024.0 * 1024.0);
            }
        }
    }

    // Battery: full 7-file power/ETA telemetry ONLY on Vitals; minimal capacity+status every 15s during gaming/idle
    if (fullVitals || m_lastBatteryPollMs == 0 || (nowMs - m_lastBatteryPollMs) >= 15000) {
        m_lastBatteryPollMs = nowMs;
        const QString batDir = QStringLiteral("/sys/class/power_supply/battery");
        const int nextPct = qBound(0, readIntFile(batDir + QStringLiteral("/capacity"), m_batteryPercent), 100);
        const QString status = readFirstLine(batDir + QStringLiteral("/status"));
        const bool nextCharging = (status == QLatin1String("Charging") || status == QLatin1String("Full"));
        if (nextPct != m_batteryPercent || nextCharging != m_batteryCharging) {
            m_batteryPercent = nextPct;
            m_batteryCharging = nextCharging;
            statusBarChanged = true;
        }
        if (fullVitals) {
            const double voltageUv = static_cast<double>(readIntFile(batDir + QStringLiteral("/voltage_now"), 0));
            const double currentUa = static_cast<double>(readIntFile(batDir + QStringLiteral("/current_now"), 0));
            const int batTempTenths = readIntFile(batDir + QStringLiteral("/temp"), 0);
            const double chargeNowUah = static_cast<double>(readIntFile(batDir + QStringLiteral("/charge_now"), 0));
            const double chargeFullUah = static_cast<double>(readIntFile(batDir + QStringLiteral("/charge_full"), 0));

            m_batteryVoltageV = voltageUv > 0.0 ? (voltageUv / 1e6) : 0.0;
            m_batteryTempCelsius = batTempTenths > 0 ? (batTempTenths / 10.0) : 0.0;
            m_powerWatts = (voltageUv * currentUa) / 1e12;

            if (std::abs(currentUa) > 1000.0) {
                if (m_smoothedCurrentUa == 0.0 || (m_smoothedCurrentUa * currentUa) < 0.0) {
                    m_smoothedCurrentUa = currentUa;
                } else {
                    m_smoothedCurrentUa = 0.72 * m_smoothedCurrentUa + 0.28 * currentUa;
                }
            }

            if (status == QLatin1String("Full") || (m_batteryCharging && m_batteryPercent >= 100)) {
                m_batteryEtaText = QStringLiteral("Full");
            } else if (m_batteryCharging && m_smoothedCurrentUa > 80000.0 && chargeFullUah > chargeNowUah) {
                const double sec = ((chargeFullUah - chargeNowUah) / m_smoothedCurrentUa) * 3600.0;
                m_batteryEtaText = formatDurationHm(sec) + QStringLiteral(" to full");
            } else if (!m_batteryCharging && m_smoothedCurrentUa < -80000.0 && chargeNowUah > 0.0) {
                const double sec = (chargeNowUah / std::abs(m_smoothedCurrentUa)) * 3600.0;
                m_batteryEtaText = formatDurationHm(sec) + QStringLiteral(" left");
            } else {
                m_batteryEtaText.clear();
            }
        }
    }

    // Fan PWM (cached path; only read when Deck/System/Vitals/Overlay is visible)
    if ((fullVitals || m_controlsActive || m_active) && !m_fanPwmPath.isEmpty()) {
        const int pwm = readIntFile(m_fanPwmPath, 0);
        const int nextFanPct = qBound(0, static_cast<int>(std::lround((pwm * 100.0) / 255.0)), 100);
        if (nextFanPct != m_fanPercent) {
            m_fanPercent = nextFanPct;
            statusBarChanged = true;
        }
        if (fullVitals) {
            m_fanRpm = readIntFile(m_fanRpmPath, 0);
        }
    }

    // Rich Vitals-only telemetry (CPU clusters, /proc/stat, GPU, storage, uptime, net/getifaddrs, sparkline histories)
    if (fullVitals) {
        const int p0Khz = readIntFile(QStringLiteral("/sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq"), 0);
        int p3Khz = readIntFile(QStringLiteral("/sys/devices/system/cpu/cpufreq/policy3/scaling_cur_freq"), 0);
        if (p3Khz <= 0) {
            p3Khz = readIntFile(QStringLiteral("/sys/devices/system/cpu/cpufreq/policy4/scaling_cur_freq"), 0);
        }
        const int p7Khz = readIntFile(QStringLiteral("/sys/devices/system/cpu/cpufreq/policy7/scaling_cur_freq"), 0);
        const int peakKhz = std::max({p0Khz, p3Khz, p7Khz});
        m_cpuSilverGhz = p0Khz > 0 ? (p0Khz / 1000000.0) : 0.0;
        m_cpuGoldGhz = p3Khz > 0 ? (p3Khz / 1000000.0) : 0.0;
        m_cpuPrimeGhz = p7Khz > 0 ? (p7Khz / 1000000.0) : 0.0;
        m_cpuFreqGhz = peakKhz > 0 ? (peakKhz / 1000000.0) : 0.0;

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
                        const quint64 dBusy = (dTotal > dIdle) ? (dTotal - dIdle) : 0;
                        m_cpuUtilRatio = qBound(0.0, static_cast<double>(dBusy) / static_cast<double>(dTotal), 1.0);
                    }
                    m_prevCpuTotal = total;
                    m_prevCpuIdle = idle;
                }
            }
        }

        {
            const QString gpuDir = QStringLiteral("/sys/class/devfreq/3d00000.gpu");
            const quint64 curHz = readUint64File(gpuDir + QStringLiteral("/cur_freq"), 0);
            const quint64 maxHz = readUint64File(gpuDir + QStringLiteral("/max_freq"), 680000000ULL);
            m_gpuFreqMhz = static_cast<int>(std::lround(curHz / 1000000.0));
            m_gpuMaxMhz = qMax(100, static_cast<int>(std::lround(maxHz / 1000000.0)));
            const QString gov = readFirstLine(gpuDir + QStringLiteral("/governor"));
            if (!gov.isEmpty()) {
                m_gpuGovernor = gov;
            }
        }

        if (m_lastStoragePollMs == 0 || (nowMs - m_lastStoragePollMs) >= 30000) {
            m_lastStoragePollMs = nowMs;
            const QStorageInfo rootFs = QStorageInfo::root();
            if (rootFs.isValid() && rootFs.bytesTotal() > 0) {
                const double gb = 1024.0 * 1024.0 * 1024.0;
                m_storageTotalGb = static_cast<double>(rootFs.bytesTotal()) / gb;
                m_storageUsedGb = static_cast<double>(rootFs.bytesTotal() - rootFs.bytesAvailable()) / gb;
            }
        }

        {
            const QString upLine = readFirstLine(QStringLiteral("/proc/uptime"));
            if (!upLine.isEmpty()) {
                bool ok = false;
                const double upSec = upLine.split(QLatin1Char(' '), Qt::SkipEmptyParts).value(0).toDouble(&ok);
                if (ok && upSec >= 0.0) {
                    m_uptimeText = formatDurationHm(upSec);
                }
            }
        }

        {
            QFile netDev(QStringLiteral("/proc/net/dev"));
            if (netDev.open(QIODevice::ReadOnly | QIODevice::Text)) {
                quint64 rxBytes = 0;
                quint64 txBytes = 0;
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
                        rxBytes += nums[0].toULongLong();
                        txBytes += nums[8].toULongLong();
                    }
                }
                const quint64 totalBytes = rxBytes + txBytes;
                if (m_prevNetMs > 0 && nowMs > m_prevNetMs && totalBytes >= m_prevNetBytes) {
                    const double sec = (nowMs - m_prevNetMs) / 1000.0;
                    m_netRateText = formatNetRate((totalBytes - m_prevNetBytes) / sec);
                    m_netDownRateText = formatNetRate((rxBytes >= m_prevNetRxBytes ? (rxBytes - m_prevNetRxBytes) : 0) / sec);
                    m_netUpRateText = formatNetRate((txBytes >= m_prevNetTxBytes ? (txBytes - m_prevNetTxBytes) : 0) / sec);
                }
                m_prevNetBytes = totalBytes;
                m_prevNetRxBytes = rxBytes;
                m_prevNetTxBytes = txBytes;
                m_prevNetMs = nowMs;
            }
            queryPrimaryIpv4(m_netIfaceName, m_netIpAddress);
        }

        pushHistorySample(m_cpuHistory, m_cpuUtilRatio);
        pushHistorySample(m_gpuHistory, m_gpuMaxMhz > 0 ? (static_cast<double>(m_gpuFreqMhz) / static_cast<double>(m_gpuMaxMhz)) : 0.0);
        pushHistorySample(m_powerHistory, std::abs(m_powerWatts) / 14.0);
        pushHistorySample(m_tempHistory, static_cast<double>(m_tempCelsius) / 95.0);
    }

    // Controller mouse state & backlight live values (only when Deck/System/Overlay is active)
    if (m_controlsActive || m_active) {
        const QString rawMouse = readFirstLine(QStringLiteral("/run/thorch/controller-mouse.state"));
        const bool mouseNext = (rawMouse != QLatin1String("off") && rawMouse != QLatin1String("0"));
        const int topNext = (nowMs - m_topBrightUserMs < kUserEditHoldMs)
            ? m_topBrightnessPercent
            : readBacklightPercent(QStringLiteral("/sys/class/backlight/ae96000.dsi.0"), m_topBacklightMax);
        const int botNext = (nowMs - m_botBrightUserMs < kUserEditHoldMs)
            ? m_bottomBrightnessPercent
            : readBacklightPercent(QStringLiteral("/sys/class/backlight/ae94000.dsi.0"), m_botBacklightMax);
        if (mouseNext != m_controllerMouseEnabled
            || topNext != m_topBrightnessPercent
            || botNext != m_bottomBrightnessPercent) {
            m_controllerMouseEnabled = mouseNext;
            m_topBrightnessPercent = topNext;
            m_bottomBrightnessPercent = botNext;
            Q_EMIT controlsChanged();
        }
    }

    if (fullVitals || statusBarChanged) {
        Q_EMIT telemetryChanged();
    }
}

void ControlBackend::pollSlowStatus(bool includeExternalQueries)
{
    reloadThemeFromKdeglobals(false);
    reloadKeyboardHapticsConfig(false);
    bool changed = false;
    bool hapticsDidChange = false;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const bool holdClickHaptics = (nowMs - m_clickHapticsUserMs < kUserEditHoldMs);
    const bool holdHwConfig = (nowMs - m_hwConfigUserMs < kUserEditHoldMs);

    // Parse /etc/thorch/hardware.conf only when its mtime/size actually changed
    if (!holdHwConfig) {
        const QString hwPath = hardwareConfigPath();
        const QFileInfo hwInfo(hwPath);
        const qint64 hwMtime = hwInfo.exists() ? hwInfo.lastModified().toMSecsSinceEpoch() : -1;
        const qint64 hwSize = hwInfo.exists() ? hwInfo.size() : -1;
        if (hwMtime != m_hwConfMtime || hwSize != m_hwConfSize) {
            m_hwConfMtime = hwMtime;
            m_hwConfSize = hwSize;
            QFile hwConf(hwPath);
            if (hwConf.open(QIODevice::ReadOnly | QIODevice::Text)) {
                QColor nextGradient = m_rgbGradient;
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
                    } else if (k == QLatin1String("THORCH_CPU_UNDERCLOCK") && m_cpuUnderclock != v) {
                        m_cpuUnderclock = v;
                        changed = true;
                    } else if (k == QLatin1String("THORCH_CPU_BOOST")) {
                        const bool boost = parseBoolToken(v, true);
                        if (m_cpuBoostEnabled != boost) {
                            m_cpuBoostEnabled = boost;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_CPU_GOVERNOR") && m_cpuGovernor != v) {
                        m_cpuGovernor = v;
                        changed = true;
                    } else if (k == QLatin1String("THORCH_FAN_PROFILE") && m_fanProfile != v) {
                        m_fanProfile = v;
                        changed = true;
                    } else if (k == QLatin1String("THORCH_FAN_SENSOR_MODE") && m_fanSensorMode != v) {
                        m_fanSensorMode = v;
                        changed = true;
                    } else if (k == QLatin1String("THORCH_RGB_MODE") && m_rgbMode != v) {
                        m_rgbMode = v;
                        changed = true;
                    } else if (k == QLatin1String("THORCH_RGB_BRIGHTNESS")) {
                        const int b = qBound(0, v.toInt(), 255);
                        if (m_rgbBrightness != b) {
                            m_rgbBrightness = b;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_RGB_STATIC_R")) {
                        const int r = qBound(0, v.toInt(), 255);
                        if (m_rgbStaticR != r) {
                            m_rgbStaticR = r;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_RGB_STATIC_G")) {
                        const int g = qBound(0, v.toInt(), 255);
                        if (m_rgbStaticG != g) {
                            m_rgbStaticG = g;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_RGB_STATIC_B")) {
                        const int b = qBound(0, v.toInt(), 255);
                        if (m_rgbStaticB != b) {
                            m_rgbStaticB = b;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_RGB_GRADIENT_R2")) {
                        nextGradient.setRed(qBound(0, v.toInt(), 255));
                    } else if (k == QLatin1String("THORCH_RGB_GRADIENT_G2")) {
                        nextGradient.setGreen(qBound(0, v.toInt(), 255));
                    } else if (k == QLatin1String("THORCH_RGB_GRADIENT_B2")) {
                        nextGradient.setBlue(qBound(0, v.toInt(), 255));
                    } else if (k == QLatin1String("THORCH_RGB_EFFECT")) {
                        const QString effect = normalizeRgbEffect(v);
                        if (m_rgbEffect != effect) {
                            m_rgbEffect = effect;
                            changed = true;
                        }
                    } else if (k == QLatin1String("THORCH_RGB_EFFECT_SPEED")) {
                        const int speed = qBound(1, v.toInt(), 10);
                        if (m_rgbEffectSpeed != speed) {
                            m_rgbEffectSpeed = speed;
                            changed = true;
                        }
                    } else if (!holdClickHaptics && k == QLatin1String("THORCH_HAPTICS_CLICKS")) {
                        const bool enabled = parseBoolToken(v, true);
                        if (m_clickHapticsEnabled != enabled) {
                            m_clickHapticsEnabled = enabled;
                            hapticsDidChange = true;
                        }
                    } else if (!holdClickHaptics && k == QLatin1String("THORCH_HAPTICS_STRENGTH")) {
                        const QString strength = normalizeHapticStrength(v);
                        if (m_clickHapticsStrength != strength) {
                            m_clickHapticsStrength = strength;
                            hapticsDidChange = true;
                        }
                    }
                }
                const QString nextRgbHex = QColor(m_rgbStaticR, m_rgbStaticG, m_rgbStaticB).name().toUpper();
                if (m_rgbStaticHex != nextRgbHex) {
                    m_rgbStaticHex = nextRgbHex;
                    changed = true;
                }
                if (m_rgbGradient != nextGradient) {
                    m_rgbGradient = nextGradient;
                    changed = true;
                }
            }
        }
        // Check scx_lavd scheduler state without spawning systemctl
        const bool lavdNext = QFileInfo::exists(QStringLiteral("/etc/systemd/system/multi-user.target.wants/thorch-lavd.service"));
        if (m_lavdEnabled != lavdNext) {
            m_lavdEnabled = lavdNext;
            changed = true;
        }
    }
    if (hapticsDidChange) {
        Q_EMIT hapticsChanged();
    }

    // Keyboard output screen state
    const bool kbdTopNext = readKeyboardOnTopState();
    if (m_keyboardOnTop != kbdTopNext) {
        m_keyboardOnTop = kbdTopNext;
        changed = true;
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
        if (seenBt) {
            m_rfkillBtUnblocked = btOn;
            const bool effectiveBt = btOn && (!m_bluezQueryKnown || m_bluezPowered);
            if (m_bluetoothEnabled != effectiveBt) {
                m_bluetoothEnabled = effectiveBt;
                changed = true;
            }
        } else {
            m_rfkillBtUnblocked = true;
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

    // Never spawn external subprocesses or wake KWin/BlueZ/PipeWire/NM while idle/gaming!
    if (!includeExternalQueries) {
        return;
    }

    // Async BlueZ adapter Powered query over system D-Bus (with in-flight guard)
    if (!m_bluezQueryInFlight) {
        m_bluezQueryInFlight = true;
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.bluez"),
            QStringLiteral("/org/bluez/hci0"),
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("Get"));
        msg << QStringLiteral("org.bluez.Adapter1") << QStringLiteral("Powered");
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
            m_bluezQueryInFlight = false;
            watcher->deleteLater();
            const QDBusReply<QDBusVariant> reply(watcher->reply());
            if (!reply.isValid()) {
                return;
            }
            m_bluezQueryKnown = true;
            m_bluezPowered = reply.value().variant().toBool();
            const bool effectiveBt = m_rfkillBtUnblocked && m_bluezPowered;
            if (m_bluetoothEnabled != effectiveBt) {
                m_bluetoothEnabled = effectiveBt;
                Q_EMIT controlsChanged();
            }
        });
    }

    // Async KWin Night Light status over session D-Bus (with in-flight guard)
    if (!m_nightLightQueryInFlight) {
        m_nightLightQueryInFlight = true;
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.KWin"),
            QStringLiteral("/org/kde/KWin/NightLight"),
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("Get"));
        msg << QStringLiteral("org.kde.KWin.NightLight") << QStringLiteral("running");
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
            m_nightLightQueryInFlight = false;
            watcher->deleteLater();
            const QDBusReply<QDBusVariant> reply(watcher->reply());
            if (!reply.isValid()) {
                return;
            }
            const bool running = reply.value().variant().toBool();
            if (m_nightLightEnabled != running) {
                m_nightLightEnabled = running;
                Q_EMIT controlsChanged();
            }
        });
    }

    // Async active Wi-Fi SSID lookup (only when connected and SSID not yet cached)
    if (m_wifiConnected && m_wifiSsid.isEmpty() && !m_ssidQueryInFlight) {
        m_ssidQueryInFlight = true;
        auto *proc = new QProcess(this);
        proc->setProcessEnvironment(cleanChildEnvironment());
        connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
            if (error != QProcess::FailedToStart) {
                return;
            }
            m_ssidQueryInFlight = false;
            proc->deleteLater();
        });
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

    // Async audio query (only when Deck/Overlay is actively viewed or refreshed)
    if (!m_audioQueryInFlight) {
        m_audioQueryInFlight = true;
        auto *proc = new QProcess(this);
        proc->setProcessEnvironment(cleanChildEnvironment());
        connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
            if (error != QProcess::FailedToStart) {
                return;
            }
            m_audioQueryInFlight = false;
            proc->deleteLater();
        });
        connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus exitStatus) {
            m_audioQueryInFlight = false;
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            proc->deleteLater();
            if (exitStatus != QProcess::NormalExit) {
                return;
            }
            const QStringList sections = out.split(QStringLiteral("---SEP---"));
            bool audioChanged = false;
            const qint64 audioNowMs = QDateTime::currentMSecsSinceEpoch();
            const bool holdVol = (audioNowMs - m_volumeUserMs < kUserEditHoldMs);

            if (!holdVol && sections.size() >= 1) {
                static const QRegularExpression re(QStringLiteral("(\\d+)%"));
                const auto m = re.match(sections[0]);
                if (m.hasMatch()) {
                    const int vol = qBound(0, m.captured(1).toInt(), 100);
                    if (m_volumePercent != vol) {
                        m_volumePercent = vol;
                        audioChanged = true;
                    }
                }
            }
            if (!holdVol && sections.size() >= 2 && sections[1].contains(QLatin1String("Mute:"))) {
                const bool muted = sections[1].contains(QLatin1String("yes"), Qt::CaseInsensitive);
                if (m_volumeMuted != muted) {
                    m_volumeMuted = muted;
                    audioChanged = true;
                }
            }
            if (sections.size() >= 3 && sections[2].contains(QLatin1String("Mute:"))) {
                const bool micM = sections[2].contains(QLatin1String("yes"), Qt::CaseInsensitive);
                if (m_micMuted != micM) {
                    m_micMuted = micM;
                    audioChanged = true;
                }
            }
            if (audioChanged) {
                Q_EMIT controlsChanged();
            }
        });
        proc->start(QStringLiteral("/bin/sh"),
                    {QStringLiteral("-c"),
                     QStringLiteral("LC_ALL=C pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null; printf '\\n---SEP---\\n'; LC_ALL=C pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null; printf '\\n---SEP---\\n'; LC_ALL=C pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null")});
    }

    // One-shot mode ID discovery (live Hz comes from QScreen::refreshRateChanged — zero periodic kscreen-doctor!)
    if (!m_displayModesFetched) {
        refreshDisplayModesOnce();
    }
}

void ControlBackend::refreshDisplayModesOnce()
{
    if (m_displayQueryInFlight) {
        return;
    }
    m_displayQueryInFlight = true;
    auto *proc = new QProcess(this);
    proc->setProcessEnvironment(cleanChildEnvironment());
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        m_displayQueryInFlight = false;
        proc->deleteLater();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        m_displayQueryInFlight = false;
        QString out = QString::fromUtf8(proc->readAllStandardOutput());
        proc->deleteLater();
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            return;
        }
        m_displayModesFetched = true;
        static const QRegularExpression ansiRe(QStringLiteral("\x1b\\[[0-9;]*m"));
        out.remove(ansiRe);

        bool inTop = false;
        QString topId;
        QString mode120;
        QString mode60;
        int activeHz = m_topRefreshHz;
        static const QRegularExpression outRe(QStringLiteral("^Output:\\s+(\\S+)\\s+(\\S+)"));
        static const QRegularExpression modeRe(QStringLiteral("(\\d+):(\\d+)x(\\d+)@(\\d+(?:\\.\\d+)?)(\\*?)"));

        const QStringList lines = out.split(QLatin1Char('\n'));
        for (const QString &rawLine : lines) {
            const QString line = rawLine.trimmed();
            const auto om = outRe.match(line);
            if (om.hasMatch()) {
                inTop = (om.captured(2) == QLatin1String("DSI-2"));
                if (inTop) {
                    topId = om.captured(1);
                }
                continue;
            }
            if (!inTop || !line.startsWith(QLatin1String("Modes:"))) {
                continue;
            }
            auto it = modeRe.globalMatch(line);
            while (it.hasNext()) {
                const auto mm = it.next();
                const QString id = mm.captured(1);
                const int hz = qRound(mm.captured(4).toDouble());
                const bool isCur = !mm.captured(5).isEmpty();
                if (hz >= 100 && mode120.isEmpty()) {
                    mode120 = id;
                } else if (hz >= 55 && hz <= 65 && mode60.isEmpty()) {
                    mode60 = id;
                }
                if (isCur && hz > 0) {
                    activeHz = hz;
                }
            }
        }
        if (!topId.isEmpty()) {
            m_topOutputId = topId;
        }
        if (!mode120.isEmpty()) {
            m_topMode120 = mode120;
        }
        if (!mode60.isEmpty()) {
            m_topMode60 = mode60;
        }
        if (activeHz != m_topRefreshHz) {
            m_topRefreshHz = activeHz;
            Q_EMIT controlsChanged();
        }
    });
    proc->start(QStringLiteral("kscreen-doctor"), {QStringLiteral("-o")});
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
                || lowId.contains(QLatin1String("plasma.keyboard"))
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
            bool inTerminal = false;
            QString name;
            QString exec;
            QString tryExec;
            QString onlyShowIn;
            QString notShowIn;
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
                } else if (k == QLatin1String("Terminal")) {
                    inTerminal = (v.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
                } else if (k == QLatin1String("Name") && name.isEmpty()) {
                    name = v;
                } else if (k == QLatin1String("Exec")) {
                    exec = v;
                } else if (k == QLatin1String("TryExec")) {
                    tryExec = v;
                } else if (k == QLatin1String("OnlyShowIn")) {
                    onlyShowIn = v;
                } else if (k == QLatin1String("NotShowIn")) {
                    notShowIn = v;
                } else if (k == QLatin1String("Icon")) {
                    icon = v;
                } else if (k == QLatin1String("Categories")) {
                    categories = v;
                }
            }
            // Insert id into seenIds BEFORE checking Hidden/NoDisplay so user-local
            // overrides with Hidden=true properly mask system .desktop entries.
            seenIds.insert(id);
            if (!isApp || noDisplay || hidden || name.isEmpty() || exec.isEmpty()) {
                continue;
            }
            if (!notShowIn.isEmpty() && desktopEnvListContainsKde(notShowIn)) {
                continue;
            }
            if (!onlyShowIn.isEmpty() && !desktopEnvListContainsKde(onlyShowIn)) {
                continue;
            }
            if (!executableExists(tryExec)) {
                continue;
            }
            if (inTerminal) {
                exec = QStringLiteral("/usr/bin/konsole -e ") + exec;
            }
            AppEntry e;
            e.id = id;
            e.name = name;
            e.exec = exec;
            const QString iconKey = (m_isLightTheme ? QStringLiteral("L:") : QStringLiteral("D:")) + icon;
            auto cachedIcon = m_iconUrlCache.constFind(iconKey);
            if (cachedIcon != m_iconUrlCache.constEnd()) {
                e.iconUrl = cachedIcon.value();
            } else {
                e.iconUrl = resolveIconUrl(icon, m_isLightTheme);
                m_iconUrlCache.insert(iconKey, e.iconUrl);
            }
            e.category = classifyCategory(categories);
            e.rank = pinnedRankForId(id, pinnedIds);
            entries.append(e);
        }
    }

    m_appsLoaded = true;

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
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("profile"), profile});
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
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("fan-profile"), profile});
}

void ControlBackend::toggleWifi()
{
    const bool next = !m_wifiEnabled;
    m_wifiEnabled = next;
    if (!next) {
        m_wifiConnected = false;
        m_wifiSsid.clear();
    }
    Q_EMIT controlsChanged();
    if (next) {
        runChainedCommands(QStringLiteral("rfkill"), {QStringLiteral("unblock"), QStringLiteral("wifi")},
                           QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi"), QStringLiteral("on")});
    } else {
        runChainedCommands(QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi"), QStringLiteral("off")},
                           QStringLiteral("rfkill"), {QStringLiteral("block"), QStringLiteral("wifi")});
    }
}

void ControlBackend::toggleBluetooth()
{
    const bool next = !m_bluetoothEnabled;
    m_bluetoothEnabled = next;
    Q_EMIT controlsChanged();
    if (next) {
        runChainedCommands(QStringLiteral("rfkill"), {QStringLiteral("unblock"), QStringLiteral("bluetooth")},
                           QStringLiteral("bluetoothctl"), {QStringLiteral("power"), QStringLiteral("on")});
    } else {
        runChainedCommands(QStringLiteral("bluetoothctl"), {QStringLiteral("power"), QStringLiteral("off")},
                           QStringLiteral("rfkill"), {QStringLiteral("block"), QStringLiteral("bluetooth")});
    }
}

void ControlBackend::toggleRgb()
{
    const QString next = (m_rgbMode == QLatin1String("off")) ? QStringLiteral("battery") : QStringLiteral("off");
    m_rgbMode = next;
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-quicksetting-toggle"), QStringLiteral("rgb"), QStringLiteral("toggle")});
}

void ControlBackend::toggleLavd()
{
    const bool next = !m_lavdEnabled;
    m_lavdEnabled = next;
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("scheduler"), next ? QStringLiteral("lavd") : QStringLiteral("regular")});
}

void ControlBackend::toggleControllerMouse()
{
    m_controllerMouseEnabled = !m_controllerMouseEnabled;
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("/usr/bin/thorch-mousectl"), {QStringLiteral("toggle")});
}

void ControlBackend::releaseCaffeineInhibits()
{
    auto bus = QDBusConnection::sessionBus();
    if (m_screensaverCookie != 0) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("UnInhibit"));
        msg << m_screensaverCookie;
        bus.asyncCall(msg);
        m_screensaverCookie = 0;
    }
    if (m_powerPolicyCookie != 0) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
            QStringLiteral("/org/kde/Solid/PowerManagement/PolicyAgent"),
            QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
            QStringLiteral("ReleaseInhibition"));
        msg << m_powerPolicyCookie;
        bus.asyncCall(msg);
        m_powerPolicyCookie = 0;
    }
}

void ControlBackend::toggleCaffeine()
{
    ++m_caffeineGeneration;
    if (m_caffeineEnabled) {
        m_caffeineEnabled = false;
        releaseCaffeineInhibits();
        Q_EMIT controlsChanged();
        return;
    }

    releaseCaffeineInhibits();
    m_caffeineEnabled = true;
    const quint32 gen = m_caffeineGeneration;
    Q_EMIT controlsChanged();

    auto bus = QDBusConnection::sessionBus();
    {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("Inhibit"));
        msg << QStringLiteral("Thorch Control Center") << QStringLiteral("Caffeine keep-awake active");
        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, gen]() {
            watcher->deleteLater();
            const QDBusReply<quint32> reply(watcher->reply());
            if (!reply.isValid()) {
                return;
            }
            if (m_caffeineEnabled && m_caffeineGeneration == gen) {
                m_screensaverCookie = reply.value();
            } else {
                QDBusMessage un = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("/ScreenSaver"),
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("UnInhibit"));
                un << reply.value();
                QDBusConnection::sessionBus().asyncCall(un);
            }
        });
    }
    {
        // Policy flags: 1 = InterruptSession (suspend) | 4 = ChangeScreenSettings (dim/DPMS)
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
            QStringLiteral("/org/kde/Solid/PowerManagement/PolicyAgent"),
            QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
            QStringLiteral("AddInhibition"));
        msg << static_cast<quint32>(1 | 4)
            << QStringLiteral("Thorch Control Center")
            << QStringLiteral("Caffeine keep-awake active");
        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, gen]() {
            watcher->deleteLater();
            const QDBusReply<quint32> reply(watcher->reply());
            if (!reply.isValid()) {
                return;
            }
            if (m_caffeineEnabled && m_caffeineGeneration == gen) {
                m_powerPolicyCookie = reply.value();
            } else {
                QDBusMessage un = QDBusMessage::createMethodCall(
                    QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
                    QStringLiteral("/org/kde/Solid/PowerManagement/PolicyAgent"),
                    QStringLiteral("org.kde.Solid.PowerManagement.PolicyAgent"),
                    QStringLiteral("ReleaseInhibition"));
                un << reply.value();
                QDBusConnection::sessionBus().asyncCall(un);
            }
        });
    }
}

void ControlBackend::toggleTopRefreshRate()
{
    const bool want60 = (m_topRefreshHz >= 100);
    const int targetHz = want60 ? 60 : 120;
    const QString outSel = m_topOutputId.isEmpty() ? QStringLiteral("DSI-2") : m_topOutputId;
    const QString modeSel = want60
        ? (m_topMode60.isEmpty() ? QStringLiteral("1080x1920@60") : m_topMode60)
        : (m_topMode120.isEmpty() ? QStringLiteral("1080x1920@120") : m_topMode120);

    m_topRefreshHz = targetHz;
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("kscreen-doctor"),
                         {QStringLiteral("output.%1.mode.%2").arg(outSel, modeSel)});
}

void ControlBackend::toggleKeyboardScreen()
{
    const QString next = (m_oskPanelOutput == QLatin1String("DSI-2"))
        ? QStringLiteral("DSI-1")
        : QStringLiteral("DSI-2");
    setOskPanelOutput(next);
}

void ControlBackend::toggleMicMute()
{
    m_micMuted = !m_micMuted;
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pactl"),
                         {QStringLiteral("set-source-mute"), QStringLiteral("@DEFAULT_SOURCE@"), QStringLiteral("toggle")});
}

void ControlBackend::toggleNightLight()
{
    const bool next = !m_nightLightEnabled;
    m_nightLightEnabled = next;
    Q_EMIT controlsChanged();

    const QString cmd = next
        ? QStringLiteral("kwriteconfig6 --file kwinrc --group NightColor --key Mode Constant && kwriteconfig6 --file kwinrc --group NightColor --key NightTemperature 3800 && kwriteconfig6 --notify --file kwinrc --group NightColor --key Active true")
        : QStringLiteral("kwriteconfig6 --notify --file kwinrc --group NightColor --key Active false");
    runCommandAndRefresh(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), cmd});
}

void ControlBackend::toggleAirplaneMode()
{
    const bool enableAirplane = !airplaneMode();
    if (enableAirplane) {
        m_preAirplaneWifi = m_wifiEnabled;
        m_preAirplaneBt = m_bluetoothEnabled;
        m_wifiEnabled = false;
        m_wifiConnected = false;
        m_wifiSsid.clear();
        m_bluetoothEnabled = false;
        Q_EMIT controlsChanged();
        runCommandAndRefresh(QStringLiteral("/bin/sh"),
                             {QStringLiteral("-c"),
                              QStringLiteral("nmcli radio wifi off >/dev/null 2>&1 || true; bluetoothctl power off >/dev/null 2>&1 || true; rfkill block wifi bluetooth >/dev/null 2>&1 || true")});
    } else {
        const bool restoreWifi = m_preAirplaneWifi || !m_preAirplaneBt;
        const bool restoreBt = m_preAirplaneBt;
        m_wifiEnabled = restoreWifi;
        m_bluetoothEnabled = restoreBt;
        Q_EMIT controlsChanged();
        QString cmd;
        if (restoreWifi) {
            cmd += QStringLiteral("rfkill unblock wifi >/dev/null 2>&1 || true; nmcli radio wifi on >/dev/null 2>&1 || true; ");
        }
        if (restoreBt) {
            cmd += QStringLiteral("rfkill unblock bluetooth >/dev/null 2>&1 || true; bluetoothctl power on >/dev/null 2>&1 || true; ");
        }
        runCommandAndRefresh(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), cmd});
    }
}

void ControlBackend::takeScreenshot()
{
    // Pass no explicit connector so thorch-screenshot captures DSI-2 by default
    // and automatically falls back to the active screen when docked.
    startCleanDetached(QStringLiteral("/usr/bin/thorch-screenshot"), {});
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
    m_topBrightUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    m_topBrightTimer.start();
}

void ControlBackend::setBottomBrightness(int percent)
{
    m_bottomBrightnessPercent = qBound(1, percent, 100);
    m_botBrightUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    m_botBrightTimer.start();
}

void ControlBackend::setVolume(int percent)
{
    m_volumePercent = qBound(0, percent, 100);
    m_volumeMuted = false;
    m_volumeUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    m_volumeTimer.start();
}

void ControlBackend::toggleMute()
{
    m_volumeTimer.stop();
    m_volumeMuted = !m_volumeMuted;
    m_volumeUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), QStringLiteral("@DEFAULT_SINK@"), QStringLiteral("toggle")});
}

void ControlBackend::windowAction(const QString &cmd)
{
    runDetached(QStringLiteral("/usr/bin/thorch-windowctl"), {cmd}, false);
    QTimer::singleShot(280, this, &ControlBackend::refreshWindows);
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
        const QString bin = QFileInfo::exists(QStringLiteral("/usr/bin/bazaar-daemon"))
            ? QStringLiteral("/usr/bin/bazaar-daemon")
            : QStringLiteral("/usr/bin/bazaar");
        launchRouted(bin, {}, onBottom);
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
    if (target == QLatin1String("wifi") || target == QLatin1String("airplane")) {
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
    } else if (target == QLatin1String("audio") || target == QLatin1String("mic")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_pulseaudio")}, true);
    } else if (target == QLatin1String("display")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_kscreen")}, true);
    } else if (target == QLatin1String("caffeine") || target == QLatin1String("power")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_powerdevilprofilesconfig")}, true);
    } else if (target == QLatin1String("nightlight")) {
        launchRouted(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_nightlight")}, true);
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
    runCommandAndRefresh(QStringLiteral("/usr/bin/thorch-themectl"), {QStringLiteral("set-theme"), themeId});
}

void ControlBackend::setAccentColor(const QString &hex)
{
    const QColor c(hex.trimmed());
    if (!c.isValid()) {
        return;
    }
    const QString norm = c.name().toUpper();
    runCommandAndRefresh(QStringLiteral("/usr/bin/thorch-themectl"), {QStringLiteral("set-accent"), norm});
}

void ControlBackend::reloadTheme()
{
    reloadThemeFromKdeglobals(true);
}

void ControlBackend::setCpuUnderclock(const QString &preset)
{
    if (preset != QLatin1String("none") && preset != QLatin1String("small")
        && preset != QLatin1String("medium") && preset != QLatin1String("large")) {
        return;
    }
    m_cpuUnderclock = preset;
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("cpu-underclock"),
                          preset});
}

void ControlBackend::setCpuBoost(bool enabled)
{
    m_cpuBoostEnabled = enabled;
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("cpu-boost"),
                          enabled ? QStringLiteral("on") : QStringLiteral("off")});
}

void ControlBackend::setFanSensorMode(const QString &mode)
{
    const QString norm = (mode == QLatin1String("average")) ? QStringLiteral("average") : QStringLiteral("max");
    m_fanSensorMode = norm;
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    const QString fanProf = (m_fanProfile == QLatin1String("auto")) ? QStringLiteral("moderate") : m_fanProfile;
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("fan-state"),
                          fanProf,
                          norm});
}

void ControlBackend::setRgbState(const QString &mode, int brightness, const QString &hexColor,
                                 const QString &gradientHex, const QString &effect, int effectSpeed)
{
    const QString normMode = (mode == QLatin1String("battery")
                              || mode == QLatin1String("static")
                              || mode == QLatin1String("gradient")
                              || mode == QLatin1String("effect")
                              || mode == QLatin1String("off"))
        ? mode
        : m_rgbMode;
    const int normBright = qBound(0, brightness, 255);
    QColor col(hexColor);
    if (!col.isValid()) {
        col = QColor(m_rgbStaticR, m_rgbStaticG, m_rgbStaticB);
    }
    m_rgbMode = normMode;
    m_rgbBrightness = normBright;
    m_rgbStaticR = col.red();
    m_rgbStaticG = col.green();
    m_rgbStaticB = col.blue();
    m_rgbStaticHex = col.name().toUpper();
    const QColor gradient(gradientHex);
    if (gradient.isValid()) {
        m_rgbGradient = gradient;
    }
    m_rgbEffect = normalizeRgbEffect(effect);
    m_rgbEffectSpeed = qBound(1, effectSpeed, 10);
    m_hwConfigUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("rgb-state"),
                          normMode,
                          QString::number(normBright),
                          QString::number(m_rgbStaticR),
                          QString::number(m_rgbStaticG),
                          QString::number(m_rgbStaticB),
                          QString::number(m_rgbGradient.red()),
                          QString::number(m_rgbGradient.green()),
                          QString::number(m_rgbGradient.blue()),
                          m_rgbEffect,
                          QString::number(m_rgbEffectSpeed)});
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

void ControlBackend::reloadKeyboardHapticsConfig(bool force)
{
    if (!m_keyboardRcPath.isEmpty() && QFile::exists(m_keyboardRcPath)
        && !m_themeWatcher.files().contains(m_keyboardRcPath)) {
        m_themeWatcher.addPath(m_keyboardRcPath);
    }

    const QFileInfo fi(m_keyboardRcPath);
    const qint64 mtime = fi.exists() ? fi.lastModified().toMSecsSinceEpoch() : -1;
    const qint64 sz = fi.exists() ? fi.size() : -1;
    if (!force && mtime == m_keyboardRcMtime && sz == m_keyboardRcSize) {
        return;
    }
    m_keyboardRcMtime = mtime;
    m_keyboardRcSize = sz;

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const bool holdHaptics = (nowMs - m_keyboardHapticsUserMs < kUserEditHoldMs);
    const bool holdOsk = (nowMs - m_oskSettingsUserMs < kUserEditHoldMs);
    if (holdHaptics && holdOsk) {
        return;
    }

    bool nextEnabled = true;
    QString nextStrength = QStringLiteral("medium");
    int nextMs = 12;
    QString nextOutput = QStringLiteral("DSI-1");
    int nextHeight = 65;
    bool nextFillWidth = true;
    bool nextNumRow = true;
    bool nextFnRow = false;
    bool nextAutoCap = true;

    QFile f(m_keyboardRcPath);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QString section;
        while (!f.atEnd()) {
            const QString line = QString::fromUtf8(f.readLine()).trimmed();
            if (line.isEmpty() || line.startsWith(QLatin1Char('#')) || line.startsWith(QLatin1Char(';'))) {
                continue;
            }
            if (line.startsWith(QLatin1Char('[')) && line.endsWith(QLatin1Char(']'))) {
                section = line;
                continue;
            }
            if (!section.isEmpty() && section != QLatin1String("[General]")) {
                continue;
            }
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq <= 0) {
                continue;
            }
            const QString k = line.left(eq).trimmed();
            const QString v = line.mid(eq + 1).trimmed();
            if (k == QLatin1String("vibrationEnabled")) {
                nextEnabled = parseBoolToken(v, true);
            } else if (k == QLatin1String("vibrationStrength")) {
                nextStrength = normalizeHapticStrength(v);
            } else if (k == QLatin1String("vibrationMs")) {
                bool ok = false;
                const int parsed = v.toInt(&ok);
                if (ok && parsed >= 6 && parsed <= 40) {
                    nextMs = parsed;
                }
            } else if (k == QLatin1String("panelOutput")) {
                nextOutput = normalizeOskOutput(v);
            } else if (k == QLatin1String("panelHeightPercent")) {
                bool ok = false;
                const int parsed = v.toInt(&ok);
                if (ok) {
                    nextHeight = qBound(50, parsed, 100);
                }
            } else if (k == QLatin1String("panelFillScreenWidth")) {
                nextFillWidth = parseBoolToken(v, true);
            } else if (k == QLatin1String("showNumberRow")) {
                nextNumRow = parseBoolToken(v, true);
            } else if (k == QLatin1String("showFunctionRow")) {
                nextFnRow = parseBoolToken(v, false);
            } else if (k == QLatin1String("autoCapitalizationEnabled")) {
                nextAutoCap = parseBoolToken(v, true);
            }
        }
    }

    if (!holdHaptics
        && (m_keyboardHapticsEnabled != nextEnabled
            || m_keyboardHapticsStrength != nextStrength
            || m_keyboardHapticsMs != nextMs)) {
        m_keyboardHapticsEnabled = nextEnabled;
        m_keyboardHapticsStrength = nextStrength;
        m_keyboardHapticsMs = nextMs;
        Q_EMIT hapticsChanged();
    }
    if (!holdOsk
        && (m_oskPanelOutput != nextOutput
            || m_oskPanelHeightPercent != nextHeight
            || m_oskFillWidth != nextFillWidth
            || m_oskShowNumberRow != nextNumRow
            || m_oskShowFunctionRow != nextFnRow
            || m_oskAutoCap != nextAutoCap)) {
        m_oskPanelOutput = nextOutput;
        m_oskPanelHeightPercent = nextHeight;
        m_oskFillWidth = nextFillWidth;
        m_oskShowNumberRow = nextNumRow;
        m_oskShowFunctionRow = nextFnRow;
        m_oskAutoCap = nextAutoCap;
        Q_EMIT oskSettingsChanged();
    }
}

void ControlBackend::loadLaptopConfig()
{
    QFile f(m_bottomShellConfigPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).split(QLatin1Char('#')).first().trimmed();
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq <= 0) {
            continue;
        }
        const QString k = line.left(eq).trimmed();
        const QString v = line.mid(eq + 1).trimmed();
        if (k == QLatin1String("laptop_split_mode")) {
            m_laptopSplitMode = parseBoolToken(v, false);
        } else if (k == QLatin1String("laptop_keyboard_on_top")) {
            m_laptopKeyboardOnTop = parseBoolToken(v, true);
        } else if (k == QLatin1String("laptop_trackpad_ratio")) {
            bool ok = false;
            const double val = v.toDouble(&ok);
            if (ok && std::isfinite(val)) {
                m_laptopTrackpadRatio = qBound(0.28, val, 0.58);
            }
        } else if (k == QLatin1String("laptop_trackpad_speed")) {
            bool ok = false;
            const double val = v.toDouble(&ok);
            if (ok && std::isfinite(val)) {
                m_laptopTrackpadSpeed = qBound(0.5, val, 2.5);
            }
        } else if (k == QLatin1String("laptop_tap_to_click")) {
            m_laptopTapToClick = parseBoolToken(v, true);
        } else if (k == QLatin1String("laptop_natural_scroll")) {
            m_laptopNaturalScroll = parseBoolToken(v, true);
        } else if (k == QLatin1String("laptop_show_mouse_buttons")) {
            m_laptopShowMouseButtons = parseBoolToken(v, true);
        } else if (k == QLatin1String("laptop_show_number_row")) {
            m_laptopShowNumberRow = parseBoolToken(v, true);
        } else if (k == QLatin1String("laptop_show_function_row")) {
            m_laptopShowFunctionRow = parseBoolToken(v, false);
        }
    }
}

void ControlBackend::saveLaptopConfig()
{
    if (m_bottomShellConfigPath.isEmpty()) {
        return;
    }
    QDir().mkpath(QFileInfo(m_bottomShellConfigPath).absolutePath());
    QFile f(m_bottomShellConfigPath);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        return;
    }
    QString out;
    out += QStringLiteral("# Thorch Bottom Shell preferences\n");
    out += QStringLiteral("laptop_split_mode=%1\n").arg(m_laptopSplitMode ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_keyboard_on_top=%1\n").arg(m_laptopKeyboardOnTop ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_trackpad_ratio=%1\n").arg(QString::number(m_laptopTrackpadRatio, 'f', 2));
    out += QStringLiteral("laptop_trackpad_speed=%1\n").arg(QString::number(m_laptopTrackpadSpeed, 'f', 2));
    out += QStringLiteral("laptop_tap_to_click=%1\n").arg(m_laptopTapToClick ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_natural_scroll=%1\n").arg(m_laptopNaturalScroll ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_show_mouse_buttons=%1\n").arg(m_laptopShowMouseButtons ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_show_number_row=%1\n").arg(m_laptopShowNumberRow ? QStringLiteral("true") : QStringLiteral("false"));
    out += QStringLiteral("laptop_show_function_row=%1\n").arg(m_laptopShowFunctionRow ? QStringLiteral("true") : QStringLiteral("false"));
    f.write(out.toUtf8());
}

void ControlBackend::hapticClick()
{
    if (!m_clickHapticsEnabled) {
        return;
    }
    m_haptics.trigger(HapticEngine::PulseKind::Click, HapticEngine::parseStrength(m_clickHapticsStrength));
}

void ControlBackend::hapticHeavy()
{
    if (!m_clickHapticsEnabled) {
        return;
    }
    m_haptics.trigger(HapticEngine::PulseKind::HeavyClick, HapticEngine::parseStrength(m_clickHapticsStrength));
}

void ControlBackend::hapticTick()
{
    if (!m_clickHapticsEnabled) {
        return;
    }
    m_haptics.trigger(HapticEngine::PulseKind::Tick, HapticEngine::parseStrength(m_clickHapticsStrength));
}

void ControlBackend::hapticKeyTap(bool emphasized)
{
    if (!m_keyboardHapticsEnabled) {
        return;
    }
    m_haptics.trigger(emphasized ? HapticEngine::PulseKind::KeySpecial : HapticEngine::PulseKind::KeyTap,
                      HapticEngine::parseStrength(m_keyboardHapticsStrength),
                      m_keyboardHapticsMs);
}

void ControlBackend::toggleClickHaptics()
{
    const bool next = !m_clickHapticsEnabled;
    m_clickHapticsEnabled = next;
    m_clickHapticsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT hapticsChanged();
    if (next) {
        hapticClick();
    }
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("haptics-clicks"),
                          next ? QStringLiteral("on") : QStringLiteral("off")});
}

void ControlBackend::setClickHapticsStrength(const QString &strength)
{
    const QString norm = normalizeHapticStrength(strength);
    m_clickHapticsStrength = norm;
    m_clickHapticsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT hapticsChanged();
    if (m_clickHapticsEnabled) {
        hapticClick();
    }
    runCommandAndRefresh(QStringLiteral("pkexec"),
                         {QStringLiteral("/usr/bin/thorch-hardwarectl"),
                          QStringLiteral("set"),
                          QStringLiteral("haptics-strength"),
                          norm});
}

void ControlBackend::toggleKeyboardHaptics()
{
    const bool next = !m_keyboardHapticsEnabled;
    m_keyboardHapticsEnabled = next;
    m_keyboardHapticsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT hapticsChanged();
    if (next) {
        hapticKeyTap(false);
    }
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("vibrationEnabled"),
                          next ? QStringLiteral("true") : QStringLiteral("false")});
}

void ControlBackend::setKeyboardHapticsStrength(const QString &strength)
{
    const QString norm = normalizeHapticStrength(strength);
    m_keyboardHapticsStrength = norm;
    m_keyboardHapticsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT hapticsChanged();
    if (m_keyboardHapticsEnabled) {
        hapticKeyTap(false);
    }
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("vibrationStrength"),
                          norm});
}

void ControlBackend::setKeyboardHapticsMs(int ms)
{
    const int bounded = qBound(6, ms, 40);
    m_keyboardHapticsMs = bounded;
    m_keyboardHapticsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT hapticsChanged();
    if (m_keyboardHapticsEnabled) {
        hapticKeyTap(false);
    }
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("vibrationMs"),
                          QString::number(bounded)});
}

void ControlBackend::setOskPanelOutput(const QString &output)
{
    const QString norm = normalizeOskOutput(output);
    m_oskPanelOutput = norm;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    m_keyboardOnTop = (norm == QLatin1String("DSI-2"));
    writeRuntimeVkbdOutput(norm);
    Q_EMIT oskSettingsChanged();
    Q_EMIT controlsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("panelOutput"),
                          norm});
}

void ControlBackend::setOskPanelHeightPercent(int percent)
{
    const int bounded = qBound(50, percent, 100);
    m_oskPanelHeightPercent = bounded;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT oskSettingsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("panelHeightPercent"),
                          QString::number(bounded)});
}

void ControlBackend::setOskFillWidth(bool fill)
{
    m_oskFillWidth = fill;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT oskSettingsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("panelFillScreenWidth"),
                          fill ? QStringLiteral("true") : QStringLiteral("false")});
}

void ControlBackend::setOskShowNumberRow(bool enabled)
{
    m_oskShowNumberRow = enabled;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT oskSettingsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("showNumberRow"),
                          enabled ? QStringLiteral("true") : QStringLiteral("false")});
}

void ControlBackend::setOskShowFunctionRow(bool enabled)
{
    m_oskShowFunctionRow = enabled;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT oskSettingsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("showFunctionRow"),
                          enabled ? QStringLiteral("true") : QStringLiteral("false")});
}

void ControlBackend::setOskAutoCap(bool enabled)
{
    m_oskAutoCap = enabled;
    m_oskSettingsUserMs = QDateTime::currentMSecsSinceEpoch();
    Q_EMIT oskSettingsChanged();
    runCommandAndRefresh(QStringLiteral("kwriteconfig6"),
                         {QStringLiteral("--notify"),
                          QStringLiteral("--file"), QStringLiteral("plasmakeyboardrc"),
                          QStringLiteral("--group"), QStringLiteral("General"),
                          QStringLiteral("--key"), QStringLiteral("autoCapitalizationEnabled"),
                          enabled ? QStringLiteral("true") : QStringLiteral("false")});
}

void ControlBackend::setLaptopSplitMode(bool enabled)
{
    if (m_laptopSplitMode == enabled) {
        return;
    }
    m_laptopSplitMode = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::toggleLaptopSplitMode()
{
    hapticClick();
    setLaptopSplitMode(!m_laptopSplitMode);
}

void ControlBackend::setLaptopKeyboardOnTop(bool onTop)
{
    if (m_laptopKeyboardOnTop == onTop) {
        return;
    }
    m_laptopKeyboardOnTop = onTop;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::toggleLaptopLayoutOrder()
{
    hapticClick();
    setLaptopKeyboardOnTop(!m_laptopKeyboardOnTop);
}

void ControlBackend::setLaptopTrackpadRatio(double ratio)
{
    const double bounded = qBound(0.28, ratio, 0.58);
    if (std::abs(m_laptopTrackpadRatio - bounded) < 0.005) {
        return;
    }
    m_laptopTrackpadRatio = bounded;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopTrackpadSpeed(double speed)
{
    const double bounded = qBound(0.5, speed, 2.5);
    if (std::abs(m_laptopTrackpadSpeed - bounded) < 0.01) {
        return;
    }
    m_laptopTrackpadSpeed = bounded;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopTapToClick(bool enabled)
{
    if (m_laptopTapToClick == enabled) {
        return;
    }
    m_laptopTapToClick = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopNaturalScroll(bool enabled)
{
    if (m_laptopNaturalScroll == enabled) {
        return;
    }
    m_laptopNaturalScroll = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopShowMouseButtons(bool enabled)
{
    if (m_laptopShowMouseButtons == enabled) {
        return;
    }
    m_laptopShowMouseButtons = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopShowNumberRow(bool enabled)
{
    if (m_laptopShowNumberRow == enabled) {
        return;
    }
    m_laptopShowNumberRow = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::setLaptopShowFunctionRow(bool enabled)
{
    if (m_laptopShowFunctionRow == enabled) {
        return;
    }
    m_laptopShowFunctionRow = enabled;
    saveLaptopConfig();
    Q_EMIT laptopConfigChanged();
}

void ControlBackend::laptopEnsureReady()
{
    const bool before = m_virtualInput.isAvailable();
    const bool ready = m_virtualInput.ensureReady();
    if (before != ready) {
        Q_EMIT laptopConfigChanged();
    }
}

void ControlBackend::laptopTouchStarted()
{
    m_oskMoveAccumPx = 0.0;
}

void ControlBackend::laptopReleaseAll()
{
    m_oskMoveAccumPx = 0.0;
    m_virtualInput.releaseAll();
}

void ControlBackend::laptopMovePointer(double dx, double dy)
{
    m_virtualInput.movePointer(dx, dy, m_laptopTrackpadSpeed);
    // On Trackpad-only tab, deliberately moving the cursor on the exposed upper
    // trackpad area tucks away an open bottom-screen OSK once past the tap grace
    // period so the user seamlessly gets the full trackpad back.
    if (!isBuiltInKeyboardVisible() && m_systemKeyboardVisible
        && m_oskPanelOutput != QLatin1String("DSI-2")
        && (!m_systemOskShownTimer.isValid() || m_systemOskShownTimer.elapsed() >= 350)) {
        m_oskMoveAccumPx += std::hypot(dx, dy);
        if (m_oskMoveAccumPx >= 36.0) {
            m_oskMoveAccumPx = 0.0;
            dismissSystemKeyboardInternal(false);
        }
    }
}

void ControlBackend::laptopScrollPointer(double dx, double dy)
{
    const int detents = m_virtualInput.scrollPointer(dx, dy, m_laptopNaturalScroll);
    if (detents > 0) {
        hapticTick();
        // Starting to 2-finger scroll while the system OSK is open tucks it out
        // of the way cleanly (e.g., if a page auto-focused a search input).
        if (!isBuiltInKeyboardVisible() && m_systemKeyboardVisible
            && (!m_systemOskShownTimer.isValid() || m_systemOskShownTimer.elapsed() >= 200)) {
            m_oskMoveAccumPx = 0.0;
            dismissSystemKeyboardInternal(false);
        }
    }
}

void ControlBackend::laptopClickPointer(int button)
{
    hapticClick();
    m_oskMoveAccumPx = 0.0;
    m_virtualInput.clickPointerButton(button);
    // On Trackpad-only mode, left-click (button 0) into a text field MUST keep
    // the system OSK open so the user can type; suppress OSK only when the
    // built-in Keyboard tab/split is visible or on right/middle-click (1/2).
    if (isBuiltInKeyboardVisible() || button != 0) {
        scheduleDismissAutoPoppedKeyboard();
    }
}

void ControlBackend::laptopSetPointerButton(int button, bool pressed)
{
    if (pressed) {
        hapticClick();
        m_oskMoveAccumPx = 0.0;
    }
    m_virtualInput.setPointerButton(button, pressed);
    if (!pressed && (isBuiltInKeyboardVisible() || button != 0)) {
        scheduleDismissAutoPoppedKeyboard();
    }
}

void ControlBackend::laptopTapKey(const QString &keyName, int modifiersMask, bool emphasized)
{
    hapticKeyTap(emphasized);
    m_virtualInput.tapNamedKey(keyName, modifiersMask);
    if (m_systemKeyboardVisible) {
        dismissSystemKeyboardInternal(false);
    }
}

void ControlBackend::laptopChord(const QString &chordName)
{
    hapticKeyTap(true);
    m_virtualInput.sendChord(chordName);
    if (m_systemKeyboardVisible) {
        dismissSystemKeyboardInternal(false);
    }
}

bool ControlBackend::isBuiltInKeyboardVisible() const
{
    return m_homeBuiltInKeyboardVisible || m_overlayBuiltInKeyboardVisible;
}

void ControlBackend::setBuiltInKeyboardVisible(bool visible, bool isOverlay)
{
    bool &slot = isOverlay ? m_overlayBuiltInKeyboardVisible : m_homeBuiltInKeyboardVisible;
    if (slot == visible) {
        return;
    }
    const bool wasBuiltIn = isBuiltInKeyboardVisible();
    slot = visible;
    const bool nowBuiltIn = isBuiltInKeyboardVisible();
    if (!wasBuiltIn && nowBuiltIn) {
        if (m_systemKeyboardVisible) {
            dismissSystemKeyboardInternal(true);
        } else {
            queryVirtualKeyboardState();
        }
    }
}

void ControlBackend::setupVirtualKeyboardWatcher()
{
    auto bus = QDBusConnection::sessionBus();
    bus.connect(QStringLiteral("org.kde.KWin"),
                QStringLiteral("/VirtualKeyboard"),
                QStringLiteral("org.kde.kwin.VirtualKeyboard"),
                QStringLiteral("visibleChanged"),
                this,
                SLOT(onVirtualKeyboardSignal()));
    bus.connect(QStringLiteral("org.kde.KWin"),
                QStringLiteral("/VirtualKeyboard"),
                QStringLiteral("org.kde.kwin.VirtualKeyboard"),
                QStringLiteral("activeChanged"),
                this,
                SLOT(onVirtualKeyboardSignal()));
    queryVirtualKeyboardState();
}

void ControlBackend::onVirtualKeyboardSignal()
{
    queryVirtualKeyboardState();
}

void ControlBackend::queryVirtualKeyboardState()
{
    if (m_vkbdQueryInFlight) {
        m_vkbdQueryPending = true;
        return;
    }
    m_vkbdQueryInFlight = true;
    m_vkbdQueryPending = false;
    QDBusMessage getAll = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/VirtualKeyboard"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll"));
    getAll << QStringLiteral("org.kde.kwin.VirtualKeyboard");
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(getAll), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        watcher->deleteLater();
        m_vkbdQueryInFlight = false;
        const QDBusReply<QVariantMap> reply(watcher->reply());
        if (reply.isValid()) {
            const QVariantMap props = reply.value();
            const bool isActive = props.value(QStringLiteral("active")).toBool();
            const bool isVisible = props.value(QStringLiteral("visible")).toBool();
            if (m_systemKeyboardVisible != isVisible) {
                m_systemKeyboardVisible = isVisible;
                if (isVisible) {
                    m_systemOskShownTimer.restart();
                    m_oskMoveAccumPx = 0.0;
                } else {
                    m_systemOskShownTimer.invalidate();
                    m_oskMoveAccumPx = 0.0;
                }
                Q_EMIT laptopConfigChanged();
            }
            // Whenever the Bottom Shell's own Keyboard tab or Split keyboard is
            // visible, immediately suppress KWin's redundant popup OSK so tapping
            // any text field (touch or trackpad) never stacks two keyboards.
            if (isBuiltInKeyboardVisible() && (isVisible || isActive)) {
                dismissSystemKeyboardInternal(isVisible);
            }
        }
        if (m_vkbdQueryPending) {
            queryVirtualKeyboardState();
        }
    });
}

void ControlBackend::dismissSystemKeyboard()
{
    dismissSystemKeyboardInternal(true);
}

void ControlBackend::dismissSystemKeyboardInternal(bool force)
{
    const qint64 minIntervalMs = force ? 30 : 220;
    if (m_lastDismissOskTimer.isValid() && m_lastDismissOskTimer.elapsed() < minIntervalMs) {
        return;
    }
    m_lastDismissOskTimer.restart();
    QDBusMessage setCall = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/VirtualKeyboard"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Set"));
    setCall << QStringLiteral("org.kde.kwin.VirtualKeyboard")
            << QStringLiteral("active")
            << QVariant::fromValue(QDBusVariant(false));
    QDBusConnection::sessionBus().asyncCall(setCall);
}

void ControlBackend::scheduleDismissAutoPoppedKeyboard()
{
    if (!isBuiltInKeyboardVisible() && m_oskPanelOutput == QLatin1String("DSI-2")) {
        return;
    }
    m_dismissOskTimer.start();
}
