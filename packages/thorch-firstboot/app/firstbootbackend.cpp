// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "firstbootbackend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QVariantMap>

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
    refreshDisplay();
    refreshStatus();
}

bool FirstBootBackend::isCompleted()
{
    return QFileInfo::exists(systemDoneFile()) || QFileInfo::exists(userDoneFile());
}

bool FirstBootBackend::passwordRequired() const
{
    return !QFileInfo::exists(systemDoneFile());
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
    } else {
        m_bottomBrightness = clamped;
    }
    Q_EMIT displayChanged();
    QProcess::startDetached(backlightCommand(), {QStringLiteral("set"), target, QString::number(clamped)});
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

        QVariantList results;
        QStringList seen;
        bool anyConnected = false;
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
            if (ssid.isEmpty() || seen.contains(ssid)) {
                continue;
            }
            seen.append(ssid);
            if (active) {
                anyConnected = true;
                m_wifiStatus = tr("Connected to %1").arg(ssid);
            }
            QVariantMap entry;
            entry.insert(QStringLiteral("ssid"), ssid);
            entry.insert(QStringLiteral("signal"), signal);
            entry.insert(QStringLiteral("security"), security);
            entry.insert(QStringLiteral("active"), active);
            results.append(entry);
        }

        m_wifiNetworks = results;
        m_wifiConnected = anyConnected;
        if (!anyConnected) {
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
    bootProc.start(checkBootCommand(), {});
    if (bootProc.waitForFinished(2000) && bootProc.exitStatus() == QProcess::NormalExit && bootProc.exitCode() == 0) {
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
    finishSetup(QString(), QString(), QString());
}
