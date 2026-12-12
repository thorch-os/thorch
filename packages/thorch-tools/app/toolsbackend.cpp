// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "toolsbackend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>

#include <csignal>
#include <unistd.h>

namespace
{
QString cmdCheckBoot()
{
    return QStringLiteral("/usr/bin/thorch-check-boot");
}

QString cmdUpdateAbl()
{
    return QStringLiteral("/usr/bin/thorch-update-abl");
}

QString cmdInstallInternal()
{
    return QStringLiteral("/usr/bin/thorch-install-internal");
}

QString cmdGamepadCalibration()
{
    return QStringLiteral("/usr/bin/thorch-gamepad-calibration");
}

QString cmdThemeCtl()
{
    return QStringLiteral("/usr/bin/thorch-themectl");
}

QString cmdUpdate()
{
    return QStringLiteral("/usr/bin/thorch-update");
}

QString cmdChannel()
{
    return QStringLiteral("/usr/bin/thorch-channel");
}

QString cmdSnapshots()
{
    return QStringLiteral("/usr/bin/thorch-snapshots");
}

QString cmdRollback()
{
    return QStringLiteral("/usr/bin/thorch-rollback");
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

bool serviceActive(const QString &unit)
{
    QProcess proc;
    proc.start(QStringLiteral("systemctl"), {QStringLiteral("is-active"), QStringLiteral("--quiet"), unit});
    return proc.waitForFinished(1000) && proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
}

double progressForInstallPhase(const QString &phase)
{
    if (phase == QLatin1String("create-target") || phase == QLatin1String("resize-userdata")) {
        return 0.12;
    }
    if (phase == QLatin1String("create-boot") || phase == QLatin1String("create-root")) {
        return 0.20;
    }
    if (phase == QLatin1String("format")) {
        return 0.28;
    }
    if (phase == QLatin1String("copy-root")) {
        return 0.45;
    }
    if (phase == QLatin1String("copy-boot")) {
        return 0.78;
    }
    if (phase == QLatin1String("deploy-boot")) {
        return 0.88;
    }
    if (phase == QLatin1String("check-boot")) {
        return 0.94;
    }
    if (phase == QLatin1String("sync")) {
        return 0.98;
    }
    return -1.0;
}

QString labelForInstallPhase(const QString &phase)
{
    if (phase == QLatin1String("create-target") || phase == QLatin1String("resize-userdata")
        || phase == QLatin1String("create-boot") || phase == QLatin1String("create-root")) {
        return QObject::tr("Preparing internal partitions...");
    }
    if (phase == QLatin1String("format")) {
        return QObject::tr("Formatting THORCH boot and THORCH_ROOT...");
    }
    if (phase == QLatin1String("copy-root")) {
        return QObject::tr("Copying root filesystem to internal UFS...");
    }
    if (phase == QLatin1String("copy-boot")) {
        return QObject::tr("Copying boot files and OpenABL kit...");
    }
    if (phase == QLatin1String("deploy-boot")) {
        return QObject::tr("Deploying internal BLS boot configuration...");
    }
    if (phase == QLatin1String("check-boot")) {
        return QObject::tr("Validating internal boot configuration...");
    }
    if (phase == QLatin1String("sync")) {
        return QObject::tr("Syncing storage writes...");
    }
    return QObject::tr("Installing...");
}
} // namespace

ToolsBackend::ToolsBackend(bool bootstrapMode, QObject *parent)
    : QObject(parent)
{
    m_padHeartbeatTimer.setInterval(1000);
    connect(&m_padHeartbeatTimer, &QTimer::timeout, this, [this]() {
        if (m_padProc && m_padProc->state() == QProcess::Running) {
            m_padProc->write("\n");
        }
    });
    m_otaPollTimer.setInterval(1500);
    connect(&m_otaPollTimer, &QTimer::timeout, this, &ToolsBackend::pollOtaUpdateStatus);
    setupThemeWatcher();
    reloadThemeFromKdeglobals();
    if (!bootstrapMode) {
        refreshAll();
    }
}

ToolsBackend::~ToolsBackend()
{
    m_padHeartbeatTimer.stop();
    m_otaPollTimer.stop();
    if (m_otaPollProc && m_otaPollProc->state() != QProcess::NotRunning) {
        m_otaPollProc->terminate();
        if (!m_otaPollProc->waitForFinished(800)) {
            m_otaPollProc->kill();
            m_otaPollProc->waitForFinished(400);
        }
    }
    if (m_padProc && m_padProc->state() == QProcess::Running) {
        m_padProc->write("discard\n");
        m_padProc->closeWriteChannel();
        if (!m_padProc->waitForFinished(1200)) {
            m_padProc->terminate();
            m_padProc->waitForFinished(800);
        }
    }
    if (m_bootstrapProc && m_bootstrapProc->state() == QProcess::Running) {
        const qint64 pid = m_bootstrapProc->processId();
        if (pid > 0) {
            ::kill(-static_cast<pid_t>(pid), SIGTERM);
        } else {
            m_bootstrapProc->terminate();
        }
        if (!m_bootstrapProc->waitForFinished(1200)) {
            if (pid > 0) {
                ::kill(-static_cast<pid_t>(pid), SIGKILL);
            } else {
                m_bootstrapProc->kill();
            }
        }
    }
}

void ToolsBackend::setupThemeWatcher()
{
    QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (cfgDir.isEmpty()) {
        cfgDir = QDir::homePath() + QStringLiteral("/.config");
    }
    m_kdeglobalsPath = cfgDir + QStringLiteral("/kdeglobals");

    m_themeReloadTimer.setSingleShot(true);
    m_themeReloadTimer.setInterval(60);
    connect(&m_themeReloadTimer, &QTimer::timeout, this, &ToolsBackend::reloadThemeFromKdeglobals);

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

void ToolsBackend::reloadThemeFromKdeglobals()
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

void ToolsBackend::setTheme(const QString &themeId)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, themeId](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        reloadThemeFromKdeglobals();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            setActionStatus(tr("Theme switched to %1").arg(themeId));
        } else {
            setActionStatus(err.isEmpty() ? tr("Failed to switch theme") : err);
        }
    });
    proc->start(cmdThemeCtl(), {QStringLiteral("set-theme"), themeId});
}

void ToolsBackend::setAccentColor(const QString &hexColor)
{
    QString normalized = hexColor.trimmed();
    if (!normalized.startsWith(QLatin1Char('#'))) {
        normalized.prepend(QLatin1Char('#'));
    }
    const QColor parsed(normalized);
    if (!parsed.isValid()) {
        setActionStatus(tr("Enter a valid hex color like #3B82F6"));
        return;
    }
    const QString cleanHex = parsed.name(QColor::HexRgb).toUpper();
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, cleanHex](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        reloadThemeFromKdeglobals();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            setActionStatus(tr("Accent color updated to %1").arg(cleanHex));
        } else {
            setActionStatus(err.isEmpty() ? tr("Failed to update accent color") : err);
        }
    });
    proc->start(cmdThemeCtl(), {QStringLiteral("set-accent"), cleanHex});
}

void ToolsBackend::syncStickLedToAccent()
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            setActionStatus(tr("Stick LEDs synced to %1").arg(m_accentHex));
        } else {
            setActionStatus(err.isEmpty() ? tr("Failed to sync Stick LEDs") : err);
        }
    });
    proc->start(cmdThemeCtl(), {QStringLiteral("sync-rgb")});
}

void ToolsBackend::setActionStatus(const QString &message)
{
    m_actionStatus = message;
    Q_EMIT actionStatusChanged();
}

void ToolsBackend::refreshAll()
{
    reloadThemeFromKdeglobals();
    refreshOverview();
    probeStorage();
    refreshAbl();
    refreshGamepad();
    refreshOta();
}

void ToolsBackend::refreshOverview()
{
    m_hostname = QSysInfo::machineHostName();
    if (m_hostname.isEmpty()) {
        m_hostname = QStringLiteral("thorch");
    }
    m_kernelRelease = QSysInfo::kernelVersion();

    QProcess findmntProc;
    findmntProc.start(QStringLiteral("findmnt"), {QStringLiteral("-no"), QStringLiteral("SOURCE,FSTYPE"), QStringLiteral("/")});
    m_isSdBoot = false;
    m_rootSource.clear();
    m_rootFstype.clear();
    if (findmntProc.waitForFinished(1500) && findmntProc.exitStatus() == QProcess::NormalExit && findmntProc.exitCode() == 0) {
        const QStringList parts = QString::fromUtf8(findmntProc.readAllStandardOutput()).trimmed().split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (!parts.isEmpty()) {
            m_rootSource = parts[0];
            const int bracketIdx = m_rootSource.indexOf(QLatin1Char('['));
            if (bracketIdx > 0) {
                m_rootSource = m_rootSource.left(bracketIdx);
            }
            if (m_rootSource.startsWith(QLatin1String("/dev/mmcblk"))) {
                m_isSdBoot = true;
            } else if (m_rootSource.startsWith(QLatin1String("/dev/"))) {
                QString base = m_rootSource.mid(5);
                if (base.startsWith(QLatin1String("nvme")) || base.startsWith(QLatin1String("loop"))) {
                    base.remove(QRegularExpression(QStringLiteral("p[0-9]+$")));
                } else {
                    base.remove(QRegularExpression(QStringLiteral("[0-9]+$")));
                }
                QFile rem(QStringLiteral("/sys/class/block/%1/removable").arg(base));
                if (rem.open(QIODevice::ReadOnly | QIODevice::Text)) {
                    m_isSdBoot = QString::fromUtf8(rem.readAll()).trimmed() == QLatin1String("1");
                }
            }
        }
        if (parts.size() >= 2) {
            m_rootFstype = parts[1];
        }
    }

    QProcess sessProc;
    sessProc.start(QStringLiteral("/usr/bin/thorch-sessionctl"), {QStringLiteral("status")});
    m_activeSession = QStringLiteral("unknown");
    if (sessProc.waitForFinished(1500) && sessProc.exitStatus() == QProcess::NormalExit && sessProc.exitCode() == 0) {
        const QStringList lines = QString::fromUtf8(sessProc.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            if (line.startsWith(QLatin1String("mode="))) {
                m_activeSession = line.mid(5).trimmed();
                break;
            }
        }
    }

    QProcess bootProc;
    if (geteuid() == 0) {
        bootProc.start(cmdCheckBoot(), {});
    } else {
        bootProc.start(QStringLiteral("pkexec"), {cmdCheckBoot()});
    }
    if (bootProc.waitForFinished(2500) && bootProc.exitStatus() == QProcess::NormalExit && bootProc.exitCode() == 0) {
        m_bootStatusOk = true;
        m_bootStatusText = QString::fromUtf8(bootProc.readAllStandardOutput()).trimmed();
    } else {
        m_bootStatusOk = false;
        const QString err = QString::fromUtf8(bootProc.readAllStandardError()).trimmed();
        m_bootStatusText = err.isEmpty() ? tr("Boot check unavailable") : err;
    }

    m_sshEnabled = serviceActive(QStringLiteral("sshd.service"));
    m_usbNetworkEnabled = serviceActive(QStringLiteral("thorch-usb-gadget.service"));
    m_bazaarAvailable = QFileInfo(QStringLiteral("/usr/bin/bazaar-daemon")).isExecutable()
        || QFileInfo(QStringLiteral("/usr/bin/bazaar")).isExecutable();
    m_waydroidInstalled = QFileInfo(QStringLiteral("/usr/bin/waydroid")).isExecutable();
    m_waydroidInstallerAvailable = QFileInfo(QStringLiteral("/usr/bin/thorch-install-waydroid")).isExecutable();

    {
        QStringList installedProtons;
        const QString homeDir = QDir::homePath();
        const QStringList searchRoots = {
            homeDir + QStringLiteral("/.local/share/Steam/compatibilitytools.d"),
            QStringLiteral("/usr/share/steam/compatibilitytools.d"),
        };
        for (const QString &rootPath : searchRoots) {
            QDir dir(rootPath);
            if (!dir.exists()) {
                continue;
            }
            const QFileInfoList entries = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
            for (const QFileInfo &entry : entries) {
                const QString path = entry.absoluteFilePath();
                if (!QFileInfo(path + QStringLiteral("/proton")).isExecutable()
                    || !QFileInfo::exists(path + QStringLiteral("/files/bin-arm64"))) {
                    continue;
                }
                const QString name = entry.fileName();
                QString label = name;
                if (name == QLatin1String("armada-proton")) {
                    label = QStringLiteral("Armada Proton");
                } else if (name.startsWith(QLatin1String("proton-cachyos"))) {
                    label = QStringLiteral("Proton-CachyOS");
                } else if (name.startsWith(QLatin1String("GE-Proton"))) {
                    label = QStringLiteral("GE-Proton");
                }
                if (!installedProtons.contains(label)) {
                    installedProtons.append(label);
                }
            }
        }
        m_communityProtonSummary = installedProtons.isEmpty()
            ? tr("Not installed yet")
            : installedProtons.join(QStringLiteral(", "));
    }

    QProcess hwProc;
    hwProc.start(QStringLiteral("/usr/bin/thorch-hardwarectl"), {QStringLiteral("status-json")});
    if (hwProc.waitForFinished(1500) && hwProc.exitStatus() == QProcess::NormalExit && hwProc.exitCode() == 0) {
        const QJsonDocument hwDoc = QJsonDocument::fromJson(hwProc.readAllStandardOutput());
        if (hwDoc.isObject()) {
            m_perfProfile = hwDoc.object().value(QStringLiteral("perf_profile")).toString(QStringLiteral("balanced"));
        }
    }

    QFile mouseState(QStringLiteral("/run/thorch/controller-mouse.state"));
    if (mouseState.open(QIODevice::ReadOnly | QIODevice::Text)) {
        m_controllerMouseEnabled = QString::fromUtf8(mouseState.readAll()).trimmed() != QLatin1String("off");
    } else {
        m_controllerMouseEnabled = true;
    }

    m_magneticInstalled = QFileInfo::exists(QStringLiteral("/usr/lib/qt6/plugins/kwin/plugins/thorch_magnetic_mouse.so"));
    refreshMagneticStatus();

    Q_EMIT overviewChanged();
}

void ToolsBackend::setPerfProfile(const QString &profile)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, profile](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            setActionStatus(tr("Performance profile set to %1").arg(profile));
            refreshOverview();
        } else {
            setActionStatus(err.isEmpty() ? tr("Failed to change performance profile") : err);
        }
    });
    proc->start(QStringLiteral("pkexec"), {QStringLiteral("/usr/bin/thorch-hardwarectl"), QStringLiteral("set"), QStringLiteral("profile"), profile});
}

void ToolsBackend::toggleControllerMouse()
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            refreshOverview();
            setActionStatus(tr("Controller desktop mouse %1").arg(m_controllerMouseEnabled ? tr("enabled") : tr("paused")));
        } else {
            setActionStatus(tr("Failed to toggle controller mouse"));
        }
    });
    proc->start(QStringLiteral("/usr/bin/thorch-mousectl"), {QStringLiteral("toggle")});
}

void ToolsBackend::refreshMagneticStatus()
{
    m_magneticInstalled = QFileInfo::exists(QStringLiteral("/usr/lib/qt6/plugins/kwin/plugins/thorch_magnetic_mouse.so"));
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.thorch.MagneticMouse"),
        QStringLiteral("/MagneticMouse"),
        QStringLiteral("org.thorch.MagneticMouse"),
        QStringLiteral("statusJson"));
    QDBusPendingCall call = QDBusConnection::sessionBus().asyncCall(msg, 1500);
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        const QDBusReply<QString> reply = *w;
        if (reply.isValid()) {
            const QJsonDocument magDoc = QJsonDocument::fromJson(reply.value().toUtf8());
            if (magDoc.isObject()) {
                const QJsonObject obj = magDoc.object();
                m_magneticAvailable = true;
                m_magneticPreset = obj.value(QStringLiteral("preset")).toString(
                    obj.value(QStringLiteral("enabled")).toBool(true) ? QStringLiteral("balanced") : QStringLiteral("off"));
                m_magneticClickHaptics = obj.value(QStringLiteral("clickHaptics")).toBool(true);
                m_magneticClickStabilize = obj.value(QStringLiteral("clickStabilize")).toBool(true);
                m_magneticDualScreenPortal = obj.value(QStringLiteral("dualScreenPortal")).toBool(true);
                const QJsonObject scrollObj = obj.value(QStringLiteral("scroll")).toObject();
                m_magneticScrollEnabled = scrollObj.value(QStringLiteral("enabled")).toBool(true);
                m_magneticScrollInverted = scrollObj.value(QStringLiteral("inverted")).toBool(false);
                Q_EMIT overviewChanged();
                return;
            }
        }
        m_magneticAvailable = false;
        Q_EMIT overviewChanged();
    });
}

void ToolsBackend::callMagneticMethod(const QString &method, const QVariantList &args, const QString &successLabel)
{
    if (m_magneticBusy) {
        return;
    }
    m_magneticBusy = true;
    Q_EMIT overviewChanged();

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.thorch.MagneticMouse"),
        QStringLiteral("/MagneticMouse"),
        QStringLiteral("org.thorch.MagneticMouse"),
        method);
    msg.setArguments(args);
    QDBusPendingCall call = QDBusConnection::sessionBus().asyncCall(msg, 1500);
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, successLabel](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        m_magneticBusy = false;
        if (w->isError()) {
            const QString errMsg = w->error().message().trimmed();
            setActionStatus(errMsg.isEmpty() ? tr("Failed to update controller mouse setting") : errMsg);
        } else {
            setActionStatus(successLabel);
        }
        refreshMagneticStatus();
    });
}

void ToolsBackend::setMagneticPreset(const QString &preset)
{
    callMagneticMethod(QStringLiteral("setPreset"), {preset}, tr("Target assist set to %1").arg(preset));
}

void ToolsBackend::setMagneticScrollEnabled(bool enabled)
{
    callMagneticMethod(QStringLiteral("setScrollEnabled"),
                       {enabled},
                       enabled ? tr("Smooth Left Stick scroll enabled")
                               : tr("Smooth Left Stick scroll disabled (discrete step fallback)"));
}

void ToolsBackend::setMagneticScrollInverted(bool inverted)
{
    callMagneticMethod(QStringLiteral("setScrollInverted"),
                       {inverted},
                       inverted ? tr("Inverted scroll direction") : tr("Standard scroll direction"));
}

void ToolsBackend::setMagneticClickHaptics(bool enabled)
{
    callMagneticMethod(QStringLiteral("setClickHaptics"),
                       {enabled},
                       enabled ? tr("Click release haptics enabled") : tr("Click release haptics disabled"));
}

void ToolsBackend::setMagneticClickStabilize(bool enabled)
{
    callMagneticMethod(QStringLiteral("setClickStabilize"),
                       {enabled},
                       enabled ? tr("Click anti-drift enabled") : tr("Click anti-drift disabled"));
}

void ToolsBackend::setMagneticDualScreenPortal(bool enabled)
{
    callMagneticMethod(QStringLiteral("setDualScreenPortal"),
                       {enabled},
                       enabled ? tr("Dual-screen seam portal enabled") : tr("Dual-screen seam portal disabled"));
}

void ToolsBackend::loadMagneticPlugin()
{
    if (m_magneticBusy) {
        return;
    }
    m_magneticBusy = true;
    Q_EMIT overviewChanged();

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Plugins"),
        QStringLiteral("org.kde.KWin.Plugins"),
        QStringLiteral("LoadPlugin"));
    msg.setArguments({QStringLiteral("thorch_magnetic_mouse")});
    QDBusPendingCall call = QDBusConnection::sessionBus().asyncCall(msg, 2000);
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        m_magneticBusy = false;
        const QDBusReply<bool> reply = *w;
        if (reply.isValid() && reply.value()) {
            setActionStatus(tr("Loaded Magnetic Controller Mouse plugin"));
        } else {
            setActionStatus(tr("Failed to load Magnetic Controller Mouse plugin"));
        }
        refreshMagneticStatus();
    });
}

void ToolsBackend::openHardwareSettings()
{
    if (!QProcess::startDetached(QStringLiteral("kcmshell6"), {QStringLiteral("kcm_thorch_hardware")})) {
        setActionStatus(tr("Failed to open Thorch Hardware Settings"));
    }
}

void ToolsBackend::runDisplaySetup()
{
    if (QProcess::startDetached(QStringLiteral("/usr/bin/thorch-display-setup"), {QStringLiteral("--reset")})) {
        setActionStatus(tr("Reset dual-display layout and touch mapping"));
    } else {
        setActionStatus(tr("Failed to run display setup"));
    }
}

void ToolsBackend::switchSession(const QString &mode)
{
    if (QProcess::startDetached(QStringLiteral("/usr/bin/thorch-switch-session"), {mode})) {
        setActionStatus(tr("Switching session to %1...").arg(mode));
    } else {
        setActionStatus(tr("Failed to launch session switcher"));
    }
}

void ToolsBackend::launchFirstboot()
{
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/thorch-firstboot"), {})) {
        setActionStatus(tr("Failed to open Thorch Setup"));
    }
}

void ToolsBackend::rebootSystem()
{
    if (!QProcess::startDetached(QStringLiteral("systemctl"), {QStringLiteral("reboot")})) {
        setActionStatus(tr("Failed to initiate reboot"));
    }
}

void ToolsBackend::probeStorage()
{
    if (m_storageProbing) {
        return;
    }
    m_storageProbing = true;
    m_storageReason.clear();
    Q_EMIT storageChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_storageProbing = false;
        m_storageMode = QStringLiteral("unavailable");
        m_storageReason = tr("Could not probe internal storage (%1)").arg(proc->errorString());
        Q_EMIT storageChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        m_storageProbing = false;

        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
            m_storageMode = QStringLiteral("unavailable");
            m_storageReason = err.isEmpty() ? tr("Internal storage probe failed") : err;
            Q_EMIT storageChanged();
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(proc->readAllStandardOutput());
        if (!doc.isObject()) {
            m_storageMode = QStringLiteral("unavailable");
            m_storageReason = tr("Invalid response from internal storage probe");
            Q_EMIT storageChanged();
            return;
        }
        const QJsonObject obj = doc.object();
        m_storageMode = obj.value(QStringLiteral("mode")).toString(QStringLiteral("unavailable"));
        m_storageDisk = obj.value(QStringLiteral("disk")).toString();
        m_storageBootDevice = obj.value(QStringLiteral("boot_device")).toString();
        m_storageRootDevice = obj.value(QStringLiteral("root_device")).toString();
        m_storagePostUserdataFreeMib = obj.value(QStringLiteral("post_userdata_free_mib")).toInt();
        m_storageUserdataOrigGib = obj.value(QStringLiteral("userdata_orig_gib")).toInt();
        m_storageUserdataMinGib = qMax(1, obj.value(QStringLiteral("userdata_min_gib")).toInt(1));
        m_storageUserdataMaxGib = obj.value(QStringLiteral("userdata_max_gib")).toInt();
        m_storageUserdataDefaultGib = obj.value(QStringLiteral("userdata_default_gib")).toInt(m_storageUserdataMinGib);
        m_storageReason = obj.value(QStringLiteral("reason")).toString();
        Q_EMIT storageChanged();
    });

    proc->start(QStringLiteral("pkexec"), {cmdInstallInternal(), QStringLiteral("--probe-json")});
}

void ToolsBackend::appendInstallLog(const QString &chunk)
{
    const QStringList lines = chunk.split(QRegularExpression(QStringLiteral("[\\r\\n]+")), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QString trimmed = line.trimmed();
        if (trimmed.isEmpty()) {
            continue;
        }
        if (trimmed.startsWith(QLatin1String(":: thorch-install phase="))) {
            const QString phase = trimmed.mid(24).trimmed();
            const double nextProgress = progressForInstallPhase(phase);
            if (nextProgress >= 0.0) {
                m_installProgress = nextProgress;
            }
            m_installPhase = labelForInstallPhase(phase);
            continue;
        }
        m_installLines.append(trimmed);
        if (m_installLines.size() > 200) {
            m_installLines.removeFirst();
        }
    }
    m_installLog = m_installLines.join(QLatin1Char('\n'));
    Q_EMIT installChanged();
}

void ToolsBackend::startInternalInstall(int userdataKeepGib)
{
    if (m_installRunning) {
        return;
    }
    if (m_storageMode != QLatin1String("reuse_existing")
        && m_storageMode != QLatin1String("reuse_post_userdata")
        && m_storageMode != QLatin1String("shrink_userdata")) {
        m_installError = m_storageReason.isEmpty() ? tr("No valid internal install target available.") : m_storageReason;
        Q_EMIT installChanged();
        return;
    }

    m_installRunning = true;
    m_installSucceeded = false;
    m_installPhase = tr("Authenticating and starting installer...");
    m_installProgress = 0.05;
    m_installLines.clear();
    m_installLog.clear();
    m_installError.clear();
    Q_EMIT installChanged();

    QStringList args{cmdInstallInternal(), QStringLiteral("--yes"), QStringLiteral("--progress")};
    if (m_storageMode == QLatin1String("reuse_post_userdata")) {
        args << QStringLiteral("--create-from-userdata");
    } else if (m_storageMode == QLatin1String("shrink_userdata")) {
        args << QStringLiteral("--create-from-userdata")
             << QStringLiteral("--userdata-keep-gib")
             << QString::number(qBound(m_storageUserdataMinGib, userdataKeepGib, qMax(m_storageUserdataMinGib, m_storageUserdataMaxGib)));
    }

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("THORCH_INSTALL_PROGRESS"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);

    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        appendInstallLog(QString::fromUtf8(proc->readAllStandardOutput()));
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_installRunning = false;
        m_installError = tr("Failed to launch installer (%1)").arg(proc->errorString());
        Q_EMIT installChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            appendInstallLog(tail);
        }
        proc->deleteLater();
        m_installRunning = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_installSucceeded = true;
            m_installProgress = 1.0;
            m_installPhase = tr("Internal install complete — ready to reboot");
        } else {
            m_installSucceeded = false;
            m_installError = tr("Internal installation failed (exit code %1). Check log below.").arg(exitCode);
        }
        Q_EMIT installChanged();
    });

    proc->start(QStringLiteral("pkexec"), args);
}

void ToolsBackend::refreshAbl()
{
    if (m_ablBusy) {
        return;
    }
    m_ablBusy = true;
    m_ablError.clear();
    Q_EMIT ablChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_ablBusy = false;
        m_ablError = tr("Unable to query OpenABL status (%1)").arg(proc->errorString());
        Q_EMIT ablChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        m_ablBusy = false;
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
            m_ablError = err.isEmpty() ? tr("OpenABL status unavailable") : err;
            Q_EMIT ablChanged();
            return;
        }
        const QStringList lines = QString::fromUtf8(proc->readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq <= 0) {
                continue;
            }
            const QString k = line.left(eq).trimmed();
            const QString v = line.mid(eq + 1).trimmed();
            if (k == QLatin1String("state")) {
                m_ablState = v;
            } else if (k == QLatin1String("running_openabl")) {
                m_ablRunningVersion = v;
            } else if (k == QLatin1String("shipped_version")) {
                m_ablShippedVersion = v;
            } else if (k == QLatin1String("needs_openabl")) {
                m_ablNeedsUpdate = (v == QLatin1String("1"));
            } else if (k == QLatin1String("current_a")) {
                m_ablCurrentA = v;
            } else if (k == QLatin1String("current_b")) {
                m_ablCurrentB = v;
            } else if (k == QLatin1String("shipped_sum")) {
                m_ablShippedSum = v;
            }
        }
        Q_EMIT ablChanged();
    });

    proc->start(QStringLiteral("pkexec"), {cmdUpdateAbl(), QStringLiteral("--status")});
}

void ToolsBackend::runAblAction(const QStringList &args, const QString &busyLabel)
{
    if (m_ablBusy) {
        return;
    }
    m_ablBusy = true;
    m_ablError.clear();
    m_ablLog = busyLabel;
    Q_EMIT ablChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_ablBusy = false;
        m_ablError = proc->errorString();
        Q_EMIT ablChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        proc->deleteLater();
        m_ablBusy = false;
        if (!out.isEmpty()) {
            m_ablLog = out;
        }
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            m_ablError = out.isEmpty() ? tr("Command failed (exit %1)").arg(exitCode) : out;
            Q_EMIT ablChanged();
            return;
        }
        Q_EMIT ablChanged();
        refreshAbl();
        refreshOverview();
    });

    proc->start(QStringLiteral("pkexec"), args);
}

void ToolsBackend::verifyBoot()
{
    runAblAction({cmdCheckBoot()}, tr("Verifying /boot BLS & OpenABL files..."));
}

void ToolsBackend::stageOpenAbl()
{
    runAblAction({cmdUpdateAbl(), QStringLiteral("--stage"), QStringLiteral("--yes")}, tr("Staging OpenABL update..."));
}

void ToolsBackend::flashOpenAblDirect()
{
    runAblAction({cmdUpdateAbl(), QStringLiteral("--direct"), QStringLiteral("--yes")}, tr("Backing up abl_a/abl_b and flashing OpenABL..."));
}

void ToolsBackend::refreshGamepad()
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray raw = proc->readAllStandardOutput();
        proc->deleteLater();
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            m_padAvailable = false;
            Q_EMIT padChanged();
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(raw);
        if (!doc.isObject()) {
            return;
        }
        const QJsonObject obj = doc.object();
        m_padAvailable = obj.value(QStringLiteral("available")).toBool();
        m_padDriver = obj.value(QStringLiteral("driver")).toString();
        m_padSaved = obj.value(QStringLiteral("saved")).toBool();
        m_padDefaultsRecorded = obj.value(QStringLiteral("defaults_recorded")).toBool();
        Q_EMIT padChanged();
    });
    proc->start(cmdGamepadCalibration(), {QStringLiteral("status"), QStringLiteral("--json")});
}

void ToolsBackend::applyPadJson(const QJsonObject &obj)
{
    if (obj.contains(QStringLiteral("live")) && obj.value(QStringLiteral("live")).isObject()) {
        const QJsonObject live = obj.value(QStringLiteral("live")).toObject();
        m_padLx = live.value(QStringLiteral("lx")).toDouble();
        m_padLy = live.value(QStringLiteral("ly")).toDouble();
        m_padRx = live.value(QStringLiteral("rx")).toDouble();
        m_padRy = live.value(QStringLiteral("ry")).toDouble();
        m_padLt = live.value(QStringLiteral("lt")).toDouble();
        m_padRt = live.value(QStringLiteral("rt")).toDouble();
    }
    if (obj.contains(QStringLiteral("phase"))) {
        m_padPhase = obj.value(QStringLiteral("phase")).toString();
    }
    if (obj.contains(QStringLiteral("step"))) {
        m_padStep = obj.value(QStringLiteral("step")).toInt();
    }
    if (obj.contains(QStringLiteral("steps"))) {
        m_padSteps = obj.value(QStringLiteral("steps")).toInt();
    }
    if (obj.contains(QStringLiteral("control"))) {
        m_padControl = obj.value(QStringLiteral("control")).toString();
    }
    if (obj.contains(QStringLiteral("kind"))) {
        m_padKind = obj.value(QStringLiteral("kind")).toString();
    }
    if (obj.contains(QStringLiteral("direction"))) {
        m_padDirection = obj.value(QStringLiteral("direction")).toString();
    }
    if (obj.contains(QStringLiteral("stage"))) {
        m_padStage = obj.value(QStringLiteral("stage")).toString();
    }
    if (obj.contains(QStringLiteral("progress"))) {
        m_padHoldProgress = obj.value(QStringLiteral("progress")).toDouble();
    }
    if (obj.contains(QStringLiteral("warning"))) {
        m_padMessage = obj.value(QStringLiteral("warning")).toString();
    }
    Q_EMIT padChanged();
}

void ToolsBackend::parsePadOutput(const QString &chunk)
{
    m_padOutBuffer += chunk;
    int idx = -1;
    while ((idx = m_padOutBuffer.indexOf(QLatin1Char('\n'))) >= 0) {
        const QString line = m_padOutBuffer.left(idx).trimmed();
        m_padOutBuffer = m_padOutBuffer.mid(idx + 1);
        if (!line.startsWith(QLatin1String("THORCH:"))) {
            continue;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(line.mid(7).toUtf8());
        if (doc.isObject()) {
            applyPadJson(doc.object());
        }
    }
}

void ToolsBackend::startCalibration()
{
    if (m_padBusy) {
        return;
    }
    m_padBusy = true;
    m_padPhase = QStringLiteral("capture");
    m_padStep = 0;
    m_padHoldProgress = 0.0;
    m_padMessage.clear();
    m_padError.clear();
    m_padOutBuffer.clear();
    Q_EMIT padChanged();

    auto *proc = new QProcess(this);
    m_padProc = proc;
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        parsePadOutput(QString::fromUtf8(proc->readAllStandardOutput()));
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        m_padHeartbeatTimer.stop();
        proc->deleteLater();
        m_padBusy = false;
        m_padPhase.clear();
        m_padError = tr("Failed to launch gamepad calibration (%1)").arg(proc->errorString());
        Q_EMIT padChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        m_padHeartbeatTimer.stop();
        parsePadOutput(QString::fromUtf8(proc->readAllStandardOutput()));
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_padBusy = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            if (m_padPhase == QLatin1String("saved")) {
                m_padMessage = tr("Calibration saved and applied.");
            } else if (m_padPhase == QLatin1String("discarded")) {
                m_padMessage = tr("Calibration discarded; previous ranges kept.");
            }
            m_padPhase.clear();
        } else {
            m_padPhase.clear();
            m_padError = err.isEmpty() ? tr("Calibration stopped (exit %1)").arg(exitCode) : err;
        }
        Q_EMIT padChanged();
        refreshGamepad();
    });

    m_padHeartbeatTimer.start();
    proc->start(QStringLiteral("pkexec"), {cmdGamepadCalibration(), QStringLiteral("calibrate")});
}

void ToolsBackend::saveCalibration()
{
    if (m_padProc && m_padProc->state() == QProcess::Running) {
        m_padProc->write("save\n");
    }
}

void ToolsBackend::discardCalibration()
{
    m_padHeartbeatTimer.stop();
    if (m_padProc && m_padProc->state() == QProcess::Running) {
        m_padProc->write("discard\n");
        m_padProc->closeWriteChannel();
    }
}

void ToolsBackend::runGamepadOneShot(const QStringList &args, const QString &successMessage)
{
    if (m_padBusy) {
        return;
    }
    m_padBusy = true;
    m_padError.clear();
    m_padMessage.clear();
    Q_EMIT padChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_padBusy = false;
        m_padError = proc->errorString();
        Q_EMIT padChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, successMessage](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_padBusy = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_padMessage = successMessage;
        } else {
            m_padError = err.isEmpty() ? tr("Gamepad command failed (exit %1)").arg(exitCode) : err;
        }
        Q_EMIT padChanged();
        refreshGamepad();
    });

    proc->start(QStringLiteral("pkexec"), args);
}

void ToolsBackend::resetCalibration()
{
    runGamepadOneShot({cmdGamepadCalibration(), QStringLiteral("reset")}, tr("Reset gamepad calibration to driver defaults."));
}

void ToolsBackend::recoverCalibration()
{
    runGamepadOneShot({cmdGamepadCalibration(), QStringLiteral("recover")}, tr("Re-applied saved gamepad calibration."));
}

void ToolsBackend::openGamepadTester()
{
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/thorch-start-gamepad-tester"), {})) {
        setActionStatus(tr("Failed to open Gamepad Tester"));
    }
}

void ToolsBackend::launchInTerminal(const QString &program)
{
    if (QFileInfo(QStringLiteral("/usr/bin/konsole")).isExecutable()) {
        if (QProcess::startDetached(QStringLiteral("/usr/bin/konsole"), {QStringLiteral("--hold"), QStringLiteral("-e"), program})) {
            setActionStatus(tr("Launched %1 in terminal").arg(program));
            return;
        }
    }
    setActionStatus(tr("Unable to open terminal for %1").arg(program));
}

void ToolsBackend::launchBazaar()
{
    const QString bin = QFileInfo(QStringLiteral("/usr/bin/bazaar-daemon")).isExecutable()
        ? QStringLiteral("/usr/bin/bazaar-daemon")
        : QStringLiteral("/usr/bin/bazaar");
    if (!QProcess::startDetached(bin, {})) {
        setActionStatus(tr("Failed to open Bazaar"));
    }
}

void ToolsBackend::launchSteam()
{
    QProcess proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("THORCH_STEAM_USE_GAMESCOPE"), QStringLiteral("0"));
    proc.setProcessEnvironment(env);
    proc.setProgram(QStringLiteral("/usr/bin/thorch-start-steam-arm64"));
    if (!proc.startDetached()) {
        setActionStatus(tr("Failed to start Steam"));
    }
}

void ToolsBackend::installGamingStack()
{
    startBootstrap(QStringLiteral("steam"), false);
}

void ToolsBackend::installCommunityProton()
{
    startBootstrap(QStringLiteral("proton"), false);
}

void ToolsBackend::launchHeroic()
{
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/thorch-start-heroic"), {})) {
        setActionStatus(tr("Failed to start Heroic"));
    }
}

void ToolsBackend::installHeroic()
{
    startBootstrap(QStringLiteral("heroic"), false);
}

void ToolsBackend::installWaydroid()
{
    launchInTerminal(QStringLiteral("/usr/bin/thorch-install-waydroid"));
}

void ToolsBackend::launchSteamOsMode()
{
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/thorch-steamos-mode"), {QStringLiteral("start")})) {
        setActionStatus(tr("Failed to start SteamOS Mode"));
    }
}

void ToolsBackend::runQuicksettingToggle(const QString &setting, const QString &label)
{
    if (m_serviceToggleBusy) {
        return;
    }
    m_serviceToggleBusy = true;
    Q_EMIT overviewChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc, label](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_serviceToggleBusy = false;
        setActionStatus(tr("Failed to toggle %1").arg(label));
        Q_EMIT overviewChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, label](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_serviceToggleBusy = false;
        refreshOverview();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            setActionStatus(tr("Updated %1").arg(label));
        } else {
            setActionStatus(err.isEmpty() ? tr("Failed to toggle %1").arg(label) : err);
        }
    });
    proc->start(QStringLiteral("/usr/bin/thorch-quicksetting-toggle"), {setting, QStringLiteral("toggle")});
}

void ToolsBackend::toggleSsh()
{
    runQuicksettingToggle(QStringLiteral("ssh"), tr("SSH Server"));
}

void ToolsBackend::toggleUsbNetwork()
{
    runQuicksettingToggle(QStringLiteral("usb"), tr("USB Gadget Network"));
}

void ToolsBackend::appendBootstrapLog(const QString &chunk)
{
    const QStringList lines = chunk.split(QRegularExpression(QStringLiteral("[\\r\\n]+")), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QString trimmed = line.trimmed();
        if (trimmed.isEmpty()) {
            continue;
        }
        m_bootstrapLines.append(trimmed);
        if (m_bootstrapLines.size() > 250) {
            m_bootstrapLines.removeFirst();
        }
    }
    m_bootstrapLog = m_bootstrapLines.join(QLatin1Char('\n'));
    Q_EMIT bootstrapChanged();
}

void ToolsBackend::startBootstrap(const QString &target, bool exitOnSuccess)
{
    if (m_bootstrapRunning) {
        return;
    }
    m_bootstrapQueue.clear();
    m_bootstrapExitOnSuccess = exitOnSuccess;
    m_bootstrapRunning = true;
    m_bootstrapSucceeded = false;
    m_bootstrapLines.clear();
    m_bootstrapLog.clear();
    m_bootstrapError.clear();
    m_bootstrapProgress = 0.06;

    if (target == QLatin1String("heroic")) {
        m_bootstrapTitle = tr("Setting up Heroic Games Launcher");
        QStringList heroicArgs;
        if (!exitOnSuccess) {
            heroicArgs << QStringLiteral("--force");
        }
        m_bootstrapQueue.append({
            tr("Downloading and installing Heroic Games Launcher (ARM64)..."),
            QStringLiteral("/usr/bin/thorch-install-heroic-arm64"),
            heroicArgs,
            0.12,
            0.96,
        });
    } else if (target == QLatin1String("proton")) {
        m_bootstrapTitle = tr("Setting up Community ARM64 Proton");
        m_bootstrapQueue.append({
            tr("Installing Armada Proton, Proton-CachyOS, and GE-Proton (ARM64)..."),
            QStringLiteral("/usr/bin/thorch-install-proton-community"),
            {},
            0.10,
            0.96,
        });
    } else {
        m_bootstrapTitle = tr("Setting up Steam + FEX + Proton");
        m_bootstrapQueue.append({
            tr("Step 1/3: Fetching compressed FEX ArchLinux SquashFS rootfs..."),
            QStringLiteral("/usr/bin/thorch-install-fex"),
            {},
            0.06,
            0.34,
        });
        m_bootstrapQueue.append({
            tr("Step 2/3: Installing Steam ARM64 runtime and launcher..."),
            QStringLiteral("/usr/bin/thorch-install-steam-arm64"),
            {QStringLiteral("--yes"), QStringLiteral("--skip-proton")},
            0.36,
            0.64,
        });
        m_bootstrapQueue.append({
            tr("Step 3/3: Installing Community ARM64 Protons (Armada, CachyOS, GE)..."),
            QStringLiteral("/usr/bin/thorch-install-proton-community"),
            {},
            0.66,
            0.96,
        });
    }

    Q_EMIT bootstrapChanged();
    runNextBootstrapStep();
}

void ToolsBackend::runNextBootstrapStep()
{
    if (m_bootstrapQueue.isEmpty()) {
        m_bootstrapRunning = false;
        m_bootstrapSucceeded = true;
        m_bootstrapProgress = 1.0;
        m_bootstrapStepLabel = tr("Setup complete!");
        Q_EMIT bootstrapChanged();
        refreshOverview();
        if (m_bootstrapExitOnSuccess) {
            m_bootstrapStepLabel = tr("Setup complete! Launching...");
            Q_EMIT bootstrapChanged();
            QTimer::singleShot(800, this, [this]() {
                Q_EMIT bootstrapExitRequested(0);
            });
        }
        return;
    }

    const BootstrapStep step = m_bootstrapQueue.takeFirst();
    m_bootstrapStepLabel = step.label;
    m_bootstrapProgress = step.startProgress;
    appendBootstrapLog(QStringLiteral("==> ") + step.label);

    auto *proc = new QProcess(this);
    m_bootstrapProc = proc;
    proc->setProcessChannelMode(QProcess::MergedChannels);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("THORCH_PROTON_BEST_EFFORT"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);
    proc->setChildProcessModifier([]() {
        ::setsid();
    });
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc, step]() {
        appendBootstrapLog(QString::fromUtf8(proc->readAllStandardOutput()));
        if (m_bootstrapProgress < step.endProgress - 0.04) {
            m_bootstrapProgress = qMin(step.endProgress - 0.04, m_bootstrapProgress + 0.015);
            Q_EMIT bootstrapChanged();
        }
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_bootstrapRunning = false;
        m_bootstrapSucceeded = false;
        m_bootstrapQueue.clear();
        m_bootstrapError = tr("Failed to run setup step (%1)").arg(proc->errorString());
        Q_EMIT bootstrapChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, step](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            appendBootstrapLog(tail);
        }
        proc->deleteLater();
        if (!m_bootstrapRunning) {
            return;
        }
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_bootstrapProgress = step.endProgress;
            Q_EMIT bootstrapChanged();
            runNextBootstrapStep();
        } else {
            m_bootstrapRunning = false;
            m_bootstrapSucceeded = false;
            m_bootstrapQueue.clear();
            m_bootstrapError = tr("Setup failed (exit code %1). Check details below.").arg(exitCode);
            Q_EMIT bootstrapChanged();
        }
    });

    proc->start(step.program, step.args);
}

void ToolsBackend::cancelBootstrap()
{
    m_bootstrapQueue.clear();
    m_bootstrapRunning = false;
    if (m_bootstrapProc && m_bootstrapProc->state() == QProcess::Running) {
        const qint64 pid = m_bootstrapProc->processId();
        if (pid > 0) {
            ::kill(-static_cast<pid_t>(pid), SIGTERM);
            QPointer<QProcess> procRef = m_bootstrapProc;
            QTimer::singleShot(1200, this, [procRef, pid]() {
                if (procRef && procRef->state() == QProcess::Running) {
                    ::kill(-static_cast<pid_t>(pid), SIGKILL);
                }
            });
        } else {
            m_bootstrapProc->terminate();
        }
    }
    m_bootstrapError = tr("Setup cancelled.");
    Q_EMIT bootstrapChanged();
    if (m_bootstrapExitOnSuccess) {
        Q_EMIT bootstrapExitRequested(1);
    }
}

void ToolsBackend::refreshOta()
{
    m_otaAvailable = QFileInfo::exists(cmdUpdate());
    if (!m_otaAvailable) {
        m_otaSnapshotsSupported = false;
        m_otaSnapshotsReason = tr("OTA updater package (thorch-updater) is not installed on this image.");
        Q_EMIT otaChanged();
        return;
    }

    // Channel & base mode (read-only; runs without elevation)
    if (QFileInfo::exists(cmdChannel())) {
        auto *proc = new QProcess(this);
        connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                proc->deleteLater();
            }
        });
        connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
            const QByteArray out = proc->readAllStandardOutput();
            proc->deleteLater();
            if (exitStatus == QProcess::NormalExit && exitCode == 0) {
                const QJsonDocument doc = QJsonDocument::fromJson(out);
                if (doc.isObject()) {
                    const QJsonObject obj = doc.object();
                    m_otaChannel = obj.value(QStringLiteral("channel")).toString(QStringLiteral("nightly"));
                    m_otaBaseMode = obj.value(QStringLiteral("base_mode")).toString(QStringLiteral("rolling"));
                    m_otaBaseSnapshot = obj.value(QStringLiteral("base_snapshot")).toString(QStringLiteral("0"));
                    Q_EMIT otaChanged();
                }
            }
        });
        proc->start(cmdChannel(), {QStringLiteral("status"), QStringLiteral("--json")});
    }

    refreshOtaSnapshots();
    pollOtaUpdateStatus();
}

void ToolsBackend::refreshOtaSnapshots()
{
    if (m_otaSnapshotsRefreshing) {
        return;
    }
    if (!QFileInfo::exists(cmdSnapshots())) {
        m_otaSnapshotsSupported = false;
        m_otaSnapshotsReason = tr("Snapshot tooling (thorch-snapshots) is not installed.");
        m_otaSnapshots.clear();
        Q_EMIT otaChanged();
        return;
    }
    m_otaSnapshotsRefreshing = true;

    auto *statusProc = new QProcess(this);
    connect(statusProc, &QProcess::errorOccurred, this, [this, statusProc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        statusProc->deleteLater();
        m_otaSnapshotsRefreshing = false;
        m_otaSnapshotsSupported = false;
        m_otaSnapshotsReason = tr("Unable to inspect snapshots (%1).").arg(statusProc->errorString());
        Q_EMIT otaChanged();
    });
    connect(statusProc, &QProcess::finished, this, [this, statusProc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray out = statusProc->readAllStandardOutput();
        const QString err = QString::fromUtf8(statusProc->readAllStandardError()).trimmed();
        statusProc->deleteLater();
        m_otaSnapshotsRefreshing = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            const QJsonDocument doc = QJsonDocument::fromJson(out);
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                m_otaSnapshotsSupported = obj.value(QStringLiteral("supported")).toBool(false);
                m_otaRollbackPending = obj.value(QStringLiteral("rollback_pending")).toBool(false);
                m_otaRolledBackFrom = obj.value(QStringLiteral("rolled_back_from")).toString();
                if (obj.value(QStringLiteral("reboot_required")).toBool(false)) {
                    m_otaRebootRequired = true;
                }
                if (!m_otaSnapshotsSupported) {
                    const QString fs = obj.value(QStringLiteral("fstype")).toString(QStringLiteral("unknown"));
                    if (fs != QLatin1String("btrfs")) {
                        m_otaSnapshotsReason = tr("Snapshots require a Btrfs subvolume root (current filesystem: %1).").arg(fs);
                    } else {
                        m_otaSnapshotsReason = tr("This Btrfs root uses the legacy flat layout without @snapshots. Fresh installs enable automatic rollback.");
                    }
                } else {
                    m_otaSnapshotsReason.clear();
                }
                Q_EMIT otaChanged();
                return;
            }
        }
        m_otaSnapshotsSupported = false;
        m_otaSnapshotsReason = err.isEmpty()
            ? tr("Unable to query snapshot status (exit %1).").arg(exitCode)
            : err;
        Q_EMIT otaChanged();
    });
    statusProc->start(QStringLiteral("pkexec"), {cmdSnapshots(), QStringLiteral("status"), QStringLiteral("--json")});

    auto *listProc = new QProcess(this);
    connect(listProc, &QProcess::errorOccurred, this, [listProc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            listProc->deleteLater();
        }
    });
    connect(listProc, &QProcess::finished, this, [this, listProc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray out = listProc->readAllStandardOutput();
        listProc->deleteLater();
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            const QJsonDocument doc = QJsonDocument::fromJson(out);
            if (doc.isArray()) {
                QVariantList reversed;
                const QJsonArray arr = doc.array();
                for (int i = arr.size() - 1; i >= 0; --i) {
                    if (arr.at(i).isObject()) {
                        reversed.append(arr.at(i).toObject().toVariantMap());
                    }
                }
                m_otaSnapshots = reversed;
                Q_EMIT otaChanged();
            }
        }
    });
    listProc->start(QStringLiteral("pkexec"), {cmdSnapshots(), QStringLiteral("list"), QStringLiteral("--json")});
}

void ToolsBackend::pollOtaUpdateStatus()
{
    if (!m_otaAvailable || m_otaApplying) {
        return;
    }
    if (m_otaPollProc && m_otaPollProc->state() != QProcess::NotRunning) {
        return;
    }

    auto *proc = new QProcess(this);
    const quint64 gen = ++m_otaPollGeneration;
    m_otaPollProc = proc;
    connect(proc, &QProcess::errorOccurred, this, [this, proc, gen](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        if (m_otaPollProc == proc) {
            m_otaPollProc = nullptr;
        }
        proc->deleteLater();
        if (m_otaApplying || gen != m_otaPollGeneration) {
            return;
        }
        m_otaPollTimer.stop();
        m_otaUpdating = false;
        m_otaError = tr("Unable to poll update status (%1).").arg(proc->errorString());
        Q_EMIT otaChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, gen](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray out = proc->readAllStandardOutput();
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        if (m_otaPollProc == proc) {
            m_otaPollProc = nullptr;
        }
        proc->deleteLater();
        if (m_otaApplying || gen != m_otaPollGeneration) {
            return;
        }
        auto handlePollFailure = [this, exitCode, &err]() {
            ++m_otaPollFailures;
            if (exitCode == 126 || exitCode == 127 || m_otaPollFailures >= 3) {
                m_otaPollTimer.stop();
                m_otaUpdating = false;
                m_otaError = err.isEmpty()
                    ? tr("Unable to poll update status (exit %1).").arg(exitCode)
                    : err;
                Q_EMIT otaChanged();
            }
        };
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            handlePollFailure();
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(out);
        if (!doc.isObject()) {
            handlePollFailure();
            return;
        }
        m_otaPollFailures = 0;
        const QJsonObject obj = doc.object();
        const bool wasUpdating = m_otaUpdating;
        m_otaUpdating = obj.value(QStringLiteral("running")).toBool(false);
        const bool interrupted = obj.value(QStringLiteral("interrupted")).toBool(false);
        const QJsonValue codeVal = obj.value(QStringLiteral("exit_code"));
        m_otaUpdateExitCode = codeVal.isNull() ? -999 : codeVal.toInt(-1);
        m_otaUpdateLog = obj.value(QStringLiteral("log")).toString();
        m_otaRebootRequired = obj.value(QStringLiteral("reboot_required")).toBool(false);
        m_otaRollbackPending = obj.value(QStringLiteral("rollback_pending")).toBool(false);

        if (m_otaUpdating) {
            if (!m_otaPollTimer.isActive()) {
                m_otaPollTimer.start();
            }
        } else {
            m_otaPollTimer.stop();
            if (interrupted) {
                m_otaError = tr("Previous update was interrupted unexpectedly. Review the log below or retry.");
            } else if (m_otaUpdateExitCode != -999 && m_otaUpdateExitCode != 0) {
                m_otaError = tr("Update finished with exit code %1. Review the log below.").arg(m_otaUpdateExitCode);
            } else if (wasUpdating && m_otaUpdateExitCode == 0) {
                m_otaPendingUpdates.clear();
                m_otaKernelUpdate = false;
                m_otaError.clear();
                setActionStatus(tr("System updates installed successfully."));
            }
            if (wasUpdating) {
                refreshOverview();
                refreshOtaSnapshots();
            }
        }
        Q_EMIT otaChanged();
    });
    // Use pkexec (allowlisted passwordlessly in 51-thorch-update.rules) so
    // btrfs subvolume show/get-default accurately report rollback_pending.
    proc->start(QStringLiteral("pkexec"), {cmdUpdate(), QStringLiteral("--status"), QStringLiteral("--json")});
}

void ToolsBackend::checkOtaUpdates()
{
    if (!m_otaAvailable || m_otaChecking || m_otaUpdating || m_otaApplying || m_otaChannelBusy) {
        return;
    }
    m_otaChecking = true;
    m_otaError.clear();
    Q_EMIT otaChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_otaChecking = false;
        m_otaError = tr("Failed to run thorch-update: %1").arg(proc->errorString());
        Q_EMIT otaChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray out = proc->readAllStandardOutput();
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_otaChecking = false;
        m_otaCheckedOnce = true;

        const QJsonDocument doc = QJsonDocument::fromJson(out);
        if (doc.isObject()) {
            const QJsonObject obj = doc.object();
            if (!obj.value(QStringLiteral("ok")).toBool(false)) {
                m_otaError = obj.value(QStringLiteral("error")).toString(err.isEmpty() ? tr("Update check failed.") : err);
                Q_EMIT otaChanged();
                return;
            }
            m_otaChannel = obj.value(QStringLiteral("channel")).toString(m_otaChannel);
            m_otaBaseMode = obj.value(QStringLiteral("base_mode")).toString(m_otaBaseMode);
            m_otaBaseSnapshot = obj.value(QStringLiteral("base_snapshot")).toString(m_otaBaseSnapshot);
            m_otaKernelUpdate = obj.value(QStringLiteral("kernel_update")).toBool(false);
            m_otaRebootRequired = obj.value(QStringLiteral("reboot_required")).toBool(false);
            m_otaRollbackPending = obj.value(QStringLiteral("rollback_pending")).toBool(false);

            QVariantList updates;
            const QJsonArray arr = obj.value(QStringLiteral("updates")).toArray();
            for (const QJsonValue &val : arr) {
                if (val.isObject()) {
                    updates.append(val.toObject().toVariantMap());
                }
            }
            m_otaPendingUpdates = updates;
            m_otaError.clear();
            setActionStatus(updates.isEmpty() ? tr("Thorch is up to date.") : tr("%1 update(s) available.").arg(updates.size()));
            Q_EMIT otaChanged();
            return;
        }

        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            m_otaError = err.isEmpty() ? tr("Update check failed (exit %1).").arg(exitCode) : err;
        } else {
            m_otaError = tr("Unexpected response from thorch-update.");
        }
        Q_EMIT otaChanged();
    });
    proc->start(QStringLiteral("pkexec"), {cmdUpdate(), QStringLiteral("--check"), QStringLiteral("--json")});
}

void ToolsBackend::startOtaUpdate(bool force)
{
    if (!m_otaAvailable || m_otaUpdating || m_otaApplying || m_otaRollbackBusy || m_otaChannelBusy) {
        return;
    }
    m_otaError.clear();
    m_otaUpdateExitCode = -999;
    m_otaPollFailures = 0;
    ++m_otaPollGeneration;
    m_otaPollProc = nullptr;
    m_otaApplying = true;
    m_otaUpdating = true;
    m_otaPollTimer.stop();
    Q_EMIT otaChanged();

    QStringList args{cmdUpdate(), QStringLiteral("--apply")};
    if (force) {
        args.append(QStringLiteral("--force"));
    }

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_otaApplying = false;
        m_otaUpdating = false;
        m_otaError = tr("Failed to launch updater (%1).").arg(proc->errorString());
        Q_EMIT otaChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_otaApplying = false;
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            m_otaUpdating = false;
            m_otaError = err.isEmpty() ? tr("Could not start update (exit %1).").arg(exitCode) : err;
            Q_EMIT otaChanged();
            return;
        }
        m_otaPollTimer.start();
        pollOtaUpdateStatus();
    });
    proc->start(QStringLiteral("pkexec"), args);
}

void ToolsBackend::switchOtaChannel(const QString &channel)
{
    if (channel != QLatin1String("nightly") && channel != QLatin1String("stable")) {
        return;
    }
    if (m_otaUpdating || m_otaApplying || m_otaChecking || m_otaRollbackBusy || m_otaRollbackPending || m_otaChannelBusy || channel == m_otaChannel) {
        return;
    }
    m_otaChannelBusy = true;
    m_otaError.clear();
    Q_EMIT otaChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_otaChannelBusy = false;
        m_otaError = tr("Failed to launch channel switcher (%1).").arg(proc->errorString());
        Q_EMIT otaChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, channel](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_otaChannelBusy = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_otaChannel = channel;
            m_otaPendingUpdates.clear();
            m_otaCheckedOnce = false;
            setActionStatus(tr("Switched OTA channel to %1.").arg(channel));
            Q_EMIT otaChanged();
            refreshOta();
        } else {
            m_otaError = err.isEmpty() ? tr("Failed to switch channel (exit %1).").arg(exitCode) : err;
            Q_EMIT otaChanged();
        }
    });
    proc->start(QStringLiteral("pkexec"), {cmdChannel(), QStringLiteral("set-channel"), channel});
}

void ToolsBackend::rollbackToSnapshot(const QString &snapshotId)
{
    static const QRegularExpression idRe(QStringLiteral("^[0-9]{4,}$"));
    if (!idRe.match(snapshotId).hasMatch() || m_otaRollbackBusy || m_otaUpdating || m_otaApplying || m_otaChannelBusy) {
        return;
    }
    m_otaRollbackBusy = true;
    m_otaError.clear();
    Q_EMIT otaChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        proc->deleteLater();
        m_otaRollbackBusy = false;
        m_otaError = tr("Failed to launch rollback helper (%1).").arg(proc->errorString());
        Q_EMIT otaChanged();
    });
    connect(proc, &QProcess::finished, this, [this, proc, snapshotId](int exitCode, QProcess::ExitStatus exitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_otaRollbackBusy = false;
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            m_otaRebootRequired = true;
            m_otaRollbackPending = true;
            setActionStatus(tr("Snapshot %1 restored. Reboot to boot into it.").arg(snapshotId));
            Q_EMIT otaChanged();
            refreshOtaSnapshots();
        } else {
            m_otaError = err.isEmpty() ? tr("Rollback failed (exit %1).").arg(exitCode) : err;
            Q_EMIT otaChanged();
        }
    });
    proc->start(QStringLiteral("pkexec"), {cmdRollback(), QStringLiteral("--to"), snapshotId, QStringLiteral("--yes")});
}
