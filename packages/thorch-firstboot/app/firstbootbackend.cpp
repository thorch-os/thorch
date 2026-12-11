// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "firstbootbackend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QVariantMap>

#include <algorithm>
#include <unistd.h>

namespace
{
QString systemDoneFile()
{
    const QString overridePath = qEnvironmentVariable("THORCH_FIRSTBOOT_DONE_FILE");
    return overridePath.isEmpty() ? QStringLiteral("/var/lib/thorch/firstboot.done") : overridePath;
}

QString userDoneFile()
{
    const QString cfg = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    return cfg + QStringLiteral("/thorch/firstboot-done");
}

QString backlightCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_BACKLIGHT");
    return overrideCmd.isEmpty() ? QStringLiteral("/usr/bin/thorch-backlight") : overrideCmd;
}

QString applyHelperCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_APPLY_HELPER");
    return overrideCmd.isEmpty() ? QStringLiteral("/usr/lib/thorch/thorch-firstboot-apply") : overrideCmd;
}

QString checkBootCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_CHECK_BOOT");
    return overrideCmd.isEmpty() ? QStringLiteral("/usr/bin/thorch-check-boot") : overrideCmd;
}

QString nmcliCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_NMCLI");
    return overrideCmd.isEmpty() ? QStringLiteral("nmcli") : overrideCmd;
}

QString toolsCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_TOOLS_CMD");
    return overrideCmd.isEmpty() ? QStringLiteral("/usr/bin/thorch-tools") : overrideCmd;
}

QString updateAblCommand()
{
    const QString overrideCmd = qEnvironmentVariable("THORCH_FIRSTBOOT_UPDATE_ABL");
    return overrideCmd.isEmpty() ? QStringLiteral("/usr/bin/thorch-update-abl") : overrideCmd;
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
} // namespace

FirstBootBackend::FirstBootBackend(QObject *parent)
    : QObject(parent)
{
    m_currentUser = qEnvironmentVariable("USER");
    if (m_currentUser.isEmpty()) {
        m_currentUser = QStringLiteral("thorch");
    }
    m_hostname = QSysInfo::machineHostName();
    if (m_hostname.isEmpty()) {
        m_hostname = QStringLiteral("thorch");
    }
    m_isSdBoot = detectSdBoot();
    m_timezones = loadTimezones();

    m_topBrightTimer.setSingleShot(true);
    m_topBrightTimer.setInterval(40);
    connect(&m_topBrightTimer, &QTimer::timeout, this, [this]() {
        QProcess::startDetached(backlightCommand(), {QStringLiteral("set"), QStringLiteral("top"), QString::number(m_topBrightness)});
    });

    m_botBrightTimer.setSingleShot(true);
    m_botBrightTimer.setInterval(40);
    connect(&m_botBrightTimer, &QTimer::timeout, this, [this]() {
        QProcess::startDetached(backlightCommand(), {QStringLiteral("set"), QStringLiteral("bottom"), QString::number(m_bottomBrightness)});
    });

    setupThemeWatcher();
    reloadThemeFromKdeglobals();
    refreshDisplay();
    refreshStatus();
}

void FirstBootBackend::setupThemeWatcher()
{
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    m_kdeglobalsPath = cfgDir + QStringLiteral("/kdeglobals");

    m_themeReloadTimer.setSingleShot(true);
    m_themeReloadTimer.setInterval(60);
    connect(&m_themeReloadTimer, &QTimer::timeout, this, &FirstBootBackend::reloadThemeFromKdeglobals);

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

void FirstBootBackend::reloadThemeFromKdeglobals()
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

    const QColor nextAccent = accent.isValid() ? accent : (selectionBg.isValid() ? selectionBg : defaultAccent);
    const QString nextHex = nextAccent.name(QColor::HexRgb).toUpper();
    QColor nextSoft = nextAccent;
    nextSoft.setAlpha(nextLight ? 36 : 48);
    const QColor nextAccentText = contrastingTextFor(nextAccent);

    if (m_themeId != nextThemeId
        || m_isLightTheme != nextLight
        || m_surfaceCanvas != nextCanvas
        || m_surfaceCard != nextCard
        || m_surfaceElevated != nextElevated
        || m_borderHairline != nextBorder
        || m_textPrimary != nextPrimary
        || m_textMuted != nextMuted
        || m_accentColor != nextAccent
        || m_accentHex != nextHex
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
        m_accentHex = nextHex;
        m_accentSoftColor = nextSoft;
        m_accentTextColor = nextAccentText;
        Q_EMIT themeChanged();
    }
}

void FirstBootBackend::setTheme(const QString &themeId)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc]() {
        proc->deleteLater();
        reloadThemeFromKdeglobals();
    });
    proc->start(QStringLiteral("/usr/bin/thorch-themectl"), {QStringLiteral("set-theme"), themeId});
}

void FirstBootBackend::setAccentColor(const QString &hexColor)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc]() {
        proc->deleteLater();
        reloadThemeFromKdeglobals();
    });
    proc->start(QStringLiteral("/usr/bin/thorch-themectl"), {QStringLiteral("set-accent"), hexColor});
}

bool FirstBootBackend::isCompleted()
{
    return QFileInfo::exists(systemDoneFile())
        || QFileInfo::exists(QStringLiteral("/var/lib/thorch/firstboot/done"))
        || QFileInfo::exists(userDoneFile());
}

bool FirstBootBackend::passwordRequired() const
{
    return !QFileInfo::exists(systemDoneFile())
        && !QFileInfo::exists(QStringLiteral("/var/lib/thorch/firstboot/done"));
}

bool FirstBootBackend::toolsAvailable() const
{
    return QFileInfo(toolsCommand()).isExecutable();
}

bool FirstBootBackend::detectSdBoot()
{
    const QString overrideFlag = qEnvironmentVariable("THORCH_FIRSTBOOT_IS_SD_BOOT");
    if (overrideFlag == QLatin1String("1")) {
        return true;
    }
    if (overrideFlag == QLatin1String("0")) {
        return false;
    }

    QProcess proc;
    proc.start(QStringLiteral("findmnt"), {QStringLiteral("-no"), QStringLiteral("SOURCE"), QStringLiteral("/")});
    if (!proc.waitForFinished(1500) || proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        return false;
    }
    QString src = QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
    const int bracketIdx = src.indexOf(QLatin1Char('['));
    if (bracketIdx > 0) {
        src = src.left(bracketIdx);
    }
    if (!src.startsWith(QLatin1String("/dev/"))) {
        return false;
    }
    if (src.startsWith(QLatin1String("/dev/mmcblk"))) {
        return true;
    }

    QString base = src.mid(5);
    static const QRegularExpression partSuffix(QStringLiteral("(p?[0-9]+)$"));
    if (base.startsWith(QLatin1String("mmcblk")) || base.startsWith(QLatin1String("nvme")) || base.startsWith(QLatin1String("loop"))) {
        base.remove(QRegularExpression(QStringLiteral("p[0-9]+$")));
    } else {
        base.remove(QRegularExpression(QStringLiteral("[0-9]+$")));
    }
    Q_UNUSED(partSuffix);
    QFile remFile(QStringLiteral("/sys/class/block/%1/removable").arg(base));
    if (remFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return QString::fromUtf8(remFile.readAll()).trimmed() == QLatin1String("1");
    }
    return false;
}

void FirstBootBackend::markUserCompleted()
{
    const QString path = userDoneFile();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        file.write("done\n");
        file.close();
    }
}

QStringList FirstBootBackend::loadTimezones()
{
    QProcess proc;
    proc.start(QStringLiteral("timedatectl"), {QStringLiteral("list-timezones")});
    if (proc.waitForFinished(3000) && proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0) {
        const QString out = QString::fromUtf8(proc.readAllStandardOutput());
        QStringList zones = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        if (!zones.isEmpty()) {
            return zones;
        }
    }
    return {
        QStringLiteral("UTC"),
        QStringLiteral("America/New_York"),
        QStringLiteral("America/Chicago"),
        QStringLiteral("America/Denver"),
        QStringLiteral("America/Los_Angeles"),
        QStringLiteral("Europe/London"),
        QStringLiteral("Europe/Berlin"),
        QStringLiteral("Asia/Tokyo"),
        QStringLiteral("Pacific/Auckland"),
    };
}

QStringList FirstBootBackend::parseNmcliEscapedLine(const QString &line)
{
    QStringList fields;
    QString current;
    bool escaped = false;

    for (const QChar ch : line) {
        if (escaped) {
            current.append(ch);
            escaped = false;
        } else if (ch == QLatin1Char('\\')) {
            escaped = true;
        } else if (ch == QLatin1Char(':')) {
            fields.append(current);
            current.clear();
        } else {
            current.append(ch);
        }
    }
    fields.append(current);
    return fields;
}

void FirstBootBackend::refreshDisplay()
{
    QProcess proc;
    const QString cmd = backlightCommand();
    if (!QFileInfo::exists(cmd) && !cmd.contains(QLatin1Char('/'))) {
        return;
    }
    proc.start(cmd, {QStringLiteral("status")});
    if (!proc.waitForFinished(2000) || proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        return;
    }

    const QStringList lines = QString::fromUtf8(proc.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList parts = line.simplified().split(QLatin1Char(' '));
        if (parts.size() < 3) {
            continue;
        }
        bool okVal = false;
        bool okMax = false;
        const int val = parts[1].toInt(&okVal);
        const int maxVal = parts[2].toInt(&okMax);
        if (!okVal || !okMax || maxVal < 1) {
            continue;
        }
        if (parts[0] == QLatin1String("top")) {
            m_topBrightness = qBound(1, val, maxVal);
            m_topMaxBrightness = maxVal;
        } else if (parts[0] == QLatin1String("bottom")) {
            m_bottomBrightness = qBound(1, val, maxVal);
            m_bottomMaxBrightness = maxVal;
        }
    }
    Q_EMIT displayChanged();
}

void FirstBootBackend::setDisplayBrightness(const QString &target, int value)
{
    if (target != QLatin1String("top") && target != QLatin1String("bottom")) {
        return;
    }
    const int maxVal = (target == QLatin1String("top")) ? m_topMaxBrightness : m_bottomMaxBrightness;
    if (maxVal < 1) {
        return;
    }
    const int clamped = qBound(1, value, maxVal);
    if (target == QLatin1String("top")) {
        m_topBrightness = clamped;
        m_topBrightTimer.start();
    } else {
        m_bottomBrightness = clamped;
        m_botBrightTimer.start();
    }
    Q_EMIT displayChanged();
}

void FirstBootBackend::scanWifi()
{
    if (m_wifiBusy) {
        return;
    }
    m_wifiBusy = true;
    m_wifiStatus = tr("Scanning for networks...");
    Q_EMIT wifiChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_wifiBusy = false;
        m_wifiStatus = tr("Wi-Fi scan unavailable (%1)").arg(proc->errorString());
        Q_EMIT wifiChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        m_wifiBusy = false;

        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
            m_wifiStatus = err.isEmpty() ? tr("Wi-Fi scan unavailable") : err;
            Q_EMIT wifiChanged();
            return;
        }

        struct NetInfo {
            QString ssid;
            int signal = 0;
            QString security;
            bool active = false;
        };
        QHash<QString, NetInfo> bySsid;
        bool anyConnected = false;
        QString activeSsid;
        const QStringList lines = QString::fromUtf8(proc->readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QStringList fields = parseNmcliEscapedLine(line);
            if (fields.size() < 4) {
                continue;
            }
            const bool active = fields[0].trimmed() == QLatin1String("*");
            const QString ssid = fields[1];
            const int signal = fields[2].toInt();
            const QString security = fields[3].trimmed();
            if (ssid.isEmpty()) {
                continue;
            }
            if (active) {
                anyConnected = true;
                activeSsid = ssid;
            }
            auto it = bySsid.find(ssid);
            if (it == bySsid.end()) {
                bySsid.insert(ssid, NetInfo{ssid, signal, security, active});
            } else {
                // Keep active band first; otherwise keep the strongest BSSID signal
                if (active && !it->active) {
                    it->active = true;
                    it->signal = signal;
                    if (!security.isEmpty()) {
                        it->security = security;
                    }
                } else if (active == it->active && signal > it->signal) {
                    it->signal = signal;
                    if (!security.isEmpty()) {
                        it->security = security;
                    }
                }
            }
        }

        QList<NetInfo> sorted = bySsid.values();
        std::sort(sorted.begin(), sorted.end(), [](const NetInfo &a, const NetInfo &b) {
            if (a.active != b.active) {
                return a.active;
            }
            if (a.signal != b.signal) {
                return a.signal > b.signal;
            }
            return a.ssid.compare(b.ssid, Qt::CaseInsensitive) < 0;
        });

        QVariantList results;
        results.reserve(sorted.size());
        for (const NetInfo &n : sorted) {
            QVariantMap entry;
            entry.insert(QStringLiteral("ssid"), n.ssid);
            entry.insert(QStringLiteral("signal"), n.signal);
            entry.insert(QStringLiteral("security"), n.security);
            entry.insert(QStringLiteral("active"), n.active);
            results.append(entry);
        }

        m_wifiNetworks = results;
        m_wifiConnected = anyConnected;
        if (anyConnected) {
            m_wifiStatus = tr("Connected to %1").arg(activeSsid);
        } else {
            m_wifiStatus = results.isEmpty() ? tr("No Wi-Fi networks found") : tr("Select a network");
        }
        Q_EMIT wifiChanged();
    });

    proc->start(nmcliCommand(),
                {QStringLiteral("-t"),
                 QStringLiteral("-f"),
                 QStringLiteral("IN-USE,SSID,SIGNAL,SECURITY"),
                 QStringLiteral("device"),
                 QStringLiteral("wifi"),
                 QStringLiteral("list"),
                 QStringLiteral("--rescan"),
                 QStringLiteral("yes")});
}

void FirstBootBackend::connectWifi(const QString &ssid, const QString &password)
{
    if (m_wifiBusy || ssid.isEmpty()) {
        return;
    }
    m_wifiBusy = true;
    m_wifiStatus = tr("Connecting to %1...").arg(ssid);
    Q_EMIT wifiChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc, ssid](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_wifiBusy = false;
        m_wifiStatus = tr("Failed to connect to %1 (%2)").arg(ssid, proc->errorString());
        Q_EMIT wifiChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, ssid](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        m_wifiBusy = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_wifiConnected = true;
            m_wifiStatus = tr("Connected to %1").arg(ssid);
            Q_EMIT wifiChanged();
            scanWifi();
        } else {
            const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
            m_wifiStatus = err.isEmpty() ? tr("Failed to connect to %1").arg(ssid) : err;
            Q_EMIT wifiChanged();
        }
    });

    QStringList args{QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("connect"), ssid};
    if (!password.isEmpty()) {
        args << QStringLiteral("password") << password;
    }
    proc->start(nmcliCommand(), args);
}

QStringList FirstBootBackend::filterTimezones(const QString &query) const
{
    const QString trimmed = query.trimmed();
    if (trimmed.isEmpty()) {
        return m_timezones.mid(0, 80);
    }
    QStringList matches;
    for (const QString &tz : m_timezones) {
        if (tz.contains(trimmed, Qt::CaseInsensitive)) {
            matches.append(tz);
            if (matches.size() >= 80) {
                break;
            }
        }
    }
    return matches;
}

void FirstBootBackend::refreshStatus()
{
    QProcess tzProc;
    tzProc.start(QStringLiteral("timedatectl"), {QStringLiteral("show"), QStringLiteral("-p"), QStringLiteral("Timezone"), QStringLiteral("--value")});
    if (tzProc.waitForFinished(2000) && tzProc.exitStatus() == QProcess::NormalExit && tzProc.exitCode() == 0) {
        const QString tz = QString::fromUtf8(tzProc.readAllStandardOutput()).trimmed();
        if (!tz.isEmpty()) {
            m_currentTimezone = tz;
        }
    }
    if (m_currentTimezone.isEmpty()) {
        m_currentTimezone = QStringLiteral("UTC");
    }

    const QString bootDir = qEnvironmentVariable("THORCH_BOOT_DIR").isEmpty()
                                ? QStringLiteral("/boot")
                                : qEnvironmentVariable("THORCH_BOOT_DIR");
    QFile verFile(bootDir + QStringLiteral("/openabl/version"));
    if (verFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        m_openAblVersion = QString::fromUtf8(verFile.readAll()).trimmed();
    } else {
        m_openAblVersion = tr("Not detected on /boot");
    }

    m_openAblSummary = m_openAblVersion.isEmpty() || !verFile.exists()
                           ? tr("Not detected on /boot")
                           : tr("Kit %1 staged on /boot").arg(m_openAblVersion);

    const QString ablCmd = updateAblCommand();
    if (QFileInfo(ablCmd).isExecutable()) {
        QProcess ablProc;
        const bool direct = (geteuid() == 0) || qEnvironmentVariable("THORCH_FIRSTBOOT_NO_PKEXEC") == QLatin1String("1");
        if (direct) {
            ablProc.start(ablCmd, {QStringLiteral("--status")});
        } else {
            ablProc.start(QStringLiteral("pkexec"), {ablCmd, QStringLiteral("--status")});
        }
        if (ablProc.waitForFinished(2500) && ablProc.exitStatus() == QProcess::NormalExit && ablProc.exitCode() == 0) {
            QString state;
            QString runningAbl;
            QString shippedAbl;
            QString needsAbl;
            const QStringList lines = QString::fromUtf8(ablProc.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                const int eq = line.indexOf(QLatin1Char('='));
                if (eq <= 0) {
                    continue;
                }
                const QString k = line.left(eq).trimmed();
                const QString v = line.mid(eq + 1).trimmed();
                if (k == QLatin1String("state")) {
                    state = v;
                } else if (k == QLatin1String("running_openabl")) {
                    runningAbl = v;
                } else if (k == QLatin1String("shipped_version")) {
                    shippedAbl = v;
                } else if (k == QLatin1String("needs_openabl")) {
                    needsAbl = v;
                }
            }
            if (state == QLatin1String("uptodate")) {
                const QString ver = runningAbl.isEmpty() ? shippedAbl : runningAbl;
                if (!ver.isEmpty()) {
                    m_openAblVersion = ver;
                    m_openAblSummary = tr("OpenABL %1 (up to date)").arg(ver);
                }
            } else if (!runningAbl.isEmpty() && needsAbl == QLatin1String("1")) {
                m_openAblSummary = tr("Running OpenABL %1 (kit %2 available)").arg(runningAbl, shippedAbl);
            } else if (!runningAbl.isEmpty()) {
                m_openAblVersion = runningAbl;
                m_openAblSummary = tr("OpenABL %1 active (kit %2)").arg(runningAbl, shippedAbl);
            } else if (state == QLatin1String("differs") || state == QLatin1String("mixed")) {
                m_openAblSummary = tr("Kit %1 staged on /boot (running ABL differs)").arg(shippedAbl);
            }
        }
    }

    QProcess bootProc;
    const bool directBootCheck = (geteuid() == 0)
        || qEnvironmentVariable("THORCH_FIRSTBOOT_NO_PKEXEC") == QLatin1String("1")
        || !qEnvironmentVariable("THORCH_FIRSTBOOT_CHECK_BOOT").isEmpty();
    if (directBootCheck) {
        bootProc.start(checkBootCommand(), {});
    } else {
        bootProc.start(QStringLiteral("pkexec"), {checkBootCommand()});
    }
    if (bootProc.waitForFinished(2500) && bootProc.exitStatus() == QProcess::NormalExit && bootProc.exitCode() == 0) {
        m_bootStatusOk = true;
        m_bootStatusText = QString::fromUtf8(bootProc.readAllStandardOutput()).trimmed();
    } else {
        m_bootStatusOk = false;
        const QString err = QString::fromUtf8(bootProc.readAllStandardError()).trimmed();
        m_bootStatusText = err.isEmpty() ? tr("Boot check incomplete") : err;
    }

    Q_EMIT statusChanged();
}

void FirstBootBackend::finishSetup(const QString &timezone,
                                   const QString &newHostname,
                                   const QString &newPassword,
                                   bool launchInstaller)
{
    if (m_applying) {
        return;
    }
    m_applying = true;
    m_applyError.clear();
    Q_EMIT applyingChanged();

    QStringList helperArgs;
    if (!timezone.trimmed().isEmpty()) {
        helperArgs << QStringLiteral("--timezone") << timezone.trimmed();
    }
    if (!newHostname.trimmed().isEmpty()) {
        helperArgs << QStringLiteral("--hostname") << newHostname.trimmed();
    }
    if (!newPassword.isEmpty()) {
        helperArgs << QStringLiteral("--user") << m_currentUser << QStringLiteral("--password-stdin");
    }

    const bool useDirect = !qEnvironmentVariable("THORCH_FIRSTBOOT_APPLY_HELPER").isEmpty() || QFileInfo(applyHelperCommand()).isExecutable() && qEnvironmentVariable("THORCH_FIRSTBOOT_NO_PKEXEC") == QLatin1String("1");
    const QString program = useDirect ? applyHelperCommand() : QStringLiteral("pkexec");
    QStringList args;
    if (!useDirect) {
        args << applyHelperCommand();
    }
    args << helperArgs;

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_applying = false;
        m_applyError = tr("Failed to launch first-boot helper: %1").arg(proc->errorString());
        Q_EMIT applyingChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, launchInstaller](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        m_applying = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            markUserCompleted();
            Q_EMIT applyingChanged();
            if (launchInstaller && toolsAvailable()) {
                QProcess::startDetached(toolsCommand(), {QStringLiteral("--page"), QStringLiteral("storage")});
            }
            Q_EMIT setupFinished();
            return;
        }
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        m_applyError = err.isEmpty() ? tr("Failed to apply first-boot settings") : err;
        Q_EMIT applyingChanged();
    });

    proc->start(program, args);
    if (!newPassword.isEmpty()) {
        proc->write(newPassword.toUtf8());
        proc->write("\n");
    }
    proc->closeWriteChannel();
}

void FirstBootBackend::skipSetup()
{
    if (QFileInfo::exists(systemDoneFile())) {
        markUserCompleted();
        Q_EMIT setupFinished();
        return;
    }
    finishSetup(QString(), QString(), QString());
}
