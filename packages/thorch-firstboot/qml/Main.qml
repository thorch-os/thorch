// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.thorch.firstboot

ApplicationWindow {
    id: win

    required property FirstBootBackend backend

    visible: true
    width: 820
    height: 540
    minimumWidth: 520
    minimumHeight: 420
    title: qsTr("Thorch Setup")
    color: "#000000"

    property int step: 0
    property string selectedSsid: ""
    property string selectedTimezone: backend.currentTimezone
    property bool wifiScannedOnce: false

    readonly property color bgCard: "#12141a"
    readonly property color borderCard: "#232734"
    readonly property color accent: "#3daee9"
    readonly property color fgMain: "#f2f4f8"
    readonly property color fgMuted: "#9aa3b2"
    readonly property color danger: "#f46464"
    readonly property color okColor: "#4cd98c"

    Component.onCompleted: {
        if (selectedTimezone.length === 0) {
            selectedTimezone = backend.currentTimezone;
        }
    }

    function passwordError() {
        if (passwordNew.text !== passwordConfirm.text) {
            return qsTr("Passwords do not match.");
        }
        if (win.backend.passwordRequired && passwordNew.text.length === 0) {
            return qsTr("Set a password for %1 (required for sudo and system changes).").arg(win.backend.currentUser);
        }
        return "";
    }

    header: Rectangle {
        height: 58
        color: "#090b0f"
        border.color: win.borderCard
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 12

            Label {
                text: qsTr("Thorch Linux")
                color: win.fgMain
                font.pixelSize: 18
                font.bold: true
            }

            Label {
                text: qsTr("Step %1 of 4").arg(win.step + 1)
                color: win.accent
                font.pixelSize: 13
                font.bold: true
            }

            Item {
                Layout.fillWidth: true
            }

            Row {
                spacing: 6
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: index === win.step ? 22 : 10
                        height: 6
                        radius: 3
                        color: index <= win.step ? win.accent : "#2c3242"
                    }
                }
            }
        }
    }

    Flickable {
        id: stepFlick
        anchors.fill: parent
        anchors.margins: 20
        contentWidth: stepFlick.width
        contentHeight: stepColumn.implicitHeight
        clip: true
        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
        }

        ColumnLayout {
            id: stepColumn
            width: parent.width
            spacing: 14

            // Step 0: Welcome & Display
            ColumnLayout {
                visible: win.step === 0
                Layout.fillWidth: true
                spacing: 14

                Label {
                    text: qsTr("Welcome to AYN Thor")
                    color: win.fgMain
                    font.pixelSize: 22
                    font.bold: true
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Verify both displays and set comfortable brightness levels before continuing.")
                    color: win.fgMuted
                    wrapMode: Text.Wrap
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: dispCol.implicitHeight + 28
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: dispCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: qsTr("Top display (DSI-2)")
                                color: win.fgMain
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            Label {
                                text: win.backend.topMaxBrightness > 0 ? Math.round(win.backend.topBrightness * 100 / win.backend.topMaxBrightness) + "%" : qsTr("Unavailable")
                                color: win.accent
                            }
                        }

                        Slider {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            enabled: win.backend.topMaxBrightness > 0
                            from: 1
                            to: Math.max(1, win.backend.topMaxBrightness)
                            stepSize: 1
                            value: win.backend.topBrightness
                            onMoved: win.backend.setDisplayBrightness("top", Math.round(value))
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: qsTr("Bottom display (DSI-1)")
                                color: win.fgMain
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            Label {
                                text: win.backend.bottomMaxBrightness > 0 ? Math.round(win.backend.bottomBrightness * 100 / win.backend.bottomMaxBrightness) + "%" : qsTr("Unavailable")
                                color: win.accent
                            }
                        }

                        Slider {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            enabled: win.backend.bottomMaxBrightness > 0
                            from: 1
                            to: Math.max(1, win.backend.bottomMaxBrightness)
                            stepSize: 1
                            value: win.backend.bottomBrightness
                            onMoved: win.backend.setDisplayBrightness("bottom", Math.round(value))
                        }
                    }
                }
            }

            // Step 1: Wi-Fi
            ColumnLayout {
                visible: win.step === 1
                Layout.fillWidth: true
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        text: qsTr("Wi-Fi")
                        color: win.fgMain
                        font.pixelSize: 22
                        font.bold: true
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Button {
                        text: win.backend.wifiBusy ? qsTr("Scanning...") : qsTr("Rescan")
                        enabled: !win.backend.wifiBusy
                        implicitHeight: 40
                        onClicked: win.backend.scanWifi()
                    }
                }

                Label {
                    Layout.fillWidth: true
                    text: win.backend.wifiStatus.length > 0 ? win.backend.wifiStatus : qsTr("Select a Wi-Fi network or skip this step.")
                    color: win.backend.wifiConnected ? win.okColor : win.fgMuted
                    wrapMode: Text.Wrap
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 190
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ListView {
                        anchors.fill: parent
                        anchors.margins: 6
                        clip: true
                        model: win.backend.wifiNetworks
                        delegate: ItemDelegate {
                            id: wifiDelegate
                            required property var modelData
                            width: ListView.view.width
                            height: 44
                            highlighted: wifiDelegate.modelData.ssid === win.selectedSsid
                            onClicked: win.selectedSsid = wifiDelegate.modelData.ssid

                            background: Rectangle {
                                radius: 6
                                color: wifiDelegate.highlighted ? "#1c2c3c" : (wifiDelegate.hovered ? "#171b24" : "transparent")
                            }

                            contentItem: RowLayout {
                                spacing: 10
                                Label {
                                    text: wifiDelegate.modelData.ssid
                                    color: win.fgMain
                                    font.bold: wifiDelegate.modelData.active
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Label {
                                    text: wifiDelegate.modelData.active ? qsTr("Connected") : (wifiDelegate.modelData.security.length > 0 ? wifiDelegate.modelData.security : qsTr("Open"))
                                    color: wifiDelegate.modelData.active ? win.okColor : win.fgMuted
                                    font.pixelSize: 12
                                }
                                Label {
                                    text: wifiDelegate.modelData.signal + "%"
                                    color: win.accent
                                    font.pixelSize: 12
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: win.selectedSsid.length > 0

                    TextField {
                        id: wifiPass
                        Layout.fillWidth: true
                        implicitHeight: 42
                        placeholderText: qsTr("Password for %1").arg(win.selectedSsid)
                        echoMode: TextInput.Password
                        color: win.fgMain
                    }

                    Button {
                        text: qsTr("Connect")
                        enabled: !win.backend.wifiBusy && win.selectedSsid.length > 0
                        implicitHeight: 42
                        onClicked: win.backend.connectWifi(win.selectedSsid, wifiPass.text)
                    }
                }
            }

            // Step 2: Account & Timezone
            ColumnLayout {
                visible: win.step === 2
                Layout.fillWidth: true
                spacing: 12

                Label {
                    text: qsTr("Account & Timezone")
                    color: win.fgMain
                    font.pixelSize: 22
                    font.bold: true
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: acctCol.implicitHeight + 24
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: acctCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Label {
                                text: qsTr("Device hostname")
                                color: win.fgMain
                                Layout.preferredWidth: 150
                            }
                            TextField {
                                id: hostField
                                Layout.fillWidth: true
                                implicitHeight: 40
                                text: win.backend.hostname
                                color: win.fgMain
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Label {
                                text: qsTr("Password (%1)").arg(win.backend.currentUser)
                                color: win.fgMain
                                Layout.preferredWidth: 150
                            }
                            TextField {
                                id: passwordNew
                                Layout.fillWidth: true
                                implicitHeight: 40
                                placeholderText: win.backend.passwordRequired ? qsTr("Required password") : qsTr("Optional new password")
                                echoMode: TextInput.Password
                                color: win.fgMain
                            }
                            TextField {
                                id: passwordConfirm
                                Layout.fillWidth: true
                                implicitHeight: 40
                                placeholderText: qsTr("Confirm password")
                                echoMode: TextInput.Password
                                color: win.fgMain
                            }
                        }

                        Label {
                            visible: win.passwordError().length > 0
                            text: win.passwordError()
                            color: win.danger
                        }

                        TextField {
                            id: tzFilter
                            Layout.fillWidth: true
                            implicitHeight: 40
                            placeholderText: qsTr("Search timezone (selected: %1)").arg(win.selectedTimezone)
                            color: win.fgMain
                        }

                        ListView {
                            Layout.fillWidth: true
                            implicitHeight: 120
                            clip: true
                            model: win.backend.filterTimezones(tzFilter.text)
                            delegate: ItemDelegate {
                                id: tzDelegate
                                required property string modelData
                                width: ListView.view.width
                                height: 34
                                highlighted: tzDelegate.modelData === win.selectedTimezone
                                onClicked: win.selectedTimezone = tzDelegate.modelData

                                background: Rectangle {
                                    radius: 4
                                    color: tzDelegate.highlighted ? "#1c2c3c" : "transparent"
                                }
                                contentItem: Label {
                                    text: tzDelegate.modelData
                                    color: tzDelegate.highlighted ? win.accent : win.fgMain
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }
                }
            }

            // Step 3: Done & OpenABL Status
            ColumnLayout {
                visible: win.step === 3
                Layout.fillWidth: true
                spacing: 12

                Label {
                    text: qsTr("Ready to Use Thorch")
                    color: win.fgMain
                    font.pixelSize: 22
                    font.bold: true
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: summaryCol.implicitHeight + 28
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: summaryCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8

                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Boot verification: %1").arg(win.backend.bootStatusText)
                            color: win.backend.bootStatusOk ? win.okColor : win.fgMuted
                            wrapMode: Text.Wrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("OpenABL kit version: %1").arg(win.backend.openAblVersion)
                            color: win.fgMain
                            wrapMode: Text.Wrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Timezone: %1 | Hostname: %2").arg(win.selectedTimezone).arg(hostField.text)
                            color: win.fgMuted
                            wrapMode: Text.Wrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Note: OpenABL flashing scripts remain in /boot/openabl (never auto-flashed by setup).")
                            color: win.fgMuted
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Label {
                    visible: win.backend.applyError.length > 0
                    Layout.fillWidth: true
                    text: win.backend.applyError
                    color: win.danger
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    footer: Rectangle {
        height: 64
        color: "#090b0f"
        border.color: win.borderCard
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 10

            Button {
                text: qsTr("Skip")
                implicitHeight: 42
                visible: !win.backend.passwordRequired
                enabled: !win.backend.applying
                onClicked: win.backend.skipSetup()
            }

            Item {
                Layout.fillWidth: true
            }

            Button {
                text: qsTr("Back")
                implicitHeight: 42
                visible: win.step > 0
                enabled: !win.backend.applying
                onClicked: win.step -= 1
            }

            Button {
                text: win.step < 3 ? (win.step === 1 && !win.backend.wifiConnected ? qsTr("Continue without Wi-Fi") : qsTr("Next")) : (win.backend.applying ? qsTr("Saving...") : qsTr("Finish"))
                implicitHeight: 42
                enabled: !win.backend.applying && !(win.step === 2 && win.passwordError().length > 0)
                onClicked: {
                    if (win.step < 3) {
                        win.step += 1;
                        if (win.step === 1 && !win.wifiScannedOnce) {
                            win.wifiScannedOnce = true;
                            win.backend.scanWifi();
                        } else if (win.step === 3) {
                            win.backend.refreshStatus();
                        }
                    } else {
                        win.backend.finishSetup(win.selectedTimezone, hostField.text, passwordNew.text);
                    }
                }
            }
        }
    }
}
