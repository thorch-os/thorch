// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import org.thorch.controlcenter 1.0

Window {
    id: barWindow

    property var backend: thorchShell.backend

    function perfShort(mode) {
        switch (mode) {
        case "eco":
            return "ECO";
        case "balanced":
            return "BAL";
        case "performance":
            return "PERF";
        case "max":
            return "MAX";
        default:
            return "CUST";
        }
    }

    width: 620
    height: 28
    visible: false
    color: "transparent"
    title: "Thorch Status Bar"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(barWindow.backend.surfaceCanvas.r, barWindow.backend.surfaceCanvas.g, barWindow.backend.surfaceCanvas.b, 0.95)

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: barWindow.backend.borderHairline
        }

        // Swipe down anywhere on the status bar or tap to summon the Control Center overlay.
        MouseArea {
            id: swipeArea

            property real startY: 0
            property bool triggered: false

            anchors.fill: parent
            onPressed: function (mouse) {
                startY = mouse.y;
                triggered = false;
            }
            onPositionChanged: function (mouse) {
                if (pressed && !triggered && (mouse.y - startY) >= 10) {
                    triggered = true;
                    thorchShell.openOverlay();
                }
            }
            onClicked: function (mouse) {
                if (!triggered)
                    thorchShell.toggleOverlay();
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            // Left: Time + Perf Badge + Compact live vitals
            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 6

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: barWindow.backend.clockText
                    color: barWindow.backend.textPrimary
                    font.pixelSize: 13
                    font.bold: true
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: perfBadgeText.implicitWidth + 12
                    radius: 9
                    color: barWindow.backend.accentSoftColor
                    border.color: barWindow.backend.accentColor
                    border.width: 1

                    Text {
                        id: perfBadgeText

                        anchors.centerIn: parent
                        text: barWindow.perfShort(barWindow.backend.perfProfile)
                        color: barWindow.backend.isLightTheme ? barWindow.backend.accentColor : barWindow.backend.textPrimary
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: barWindow.backend.tempCelsius + "°C · " + barWindow.backend.ramUsedGb.toFixed(1) + "G"
                    color: barWindow.backend.textMuted
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                Rectangle {
                    visible: barWindow.backend.controllerMouseEnabled
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: mouseText.implicitWidth + 10
                    radius: 9
                    color: barWindow.backend.surfaceElevated
                    border.color: barWindow.backend.borderHairline
                    border.width: 1

                    Text {
                        id: mouseText

                        anchors.centerIn: parent
                        text: "MOUSE"
                        color: barWindow.backend.textPrimary
                        font.pixelSize: 9
                        font.bold: true
                    }
                }

                Rectangle {
                    visible: barWindow.backend.caffeineEnabled
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: awakeText.implicitWidth + 10
                    radius: 9
                    color: barWindow.backend.accentSoftColor
                    border.color: barWindow.backend.accentColor
                    border.width: 1

                    Text {
                        id: awakeText

                        anchors.centerIn: parent
                        text: "AWAKE"
                        color: barWindow.backend.isLightTheme ? barWindow.backend.accentColor : barWindow.backend.textPrimary
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
            }

            // Center spacer + Pull-Down Handle Pill
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Row {
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 64
                        height: 4
                        radius: 2
                        color: swipeArea.pressed ? barWindow.backend.accentColor : barWindow.backend.borderHairline
                    }

                    GlyphIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 11
                        height: 11
                        name: "chevron-down"
                        iconColor: swipeArea.pressed ? barWindow.backend.accentColor : barWindow.backend.textMuted
                    }
                }
            }

            // Right: Net rate + Wi-Fi + BT + Battery %
            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: barWindow.backend.netRateText
                    color: barWindow.backend.textMuted
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                GlyphIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 13
                    height: 13
                    name: barWindow.backend.wifiConnected ? "wifi" : "wifi-off"
                    iconColor: barWindow.backend.wifiConnected ? barWindow.backend.textPrimary : barWindow.backend.textMuted
                    opacity: barWindow.backend.wifiConnected ? 1 : (barWindow.backend.wifiEnabled ? 0.65 : 0.35)
                }

                GlyphIcon {
                    visible: barWindow.backend.bluetoothEnabled
                    anchors.verticalCenter: parent.verticalCenter
                    width: 13
                    height: 13
                    name: "bluetooth"
                    iconColor: barWindow.backend.accentColor
                }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 10
                        radius: 2.5
                        color: "transparent"
                        border.color: barWindow.backend.batteryCharging ? "#10B981" : (barWindow.backend.batteryPercent <= 15 ? "#EF4444" : barWindow.backend.textMuted)
                        border.width: 1.2

                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            height: 6
                            radius: 1
                            width: Math.max(2, Math.round((parent.width - 4) * Math.max(0, Math.min(100, barWindow.backend.batteryPercent)) / 100))
                            color: barWindow.backend.batteryCharging ? "#10B981" : (barWindow.backend.batteryPercent <= 15 ? "#EF4444" : barWindow.backend.textPrimary)
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: barWindow.backend.batteryPercent + "%"
                        color: barWindow.backend.batteryCharging ? "#10B981" : barWindow.backend.textPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }
                }
            }
        }
    }
}
