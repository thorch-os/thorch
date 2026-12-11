// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QQmlEngine>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

class FirstBootBackend : public QObject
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

    Q_PROPERTY(int topBrightness READ topBrightness NOTIFY displayChanged)
    Q_PROPERTY(int topMaxBrightness READ topMaxBrightness NOTIFY displayChanged)
    Q_PROPERTY(int bottomBrightness READ bottomBrightness NOTIFY displayChanged)
    Q_PROPERTY(int bottomMaxBrightness READ bottomMaxBrightness NOTIFY displayChanged)

    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY wifiChanged)
    Q_PROPERTY(bool wifiBusy READ wifiBusy NOTIFY wifiChanged)
    Q_PROPERTY(bool wifiConnected READ wifiConnected NOTIFY wifiChanged)
    Q_PROPERTY(QString wifiStatus READ wifiStatus NOTIFY wifiChanged)

    Q_PROPERTY(QString currentUser READ currentUser CONSTANT)
    Q_PROPERTY(QString hostname READ hostname CONSTANT)
    Q_PROPERTY(QString currentTimezone READ currentTimezone NOTIFY statusChanged)
    Q_PROPERTY(QStringList timezones READ timezones CONSTANT)
    Q_PROPERTY(bool passwordRequired READ passwordRequired CONSTANT)
    Q_PROPERTY(bool isSdBoot READ isSdBoot CONSTANT)
    Q_PROPERTY(bool toolsAvailable READ toolsAvailable CONSTANT)

    Q_PROPERTY(bool bootStatusOk READ bootStatusOk NOTIFY statusChanged)
    Q_PROPERTY(QString bootStatusText READ bootStatusText NOTIFY statusChanged)
    Q_PROPERTY(QString openAblVersion READ openAblVersion NOTIFY statusChanged)
    Q_PROPERTY(QString openAblSummary READ openAblSummary NOTIFY statusChanged)

    Q_PROPERTY(bool applying READ applying NOTIFY applyingChanged)
    Q_PROPERTY(QString applyError READ applyError NOTIFY applyingChanged)

public:
    explicit FirstBootBackend(QObject *parent = nullptr);

    static bool isCompleted();
    static void markUserCompleted();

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

    int topBrightness() const { return m_topBrightness; }
    int topMaxBrightness() const { return m_topMaxBrightness; }
    int bottomBrightness() const { return m_bottomBrightness; }
    int bottomMaxBrightness() const { return m_bottomMaxBrightness; }

    QVariantList wifiNetworks() const { return m_wifiNetworks; }
    bool wifiBusy() const { return m_wifiBusy; }
    bool wifiConnected() const { return m_wifiConnected; }
    QString wifiStatus() const { return m_wifiStatus; }

    QString currentUser() const { return m_currentUser; }
    QString hostname() const { return m_hostname; }
    QString currentTimezone() const { return m_currentTimezone; }
    QStringList timezones() const { return m_timezones; }
    bool passwordRequired() const;
    bool isSdBoot() const { return m_isSdBoot; }
    bool toolsAvailable() const;

    bool bootStatusOk() const { return m_bootStatusOk; }
    QString bootStatusText() const { return m_bootStatusText; }
    QString openAblVersion() const { return m_openAblVersion; }
    QString openAblSummary() const { return m_openAblSummary; }

    bool applying() const { return m_applying; }
    QString applyError() const { return m_applyError; }

    Q_INVOKABLE void setTheme(const QString &themeId);
    Q_INVOKABLE void setAccentColor(const QString &hexColor);
    Q_INVOKABLE void refreshDisplay();
    Q_INVOKABLE void setDisplayBrightness(const QString &target, int value);
    Q_INVOKABLE void scanWifi();
    Q_INVOKABLE void connectWifi(const QString &ssid, const QString &password);
    Q_INVOKABLE QStringList filterTimezones(const QString &query) const;
    Q_INVOKABLE void refreshStatus();
    Q_INVOKABLE void finishSetup(const QString &timezone,
                                 const QString &newHostname,
                                 const QString &newPassword,
                                 bool launchInstaller = false);
    Q_INVOKABLE void skipSetup();

Q_SIGNALS:
    void themeChanged();
    void displayChanged();
    void wifiChanged();
    void statusChanged();
    void applyingChanged();
    void setupFinished();

private:
    void setupThemeWatcher();
    void reloadThemeFromKdeglobals();
    static bool detectSdBoot();
    static QStringList loadTimezones();
    static QStringList parseNmcliEscapedLine(const QString &line);

    QFileSystemWatcher m_themeWatcher;
    QTimer m_themeReloadTimer;
    QTimer m_topBrightTimer;
    QTimer m_botBrightTimer;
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

    bool m_isSdBoot = false;

    int m_topBrightness = 1;
    int m_topMaxBrightness = 0;
    int m_bottomBrightness = 1;
    int m_bottomMaxBrightness = 0;

    QVariantList m_wifiNetworks;
    bool m_wifiBusy = false;
    bool m_wifiConnected = false;
    QString m_wifiStatus;

    QString m_currentUser;
    QString m_hostname;
    QString m_currentTimezone;
    QStringList m_timezones;

    bool m_bootStatusOk = false;
    QString m_bootStatusText;
    QString m_openAblVersion;
    QString m_openAblSummary;

    bool m_applying = false;
    QString m_applyError;
};
