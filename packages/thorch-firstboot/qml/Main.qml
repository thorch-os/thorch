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
    width: 600
    height: 430
    minimumWidth: 480
    minimumHeight: 350
    title: qsTr("Thorch Setup")
    color: win.backend.surfaceCanvas

    property int step: 0
    property string selectedSsid: ""
    property string selectedSecurity: ""
    readonly property bool selectedActive: {
        if (win.selectedSsid.length === 0) {
            return false;
        }
        const nets = win.backend.wifiNetworks;
        for (let i = 0; i < nets.length; ++i) {
            if (nets[i].ssid === win.selectedSsid) {
                return !!nets[i].active;
            }
        }
        return false;
    }
    property bool showWifiPassword: false
    property bool showAccountPassword: false
    property string selectedTimezone: backend.currentTimezone
    property bool wifiScannedOnce: false

    readonly property color dangerColor: win.backend.isLightTheme ? "#DC2626" : "#EF4444"
    readonly property color okColor: win.backend.isLightTheme ? "#059669" : "#10B981"

    Component.onCompleted: {
        if (selectedTimezone.length === 0) {
            selectedTimezone = backend.currentTimezone;
        }
    }

    function hostnameError() {
        const h = hostField.text.trim();
        if (h.length === 0) {
            return "";
        }
        if (!/^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$/.test(h)) {
            return qsTr("Hostname may only use letters, digits, and hyphens (must start/end with letter or digit).");
        }
        return "";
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

    function accountFormError() {
        const he = hostnameError();
        if (he.length > 0) {
            return he;
        }
        return passwordError();
    }

    component ThorchButton: Button {
        id: btn
        property bool primary: false
        implicitHeight: 36
        leftPadding: 14
        rightPadding: 14
        topPadding: 6
        bottomPadding: 6

        background: Rectangle {
            radius: 10
            color: {
                if (!btn.enabled) {
                    return win.backend.surfaceElevated;
                }
                if (btn.primary) {
                    return btn.down ? Qt.darker(win.backend.accentColor, 1.15) : win.backend.accentColor;
                }
                return btn.down ? win.backend.borderHairline : win.backend.surfaceElevated;
            }
            border.color: btn.primary ? win.backend.accentColor : win.backend.borderHairline
            border.width: 1
            opacity: btn.enabled ? 1.0 : 0.45
        }

        contentItem: Text {
            text: btn.text
            color: {
                if (!btn.enabled) {
                    return win.backend.textMuted;
                }
                return btn.primary ? win.backend.accentTextColor : win.backend.textPrimary;
            }
            font.pixelSize: 12
            font.weight: btn.primary ? Font.Bold : Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            opacity: btn.enabled ? 1.0 : 0.72
        }
    }

    component ThorchTextField: TextField {
        id: tf
        implicitHeight: 36
        leftPadding: 12
        rightPadding: 12
        color: win.backend.textPrimary
        placeholderTextColor: win.backend.textMuted
        selectionColor: win.backend.accentColor
        selectedTextColor: win.backend.accentTextColor
        font.pixelSize: 12

        background: Rectangle {
            radius: 10
            color: win.backend.surfaceElevated
            border.color: tf.activeFocus ? win.backend.accentColor : win.backend.borderHairline
            border.width: tf.activeFocus ? 1.5 : 1
        }
    }

    component ThorchSlider: Slider {
        id: sl
        implicitHeight: 30

        background: Rectangle {
            x: sl.leftPadding
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            width: sl.availableWidth
            height: 6
            radius: 3
            color: win.backend.surfaceElevated

            Rectangle {
                width: sl.visualPosition * parent.width
                height: parent.height
                radius: 3
                color: win.backend.accentColor
            }
        }

        handle: Rectangle {
            x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            implicitWidth: 20
            implicitHeight: 20
            radius: 10
            color: sl.pressed ? Qt.darker(win.backend.accentColor, 1.1) : win.backend.accentColor
            border.color: win.backend.surfaceCard
            border.width: 2
        }
    }

    header: Rectangle {
        height: 44
        color: win.backend.surfaceCard

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: win.backend.borderHairline
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 10

            Label {
                text: qsTr("Thorch Linux")
                color: win.backend.textPrimary
                font.pixelSize: 16
                font.bold: true
            }

            Label {
                text: qsTr("Step %1 of 4").arg(win.step + 1)
                color: win.backend.accentColor
                font.pixelSize: 12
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
                        width: index === win.step ? 22 : 8
                        height: 6
                        radius: 3
                        color: index <= win.step ? win.backend.accentColor : win.backend.borderHairline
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

        // Step 0: Look, Accent & Display Brightness
        ScrollView {
            id: step0Scroll
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: step0Scroll.availableWidth
                spacing: 8

                Label {
                    text: qsTr("Welcome to AYN Thor")
                    color: win.backend.textPrimary
                    font.pixelSize: 18
                    font.bold: true
                }

                // Compact Theme & Accent Card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: themeCol.implicitHeight + 18
                    color: win.backend.surfaceCard
                    border.color: win.backend.borderHairline
                    border.width: 1
                    radius: 12

                    ColumnLayout {
                        id: themeCol
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                text: qsTr("Theme")
                                color: win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: true
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: 9
                                color: win.backend.surfaceElevated
                                border.color: win.backend.borderHairline
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    spacing: 3

                                    Repeater {
                                        model: [
                                            {
                                                id: "slate-dark",
                                                label: qsTr("Slate Dark")
                                            },
                                            {
                                                id: "paper-light",
                                                label: qsTr("Paper Light")
                                            },
                                            {
                                                id: "oled-black",
                                                label: qsTr("OLED Black")
                                            }
                                        ]
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool selected: win.backend.themeId === modelData.id
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: 6
                                            color: selected ? win.backend.accentColor : "transparent"

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: selected ? win.backend.accentTextColor : win.backend.textPrimary
                                                font.pixelSize: 11
                                                font.bold: selected
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: win.backend.setTheme(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Label {
                                text: qsTr("Accent")
                                color: win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: true
                            }

                            RowLayout {
                                spacing: 8
                                Repeater {
                                    model: [
                                        {
                                            hex: "#12B59A",
                                            name: qsTr("Aurora")
                                        },
                                        {
                                            hex: "#4C82FB",
                                            name: qsTr("Cobalt")
                                        },
                                        {
                                            hex: "#8B6CF6",
                                            name: qsTr("Iris")
                                        },
                                        {
                                            hex: "#E54D6E",
                                            name: qsTr("Crimson")
                                        },
                                        {
                                            hex: "#E07838",
                                            name: qsTr("Ember")
                                        },
                                        {
                                            hex: "#7E90A8",
                                            name: qsTr("Frost")
                                        }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        readonly property bool chosen: win.backend.accentHex.toUpperCase() === modelData.hex
                                        Layout.preferredWidth: 24
                                        Layout.preferredHeight: 24
                                        radius: 12
                                        color: modelData.hex
                                        border.color: chosen ? win.backend.textPrimary : "transparent"
                                        border.width: chosen ? 2.5 : 0
                                        ToolTip.visible: swatchMouse.containsMouse
                                        ToolTip.text: modelData.name

                                        MouseArea {
                                            id: swatchMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: win.backend.setAccentColor(modelData.hex)
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // Compact Brightness Card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: dispCol.implicitHeight + 18
                    color: win.backend.surfaceCard
                    border.color: win.backend.borderHairline
                    border.width: 1
                    radius: 12

                    ColumnLayout {
                        id: dispCol
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: qsTr("Top display (DSI-2)")
                                color: win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            Label {
                                text: win.backend.topMaxBrightness > 0 ? Math.round(win.backend.topBrightness * 100 / win.backend.topMaxBrightness) + "%" : qsTr("Unavailable")
                                color: win.backend.accentColor
                                font.pixelSize: 12
                                font.bold: true
                            }
                        }

                        ThorchSlider {
                            Layout.fillWidth: true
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
                                color: win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            Label {
                                text: win.backend.bottomMaxBrightness > 0 ? Math.round(win.backend.bottomBrightness * 100 / win.backend.bottomMaxBrightness) + "%" : qsTr("Unavailable")
                                color: win.backend.accentColor
                                font.pixelSize: 12
                                font.bold: true
                            }
                        }

                        ThorchSlider {
                            Layout.fillWidth: true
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
        }

        // Step 1: Wi-Fi (guaranteed compact fit with password row visible)
        ColumnLayout {
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Wi-Fi")
                    color: win.backend.textPrimary
                    font.pixelSize: 18
                    font.bold: true
                }
                Label {
                    Layout.fillWidth: true
                    text: win.backend.wifiStatus.length > 0 ? win.backend.wifiStatus : qsTr("Select a network or continue offline.")
                    color: win.backend.wifiConnected ? win.okColor : win.backend.textMuted
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                ThorchButton {
                    text: win.backend.wifiBusy ? qsTr("Scanning...") : qsTr("Rescan")
                    enabled: !win.backend.wifiBusy
                    implicitHeight: 32
                    onClicked: win.backend.scanWifi()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 80
                color: win.backend.surfaceCard
                border.color: win.backend.borderHairline
                border.width: 1
                radius: 12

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
                        height: 34
                        highlighted: wifiDelegate.modelData.ssid === win.selectedSsid
                        onClicked: {
                            if (win.selectedSsid !== wifiDelegate.modelData.ssid) {
                                wifiPass.text = "";
                            }
                            win.selectedSsid = wifiDelegate.modelData.ssid;
                            win.selectedSecurity = wifiDelegate.modelData.security || "";
                            if (!wifiDelegate.modelData.active && win.selectedSecurity.length > 0 && win.selectedSecurity !== "--") {
                                wifiPass.forceActiveFocus();
                            }
                        }

                        background: Rectangle {
                            radius: 8
                            color: wifiDelegate.highlighted ? win.backend.accentSoftColor : (wifiDelegate.hovered ? win.backend.surfaceElevated : "transparent")
                            border.color: wifiDelegate.highlighted ? win.backend.accentColor : "transparent"
                            border.width: wifiDelegate.highlighted ? 1 : 0
                        }

                        contentItem: RowLayout {
                            spacing: 10
                            Label {
                                text: wifiDelegate.modelData.ssid
                                color: win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: wifiDelegate.modelData.active || wifiDelegate.highlighted
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Label {
                                text: wifiDelegate.modelData.active ? qsTr("Connected") : (wifiDelegate.modelData.security.length > 0 ? wifiDelegate.modelData.security : qsTr("Open"))
                                color: wifiDelegate.modelData.active ? win.okColor : win.backend.textMuted
                                font.pixelSize: 11
                            }
                            Label {
                                text: wifiDelegate.modelData.signal + "%"
                                color: win.backend.accentColor
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: win.selectedSsid.length > 0 && !win.selectedActive
                readonly property bool isOpenNetwork: win.selectedSecurity.length === 0 || win.selectedSecurity === "--"

                ThorchTextField {
                    id: wifiPass
                    visible: !parent.isOpenNetwork
                    Layout.fillWidth: true
                    placeholderText: qsTr("Password for %1").arg(win.selectedSsid)
                    echoMode: win.showWifiPassword ? TextInput.Normal : TextInput.Password
                    onAccepted: {
                        if (!win.backend.wifiBusy && win.selectedSsid.length > 0) {
                            win.backend.connectWifi(win.selectedSsid, wifiPass.text);
                        }
                    }
                }

                ThorchButton {
                    visible: !parent.isOpenNetwork
                    leftPadding: 10
                    rightPadding: 10
                    text: win.showWifiPassword ? qsTr("Hide") : qsTr("Show")
                    onClicked: win.showWifiPassword = !win.showWifiPassword
                }

                Label {
                    visible: parent.isOpenNetwork
                    Layout.fillWidth: true
                    text: qsTr("Open network: %1").arg(win.selectedSsid)
                    color: win.backend.textMuted
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }

                ThorchButton {
                    primary: true
                    text: qsTr("Connect")
                    enabled: !win.backend.wifiBusy && win.selectedSsid.length > 0
                    onClicked: win.backend.connectWifi(win.selectedSsid, parent.isOpenNetwork ? "" : wifiPass.text)
                }
            }
        }

        // Step 2: Account & Timezone
        ColumnLayout {
            spacing: 8

            Label {
                text: qsTr("Account & Timezone")
                color: win.backend.textPrimary
                font.pixelSize: 18
                font.bold: true
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.backend.surfaceCard
                border.color: win.backend.borderHairline
                border.width: 1
                radius: 12

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Label {
                            text: qsTr("Hostname")
                            color: win.backend.textPrimary
                            font.pixelSize: 12
                            font.bold: true
                            Layout.preferredWidth: 100
                        }
                        ThorchTextField {
                            id: hostField
                            Layout.fillWidth: true
                            implicitHeight: 34
                            text: win.backend.hostname
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Label {
                            text: qsTr("Password (%1)").arg(win.backend.currentUser)
                            color: win.backend.textPrimary
                            font.pixelSize: 12
                            font.bold: true
                            Layout.preferredWidth: 112
                            elide: Text.ElideRight
                        }
                        ThorchTextField {
                            id: passwordNew
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: win.backend.passwordRequired ? qsTr("Required") : qsTr("Optional")
                            echoMode: win.showAccountPassword ? TextInput.Normal : TextInput.Password
                        }
                        ThorchTextField {
                            id: passwordConfirm
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: qsTr("Confirm")
                            echoMode: win.showAccountPassword ? TextInput.Normal : TextInput.Password
                        }
                        ThorchButton {
                            implicitHeight: 34
                            leftPadding: 9
                            rightPadding: 9
                            text: win.showAccountPassword ? qsTr("Hide") : qsTr("Show")
                            onClicked: win.showAccountPassword = !win.showAccountPassword
                        }
                    }

                    Label {
                        visible: win.accountFormError().length > 0
                        Layout.fillWidth: true
                        text: win.accountFormError()
                        color: win.dangerColor
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ThorchTextField {
                            id: tzFilter
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: qsTr("Type city or region (selected: %1)").arg(win.selectedTimezone)
                        }
                        Label {
                            text: win.selectedTimezone
                            color: win.backend.accentColor
                            font.pixelSize: 11
                            font.bold: true
                            elide: Text.ElideMiddle
                            Layout.maximumWidth: 150
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 64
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
                                radius: 6
                                color: tzDelegate.highlighted ? win.backend.accentSoftColor : "transparent"
                            }
                            contentItem: Label {
                                text: tzDelegate.modelData
                                color: tzDelegate.highlighted ? win.backend.accentColor : win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: tzDelegate.highlighted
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
                color: win.backend.textPrimary
                font.pixelSize: 18
                font.bold: true
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: summaryCol.implicitHeight + 20
                color: win.backend.surfaceCard
                border.color: win.backend.borderHairline
                border.width: 1
                radius: 12

                ColumnLayout {
                    id: summaryCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Boot verification: %1").arg(win.backend.bootStatusText)
                        color: win.backend.bootStatusOk ? win.okColor : win.backend.textMuted
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Bootloader: %1").arg(win.backend.openAblSummary)
                        color: win.backend.textPrimary
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Timezone: %1 | Hostname: %2").arg(win.selectedTimezone).arg(hostField.text)
                        color: win.backend.textMuted
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                }
            }

            Rectangle {
                visible: win.backend.isSdBoot && win.backend.toolsAvailable
                Layout.fillWidth: true
                implicitHeight: sdCol.implicitHeight + 20
                color: win.backend.accentSoftColor
                border.color: win.backend.accentColor
                border.width: 1
                radius: 12

                ColumnLayout {
                    id: sdCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4

                    Label {
                        text: qsTr("Booted from microSD")
                        color: win.backend.accentColor
                        font.pixelSize: 12
                        font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Choose \"Finish & Install to Internal Storage\" below to copy Thorch (and your new settings) to internal UFS storage via Thorch Tools, or open Thorch Tools anytime from the app menu.")
                        color: win.backend.textPrimary
                        wrapMode: Text.Wrap
                        font.pixelSize: 11
                    }
                }
            }

            Label {
                visible: win.backend.applyError.length > 0
                Layout.fillWidth: true
                text: win.backend.applyError
                color: win.dangerColor
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }

            Item {
                Layout.fillHeight: true
            }
        }
    }

    footer: Rectangle {
        height: 52
        color: win.backend.surfaceCard

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: win.backend.borderHairline
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 8

            ThorchButton {
                text: qsTr("Skip")
                visible: !win.backend.passwordRequired
                enabled: !win.backend.applying
                onClicked: win.backend.skipSetup()
            }

            Item {
                Layout.fillWidth: true
            }

            ThorchButton {
                text: qsTr("Back")
                visible: win.step > 0
                enabled: !win.backend.applying
                onClicked: win.step -= 1
            }

            ThorchButton {
                text: qsTr("Finish & Install")
                visible: win.step === 3 && win.backend.isSdBoot && win.backend.toolsAvailable
                enabled: !win.backend.applying
                onClicked: win.backend.finishSetup(win.selectedTimezone, hostField.text, passwordNew.text, true)
            }

            ThorchButton {
                primary: true
                text: win.step < 3 ? (win.step === 1 && !win.backend.wifiConnected ? qsTr("Skip Wi-Fi") : qsTr("Next")) : (win.backend.applying ? qsTr("Saving...") : qsTr("Finish"))
                enabled: !win.backend.applying && !(win.step === 2 && win.accountFormError().length > 0)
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
