// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include "hapticengine.h"
#include "virtualinput.h"

#include <QColor>
#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

class ControlBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString clockText READ clockText NOTIFY telemetryChanged)
    Q_PROPERTY(QString netRateText READ netRateText NOTIFY telemetryChanged)
    Q_PROPERTY(QString netDownRateText READ netDownRateText NOTIFY telemetryChanged)
    Q_PROPERTY(QString netUpRateText READ netUpRateText NOTIFY telemetryChanged)
    Q_PROPERTY(QString netIfaceName READ netIfaceName NOTIFY telemetryChanged)
    Q_PROPERTY(QString netIpAddress READ netIpAddress NOTIFY telemetryChanged)
    Q_PROPERTY(int batteryPercent READ batteryPercent NOTIFY telemetryChanged)
    Q_PROPERTY(bool batteryCharging READ batteryCharging NOTIFY telemetryChanged)
    Q_PROPERTY(double batteryTempCelsius READ batteryTempCelsius NOTIFY telemetryChanged)
    Q_PROPERTY(double batteryVoltageV READ batteryVoltageV NOTIFY telemetryChanged)
    Q_PROPERTY(QString batteryEtaText READ batteryEtaText NOTIFY telemetryChanged)
    Q_PROPERTY(int tempCelsius READ tempCelsius NOTIFY telemetryChanged)
    Q_PROPERTY(int fanPercent READ fanPercent NOTIFY telemetryChanged)
    Q_PROPERTY(int fanRpm READ fanRpm NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuFreqGhz READ cpuFreqGhz NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuSilverGhz READ cpuSilverGhz NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuGoldGhz READ cpuGoldGhz NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuPrimeGhz READ cpuPrimeGhz NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuUtilRatio READ cpuUtilRatio NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuFreqMhz READ gpuFreqMhz NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuMaxMhz READ gpuMaxMhz NOTIFY telemetryChanged)
    Q_PROPERTY(QString gpuGovernor READ gpuGovernor NOTIFY telemetryChanged)
    Q_PROPERTY(double powerWatts READ powerWatts NOTIFY telemetryChanged)
    Q_PROPERTY(double ramUsedGb READ ramUsedGb NOTIFY telemetryChanged)
    Q_PROPERTY(double ramTotalGb READ ramTotalGb NOTIFY telemetryChanged)
    Q_PROPERTY(double swapUsedGb READ swapUsedGb NOTIFY telemetryChanged)
    Q_PROPERTY(double swapTotalGb READ swapTotalGb NOTIFY telemetryChanged)
    Q_PROPERTY(double storageUsedGb READ storageUsedGb NOTIFY telemetryChanged)
    Q_PROPERTY(double storageTotalGb READ storageTotalGb NOTIFY telemetryChanged)
    Q_PROPERTY(QString uptimeText READ uptimeText NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList cpuHistory READ cpuHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList gpuHistory READ gpuHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList powerHistory READ powerHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList tempHistory READ tempHistory NOTIFY telemetryChanged)

    Q_PROPERTY(QString perfProfile READ perfProfile NOTIFY controlsChanged)
    Q_PROPERTY(QString cpuUnderclock READ cpuUnderclock NOTIFY controlsChanged)
    Q_PROPERTY(bool cpuBoostEnabled READ cpuBoostEnabled NOTIFY controlsChanged)
    Q_PROPERTY(QString cpuGovernor READ cpuGovernor NOTIFY controlsChanged)
    Q_PROPERTY(QString fanProfile READ fanProfile NOTIFY controlsChanged)
    Q_PROPERTY(QString fanSensorMode READ fanSensorMode NOTIFY controlsChanged)
    Q_PROPERTY(QString rgbMode READ rgbMode NOTIFY controlsChanged)
    Q_PROPERTY(int rgbBrightness READ rgbBrightness NOTIFY controlsChanged)
    Q_PROPERTY(QString rgbStaticHex READ rgbStaticHex NOTIFY controlsChanged)
    Q_PROPERTY(QString rgbGradientHex READ rgbGradientHex NOTIFY controlsChanged)
    Q_PROPERTY(QString rgbEffect READ rgbEffect NOTIFY controlsChanged)
    Q_PROPERTY(int rgbEffectSpeed READ rgbEffectSpeed NOTIFY controlsChanged)
    Q_PROPERTY(bool lavdEnabled READ lavdEnabled NOTIFY controlsChanged)
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY controlsChanged)
    Q_PROPERTY(bool wifiConnected READ wifiConnected NOTIFY controlsChanged)
    Q_PROPERTY(QString wifiSsid READ wifiSsid NOTIFY controlsChanged)
    Q_PROPERTY(bool bluetoothEnabled READ bluetoothEnabled NOTIFY controlsChanged)
    Q_PROPERTY(bool controllerMouseEnabled READ controllerMouseEnabled NOTIFY controlsChanged)
    Q_PROPERTY(bool caffeineEnabled READ caffeineEnabled NOTIFY controlsChanged)
    Q_PROPERTY(int topRefreshHz READ topRefreshHz NOTIFY controlsChanged)
    Q_PROPERTY(bool keyboardOnTop READ keyboardOnTop NOTIFY controlsChanged)
    Q_PROPERTY(bool micMuted READ micMuted NOTIFY controlsChanged)
    Q_PROPERTY(bool nightLightEnabled READ nightLightEnabled NOTIFY controlsChanged)
    Q_PROPERTY(bool airplaneMode READ airplaneMode NOTIFY controlsChanged)
    Q_PROPERTY(int topBrightnessPercent READ topBrightnessPercent NOTIFY controlsChanged)
    Q_PROPERTY(int bottomBrightnessPercent READ bottomBrightnessPercent NOTIFY controlsChanged)
    Q_PROPERTY(int volumePercent READ volumePercent NOTIFY controlsChanged)
    Q_PROPERTY(bool volumeMuted READ volumeMuted NOTIFY controlsChanged)

    Q_PROPERTY(QString themeId READ themeId NOTIFY themeChanged)
    Q_PROPERTY(bool isLightTheme READ isLightTheme NOTIFY themeChanged)
    Q_PROPERTY(QString accentHex READ accentHex NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceCanvas READ surfaceCanvas NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceCard READ surfaceCard NOTIFY themeChanged)
    Q_PROPERTY(QColor surfaceElevated READ surfaceElevated NOTIFY themeChanged)
    Q_PROPERTY(QColor borderHairline READ borderHairline NOTIFY themeChanged)
    Q_PROPERTY(QColor textPrimary READ textPrimary NOTIFY themeChanged)
    Q_PROPERTY(QColor textMuted READ textMuted NOTIFY themeChanged)
    Q_PROPERTY(QColor accentColor READ accentColor NOTIFY themeChanged)
    Q_PROPERTY(QColor accentSoftColor READ accentSoftColor NOTIFY themeChanged)
    Q_PROPERTY(QColor accentTextColor READ accentTextColor NOTIFY themeChanged)

    Q_PROPERTY(QVariantList installedApps READ installedApps NOTIFY appsChanged)
    Q_PROPERTY(QVariantList openWindows READ openWindows NOTIFY windowsChanged)

    Q_PROPERTY(bool clickHapticsEnabled READ clickHapticsEnabled NOTIFY hapticsChanged)
    Q_PROPERTY(QString clickHapticsStrength READ clickHapticsStrength NOTIFY hapticsChanged)
    Q_PROPERTY(bool keyboardHapticsEnabled READ keyboardHapticsEnabled NOTIFY hapticsChanged)
    Q_PROPERTY(QString keyboardHapticsStrength READ keyboardHapticsStrength NOTIFY hapticsChanged)
    Q_PROPERTY(int keyboardHapticsMs READ keyboardHapticsMs NOTIFY hapticsChanged)

    Q_PROPERTY(QString oskPanelOutput READ oskPanelOutput NOTIFY oskSettingsChanged)
    Q_PROPERTY(int oskPanelHeightPercent READ oskPanelHeightPercent NOTIFY oskSettingsChanged)
    Q_PROPERTY(bool oskFillWidth READ oskFillWidth NOTIFY oskSettingsChanged)
    Q_PROPERTY(bool oskShowNumberRow READ oskShowNumberRow NOTIFY oskSettingsChanged)
    Q_PROPERTY(bool oskShowFunctionRow READ oskShowFunctionRow NOTIFY oskSettingsChanged)
    Q_PROPERTY(bool oskAutoCap READ oskAutoCap NOTIFY oskSettingsChanged)

    Q_PROPERTY(bool laptopSplitMode READ laptopSplitMode NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopKeyboardOnTop READ laptopKeyboardOnTop NOTIFY laptopConfigChanged)
    Q_PROPERTY(double laptopTrackpadRatio READ laptopTrackpadRatio NOTIFY laptopConfigChanged)
    Q_PROPERTY(double laptopTrackpadSpeed READ laptopTrackpadSpeed NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopTapToClick READ laptopTapToClick NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopNaturalScroll READ laptopNaturalScroll NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopShowMouseButtons READ laptopShowMouseButtons NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopShowNumberRow READ laptopShowNumberRow NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool laptopShowFunctionRow READ laptopShowFunctionRow NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool virtualInputAvailable READ virtualInputAvailable NOTIFY laptopConfigChanged)
    Q_PROPERTY(bool systemKeyboardVisible READ systemKeyboardVisible NOTIFY laptopConfigChanged)

public:
    explicit ControlBackend(QObject *parent = nullptr);
    ~ControlBackend() override;

    bool active() const { return m_active; }
    void setActive(bool active);
    void setVitalsActive(bool active);
    void setControlsActive(bool active);
    void setIdleIntervalMs(int ms);
    void setWindowListJson(const QString &json);

    QString clockText() const { return m_clockText; }
    QString netRateText() const { return m_netRateText; }
    QString netDownRateText() const { return m_netDownRateText; }
    QString netUpRateText() const { return m_netUpRateText; }
    QString netIfaceName() const { return m_netIfaceName; }
    QString netIpAddress() const { return m_netIpAddress; }
    int batteryPercent() const { return m_batteryPercent; }
    bool batteryCharging() const { return m_batteryCharging; }
    double batteryTempCelsius() const { return m_batteryTempCelsius; }
    double batteryVoltageV() const { return m_batteryVoltageV; }
    QString batteryEtaText() const { return m_batteryEtaText; }
    int tempCelsius() const { return m_tempCelsius; }
    int fanPercent() const { return m_fanPercent; }
    int fanRpm() const { return m_fanRpm; }
    double cpuFreqGhz() const { return m_cpuFreqGhz; }
    double cpuSilverGhz() const { return m_cpuSilverGhz; }
    double cpuGoldGhz() const { return m_cpuGoldGhz; }
    double cpuPrimeGhz() const { return m_cpuPrimeGhz; }
    double cpuUtilRatio() const { return m_cpuUtilRatio; }
    int gpuFreqMhz() const { return m_gpuFreqMhz; }
    int gpuMaxMhz() const { return m_gpuMaxMhz; }
    QString gpuGovernor() const { return m_gpuGovernor; }
    double powerWatts() const { return m_powerWatts; }
    double ramUsedGb() const { return m_ramUsedGb; }
    double ramTotalGb() const { return m_ramTotalGb; }
    double swapUsedGb() const { return m_swapUsedGb; }
    double swapTotalGb() const { return m_swapTotalGb; }
    double storageUsedGb() const { return m_storageUsedGb; }
    double storageTotalGb() const { return m_storageTotalGb; }
    QString uptimeText() const { return m_uptimeText; }
    QVariantList cpuHistory() const { return m_cpuHistory; }
    QVariantList gpuHistory() const { return m_gpuHistory; }
    QVariantList powerHistory() const { return m_powerHistory; }
    QVariantList tempHistory() const { return m_tempHistory; }

    QString perfProfile() const { return m_perfProfile; }
    QString cpuUnderclock() const { return m_cpuUnderclock; }
    bool cpuBoostEnabled() const { return m_cpuBoostEnabled; }
    QString cpuGovernor() const { return m_cpuGovernor; }
    QString fanProfile() const { return m_fanProfile; }
    QString fanSensorMode() const { return m_fanSensorMode; }
    QString rgbMode() const { return m_rgbMode; }
    int rgbBrightness() const { return m_rgbBrightness; }
    QString rgbStaticHex() const { return m_rgbStaticHex; }
    QString rgbGradientHex() const { return m_rgbGradient.name().toUpper(); }
    QString rgbEffect() const { return m_rgbEffect; }
    int rgbEffectSpeed() const { return m_rgbEffectSpeed; }
    bool lavdEnabled() const { return m_lavdEnabled; }
    bool wifiEnabled() const { return m_wifiEnabled; }
    bool wifiConnected() const { return m_wifiConnected; }
    QString wifiSsid() const { return m_wifiSsid; }
    bool bluetoothEnabled() const { return m_bluetoothEnabled; }
    bool controllerMouseEnabled() const { return m_controllerMouseEnabled; }
    bool caffeineEnabled() const { return m_caffeineEnabled; }
    int topRefreshHz() const { return m_topRefreshHz; }
    bool keyboardOnTop() const { return m_keyboardOnTop; }
    bool micMuted() const { return m_micMuted; }
    bool nightLightEnabled() const { return m_nightLightEnabled; }
    bool airplaneMode() const { return !m_wifiEnabled && !m_bluetoothEnabled; }
    int topBrightnessPercent() const { return m_topBrightnessPercent; }
    int bottomBrightnessPercent() const { return m_bottomBrightnessPercent; }
    int volumePercent() const { return m_volumePercent; }
    bool volumeMuted() const { return m_volumeMuted; }

    QString themeId() const { return m_themeId; }
    bool isLightTheme() const { return m_isLightTheme; }
    QString accentHex() const { return m_accentColor.name().toUpper(); }
    QColor surfaceCanvas() const { return m_surfaceCanvas; }
    QColor surfaceCard() const { return m_surfaceCard; }
    QColor surfaceElevated() const { return m_surfaceElevated; }
    QColor borderHairline() const { return m_borderHairline; }
    QColor textPrimary() const { return m_textPrimary; }
    QColor textMuted() const { return m_textMuted; }
    QColor accentColor() const { return m_accentColor; }
    QColor accentSoftColor() const { return m_accentSoftColor; }
    QColor accentTextColor() const { return m_accentTextColor; }

    QVariantList installedApps() const { return m_installedApps; }
    QVariantList openWindows() const { return m_openWindows; }

    bool clickHapticsEnabled() const { return m_clickHapticsEnabled; }
    QString clickHapticsStrength() const { return m_clickHapticsStrength; }
    bool keyboardHapticsEnabled() const { return m_keyboardHapticsEnabled; }
    QString keyboardHapticsStrength() const { return m_keyboardHapticsStrength; }
    int keyboardHapticsMs() const { return m_keyboardHapticsMs; }

    QString oskPanelOutput() const { return m_oskPanelOutput; }
    int oskPanelHeightPercent() const { return m_oskPanelHeightPercent; }
    bool oskFillWidth() const { return m_oskFillWidth; }
    bool oskShowNumberRow() const { return m_oskShowNumberRow; }
    bool oskShowFunctionRow() const { return m_oskShowFunctionRow; }
    bool oskAutoCap() const { return m_oskAutoCap; }

    bool laptopSplitMode() const { return m_laptopSplitMode; }
    bool laptopKeyboardOnTop() const { return m_laptopKeyboardOnTop; }
    double laptopTrackpadRatio() const { return m_laptopTrackpadRatio; }
    double laptopTrackpadSpeed() const { return m_laptopTrackpadSpeed; }
    bool laptopTapToClick() const { return m_laptopTapToClick; }
    bool laptopNaturalScroll() const { return m_laptopNaturalScroll; }
    bool laptopShowMouseButtons() const { return m_laptopShowMouseButtons; }
    bool laptopShowNumberRow() const { return m_laptopShowNumberRow; }
    bool laptopShowFunctionRow() const { return m_laptopShowFunctionRow; }
    bool virtualInputAvailable() const { return m_virtualInput.isAvailable(); }
    bool systemKeyboardVisible() const { return m_systemKeyboardVisible; }

    Q_INVOKABLE void refreshNow();
    Q_INVOKABLE void cyclePerfProfile();
    Q_INVOKABLE void setPerfProfile(const QString &profile);
    Q_INVOKABLE void cycleFanProfile();
    Q_INVOKABLE void setFanProfile(const QString &profile);
    Q_INVOKABLE void toggleWifi();
    Q_INVOKABLE void toggleBluetooth();
    Q_INVOKABLE void toggleRgb();
    Q_INVOKABLE void toggleLavd();
    Q_INVOKABLE void toggleControllerMouse();
    Q_INVOKABLE void toggleCaffeine();
    Q_INVOKABLE void toggleTopRefreshRate();
    Q_INVOKABLE void toggleKeyboardScreen();
    Q_INVOKABLE void toggleMicMute();
    Q_INVOKABLE void toggleNightLight();
    Q_INVOKABLE void toggleAirplaneMode();
    Q_INVOKABLE void takeScreenshot();
    Q_INVOKABLE void toggleKeyboard();
    Q_INVOKABLE void setTopBrightness(int percent);
    Q_INVOKABLE void setBottomBrightness(int percent);
    Q_INVOKABLE void setVolume(int percent);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void windowAction(const QString &cmd);
    Q_INVOKABLE void openOverview();
    Q_INVOKABLE void launchApp(const QString &appId);
    Q_INVOKABLE void launchAppOnScreen(const QString &appIdOrExec, bool onBottom = true);
    Q_INVOKABLE void openToggleSettings(const QString &target);
    Q_INVOKABLE void refreshApps();
    Q_INVOKABLE void togglePinApp(const QString &appId);
    Q_INVOKABLE void refreshWindows();
    Q_INVOKABLE void focusWindow(const QString &id);
    Q_INVOKABLE void moveWindow(const QString &id);
    Q_INVOKABLE void closeWindow(const QString &id);
    Q_INVOKABLE void toggleBottomOverlay();
    Q_INVOKABLE void cycleTheme();
    Q_INVOKABLE void setTheme(const QString &themeId);
    Q_INVOKABLE void setAccentColor(const QString &hex);
    Q_INVOKABLE void reloadTheme();
    Q_INVOKABLE void setCpuUnderclock(const QString &preset);
    Q_INVOKABLE void setCpuBoost(bool enabled);
    Q_INVOKABLE void setFanSensorMode(const QString &mode);
    Q_INVOKABLE void setRgbState(const QString &mode, int brightness, const QString &hexColor,
                                 const QString &gradientHex, const QString &effect, int effectSpeed);
    Q_INVOKABLE void suspendSystem();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void poweroffSystem();

    Q_INVOKABLE void hapticClick();
    Q_INVOKABLE void hapticHeavy();
    Q_INVOKABLE void hapticTick();
    Q_INVOKABLE void hapticKeyTap(bool emphasized = false);
    Q_INVOKABLE void toggleClickHaptics();
    Q_INVOKABLE void setClickHapticsStrength(const QString &strength);
    Q_INVOKABLE void toggleKeyboardHaptics();
    Q_INVOKABLE void setKeyboardHapticsStrength(const QString &strength);
    Q_INVOKABLE void setKeyboardHapticsMs(int ms);

    Q_INVOKABLE void setOskPanelOutput(const QString &output);
    Q_INVOKABLE void setOskPanelHeightPercent(int percent);
    Q_INVOKABLE void setOskFillWidth(bool fill);
    Q_INVOKABLE void setOskShowNumberRow(bool enabled);
    Q_INVOKABLE void setOskShowFunctionRow(bool enabled);
    Q_INVOKABLE void setOskAutoCap(bool enabled);

    Q_INVOKABLE void setLaptopSplitMode(bool enabled);
    Q_INVOKABLE void toggleLaptopSplitMode();
    Q_INVOKABLE void setLaptopKeyboardOnTop(bool onTop);
    Q_INVOKABLE void toggleLaptopLayoutOrder();
    Q_INVOKABLE void setLaptopTrackpadRatio(double ratio);
    Q_INVOKABLE void setLaptopTrackpadSpeed(double speed);
    Q_INVOKABLE void setLaptopTapToClick(bool enabled);
    Q_INVOKABLE void setLaptopNaturalScroll(bool enabled);
    Q_INVOKABLE void setLaptopShowMouseButtons(bool enabled);
    Q_INVOKABLE void setLaptopShowNumberRow(bool enabled);
    Q_INVOKABLE void setLaptopShowFunctionRow(bool enabled);

    Q_INVOKABLE void laptopEnsureReady();
    Q_INVOKABLE void laptopTouchStarted();
    Q_INVOKABLE void laptopReleaseAll();
    Q_INVOKABLE void laptopMovePointer(double dx, double dy);
    Q_INVOKABLE void laptopScrollPointer(double dx, double dy);
    Q_INVOKABLE void laptopClickPointer(int button);
    Q_INVOKABLE void laptopSetPointerButton(int button, bool pressed);
    Q_INVOKABLE void laptopTapKey(const QString &keyName, int modifiersMask = 0, bool emphasized = false);
    Q_INVOKABLE void laptopChord(const QString &chordName);
    Q_INVOKABLE void setBuiltInKeyboardVisible(bool visible, bool isOverlay = false);
    Q_INVOKABLE void dismissSystemKeyboard();

Q_SIGNALS:
    void activeChanged();
    void telemetryChanged();
    void controlsChanged();
    void themeChanged();
    void appsChanged();
    void windowsChanged();
    void hapticsChanged();
    void oskSettingsChanged();
    void laptopConfigChanged();

private Q_SLOTS:
    void onVirtualKeyboardSignal();

private:
    void updateTimer();
    void pollFastTelemetry();
    void pollSlowStatus(bool includeExternalQueries = false);
    void refreshDisplayModesOnce();
    void syncTopRefreshFromScreens();
    void onTopRefreshRateChanged(qreal rate);
    void ensureTelemetryPathsCached();
    void setupThemeWatcher();
    void setupVirtualKeyboardWatcher();
    void queryVirtualKeyboardState();
    bool isBuiltInKeyboardVisible() const;
    void dismissSystemKeyboardInternal(bool force);
    void reloadThemeFromKdeglobals(bool force = false);
    void reloadKeyboardHapticsConfig(bool force = false);
    void loadLaptopConfig();
    void saveLaptopConfig();
    void scheduleDismissAutoPoppedKeyboard();
    void runDetached(const QString &program, const QStringList &args, bool refreshAfter = true);
    void runCommandAndRefresh(const QString &program, const QStringList &args);
    void runChainedCommands(const QString &prog1, const QStringList &args1,
                            const QString &prog2, const QStringList &args2);
    void launchRouted(const QString &program, const QStringList &args, bool onBottom);
    void releaseCaffeineInhibits();
    void scheduleDelayedRefresh(int ms = 350);

    bool m_active = false;
    bool m_vitalsActive = false;
    bool m_controlsActive = true;
    int m_idleIntervalMs = 0;
    QTimer m_timer;
    QTimer m_themeReloadTimer;
    QTimer m_topBrightTimer;
    QTimer m_botBrightTimer;
    QTimer m_volumeTimer;
    QTimer m_dismissOskTimer;
    QFileSystemWatcher m_themeWatcher;
    QString m_kdeglobalsPath;
    QString m_keyboardRcPath;
    QString m_bottomShellConfigPath;
    qint64 m_kdeglobalsMtime = -1;
    qint64 m_kdeglobalsSize = -1;
    qint64 m_keyboardRcMtime = -1;
    qint64 m_keyboardRcSize = -1;
    qint64 m_hwConfMtime = -1;
    qint64 m_hwConfSize = -1;
    int m_slowTickCounter = 0;
    bool m_telemetryPathsCached = false;
    QStringList m_socThermalPaths;
    QString m_fanPwmPath;
    QString m_fanRpmPath;
    int m_topBacklightMax = 0;
    int m_botBacklightMax = 0;
    qint64 m_lastBatteryPollMs = 0;
    QHash<QString, QString> m_iconUrlCache;
    bool m_appsLoaded = false;

    QString m_clockText = QStringLiteral("00:00");
    QString m_netRateText = QStringLiteral("0 KB/s");
    QString m_netDownRateText = QStringLiteral("0 KB/s");
    QString m_netUpRateText = QStringLiteral("0 KB/s");
    QString m_netIfaceName;
    QString m_netIpAddress;
    int m_batteryPercent = 100;
    bool m_batteryCharging = false;
    double m_batteryTempCelsius = 0.0;
    double m_batteryVoltageV = 0.0;
    QString m_batteryEtaText;
    double m_smoothedCurrentUa = 0.0;
    int m_tempCelsius = 0;
    int m_fanPercent = 0;
    int m_fanRpm = 0;
    double m_cpuFreqGhz = 0.0;
    double m_cpuSilverGhz = 0.0;
    double m_cpuGoldGhz = 0.0;
    double m_cpuPrimeGhz = 0.0;
    double m_cpuUtilRatio = 0.0;
    int m_gpuFreqMhz = 0;
    int m_gpuMaxMhz = 680;
    QString m_gpuGovernor = QStringLiteral("simple_ondemand");
    double m_powerWatts = 0.0;
    double m_ramUsedGb = 0.0;
    double m_ramTotalGb = 0.0;
    double m_swapUsedGb = 0.0;
    double m_swapTotalGb = 0.0;
    double m_storageUsedGb = 0.0;
    double m_storageTotalGb = 0.0;
    QString m_uptimeText;
    QVariantList m_cpuHistory;
    QVariantList m_gpuHistory;
    QVariantList m_powerHistory;
    QVariantList m_tempHistory;

    QString m_perfProfile = QStringLiteral("balanced");
    QString m_cpuUnderclock = QStringLiteral("small");
    bool m_cpuBoostEnabled = true;
    QString m_cpuGovernor = QStringLiteral("schedutil");
    QString m_fanProfile = QStringLiteral("moderate");
    QString m_fanSensorMode = QStringLiteral("max");
    QString m_rgbMode = QStringLiteral("battery");
    int m_rgbBrightness = 255;
    int m_rgbStaticR = 0;
    int m_rgbStaticG = 128;
    int m_rgbStaticB = 255;
    QString m_rgbStaticHex = QStringLiteral("#0080FF");
    QColor m_rgbGradient = QColor(255, 0, 128);
    QString m_rgbEffect = QStringLiteral("breathing");
    int m_rgbEffectSpeed = 5;
    bool m_lavdEnabled = true;
    bool m_wifiEnabled = true;
    bool m_wifiConnected = false;
    QString m_wifiSsid;
    bool m_bluetoothEnabled = false;
    bool m_rfkillBtUnblocked = false;
    bool m_bluezPowered = false;
    bool m_bluezQueryKnown = false;
    bool m_controllerMouseEnabled = true;
    bool m_caffeineEnabled = false;
    quint32 m_caffeineGeneration = 0;
    quint32 m_screensaverCookie = 0;
    quint32 m_powerPolicyCookie = 0;
    int m_topRefreshHz = 120;
    QString m_topOutputId;
    QString m_topMode120;
    QString m_topMode60;
    bool m_keyboardOnTop = false;
    bool m_micMuted = false;
    bool m_nightLightEnabled = false;
    bool m_preAirplaneWifi = true;
    bool m_preAirplaneBt = false;
    int m_topBrightnessPercent = 100;
    int m_bottomBrightnessPercent = 100;
    int m_volumePercent = 50;
    bool m_volumeMuted = false;
    qint64 m_topBrightUserMs = 0;
    qint64 m_botBrightUserMs = 0;
    qint64 m_volumeUserMs = 0;
    qint64 m_hwConfigUserMs = 0;

    QString m_themeId = QStringLiteral("slate-dark");
    bool m_isLightTheme = false;
    QColor m_surfaceCanvas = QColor(QStringLiteral("#13161B"));
    QColor m_surfaceCard = QColor(QStringLiteral("#1B2028"));
    QColor m_surfaceElevated = QColor(QStringLiteral("#242B35"));
    QColor m_borderHairline = QColor(QStringLiteral("#2E3745"));
    QColor m_textPrimary = QColor(QStringLiteral("#F2F5F9"));
    QColor m_textMuted = QColor(QStringLiteral("#9AA4B2"));
    QColor m_accentColor = QColor(QStringLiteral("#3B82F6"));
    QColor m_accentSoftColor = QColor(59, 130, 246, 46);
    QColor m_accentTextColor = QColor(QStringLiteral("#FFFFFF"));

    QVariantList m_installedApps;
    QVariantList m_openWindows;

    quint64 m_prevCpuTotal = 0;
    quint64 m_prevCpuIdle = 0;
    quint64 m_prevNetBytes = 0;
    quint64 m_prevNetRxBytes = 0;
    quint64 m_prevNetTxBytes = 0;
    qint64 m_prevNetMs = 0;
    qint64 m_lastStoragePollMs = 0;
    bool m_audioQueryInFlight = false;
    bool m_ssidQueryInFlight = false;
    bool m_displayQueryInFlight = false;
    bool m_bluezQueryInFlight = false;
    bool m_nightLightQueryInFlight = false;
    bool m_displayModesFetched = false;

    HapticEngine m_haptics;
    VirtualInput m_virtualInput;
    bool m_clickHapticsEnabled = true;
    QString m_clickHapticsStrength = QStringLiteral("medium");
    bool m_keyboardHapticsEnabled = true;
    QString m_keyboardHapticsStrength = QStringLiteral("medium");
    int m_keyboardHapticsMs = 12;
    qint64 m_clickHapticsUserMs = 0;
    qint64 m_keyboardHapticsUserMs = 0;

    QString m_oskPanelOutput = QStringLiteral("DSI-1");
    int m_oskPanelHeightPercent = 65;
    bool m_oskFillWidth = true;
    bool m_oskShowNumberRow = true;
    bool m_oskShowFunctionRow = false;
    bool m_oskAutoCap = true;
    qint64 m_oskSettingsUserMs = 0;

    bool m_laptopSplitMode = false;
    bool m_laptopKeyboardOnTop = true;
    double m_laptopTrackpadRatio = 0.40;
    double m_laptopTrackpadSpeed = 1.25;
    bool m_laptopTapToClick = true;
    bool m_laptopNaturalScroll = true;
    bool m_laptopShowMouseButtons = true;
    bool m_laptopShowNumberRow = true;
    bool m_laptopShowFunctionRow = false;

    bool m_homeBuiltInKeyboardVisible = false;
    bool m_overlayBuiltInKeyboardVisible = false;
    bool m_systemKeyboardVisible = false;
    bool m_vkbdQueryInFlight = false;
    bool m_vkbdQueryPending = false;
    QElapsedTimer m_systemOskShownTimer;
    QElapsedTimer m_lastDismissOskTimer;
    double m_oskMoveAccumPx = 0.0;
};
