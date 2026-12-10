// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QQmlEngine>
#include <QStringList>
#include <QTimer>

class ToolsBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Overview & system status
    Q_PROPERTY(QString hostname READ hostname NOTIFY overviewChanged)
    Q_PROPERTY(QString kernelRelease READ kernelRelease NOTIFY overviewChanged)
    Q_PROPERTY(QString activeSession READ activeSession NOTIFY overviewChanged)
    Q_PROPERTY(bool isSdBoot READ isSdBoot NOTIFY overviewChanged)
    Q_PROPERTY(QString rootSource READ rootSource NOTIFY overviewChanged)
    Q_PROPERTY(QString rootFstype READ rootFstype NOTIFY overviewChanged)
    Q_PROPERTY(bool bootStatusOk READ bootStatusOk NOTIFY overviewChanged)
    Q_PROPERTY(QString bootStatusText READ bootStatusText NOTIFY overviewChanged)
    Q_PROPERTY(bool sshEnabled READ sshEnabled NOTIFY overviewChanged)
    Q_PROPERTY(bool usbNetworkEnabled READ usbNetworkEnabled NOTIFY overviewChanged)
    Q_PROPERTY(bool bazaarAvailable READ bazaarAvailable NOTIFY overviewChanged)
    Q_PROPERTY(bool waydroidInstalled READ waydroidInstalled NOTIFY overviewChanged)
    Q_PROPERTY(QString actionStatus READ actionStatus NOTIFY actionStatusChanged)

    // Internal storage installer
    Q_PROPERTY(bool storageProbing READ storageProbing NOTIFY storageChanged)
    Q_PROPERTY(QString storageMode READ storageMode NOTIFY storageChanged)
    Q_PROPERTY(QString storageDisk READ storageDisk NOTIFY storageChanged)
    Q_PROPERTY(QString storageBootDevice READ storageBootDevice NOTIFY storageChanged)
    Q_PROPERTY(QString storageRootDevice READ storageRootDevice NOTIFY storageChanged)
    Q_PROPERTY(int storagePostUserdataFreeMib READ storagePostUserdataFreeMib NOTIFY storageChanged)
    Q_PROPERTY(int storageUserdataOrigGib READ storageUserdataOrigGib NOTIFY storageChanged)
    Q_PROPERTY(int storageUserdataMinGib READ storageUserdataMinGib NOTIFY storageChanged)
    Q_PROPERTY(int storageUserdataMaxGib READ storageUserdataMaxGib NOTIFY storageChanged)
    Q_PROPERTY(int storageUserdataDefaultGib READ storageUserdataDefaultGib NOTIFY storageChanged)
    Q_PROPERTY(QString storageReason READ storageReason NOTIFY storageChanged)
    Q_PROPERTY(bool installRunning READ installRunning NOTIFY installChanged)
    Q_PROPERTY(bool installSucceeded READ installSucceeded NOTIFY installChanged)
    Q_PROPERTY(QString installPhase READ installPhase NOTIFY installChanged)
    Q_PROPERTY(double installProgress READ installProgress NOTIFY installChanged)
    Q_PROPERTY(QString installLog READ installLog NOTIFY installChanged)
    Q_PROPERTY(QString installError READ installError NOTIFY installChanged)

    // Bootloader / OpenABL
    Q_PROPERTY(bool ablBusy READ ablBusy NOTIFY ablChanged)
    Q_PROPERTY(QString ablState READ ablState NOTIFY ablChanged)
    Q_PROPERTY(QString ablRunningVersion READ ablRunningVersion NOTIFY ablChanged)
    Q_PROPERTY(QString ablShippedVersion READ ablShippedVersion NOTIFY ablChanged)
    Q_PROPERTY(bool ablNeedsUpdate READ ablNeedsUpdate NOTIFY ablChanged)
    Q_PROPERTY(QString ablCurrentA READ ablCurrentA NOTIFY ablChanged)
    Q_PROPERTY(QString ablCurrentB READ ablCurrentB NOTIFY ablChanged)
    Q_PROPERTY(QString ablShippedSum READ ablShippedSum NOTIFY ablChanged)
    Q_PROPERTY(QString ablLog READ ablLog NOTIFY ablChanged)
    Q_PROPERTY(QString ablError READ ablError NOTIFY ablChanged)

    // Controller calibration
    Q_PROPERTY(bool padAvailable READ padAvailable NOTIFY padChanged)
    Q_PROPERTY(QString padDriver READ padDriver NOTIFY padChanged)
    Q_PROPERTY(bool padSaved READ padSaved NOTIFY padChanged)
    Q_PROPERTY(bool padDefaultsRecorded READ padDefaultsRecorded NOTIFY padChanged)
    Q_PROPERTY(bool padBusy READ padBusy NOTIFY padChanged)
    Q_PROPERTY(QString padPhase READ padPhase NOTIFY padChanged)
    Q_PROPERTY(int padStep READ padStep NOTIFY padChanged)
    Q_PROPERTY(int padSteps READ padSteps NOTIFY padChanged)
    Q_PROPERTY(QString padControl READ padControl NOTIFY padChanged)
    Q_PROPERTY(QString padKind READ padKind NOTIFY padChanged)
    Q_PROPERTY(QString padDirection READ padDirection NOTIFY padChanged)
    Q_PROPERTY(QString padStage READ padStage NOTIFY padChanged)
    Q_PROPERTY(double padHoldProgress READ padHoldProgress NOTIFY padChanged)
    Q_PROPERTY(double padLx READ padLx NOTIFY padChanged)
    Q_PROPERTY(double padLy READ padLy NOTIFY padChanged)
    Q_PROPERTY(double padRx READ padRx NOTIFY padChanged)
    Q_PROPERTY(double padRy READ padRy NOTIFY padChanged)
    Q_PROPERTY(double padLt READ padLt NOTIFY padChanged)
    Q_PROPERTY(double padRt READ padRt NOTIFY padChanged)
    Q_PROPERTY(QString padMessage READ padMessage NOTIFY padChanged)
    Q_PROPERTY(QString padError READ padError NOTIFY padChanged)

public:
    explicit ToolsBackend(QObject *parent = nullptr);
    ~ToolsBackend() override;

    QString hostname() const { return m_hostname; }
    QString kernelRelease() const { return m_kernelRelease; }
    QString activeSession() const { return m_activeSession; }
    bool isSdBoot() const { return m_isSdBoot; }
    QString rootSource() const { return m_rootSource; }
    QString rootFstype() const { return m_rootFstype; }
    bool bootStatusOk() const { return m_bootStatusOk; }
    QString bootStatusText() const { return m_bootStatusText; }
    bool sshEnabled() const { return m_sshEnabled; }
    bool usbNetworkEnabled() const { return m_usbNetworkEnabled; }
    bool bazaarAvailable() const { return m_bazaarAvailable; }
    bool waydroidInstalled() const { return m_waydroidInstalled; }
    QString actionStatus() const { return m_actionStatus; }

    bool storageProbing() const { return m_storageProbing; }
    QString storageMode() const { return m_storageMode; }
    QString storageDisk() const { return m_storageDisk; }
    QString storageBootDevice() const { return m_storageBootDevice; }
    QString storageRootDevice() const { return m_storageRootDevice; }
    int storagePostUserdataFreeMib() const { return m_storagePostUserdataFreeMib; }
    int storageUserdataOrigGib() const { return m_storageUserdataOrigGib; }
    int storageUserdataMinGib() const { return m_storageUserdataMinGib; }
    int storageUserdataMaxGib() const { return m_storageUserdataMaxGib; }
    int storageUserdataDefaultGib() const { return m_storageUserdataDefaultGib; }
    QString storageReason() const { return m_storageReason; }
    bool installRunning() const { return m_installRunning; }
    bool installSucceeded() const { return m_installSucceeded; }
    QString installPhase() const { return m_installPhase; }
    double installProgress() const { return m_installProgress; }
    QString installLog() const { return m_installLog; }
    QString installError() const { return m_installError; }

    bool ablBusy() const { return m_ablBusy; }
    QString ablState() const { return m_ablState; }
    QString ablRunningVersion() const { return m_ablRunningVersion; }
    QString ablShippedVersion() const { return m_ablShippedVersion; }
    bool ablNeedsUpdate() const { return m_ablNeedsUpdate; }
    QString ablCurrentA() const { return m_ablCurrentA; }
    QString ablCurrentB() const { return m_ablCurrentB; }
    QString ablShippedSum() const { return m_ablShippedSum; }
    QString ablLog() const { return m_ablLog; }
    QString ablError() const { return m_ablError; }

    bool padAvailable() const { return m_padAvailable; }
    QString padDriver() const { return m_padDriver; }
    bool padSaved() const { return m_padSaved; }
    bool padDefaultsRecorded() const { return m_padDefaultsRecorded; }
    bool padBusy() const { return m_padBusy; }
    QString padPhase() const { return m_padPhase; }
    int padStep() const { return m_padStep; }
    int padSteps() const { return m_padSteps; }
    QString padControl() const { return m_padControl; }
    QString padKind() const { return m_padKind; }
    QString padDirection() const { return m_padDirection; }
    QString padStage() const { return m_padStage; }
    double padHoldProgress() const { return m_padHoldProgress; }
    double padLx() const { return m_padLx; }
    double padLy() const { return m_padLy; }
    double padRx() const { return m_padRx; }
    double padRy() const { return m_padRy; }
    double padLt() const { return m_padLt; }
    double padRt() const { return m_padRt; }
    QString padMessage() const { return m_padMessage; }
    QString padError() const { return m_padError; }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshOverview();

    Q_INVOKABLE void openHardwareSettings();
    Q_INVOKABLE void runDisplaySetup();
    Q_INVOKABLE void switchSession(const QString &mode);
    Q_INVOKABLE void launchFirstboot();
    Q_INVOKABLE void rebootSystem();

    Q_INVOKABLE void probeStorage();
    Q_INVOKABLE void startInternalInstall(int userdataKeepGib);

    Q_INVOKABLE void refreshAbl();
    Q_INVOKABLE void verifyBoot();
    Q_INVOKABLE void stageOpenAbl();
    Q_INVOKABLE void flashOpenAblDirect();

    Q_INVOKABLE void refreshGamepad();
    Q_INVOKABLE void startCalibration();
    Q_INVOKABLE void saveCalibration();
    Q_INVOKABLE void discardCalibration();
    Q_INVOKABLE void resetCalibration();
    Q_INVOKABLE void recoverCalibration();
    Q_INVOKABLE void openGamepadTester();

    Q_INVOKABLE void launchBazaar();
    Q_INVOKABLE void launchSteam();
    Q_INVOKABLE void installGamingStack();
    Q_INVOKABLE void launchHeroic();
    Q_INVOKABLE void installHeroic();
    Q_INVOKABLE void installWaydroid();
    Q_INVOKABLE void launchSteamOsMode();
    Q_INVOKABLE void toggleSsh();
    Q_INVOKABLE void toggleUsbNetwork();

Q_SIGNALS:
    void overviewChanged();
    void actionStatusChanged();
    void storageChanged();
    void installChanged();
    void ablChanged();
    void padChanged();

private:
    void setActionStatus(const QString &message);
    void appendInstallLog(const QString &chunk);
    void runAblAction(const QStringList &args, const QString &busyLabel);
    void runGamepadOneShot(const QStringList &args, const QString &successMessage);
    void launchInTerminal(const QString &program);
    void parsePadOutput(const QString &chunk);
    void applyPadJson(const QJsonObject &obj);

    QString m_hostname;
    QString m_kernelRelease;
    QString m_activeSession;
    bool m_isSdBoot = false;
    QString m_rootSource;
    QString m_rootFstype;
    bool m_bootStatusOk = false;
    QString m_bootStatusText;
    bool m_sshEnabled = false;
    bool m_usbNetworkEnabled = false;
    bool m_bazaarAvailable = false;
    bool m_waydroidInstalled = false;
    QString m_actionStatus;

    bool m_storageProbing = false;
    QString m_storageMode;
    QString m_storageDisk;
    QString m_storageBootDevice;
    QString m_storageRootDevice;
    int m_storagePostUserdataFreeMib = 0;
    int m_storageUserdataOrigGib = 0;
    int m_storageUserdataMinGib = 1;
    int m_storageUserdataMaxGib = 0;
    int m_storageUserdataDefaultGib = 0;
    QString m_storageReason;

    bool m_installRunning = false;
    bool m_installSucceeded = false;
    QString m_installPhase;
    double m_installProgress = 0.0;
    QStringList m_installLines;
    QString m_installLog;
    QString m_installError;

    bool m_ablBusy = false;
    QString m_ablState;
    QString m_ablRunningVersion;
    QString m_ablShippedVersion;
    bool m_ablNeedsUpdate = false;
    QString m_ablCurrentA;
    QString m_ablCurrentB;
    QString m_ablShippedSum;
    QString m_ablLog;
    QString m_ablError;

    bool m_padAvailable = false;
    QString m_padDriver;
    bool m_padSaved = false;
    bool m_padDefaultsRecorded = false;
    bool m_padBusy = false;
    QString m_padPhase;
    int m_padStep = 0;
    int m_padSteps = 10;
    QString m_padControl;
    QString m_padKind;
    QString m_padDirection;
    QString m_padStage;
    double m_padHoldProgress = 0.0;
    double m_padLx = 0.0;
    double m_padLy = 0.0;
    double m_padRx = 0.0;
    double m_padRy = 0.0;
    double m_padLt = 0.0;
    double m_padRt = 0.0;
    QString m_padMessage;
    QString m_padError;
    QString m_padOutBuffer;
    QPointer<QProcess> m_padProc;
    QTimer m_padHeartbeatTimer;
};
