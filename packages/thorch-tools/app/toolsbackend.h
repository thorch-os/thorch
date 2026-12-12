// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QQmlEngine>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

class ToolsBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Live theme & dynamic accent
    Q_PROPERTY(QString themeId READ themeId NOTIFY themeChanged)
    Q_PROPERTY(bool isLightTheme READ isLightTheme NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceCanvas READ surfaceCanvas NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceCard READ surfaceCard NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceElevated READ surfaceElevated NOTIFY themeChanged)
    Q_PROPERTY(QColor borderHairline READ borderHairline NOTIFY themeChanged)
    Q_PROPERTY(QColor textPrimary READ textPrimary NOTIFY themeChanged)
    Q_PROPERTY(QColor textMuted READ textMuted NOTIFY themeChanged)
    Q_PROPERTY(QColor accentColor READ accentColor NOTIFY themeChanged)
    Q_PROPERTY(QString accentHex READ accentHex NOTIFY themeChanged)
    Q_PROPERTY(QColor accentSoftColor READ accentSoftColor NOTIFY themeChanged)
    Q_PROPERTY(QColor accentTextColor READ accentTextColor NOTIFY themeChanged)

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
    Q_PROPERTY(bool serviceToggleBusy READ serviceToggleBusy NOTIFY overviewChanged)
    Q_PROPERTY(bool bazaarAvailable READ bazaarAvailable NOTIFY overviewChanged)
    Q_PROPERTY(bool waydroidInstalled READ waydroidInstalled NOTIFY overviewChanged)
    Q_PROPERTY(bool waydroidInstallerAvailable READ waydroidInstallerAvailable NOTIFY overviewChanged)
    Q_PROPERTY(QString communityProtonSummary READ communityProtonSummary NOTIFY overviewChanged)
    Q_PROPERTY(QString perfProfile READ perfProfile NOTIFY overviewChanged)
    Q_PROPERTY(bool controllerMouseEnabled READ controllerMouseEnabled NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticAvailable READ magneticAvailable NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticInstalled READ magneticInstalled NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticBusy READ magneticBusy NOTIFY overviewChanged)
    Q_PROPERTY(QString magneticPreset READ magneticPreset NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticScrollEnabled READ magneticScrollEnabled NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticScrollInverted READ magneticScrollInverted NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticClickHaptics READ magneticClickHaptics NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticClickStabilize READ magneticClickStabilize NOTIFY overviewChanged)
    Q_PROPERTY(bool magneticDualScreenPortal READ magneticDualScreenPortal NOTIFY overviewChanged)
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

    // First-tap Steam / Heroic GUI bootstrap
    Q_PROPERTY(bool bootstrapRunning READ bootstrapRunning NOTIFY bootstrapChanged)
    Q_PROPERTY(bool bootstrapSucceeded READ bootstrapSucceeded NOTIFY bootstrapChanged)
    Q_PROPERTY(QString bootstrapTitle READ bootstrapTitle NOTIFY bootstrapChanged)
    Q_PROPERTY(QString bootstrapStepLabel READ bootstrapStepLabel NOTIFY bootstrapChanged)
    Q_PROPERTY(double bootstrapProgress READ bootstrapProgress NOTIFY bootstrapChanged)
    Q_PROPERTY(QString bootstrapLog READ bootstrapLog NOTIFY bootstrapChanged)
    Q_PROPERTY(QString bootstrapError READ bootstrapError NOTIFY bootstrapChanged)

    // OTA updates, channels, and Btrfs snapshots/rollback
    Q_PROPERTY(bool otaAvailable READ otaAvailable NOTIFY otaChanged)
    Q_PROPERTY(QString otaChannel READ otaChannel NOTIFY otaChanged)
    Q_PROPERTY(QString otaBaseMode READ otaBaseMode NOTIFY otaChanged)
    Q_PROPERTY(QString otaBaseSnapshot READ otaBaseSnapshot NOTIFY otaChanged)
    Q_PROPERTY(bool otaChecking READ otaChecking NOTIFY otaChanged)
    Q_PROPERTY(bool otaUpdating READ otaUpdating NOTIFY otaChanged)
    Q_PROPERTY(int otaUpdateExitCode READ otaUpdateExitCode NOTIFY otaChanged)
    Q_PROPERTY(QString otaUpdateLog READ otaUpdateLog NOTIFY otaChanged)
    Q_PROPERTY(QString otaError READ otaError NOTIFY otaChanged)
    Q_PROPERTY(QVariantList otaPendingUpdates READ otaPendingUpdates NOTIFY otaChanged)
    Q_PROPERTY(bool otaCheckedOnce READ otaCheckedOnce NOTIFY otaChanged)
    Q_PROPERTY(bool otaKernelUpdate READ otaKernelUpdate NOTIFY otaChanged)
    Q_PROPERTY(bool otaRebootRequired READ otaRebootRequired NOTIFY otaChanged)
    Q_PROPERTY(bool otaRollbackPending READ otaRollbackPending NOTIFY otaChanged)
    Q_PROPERTY(bool otaSnapshotsSupported READ otaSnapshotsSupported NOTIFY otaChanged)
    Q_PROPERTY(QString otaSnapshotsReason READ otaSnapshotsReason NOTIFY otaChanged)
    Q_PROPERTY(QVariantList otaSnapshots READ otaSnapshots NOTIFY otaChanged)
    Q_PROPERTY(bool otaRollbackBusy READ otaRollbackBusy NOTIFY otaChanged)
    Q_PROPERTY(bool otaChannelBusy READ otaChannelBusy NOTIFY otaChanged)
    Q_PROPERTY(QString otaRolledBackFrom READ otaRolledBackFrom NOTIFY otaChanged)

public:
    explicit ToolsBackend(bool bootstrapMode = false, QObject *parent = nullptr);
    ~ToolsBackend() override;

    QString themeId() const { return m_themeId; }
    bool isLightTheme() const { return m_isLightTheme; }
    QColor surfaceCanvas() const { return m_surfaceCanvas; }
    QColor surfaceCard() const { return m_surfaceCard; }
    QColor surfaceElevated() const { return m_surfaceElevated; }
    QColor borderHairline() const { return m_borderHairline; }
    QColor textPrimary() const { return m_textPrimary; }
    QColor textMuted() const { return m_textMuted; }
    QColor accentColor() const { return m_accentColor; }
    QString accentHex() const { return m_accentHex; }
    QColor accentSoftColor() const { return m_accentSoftColor; }
    QColor accentTextColor() const { return m_accentTextColor; }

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
    bool serviceToggleBusy() const { return m_serviceToggleBusy; }
    bool bazaarAvailable() const { return m_bazaarAvailable; }
    bool waydroidInstalled() const { return m_waydroidInstalled; }
    bool waydroidInstallerAvailable() const { return m_waydroidInstallerAvailable; }
    QString communityProtonSummary() const { return m_communityProtonSummary; }
    QString perfProfile() const { return m_perfProfile; }
    bool controllerMouseEnabled() const { return m_controllerMouseEnabled; }
    bool magneticAvailable() const { return m_magneticAvailable; }
    bool magneticInstalled() const { return m_magneticInstalled; }
    bool magneticBusy() const { return m_magneticBusy; }
    QString magneticPreset() const { return m_magneticPreset; }
    bool magneticScrollEnabled() const { return m_magneticScrollEnabled; }
    bool magneticScrollInverted() const { return m_magneticScrollInverted; }
    bool magneticClickHaptics() const { return m_magneticClickHaptics; }
    bool magneticClickStabilize() const { return m_magneticClickStabilize; }
    bool magneticDualScreenPortal() const { return m_magneticDualScreenPortal; }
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

    bool bootstrapRunning() const { return m_bootstrapRunning; }
    bool bootstrapSucceeded() const { return m_bootstrapSucceeded; }
    QString bootstrapTitle() const { return m_bootstrapTitle; }
    QString bootstrapStepLabel() const { return m_bootstrapStepLabel; }
    double bootstrapProgress() const { return m_bootstrapProgress; }
    QString bootstrapLog() const { return m_bootstrapLog; }
    QString bootstrapError() const { return m_bootstrapError; }

    bool otaAvailable() const { return m_otaAvailable; }
    QString otaChannel() const { return m_otaChannel; }
    QString otaBaseMode() const { return m_otaBaseMode; }
    QString otaBaseSnapshot() const { return m_otaBaseSnapshot; }
    bool otaChecking() const { return m_otaChecking; }
    bool otaUpdating() const { return m_otaUpdating; }
    int otaUpdateExitCode() const { return m_otaUpdateExitCode; }
    QString otaUpdateLog() const { return m_otaUpdateLog; }
    QString otaError() const { return m_otaError; }
    QVariantList otaPendingUpdates() const { return m_otaPendingUpdates; }
    bool otaCheckedOnce() const { return m_otaCheckedOnce; }
    bool otaKernelUpdate() const { return m_otaKernelUpdate; }
    bool otaRebootRequired() const { return m_otaRebootRequired; }
    bool otaRollbackPending() const { return m_otaRollbackPending; }
    bool otaSnapshotsSupported() const { return m_otaSnapshotsSupported; }
    QString otaSnapshotsReason() const { return m_otaSnapshotsReason; }
    QVariantList otaSnapshots() const { return m_otaSnapshots; }
    bool otaRollbackBusy() const { return m_otaRollbackBusy; }
    bool otaChannelBusy() const { return m_otaChannelBusy; }
    QString otaRolledBackFrom() const { return m_otaRolledBackFrom; }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshOverview();

    Q_INVOKABLE void setTheme(const QString &themeId);
    Q_INVOKABLE void setAccentColor(const QString &hexColor);
    Q_INVOKABLE void syncStickLedToAccent();

    Q_INVOKABLE void openHardwareSettings();
    Q_INVOKABLE void setPerfProfile(const QString &profile);
    Q_INVOKABLE void toggleControllerMouse();
    Q_INVOKABLE void refreshMagneticStatus();
    Q_INVOKABLE void setMagneticPreset(const QString &preset);
    Q_INVOKABLE void setMagneticScrollEnabled(bool enabled);
    Q_INVOKABLE void setMagneticScrollInverted(bool inverted);
    Q_INVOKABLE void setMagneticClickHaptics(bool enabled);
    Q_INVOKABLE void setMagneticClickStabilize(bool enabled);
    Q_INVOKABLE void setMagneticDualScreenPortal(bool enabled);
    Q_INVOKABLE void loadMagneticPlugin();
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
    Q_INVOKABLE void installCommunityProton();
    Q_INVOKABLE void launchHeroic();
    Q_INVOKABLE void installHeroic();
    Q_INVOKABLE void installWaydroid();
    Q_INVOKABLE void launchSteamOsMode();
    Q_INVOKABLE void toggleSsh();
    Q_INVOKABLE void toggleUsbNetwork();

    Q_INVOKABLE void startBootstrap(const QString &target, bool exitOnSuccess = true);
    Q_INVOKABLE void cancelBootstrap();

    Q_INVOKABLE void refreshOta();
    Q_INVOKABLE void checkOtaUpdates();
    Q_INVOKABLE void startOtaUpdate(bool force = false);
    Q_INVOKABLE void switchOtaChannel(const QString &channel);
    Q_INVOKABLE void rollbackToSnapshot(const QString &snapshotId);

Q_SIGNALS:
    void themeChanged();
    void overviewChanged();
    void actionStatusChanged();
    void storageChanged();
    void installChanged();
    void ablChanged();
    void padChanged();
    void bootstrapChanged();
    void otaChanged();
    void bootstrapExitRequested(int exitCode);

private:
    struct BootstrapStep {
        QString label;
        QString program;
        QStringList args;
        double startProgress;
        double endProgress;
    };

    void setupThemeWatcher();
    void reloadThemeFromKdeglobals();
    void setActionStatus(const QString &message);
    void appendInstallLog(const QString &chunk);
    void appendBootstrapLog(const QString &chunk);
    void runNextBootstrapStep();
    void runAblAction(const QStringList &args, const QString &busyLabel);
    void runGamepadOneShot(const QStringList &args, const QString &successMessage);
    void runQuicksettingToggle(const QString &setting, const QString &label);
    void launchInTerminal(const QString &program);
    void parsePadOutput(const QString &chunk);
    void applyPadJson(const QJsonObject &obj);
    void pollOtaUpdateStatus();
    void refreshOtaSnapshots();
    void callMagneticMethod(const QString &method, const QVariantList &args, const QString &successLabel);

    QFileSystemWatcher m_themeWatcher;
    QTimer m_themeReloadTimer;
    QString m_kdeglobalsPath;
    QString m_themeId = QStringLiteral("slate-dark");
    bool m_isLightTheme = false;
    QColor m_surfaceCanvas = QColor(QStringLiteral("#13161B"));
    QColor m_surfaceCard = QColor(QStringLiteral("#1B2028"));
    QColor m_surfaceElevated = QColor(QStringLiteral("#242B35"));
    QColor m_borderHairline = QColor(QStringLiteral("#2E3745"));
    QColor m_textPrimary = QColor(QStringLiteral("#F2F5F9"));
    QColor m_textMuted = QColor(QStringLiteral("#9AA4B2"));
    QColor m_accentColor = QColor(QStringLiteral("#3B82F6"));
    QString m_accentHex = QStringLiteral("#3B82F6");
    QColor m_accentSoftColor = QColor(59, 130, 246, 48);
    QColor m_accentTextColor = QColor(QStringLiteral("#FFFFFF"));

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
    bool m_serviceToggleBusy = false;
    bool m_bazaarAvailable = false;
    bool m_waydroidInstalled = false;
    bool m_waydroidInstallerAvailable = false;
    QString m_communityProtonSummary;
    QString m_perfProfile = QStringLiteral("balanced");
    bool m_controllerMouseEnabled = true;
    bool m_magneticAvailable = false;
    bool m_magneticInstalled = false;
    bool m_magneticBusy = false;
    QString m_magneticPreset = QStringLiteral("balanced");
    bool m_magneticScrollEnabled = true;
    bool m_magneticScrollInverted = false;
    bool m_magneticClickHaptics = true;
    bool m_magneticClickStabilize = true;
    bool m_magneticDualScreenPortal = true;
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

    bool m_bootstrapRunning = false;
    bool m_bootstrapSucceeded = false;
    bool m_bootstrapExitOnSuccess = true;
    QString m_bootstrapTitle;
    QString m_bootstrapStepLabel;
    double m_bootstrapProgress = 0.0;
    QStringList m_bootstrapLines;
    QString m_bootstrapLog;
    QString m_bootstrapError;
    QList<BootstrapStep> m_bootstrapQueue;
    QPointer<QProcess> m_bootstrapProc;

    bool m_otaAvailable = false;
    QString m_otaChannel = QStringLiteral("nightly");
    QString m_otaBaseMode = QStringLiteral("rolling");
    QString m_otaBaseSnapshot = QStringLiteral("0");
    bool m_otaChecking = false;
    bool m_otaUpdating = false;
    int m_otaUpdateExitCode = -999;
    QString m_otaUpdateLog;
    QString m_otaError;
    QVariantList m_otaPendingUpdates;
    bool m_otaCheckedOnce = false;
    bool m_otaKernelUpdate = false;
    bool m_otaRebootRequired = false;
    bool m_otaRollbackPending = false;
    bool m_otaSnapshotsSupported = false;
    QString m_otaSnapshotsReason;
    QVariantList m_otaSnapshots;
    bool m_otaRollbackBusy = false;
    QString m_otaRolledBackFrom;
    bool m_otaApplying = false;
    bool m_otaChannelBusy = false;
    bool m_otaSnapshotsRefreshing = false;
    int m_otaPollFailures = 0;
    quint64 m_otaPollGeneration = 0;
    QPointer<QProcess> m_otaPollProc;
    QTimer m_otaPollTimer;
};
