// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import org.thorch.controlcenter 1.0

Window {
    id: overlayWindow
    width: 620
    height: 540
    visible: false
    color: "transparent"
    title: "Thorch Control Center"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    property var backend: thorchShell.backend
    readonly property bool panelOpen: thorchShell.overlayOpen

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: overlayWindow.backend.isLightTheme ? "#141921" : "#000000"
        opacity: overlayWindow.panelOpen ? (overlayWindow.backend.isLightTheme ? 0.36 : 0.62) : 0.0
        Behavior on opacity {
            NumberAnimation {
                duration: 160
                easing.type: Easing.OutQuad
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: thorchShell.closeOverlay()
        }
    }

    Item {
        id: sheetContainer
        width: parent.width
        height: parent.height
        y: overlayWindow.panelOpen ? 0 : -height

        Behavior on y {
            NumberAnimation {
                id: slideAnim
                duration: 180
                easing.type: Easing.OutCubic
                onRunningChanged: {
                    if (!running && !overlayWindow.panelOpen) {
                        thorchShell.notifyOverlayHidden();
                    }
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top action & swipe-up header strip inside overlay
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                color: overlayWindow.backend.surfaceCanvas

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: overlayWindow.backend.borderHairline
                }

                MouseArea {
                    anchors.fill: parent
                    property real startY: 0
                    property bool swiped: false
                    onPressed: function (mouse) {
                        startY = mouse.y;
                        swiped = false;
                    }
                    onPositionChanged: function (mouse) {
                        if (pressed && !swiped && (startY - mouse.y) >= 8) {
                            swiped = true;
                            thorchShell.closeOverlay();
                        }
                    }
                    onClicked: {
                        if (!swiped) {
                            thorchShell.closeOverlay();
                        }
                    }
                }

                // Left pill: Minimize bottom apps (go straight to bottom Home dashboard)
                Rectangle {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    height: 24
                    width: homeBtnTxt.implicitWidth + 16
                    radius: 12
                    color: overlayWindow.backend.surfaceElevated
                    border.color: homeBtnMouse.pressed ? overlayWindow.backend.accentColor : overlayWindow.backend.borderHairline
                    border.width: 1

                    Text {
                        id: homeBtnTxt
                        anchors.centerIn: parent
                        text: "Hide Bottom Apps"
                        color: overlayWindow.backend.textPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }

                    MouseArea {
                        id: homeBtnMouse
                        anchors.fill: parent
                        onClicked: {
                            overlayWindow.backend.windowAction("minimize-bottom");
                            thorchShell.closeOverlay();
                        }
                    }
                }

                // Center pull handle + clock
                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 56
                        height: 4
                        radius: 2
                        color: overlayWindow.backend.accentColor
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: overlayWindow.backend.clockText
                        color: overlayWindow.backend.textMuted
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                // Right pill: Instant Done / Close overlay button
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    height: 24
                    width: doneBtnTxt.implicitWidth + 18
                    radius: 12
                    color: overlayWindow.backend.accentSoftColor
                    border.color: overlayWindow.backend.accentColor
                    border.width: 1

                    Text {
                        id: doneBtnTxt
                        anchors.centerIn: parent
                        text: "Done"
                        color: overlayWindow.backend.isLightTheme ? overlayWindow.backend.accentColor : overlayWindow.backend.textPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: thorchShell.closeOverlay()
                    }
                }
            }

            ControlDashboard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                isOverlay: true
                backend: overlayWindow.backend
                currentTab: thorchShell.currentTab
                onTabSelected: function (idx) {
                    thorchShell.currentTab = idx;
                }
                onCloseRequested: thorchShell.closeOverlay()
            }
        }
    }
}
