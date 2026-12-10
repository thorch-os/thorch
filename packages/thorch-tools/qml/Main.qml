// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.thorch.tools

ApplicationWindow {
    id: win

    required property ToolsBackend backend
    property int initialTab: 0
    property int currentTab: initialTab

    visible: true
    width: 820
    height: 460
    minimumWidth: 580
    minimumHeight: 380
    title: qsTr("Thorch Tools")
    color: "#000000"

    readonly property color bgRail: "#090b0f"
    readonly property color bgCard: "#12141a"
    readonly property color borderCard: "#232734"
    readonly property color accent: "#3daee9"
    readonly property color fgMain: "#f2f4f8"
    readonly property color fgMuted: "#9aa3b2"
    readonly property color danger: "#f46464"
    readonly property color okColor: "#4cd98c"

    property int keepGib: 32
    onKeepGibChanged: {}

    Component.onCompleted: {
        if (backend.storageUserdataDefaultGib > 0) {
            keepGib = backend.storageUserdataDefaultGib;
        }
    }

    Connections {
        target: win.backend
        function onStorageChanged() {
            if (win.backend.storageUserdataDefaultGib > 0) {
                win.keepGib = win.backend.storageUserdataDefaultGib;
            }
        }
    }

    function controlPromptText() {
        if (win.backend.padPhase === "review") {
            return qsTr("Test both sticks and triggers, then choose Save Calibration or Discard.");
        }
        const ctrl = win.backend.padControl === "left_stick" ? qsTr("Left Stick") : (win.backend.padControl === "right_stick" ? qsTr("Right Stick") : (win.backend.padControl === "left_trigger" ? qsTr("Left Trigger") : qsTr("Right Trigger")));
        const verb = win.backend.padStage === "release" ? qsTr("Release %1 back to center/rest").arg(ctrl) : (win.backend.padDirection.length > 0 ? qsTr("Hold %1 %2 until filled").arg(ctrl).arg(win.backend.padDirection) : qsTr("Pull %1 all the way and hold").arg(ctrl));
        return qsTr("Step %1/%2: %3").arg(win.backend.padStep).arg(win.backend.padSteps).arg(verb);
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left navigation rail
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 164
            color: win.bgRail
            border.color: win.borderCard
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                Label {
                    text: qsTr("Thorch Tools")
                    color: win.fgMain
                    font.pixelSize: 16
                    font.bold: true
                }
                Label {
                    text: win.backend.isSdBoot ? qsTr("Booted: microSD") : qsTr("Booted: Internal UFS")
                    color: win.backend.isSdBoot ? win.accent : win.okColor
                    font.pixelSize: 11
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: win.borderCard
                }

                Repeater {
                    model: [qsTr("Overview"), qsTr("Internal Storage"), qsTr("Bootloader"), qsTr("Controller"), qsTr("Apps & Gaming")]
                    delegate: ItemDelegate {
                        id: navBtn
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        height: 36
                        highlighted: win.currentTab === navBtn.index
                        onClicked: win.currentTab = navBtn.index

                        background: Rectangle {
                            radius: 6
                            color: navBtn.highlighted ? "#182838" : (navBtn.hovered ? "#151922" : "transparent")
                            border.color: navBtn.highlighted ? win.accent : "transparent"
                            border.width: navBtn.highlighted ? 1 : 0
                        }
                        contentItem: Label {
                            text: navBtn.modelData
                            color: navBtn.highlighted ? win.fgMain : win.fgMuted
                            font.bold: navBtn.highlighted
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }

                Item {
                    Layout.fillHeight: true
                }

                Button {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    text: qsTr("Refresh")
                    onClicked: win.backend.refreshAll()
                }
            }
        }

        // Main content area
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: win.currentTab

            // Tab 0: Overview
            ScrollView {
                id: overviewScroll
                clip: true
                padding: 12
                contentWidth: availableWidth

                ColumnLayout {
                    width: overviewScroll.availableWidth
                    spacing: 10

                    Label {
                        text: qsTr("System Overview")
                        color: win.fgMain
                        font.pixelSize: 20
                        font.bold: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: sysCol.implicitHeight + 20
                        color: win.bgCard
                        border.color: win.borderCard
                        border.width: 1
                        radius: 10

                        ColumnLayout {
                            id: sysCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Label {
                                text: qsTr("Hostname: %1   |   Kernel: %2").arg(win.backend.hostname).arg(win.backend.kernelRelease)
                                color: win.fgMain
                                wrapMode: Text.Wrap
                            }
                            Label {
                                text: qsTr("Root: %1 (%2)   |   Session: %3").arg(win.backend.rootSource).arg(win.backend.rootFstype).arg(win.backend.activeSession)
                                color: win.fgMuted
                                wrapMode: Text.Wrap
                            }
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Boot Check: %1").arg(win.backend.bootStatusText)
                                color: win.backend.bootStatusOk ? win.okColor : win.danger
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: quickGrid.implicitHeight + 20
                        color: win.bgCard
                        border.color: win.borderCard
                        border.width: 1
                        radius: 10

                        GridLayout {
                            id: quickGrid
                            anchors.fill: parent
                            anchors.margins: 10
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Thorch Hardware Settings")
                                onClicked: win.backend.openHardwareSettings()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Reset Dual-Display Layout")
                                onClicked: win.backend.runDisplaySetup()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Switch to Plasma Desktop")
                                onClicked: win.backend.switchSession("desktop")
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Switch to Plasma Mobile")
                                onClicked: win.backend.switchSession("mobile")
                            }
                            Button {
                                Layout.fillWidth: true
                                text: win.backend.sshEnabled ? qsTr("SSH Server: ON (Toggle)") : qsTr("SSH Server: OFF (Toggle)")
                                onClicked: win.backend.toggleSsh()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: win.backend.usbNetworkEnabled ? qsTr("USB Gadget Net: ON (Toggle)") : qsTr("USB Gadget Net: OFF (Toggle)")
                                onClicked: win.backend.toggleUsbNetwork()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Run First-Boot Wizard")
                                onClicked: win.backend.launchFirstboot()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Install to Internal UFS...")
                                enabled: win.backend.isSdBoot
                                onClicked: win.currentTab = 1
                            }
                        }
                    }

                    Label {
                        visible: win.backend.actionStatus.length > 0
                        Layout.fillWidth: true
                        text: win.backend.actionStatus
                        color: win.accent
                        wrapMode: Text.Wrap
                    }
                }
            }

            // Tab 1: Internal Storage
            ColumnLayout {
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12

                    Label {
                        text: qsTr("Install to Internal Storage")
                        color: win.fgMain
                        font.pixelSize: 20
                        font.bold: true
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Button {
                        text: win.backend.storageProbing ? qsTr("Scanning...") : qsTr("Rescan")
                        enabled: !win.backend.storageProbing && !win.backend.installRunning
                        onClicked: win.backend.probeStorage()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    implicitHeight: stCol.implicitHeight + 20
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: stCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        Label {
                            Layout.fillWidth: true
                            color: win.fgMain
                            font.bold: true
                            wrapMode: Text.Wrap
                            text: {
                                if (win.backend.storageProbing)
                                    return qsTr("Inspecting internal partitions...");
                                if (win.backend.storageMode === "reuse_existing")
                                    return qsTr("Existing internal Thorch partitions ready (%1, %2)").arg(win.backend.storageBootDevice).arg(win.backend.storageRootDevice);
                                if (win.backend.storageMode === "reuse_post_userdata")
                                    return qsTr("Free internal space found after Android userdata on %1 (~%2 GiB available — Android userdata will NOT be wiped)").arg(win.backend.storageDisk).arg(Math.round(win.backend.storagePostUserdataFreeMib / 1024));
                                if (win.backend.storageMode === "shrink_userdata")
                                    return qsTr("Dual-boot setup on %1 will shrink and wipe Android userdata (%2 GiB total)").arg(win.backend.storageDisk).arg(win.backend.storageUserdataOrigGib);
                                return win.backend.storageReason.length > 0 ? win.backend.storageReason : qsTr("Internal install not available.");
                            }
                        }

                        ColumnLayout {
                            visible: win.backend.storageMode === "shrink_userdata"
                            Layout.fillWidth: true
                            spacing: 4

                            Label {
                                text: qsTr("Android userdata size after resize: %1 GiB (range %2–%3 GiB)").arg(win.keepGib).arg(win.backend.storageUserdataMinGib).arg(win.backend.storageUserdataMaxGib)
                                color: win.fgMuted
                                font.pixelSize: 12
                            }
                            Slider {
                                Layout.fillWidth: true
                                enabled: !win.backend.installRunning
                                from: Math.max(1, win.backend.storageUserdataMinGib)
                                to: Math.max(win.backend.storageUserdataMinGib, win.backend.storageUserdataMaxGib)
                                stepSize: 1
                                value: win.keepGib
                                onMoved: win.keepGib = Math.round(value)
                            }
                        }

                        RowLayout {
                            visible: !win.backend.installSucceeded && (win.backend.storageMode === "reuse_existing" || win.backend.storageMode === "reuse_post_userdata" || win.backend.storageMode === "shrink_userdata")
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: installConfirm
                                Layout.fillWidth: true
                                enabled: !win.backend.installRunning
                                placeholderText: qsTr("Type INSTALL THORCH to confirm formatting target partitions")
                                color: win.fgMain
                            }

                            Button {
                                text: win.backend.installRunning ? qsTr("Installing...") : qsTr("Install Now")
                                enabled: !win.backend.installRunning && installConfirm.text.trim() === "INSTALL THORCH"
                                onClicked: win.backend.startInternalInstall(win.keepGib)
                            }
                        }

                        RowLayout {
                            visible: win.backend.installRunning || win.backend.installSucceeded
                            Layout.fillWidth: true
                            spacing: 10

                            ProgressBar {
                                Layout.fillWidth: true
                                from: 0.0
                                to: 1.0
                                value: win.backend.installProgress
                            }
                            Label {
                                text: win.backend.installPhase
                                color: win.backend.installSucceeded ? win.okColor : win.accent
                                font.pixelSize: 12
                            }
                            Button {
                                visible: win.backend.installSucceeded
                                text: qsTr("Reboot")
                                onClicked: win.backend.rebootSystem()
                            }
                        }

                        Label {
                            visible: win.backend.installError.length > 0
                            Layout.fillWidth: true
                            text: win.backend.installError
                            color: win.danger
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 12
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true

                        TextArea {
                            readOnly: true
                            text: win.backend.installLog.length > 0 ? win.backend.installLog : qsTr("Installer log output will appear here.")
                            color: win.fgMuted
                            font.family: "monospace"
                            font.pixelSize: 11
                            wrapMode: TextEdit.Wrap
                            background: null
                        }
                    }
                }
            }

            // Tab 2: Bootloader / OpenABL
            ColumnLayout {
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12

                    Label {
                        text: qsTr("OpenABL & Boot Health")
                        color: win.fgMain
                        font.pixelSize: 20
                        font.bold: true
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Button {
                        text: win.backend.ablBusy ? qsTr("Working...") : qsTr("Check Status")
                        enabled: !win.backend.ablBusy
                        onClicked: win.backend.refreshAbl()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    implicitHeight: ablCol.implicitHeight + 20
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: ablCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        Label {
                            text: qsTr("Slot state: %1   |   Running OpenABL: %2   |   Shipped Kit: %3").arg(win.backend.ablState.length > 0 ? win.backend.ablState : qsTr("unknown")).arg(win.backend.ablRunningVersion.length > 0 ? win.backend.ablRunningVersion : qsTr("none")).arg(win.backend.ablShippedVersion)
                            color: win.backend.ablState === "uptodate" ? win.okColor : win.fgMain
                            wrapMode: Text.Wrap
                        }
                        Label {
                            text: qsTr("abl_a: %1   |   abl_b: %2   |   kit: %3").arg(win.backend.ablCurrentA).arg(win.backend.ablCurrentB).arg(win.backend.ablShippedSum)
                            color: win.fgMuted
                            font.family: "monospace"
                            font.pixelSize: 12
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Button {
                                text: qsTr("Verify /boot (thorch-check-boot)")
                                enabled: !win.backend.ablBusy
                                onClicked: win.backend.verifyBoot()
                            }
                            Button {
                                text: qsTr("Stage OpenABL Update")
                                enabled: !win.backend.ablBusy && win.backend.ablRunningVersion.length > 0 && win.backend.ablState !== "uptodate"
                                onClicked: win.backend.stageOpenAbl()
                            }
                        }

                        RowLayout {
                            visible: win.backend.ablState !== "uptodate"
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: ablFlashConfirm
                                Layout.fillWidth: true
                                enabled: !win.backend.ablBusy
                                placeholderText: qsTr("Type FLASH to enable direct abl_a / abl_b write")
                                color: win.fgMain
                            }

                            Button {
                                text: qsTr("Flash abl_a / abl_b Direct")
                                enabled: !win.backend.ablBusy && win.backend.ablState !== "uptodate" && ablFlashConfirm.text.trim() === "FLASH"
                                onClicked: win.backend.flashOpenAblDirect()
                            }
                        }

                        Label {
                            visible: win.backend.ablError.length > 0
                            Layout.fillWidth: true
                            text: win.backend.ablError
                            color: win.danger
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 12
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true

                        TextArea {
                            readOnly: true
                            text: win.backend.ablLog.length > 0 ? win.backend.ablLog : qsTr("OpenABL verification and update output appears here.")
                            color: win.fgMuted
                            font.family: "monospace"
                            font.pixelSize: 11
                            wrapMode: TextEdit.Wrap
                            background: null
                        }
                    }
                }
            }

            // Tab 3: Controller Calibration
            ColumnLayout {
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12

                    Label {
                        text: qsTr("Gamepad Calibration")
                        color: win.fgMain
                        font.pixelSize: 20
                        font.bold: true
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Button {
                        text: qsTr("Open Gamepad Tester")
                        onClicked: win.backend.openGamepadTester()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    implicitHeight: padCol.implicitHeight + 20
                    color: win.bgCard
                    border.color: win.borderCard
                    border.width: 1
                    radius: 10

                    ColumnLayout {
                        id: padCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        Label {
                            text: win.backend.padAvailable ? qsTr("Controller ready (%1)   |   Saved profile: %2").arg(win.backend.padDriver).arg(win.backend.padSaved ? qsTr("Yes") : qsTr("No (driver defaults)")) : qsTr("Built-in controller not detected")
                            color: win.backend.padAvailable ? win.okColor : win.danger
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            // Left stick box
                            ColumnLayout {
                                spacing: 4
                                Label {
                                    text: qsTr("Left Stick (%1, %2)").arg(win.backend.padLx.toFixed(2)).arg(win.backend.padLy.toFixed(2))
                                    color: win.fgMuted
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    width: 96
                                    height: 96
                                    radius: 48
                                    color: "#090b0f"
                                    border.color: win.borderCard
                                    border.width: 1

                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 7
                                        color: win.accent
                                        x: (parent.width - width) / 2 + win.backend.padLx * 38
                                        y: (parent.height - height) / 2 + win.backend.padLy * 38
                                    }
                                }
                            }

                            // Right stick box
                            ColumnLayout {
                                spacing: 4
                                Label {
                                    text: qsTr("Right Stick (%1, %2)").arg(win.backend.padRx.toFixed(2)).arg(win.backend.padRy.toFixed(2))
                                    color: win.fgMuted
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    width: 96
                                    height: 96
                                    radius: 48
                                    color: "#090b0f"
                                    border.color: win.borderCard
                                    border.width: 1

                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 7
                                        color: win.accent
                                        x: (parent.width - width) / 2 + win.backend.padRx * 38
                                        y: (parent.height - height) / 2 + win.backend.padRy * 38
                                    }
                                }
                            }

                            // Triggers
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Label {
                                    text: qsTr("Left Trigger: %1%").arg(Math.round(win.backend.padLt * 100))
                                    color: win.fgMuted
                                    font.pixelSize: 12
                                }
                                ProgressBar {
                                    Layout.fillWidth: true
                                    value: win.backend.padLt
                                }
                                Label {
                                    text: qsTr("Right Trigger: %1%").arg(Math.round(win.backend.padRt * 100))
                                    color: win.fgMuted
                                    font.pixelSize: 12
                                }
                                ProgressBar {
                                    Layout.fillWidth: true
                                    value: win.backend.padRt
                                }
                            }
                        }

                        Label {
                            visible: win.backend.padBusy
                            Layout.fillWidth: true
                            text: win.controlPromptText()
                            color: win.accent
                            font.bold: true
                            wrapMode: Text.Wrap
                        }

                        ProgressBar {
                            visible: win.backend.padPhase === "capture"
                            Layout.fillWidth: true
                            value: win.backend.padHoldProgress
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Button {
                                text: qsTr("Start Guided Calibration")
                                visible: !win.backend.padBusy
                                enabled: win.backend.padAvailable
                                onClicked: win.backend.startCalibration()
                            }
                            Button {
                                text: qsTr("Save Calibration")
                                visible: win.backend.padPhase === "review"
                                onClicked: win.backend.saveCalibration()
                            }
                            Button {
                                text: qsTr("Discard")
                                visible: win.backend.padBusy
                                onClicked: win.backend.discardCalibration()
                            }
                            Button {
                                text: qsTr("Reset to Defaults")
                                visible: !win.backend.padBusy
                                enabled: win.backend.padAvailable && win.backend.padDefaultsRecorded
                                onClicked: win.backend.resetCalibration()
                            }
                            Button {
                                text: qsTr("Re-apply Saved")
                                visible: !win.backend.padBusy
                                enabled: win.backend.padAvailable
                                onClicked: win.backend.recoverCalibration()
                            }
                        }

                        Label {
                            visible: win.backend.padMessage.length > 0 || win.backend.padError.length > 0
                            Layout.fillWidth: true
                            text: win.backend.padError.length > 0 ? win.backend.padError : win.backend.padMessage
                            color: win.backend.padError.length > 0 ? win.danger : win.okColor
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Item {
                    Layout.fillHeight: true
                }
            }

            // Tab 4: Apps & Gaming
            ScrollView {
                id: appsScroll
                clip: true
                padding: 12
                contentWidth: availableWidth

                ColumnLayout {
                    width: appsScroll.availableWidth
                    spacing: 10

                    Label {
                        text: qsTr("Apps & Gaming")
                        color: win.fgMain
                        font.pixelSize: 20
                        font.bold: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: appsGrid.implicitHeight + 20
                        color: win.bgCard
                        border.color: win.borderCard
                        border.width: 1
                        radius: 10

                        GridLayout {
                            id: appsGrid
                            anchors.fill: parent
                            anchors.margins: 10
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Open Bazaar (App Store)")
                                enabled: win.backend.bazaarAvailable
                                onClicked: win.backend.launchBazaar()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Start SteamOS Mode")
                                onClicked: win.backend.launchSteamOsMode()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Install Gaming Stack (Steam + FEX + Proton)")
                                onClicked: win.backend.installGamingStack()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Launch Steam ARM64")
                                onClicked: win.backend.launchSteam()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Install Heroic Launcher")
                                onClicked: win.backend.installHeroic()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Launch Heroic")
                                onClicked: win.backend.launchHeroic()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: win.backend.waydroidInstalled ? qsTr("Waydroid Setup / Reinstall") : qsTr("Install Waydroid (Android Apps)")
                                onClicked: win.backend.installWaydroid()
                            }
                            Button {
                                Layout.fillWidth: true
                                text: qsTr("Thorch Hardware KCM")
                                onClicked: win.backend.openHardwareSettings()
                            }
                        }
                    }

                    Label {
                        visible: win.backend.actionStatus.length > 0
                        Layout.fillWidth: true
                        text: win.backend.actionStatus
                        color: win.accent
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
