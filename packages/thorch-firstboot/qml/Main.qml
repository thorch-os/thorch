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
    width: 760
    height: 450
    minimumWidth: 520
    minimumHeight: 360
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
        height: 46
        color: "#090b0f"
        border.color: win.borderCard
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 12

            Label {
                text: qsTr("Thorch Linux")
                color: win.fgMain
                font.pixelSize: 17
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

    StackLayout {
        id: stepStack
        anchors.fill: parent
        anchors.margins: 12
        currentIndex: win.step

        // Step 0: Welcome & Display
        ColumnLayout {
            spacing: 10

            Label {
                text: qsTr("Welcome to AYN Thor")
                color: win.fgMain
                font.pixelSize: 20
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
                implicitHeight: dispCol.implicitHeight + 24
                color: win.bgCard
                border.color: win.borderCard
                border.width: 1
                radius: 10

                ColumnLayout {
                    id: dispCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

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
                        implicitHeight: 34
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
                        implicitHeight: 34
                        enabled: win.backend.bottomMaxBrightness > 0
                        from: 1
                        to: Math.max(1, win.backend.bottomMaxBrightness)
                        stepSize: 1
                        value: win.backend.bottomBrightness
                        onMoved: win.backend.setDisplayBrightness("bottom", Math.round(value))
                    }
                }
            }

            Item {
                Layout.fillHeight: true
            }
        }

        // Step 1: Wi-Fi
        ColumnLayout {
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Wi-Fi")
                    color: win.fgMain
                    font.pixelSize: 20
                    font.bold: true
                }
                Item {
                    Layout.fillWidth: true
                }
                Button {
                    text: win.backend.wifiBusy ? qsTr("Scanning...") : qsTr("Rescan")
                    enabled: !win.backend.wifiBusy
                    implicitHeight: 34
                    onClicked: win.backend.scanWifi()
                }
            }

            Label {
                Layout.fillWidth: true
                text: win.backend.wifiStatus.length > 0 ? win.backend.wifiStatus : qsTr("Select a Wi-Fi network or continue offline.")
                color: win.backend.wifiConnected ? win.okColor : win.fgMuted
                elide: Text.ElideRight
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 96
                color: win.bgCard
                border.color: win.borderCard
                border.width: 1
                radius: 10

                ListView {
                    anchors.fill: parent
                    anchors.margins: 6
                    clip: true
                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                    }
                    model: win.backend.wifiNetworks
                    delegate: ItemDelegate {
                        id: wifiDelegate
                        required property var modelData
                        width: ListView.view.width
                        height: 36
                        highlighted: wifiDelegate.modelData.ssid === win.selectedSsid
                        onClicked: {
                            win.selectedSsid = wifiDelegate.modelData.ssid;
                            wifiPass.forceActiveFocus();
                        }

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
                    implicitHeight: 38
                    placeholderText: qsTr("Password for %1").arg(win.selectedSsid)
                    echoMode: TextInput.Password
                    color: win.fgMain
                    onAccepted: {
                        if (!win.backend.wifiBusy && win.selectedSsid.length > 0) {
                            win.backend.connectWifi(win.selectedSsid, wifiPass.text);
                        }
                    }
                }

                Button {
                    text: qsTr("Connect")
                    enabled: !win.backend.wifiBusy && win.selectedSsid.length > 0
                    implicitHeight: 38
                    onClicked: win.backend.connectWifi(win.selectedSsid, wifiPass.text)
                }
            }
        }

        // Step 2: Account & Timezone
        ColumnLayout {
            spacing: 8

            Label {
                text: qsTr("Account & Timezone")
                color: win.fgMain
                font.pixelSize: 20
                font.bold: true
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.bgCard
                border.color: win.borderCard
                border.width: 1
                radius: 10

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Label {
                            text: qsTr("Device hostname")
                            color: win.fgMain
                            Layout.preferredWidth: 130
                        }
                        TextField {
                            id: hostField
                            Layout.fillWidth: true
                            implicitHeight: 34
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
                            Layout.preferredWidth: 130
                        }
                        TextField {
                            id: passwordNew
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: win.backend.passwordRequired ? qsTr("Required password") : qsTr("Optional new password")
                            echoMode: TextInput.Password
                            color: win.fgMain
                        }
                        TextField {
                            id: passwordConfirm
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: qsTr("Confirm password")
                            echoMode: TextInput.Password
                            color: win.fgMain
                        }
                    }

                    Label {
                        visible: win.passwordError().length > 0
                        text: win.passwordError()
                        color: win.danger
                        font.pixelSize: 12
                    }

                    TextField {
                        id: tzFilter
                        Layout.fillWidth: true
                        implicitHeight: 34
                        placeholderText: qsTr("Search timezone (selected: %1)").arg(win.selectedTimezone)
                        color: win.fgMain
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 72
                        clip: true
                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                        }
                        model: win.backend.filterTimezones(tzFilter.text)
                        delegate: ItemDelegate {
                            id: tzDelegate
                            required property string modelData
                            width: ListView.view.width
                            height: 30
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
            spacing: 10

            Label {
                text: qsTr("Ready to Use Thorch")
                color: win.fgMain
                font.pixelSize: 20
                font.bold: true
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: summaryCol.implicitHeight + 24
                color: win.bgCard
                border.color: win.borderCard
                border.width: 1
                radius: 10

                ColumnLayout {
                    id: summaryCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Boot verification: %1").arg(win.backend.bootStatusText)
                        color: win.backend.bootStatusOk ? win.okColor : win.fgMuted
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Bootloader: %1").arg(win.backend.openAblSummary)
                        color: win.fgMain
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Timezone: %1 | Hostname: %2").arg(win.selectedTimezone).arg(hostField.text)
                        color: win.fgMuted
                        wrapMode: Text.Wrap
                    }
                }
            }

            Rectangle {
                visible: win.backend.isSdBoot && win.backend.toolsAvailable
                Layout.fillWidth: true
                implicitHeight: sdCol.implicitHeight + 20
                color: "#0e1924"
                border.color: win.accent
                border.width: 1
                radius: 10

                ColumnLayout {
                    id: sdCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4

                    Label {
                        text: qsTr("Booted from microSD")
                        color: win.accent
                        font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Choose \"Finish & Install to Internal Storage\" below to copy Thorch (and your new settings) to internal UFS storage via Thorch Tools, or open Thorch Tools anytime from the app menu.")
                        color: win.fgMain
                        wrapMode: Text.Wrap
                        font.pixelSize: 12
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

            Item {
                Layout.fillHeight: true
            }
        }
    }

    footer: Rectangle {
        height: 54
        color: "#090b0f"
        border.color: win.borderCard
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 10

            Button {
                text: qsTr("Skip")
                implicitHeight: 36
                visible: !win.backend.passwordRequired
                enabled: !win.backend.applying
                onClicked: win.backend.skipSetup()
            }

            Item {
                Layout.fillWidth: true
            }

            Button {
                text: qsTr("Back")
                implicitHeight: 36
                visible: win.step > 0
                enabled: !win.backend.applying
                onClicked: win.step -= 1
            }

            Button {
                text: qsTr("Finish & Install to Internal Storage")
                implicitHeight: 36
                visible: win.step === 3 && win.backend.isSdBoot && win.backend.toolsAvailable
                enabled: !win.backend.applying
                onClicked: win.backend.finishSetup(win.selectedTimezone, hostField.text, passwordNew.text, true)
            }

            Button {
                text: win.step < 3 ? (win.step === 1 && !win.backend.wifiConnected ? qsTr("Continue without Wi-Fi") : qsTr("Next")) : (win.backend.applying ? qsTr("Saving...") : qsTr("Finish"))
                implicitHeight: 36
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
                        win.backend.finishSetup(win.selectedTimezone, hostField.text, passwordNew.text, false);
                    }
                }
            }
        }
    }
}
