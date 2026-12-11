// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QTimer>
#include <QVariantList>

class ControlBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString clockText READ clockText NOTIFY telemetryChanged)
    Q_PROPERTY(QString netRateText READ netRateText NOTIFY telemetryChanged)
    Q_PROPERTY(int batteryPercent READ batteryPercent NOTIFY telemetryChanged)
    Q_PROPERTY(bool batteryCharging READ batteryCharging NOTIFY telemetryChanged)
    Q_PROPERTY(int tempCelsius READ tempCelsius NOTIFY telemetryChanged)
    Q_PROPERTY(int fanPercent READ fanPercent NOTIFY telemetryChanged)
    Q_PROPERTY(int fanRpm READ fanRpm NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuFreqGhz READ cpuFreqGhz NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuUtilRatio READ cpuUtilRatio NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuFreqMhz READ gpuFreqMhz NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuMaxMhz READ gpuMaxMhz NOTIFY telemetryChanged)
    Q_PROPERTY(double powerWatts READ powerWatts NOTIFY telemetryChanged)
    Q_PROPERTY(double ramUsedGb READ ramUsedGb NOTIFY telemetryChanged)
    Q_PROPERTY(double ramTotalGb READ ramTotalGb NOTIFY telemetryChanged)

    Q_PROPERTY(QString perfProfile READ perfProfile NOTIFY controlsChanged)
    Q_PROPERTY(QString fanProfile READ fanProfile NOTIFY controlsChanged)
    Q_PROPERTY(QString rgbMode READ rgbMode NOTIFY controlsChanged)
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

public:
    explicit ControlBackend(QObject *parent = nullptr);
    ~ControlBackend() override;

    bool active() const { return m_active; }
    void setActive(bool active);
    void setIdleIntervalMs(int ms);
    void setWindowListJson(const QString &json);

    QString clockText() const { return m_clockText; }
    QString netRateText() const { return m_netRateText; }
    int batteryPercent() const { return m_batteryPercent; }
    bool batteryCharging() const { return m_batteryCharging; }
    int tempCelsius() const { return m_tempCelsius; }
    int fanPercent() const { return m_fanPercent; }
    int fanRpm() const { return m_fanRpm; }
    double cpuFreqGhz() const { return m_cpuFreqGhz; }
    double cpuUtilRatio() const { return m_cpuUtilRatio; }
    int gpuFreqMhz() const { return m_gpuFreqMhz; }
    int gpuMaxMhz() const { return m_gpuMaxMhz; }
    double powerWatts() const { return m_powerWatts; }
    double ramUsedGb() const { return m_ramUsedGb; }
    double ramTotalGb() const { return m_ramTotalGb; }

    QString perfProfile() const { return m_perfProfile; }
    QString fanProfile() const { return m_fanProfile; }
    QString rgbMode() const { return m_rgbMode; }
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
    Q_INVOKABLE void reloadTheme();
    Q_INVOKABLE void suspendSystem();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void poweroffSystem();

Q_SIGNALS:
    void activeChanged();
    void telemetryChanged();
    void controlsChanged();
    void themeChanged();
    void appsChanged();
    void windowsChanged();

private:
    void updateTimer();
    void pollFastTelemetry();
    void pollSlowStatus();
    void setupThemeWatcher();
    void reloadThemeFromKdeglobals();
    void runDetached(const QString &program, const QStringList &args, bool refreshAfter = true);
    void runCommandAndRefresh(const QString &program, const QStringList &args);
    void runChainedCommands(const QString &prog1, const QStringList &args1,
                            const QString &prog2, const QStringList &args2);
    void launchRouted(const QString &program, const QStringList &args, bool onBottom);
    void releaseCaffeineInhibits();
    void scheduleDelayedRefresh(int ms = 350);

    bool m_active = true;
    int m_idleIntervalMs = 0;
    QTimer m_timer;
    QTimer m_themeReloadTimer;
    QTimer m_topBrightTimer;
    QTimer m_botBrightTimer;
    QTimer m_volumeTimer;
    QFileSystemWatcher m_themeWatcher;
    QString m_kdeglobalsPath;
    int m_slowTickCounter = 0;

    QString m_clockText = QStringLiteral("00:00");
    QString m_netRateText = QStringLiteral("0 KB/s");
    int m_batteryPercent = 100;
    bool m_batteryCharging = false;
    int m_tempCelsius = 0;
    int m_fanPercent = 0;
    int m_fanRpm = 0;
    double m_cpuFreqGhz = 0.0;
    double m_cpuUtilRatio = 0.0;
    int m_gpuFreqMhz = 0;
    int m_gpuMaxMhz = 680;
    double m_powerWatts = 0.0;
    double m_ramUsedGb = 0.0;
    double m_ramTotalGb = 0.0;

    QString m_perfProfile = QStringLiteral("balanced");
    QString m_fanProfile = QStringLiteral("moderate");
    QString m_rgbMode = QStringLiteral("battery");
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
    qint64 m_prevNetMs = 0;
    bool m_audioQueryInFlight = false;
    bool m_ssidQueryInFlight = false;
    bool m_displayQueryInFlight = false;
};
