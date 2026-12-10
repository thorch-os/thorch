// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "toolsbackend.h"

#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSysInfo>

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
    if (phase == QLatin1String("create-target") || phase == QLatin1String("resize-userdata") ||
        phase == QLatin1String("create-boot") || phase == QLatin1String("create-root")) {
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

ToolsBackend::ToolsBackend(QObject *parent)
    : QObject(parent)
{
    m_padHeartbeatTimer.setInterval(1000);
    connect(&m_padHeartbeatTimer, &QTimer::timeout, this, [this]() {
        if (m_padProc && m_padProc->state() == QProcess::Running) {
            m_padProc->write("\n");
        }
    });
    refreshAll();
}

ToolsBackend::~ToolsBackend()
{
    m_padHeartbeatTimer.stop();
    if (m_padProc && m_padProc->state() == QProcess::Running) {
        m_padProc->write("discard\n");
        m_padProc->closeWriteChannel();
        if (!m_padProc->waitForFinished(1200)) {
            m_padProc->terminate();
            m_padProc->waitForFinished(800);
        }
    }
}

void ToolsBackend::setActionStatus(const QString &message)
{
    m_actionStatus = message;
    Q_EMIT actionStatusChanged();
}

void ToolsBackend::refreshAll()
{
    refreshOverview();
    probeStorage();
    refreshAbl();
    refreshGamepad();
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
    bootProc.start(cmdCheckBoot(), {});
    if (bootProc.waitForFinished(2000) && bootProc.exitStatus() == QProcess::NormalExit && bootProc.exitCode() == 0) {
        m_bootStatusOk = true;
        m_bootStatusText = QString::fromUtf8(bootProc.readAllStandardOutput()).trimmed();
    } else {
        m_bootStatusOk = false;
        const QString err = QString::fromUtf8(bootProc.readAllStandardError()).trimmed();
        m_bootStatusText = err.isEmpty() ? tr("Boot check unavailable") : err;
    }

    m_sshEnabled = serviceActive(QStringLiteral("sshd.service"));
    m_usbNetworkEnabled = serviceActive(QStringLiteral("thorch-usb-gadget.service"));
    m_bazaarAvailable = QFileInfo(QStringLiteral("/usr/bin/bazaar")).isExecutable();
    m_waydroidInstalled = QFileInfo(QStringLiteral("/usr/bin/waydroid")).isExecutable();
    Q_EMIT overviewChanged();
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
    bool phaseChanged = false;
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
            phaseChanged = true;
            continue;
        }
        m_installLines.append(trimmed);
        if (m_installLines.size() > 200) {
            m_installLines.removeFirst();
        }
    }
    m_installLog = m_installLines.join(QLatin1Char('\n'));
    Q_UNUSED(phaseChanged);
    Q_EMIT installChanged();
}

void ToolsBackend::startInternalInstall(int userdataKeepGib)
{
    if (m_installRunning) {
        return;
    }
    if (m_storageMode != QLatin1String("reuse_existing") &&
        m_storageMode != QLatin1String("reuse_post_userdata") &&
        m_storageMode != QLatin1String("shrink_userdata")) {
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

    QStringList args{cmdInstallInternal(), QStringLiteral("--yes")};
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
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/bazaar"), {})) {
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
    launchInTerminal(QStringLiteral("/usr/bin/thorch-install-gaming-stack"));
}

void ToolsBackend::launchHeroic()
{
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/thorch-start-heroic"), {})) {
        setActionStatus(tr("Failed to start Heroic"));
    }
}

void ToolsBackend::installHeroic()
{
    launchInTerminal(QStringLiteral("/usr/bin/thorch-install-heroic-arm64"));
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

void ToolsBackend::toggleSsh()
{
    QProcess proc;
    proc.start(QStringLiteral("/usr/bin/thorch-quicksetting-toggle"), {QStringLiteral("ssh"), QStringLiteral("toggle")});
    proc.waitForFinished(3000);
    refreshOverview();
}

void ToolsBackend::toggleUsbNetwork()
{
    QProcess proc;
    proc.start(QStringLiteral("/usr/bin/thorch-quicksetting-toggle"), {QStringLiteral("usb"), QStringLiteral("toggle")});
    proc.waitForFinished(3000);
    refreshOverview();
}
