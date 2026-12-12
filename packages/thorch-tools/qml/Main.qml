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
    property string bootstrapTarget: ""
    property bool showBootstrapLog: false
    property bool showInlineBootstrapLog: false
    property string pendingSessionSwitch: ""
    property string pendingRollbackId: ""
    property string pendingRollbackCreated: ""

    readonly property bool isBootstrapMode: bootstrapTarget.length > 0
    readonly property bool compactLayout: width < 720

    visible: true
    width: isBootstrapMode ? 560 : 600
    height: isBootstrapMode ? 360 : 460
    minimumWidth: 480
    minimumHeight: 340
    title: isBootstrapMode ? (bootstrapTarget === "heroic" ? qsTr("Setting up Heroic") : (bootstrapTarget === "proton" ? qsTr("Setting up Community Proton") : qsTr("Setting up Steam"))) : qsTr("Thorch Tools")
    color: win.backend.surfaceCanvas

    readonly property color dangerColor: win.backend.isLightTheme ? "#DC2626" : "#EF4444"
    readonly property color okColor: win.backend.isLightTheme ? "#059669" : "#10B981"
    readonly property bool criticalOpRunning: win.backend.installRunning || win.backend.ablBusy || win.backend.otaRollbackBusy || win.backend.otaChannelBusy

    property int keepGib: 32

    onClosing: close => {
        if (win.criticalOpRunning) {
            close.accepted = false;
        }
    }

    Shortcut {
        sequence: StandardKey.Cancel
        onActivated: {
            if (win.pendingRollbackId.length > 0) {
                win.pendingRollbackId = "";
                return;
            }
            if (win.pendingSessionSwitch.length > 0) {
                win.pendingSessionSwitch = "";
                return;
            }
            if (win.criticalOpRunning) {
                return;
            }
            if (win.isBootstrapMode && win.backend.bootstrapRunning) {
                win.backend.cancelBootstrap();
            } else {
                win.close();
            }
        }
    }

    Component.onCompleted: {
        if (backend.storageUserdataDefaultGib > 0) {
            keepGib = backend.storageUserdataDefaultGib;
        }
        if (isBootstrapMode) {
            backend.startBootstrap(bootstrapTarget, true);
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

    component ThorchButton: Button {
        id: btn
        property bool primary: false
        property bool danger: false
        implicitHeight: 38
        leftPadding: 14
        rightPadding: 14
        topPadding: 8
        bottomPadding: 8

        background: Rectangle {
            radius: 10
            color: {
                if (!btn.enabled) {
                    return win.backend.surfaceElevated;
                }
                if (btn.danger) {
                    return btn.down ? "#B91C1C" : "#DC2626";
                }
                if (btn.primary || btn.highlighted) {
                    return btn.down ? Qt.darker(win.backend.accentColor, 1.15) : win.backend.accentColor;
                }
                return btn.down ? win.backend.borderHairline : win.backend.surfaceElevated;
            }
            border.color: {
                if (btn.danger) {
                    return "#EF4444";
                }
                if (btn.primary || btn.highlighted) {
                    return win.backend.accentColor;
                }
                return win.backend.borderHairline;
            }
            border.width: 1
            opacity: btn.enabled ? 1.0 : 0.45
        }

        contentItem: Text {
            text: btn.text
            color: {
                if (!btn.enabled) {
                    return win.backend.textMuted;
                }
                if (btn.danger) {
                    return "#FFFFFF";
                }
                if (btn.primary || btn.highlighted) {
                    return win.backend.accentTextColor;
                }
                return win.backend.textPrimary;
            }
            font.pixelSize: 12
            font.weight: (btn.primary || btn.highlighted) ? Font.Bold : Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            opacity: btn.enabled ? 1.0 : 0.72
        }
    }

    component ThorchTextField: TextField {
        id: tf
        implicitHeight: 38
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

    component ThorchProgressBar: ProgressBar {
        id: pb
        implicitHeight: 10

        background: Rectangle {
            radius: 5
            color: win.backend.surfaceElevated
            border.color: win.backend.borderHairline
            border.width: 1
        }

        contentItem: Item {
            Rectangle {
                width: pb.visualPosition * parent.width
                height: parent.height
                radius: 5
                color: win.backend.accentColor
            }
        }
    }

    component ThorchSlider: Slider {
        id: sl
        implicitHeight: 34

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
            implicitWidth: 22
            implicitHeight: 22
            radius: 11
            color: sl.pressed ? Qt.darker(win.backend.accentColor, 1.1) : win.backend.accentColor
            border.color: win.backend.surfaceCard
            border.width: 2
        }
    }

    // Mode A: Focused First-Tap Steam / Heroic Bootstrap View
    Item {
        anchors.fill: parent
        visible: win.isBootstrapMode

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Label {
                        text: win.backend.bootstrapTitle.length > 0 ? win.backend.bootstrapTitle : win.title
                        color: win.backend.textPrimary
                        font.pixelSize: 18
                        font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: win.backend.bootstrapStepLabel
                        color: win.backend.bootstrapSucceeded ? win.okColor : win.backend.textMuted
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: closeBootMouse.pressed ? win.backend.borderHairline : win.backend.surfaceElevated
                    border.color: win.backend.borderHairline
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "\u2715"
                        color: win.backend.textPrimary
                        font.pixelSize: 14
                        font.bold: true
                    }

                    MouseArea {
                        id: closeBootMouse
                        anchors.fill: parent
                        onClicked: {
                            if (win.backend.bootstrapRunning) {
                                win.backend.cancelBootstrap();
                            } else {
                                win.close();
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: bootProgCol.implicitHeight + 24
                radius: 14
                color: win.backend.surfaceCard
                border.color: win.backend.borderHairline
                border.width: 1

                ColumnLayout {
                    id: bootProgCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    ThorchProgressBar {
                        Layout.fillWidth: true
                        from: 0.0
                        to: 1.0
                        value: win.backend.bootstrapProgress
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            Layout.fillWidth: true
                            text: win.backend.bootstrapError.length > 0 ? win.backend.bootstrapError : (win.backend.bootstrapSucceeded ? qsTr("Ready! Starting app...") : qsTr("This one-time setup keeps the base OS lean and uses compressed SquashFS."))
                            color: win.backend.bootstrapError.length > 0 ? win.dangerColor : win.backend.textMuted
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }

                        Label {
                            text: Math.round(win.backend.bootstrapProgress * 100) + "%"
                            color: win.backend.accentColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: win.showBootstrapLog || win.backend.bootstrapError.length > 0
                radius: 12
                color: win.backend.surfaceCard
                border.color: win.backend.borderHairline
                border.width: 1

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true

                    TextArea {
                        readOnly: true
                        text: win.backend.bootstrapLog.length > 0 ? win.backend.bootstrapLog : qsTr("Waiting for installer output...")
                        color: win.backend.textMuted
                        font.family: "monospace"
                        font.pixelSize: 11
                        wrapMode: TextEdit.Wrap
                        background: null
                    }
                }
            }

            Item {
                Layout.fillHeight: true
                visible: !(win.showBootstrapLog || win.backend.bootstrapError.length > 0)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ThorchButton {
                    text: win.showBootstrapLog ? qsTr("Hide Details") : qsTr("Show Details")
                    onClicked: win.showBootstrapLog = !win.showBootstrapLog
                }

                Item {
                    Layout.fillWidth: true
                }

                ThorchButton {
                    visible: !win.backend.bootstrapRunning && !win.backend.bootstrapSucceeded
                    primary: true
                    text: qsTr("Retry")
                    onClicked: win.backend.startBootstrap(win.bootstrapTarget, true)
                }

                ThorchButton {
                    danger: win.backend.bootstrapRunning
                    text: win.backend.bootstrapRunning ? qsTr("Cancel") : qsTr("Close")
                    onClicked: {
                        if (win.backend.bootstrapRunning) {
                            win.backend.cancelBootstrap();
                        } else {
                            win.close();
                        }
                    }
                }
            }
        }
    }

    // Mode B: Main Unified Thorch Tools Hub
    ColumnLayout {
        anchors.fill: parent
        visible: !win.isBootstrapMode
        spacing: 0

        // Persistent Compact Top App Bar (always shows prominent Close button)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 46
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
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                Label {
                    text: qsTr("Thorch Tools")
                    color: win.backend.textPrimary
                    font.pixelSize: 15
                    font.bold: true
                }

                Rectangle {
                    Layout.preferredHeight: 22
                    Layout.preferredWidth: bootPillText.implicitWidth + 14
                    radius: 11
                    color: win.backend.accentSoftColor
                    border.color: win.backend.accentColor
                    border.width: 1

                    Text {
                        id: bootPillText
                        anchors.centerIn: parent
                        text: win.backend.isSdBoot ? qsTr("microSD") : qsTr("Internal UFS")
                        color: win.backend.isLightTheme ? win.backend.accentColor : win.backend.textPrimary
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                ThorchButton {
                    implicitHeight: 32
                    leftPadding: 10
                    rightPadding: 10
                    text: qsTr("Refresh")
                    onClicked: win.backend.refreshAll()
                }

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: closeHubMouse.pressed ? win.backend.borderHairline : win.backend.surfaceElevated
                    border.color: win.backend.borderHairline
                    border.width: 1

                    opacity: win.criticalOpRunning ? 0.35 : 1.0

                    Text {
                        anchors.centerIn: parent
                        text: "\u2715"
                        color: win.backend.textPrimary
                        font.pixelSize: 14
                        font.bold: true
                    }

                    MouseArea {
                        id: closeHubMouse
                        anchors.fill: parent
                        enabled: !win.criticalOpRunning
                        onClicked: win.close()
                    }
                }
            }
        }

        // Horizontal Pill Tabs on Compact Width (< 720px, e.g. DSI-1 620x540)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            visible: win.compactLayout
            color: win.backend.surfaceCanvas

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: win.backend.borderHairline
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                spacing: 6

                Repeater {
                    model: [qsTr("Overview"), qsTr("Storage"), qsTr("OpenABL"), qsTr("Gamepad"), qsTr("Apps"), qsTr("Updates")]
                    delegate: Rectangle {
                        id: compactTab
                        required property int index
                        required property string modelData
                        readonly property bool active: win.currentTab === compactTab.index

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 9
                        color: active ? win.backend.accentColor : win.backend.surfaceElevated
                        border.color: active ? win.backend.accentColor : win.backend.borderHairline
                        border.width: 1

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: compactTab.modelData
                            color: compactTab.active ? win.backend.accentTextColor : win.backend.textPrimary
                            font.pixelSize: 11
                            font.bold: compactTab.active
                            font.weight: compactTab.active ? Font.Bold : Font.DemiBold
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: win.currentTab = compactTab.index
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Wide-Screen Left Sidebar Rail (>= 720px)
            Rectangle {
                visible: !win.compactLayout
                Layout.fillHeight: true
                Layout.preferredWidth: 164
                color: win.backend.surfaceCard

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 1
                    color: win.backend.borderHairline
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Repeater {
                        model: [qsTr("Overview"), qsTr("Internal Storage"), qsTr("Bootloader"), qsTr("Controller"), qsTr("Apps & Gaming"), qsTr("Updates & Rollback")]
                        delegate: Rectangle {
                            id: navBtn
                            required property int index
                            required property string modelData
                            readonly property bool active: win.currentTab === navBtn.index

                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 10
                            color: active ? win.backend.accentColor : (navMouse.containsMouse ? win.backend.surfaceElevated : "transparent")

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                text: navBtn.modelData
                                color: navBtn.active ? win.backend.accentTextColor : win.backend.textPrimary
                                font.pixelSize: 12
                                font.bold: navBtn.active
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: win.currentTab = navBtn.index
                            }
                        }
                    }

                    Item {
                        Layout.fillHeight: true
                    }
                }
            }

            // Main Content Area
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: win.currentTab

                // Tab 0: Overview & Appearance
                ScrollView {
                    id: overviewScroll
                    clip: true
                    padding: 12
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: overviewScroll.availableWidth
                        spacing: 10

                        // Appearance & Dynamic Accent Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: lookCol.implicitHeight + 22
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: lookCol
                                anchors.fill: parent
                                anchors.margins: 11
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Label {
                                        text: qsTr("Appearance & Accent")
                                        color: win.backend.textPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                    }
                                    Label {
                                        text: win.backend.accentHex
                                        color: win.backend.accentColor
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                // 3-Theme Segmented Picker
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 36
                                    radius: 10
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
                                                radius: 7
                                                color: selected ? win.backend.accentColor : "transparent"

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: selected ? win.backend.accentTextColor : win.backend.textPrimary
                                                    font.pixelSize: 11
                                                    font.bold: selected
                                                    font.weight: selected ? Font.Bold : Font.DemiBold
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: win.backend.setTheme(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Curated Accent Swatches
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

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
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool chosen: win.backend.accentHex.toUpperCase() === modelData.hex
                                            Layout.preferredWidth: 28
                                            Layout.preferredHeight: 28
                                            radius: 14
                                            color: modelData.hex
                                            border.color: chosen ? win.backend.textPrimary : "transparent"
                                            border.width: chosen ? 2.5 : 0
                                            ToolTip.visible: toolsSwatchMouse.containsMouse
                                            ToolTip.text: modelData.name

                                            MouseArea {
                                                id: toolsSwatchMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: win.backend.setAccentColor(modelData.hex)
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }

                                    ThorchButton {
                                        implicitHeight: 32
                                        leftPadding: 10
                                        rightPadding: 10
                                        text: qsTr("Sync LEDs")
                                        onClicked: win.backend.syncStickLedToAccent()
                                    }
                                }

                                // Custom Hex Input Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ThorchTextField {
                                        id: customAccentField
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        placeholderText: qsTr("Custom hex, e.g. #4C82FB")
                                        onAccepted: win.backend.setAccentColor(text)
                                    }

                                    ThorchButton {
                                        implicitHeight: 32
                                        leftPadding: 12
                                        rightPadding: 12
                                        text: qsTr("Apply Hex")
                                        enabled: customAccentField.text.trim().length >= 6
                                        onClicked: win.backend.setAccentColor(customAccentField.text)
                                    }
                                }
                            }
                        }

                        // System Summary Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: sysCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: sysCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 4

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Host: %1   |   Kernel: %2").arg(win.backend.hostname).arg(win.backend.kernelRelease)
                                    color: win.backend.textPrimary
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Root: %1 (%2)   |   Session: %3").arg(win.backend.rootSource).arg(win.backend.rootFstype).arg(win.backend.activeSession)
                                    color: win.backend.textMuted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Boot Check: %1").arg(win.backend.bootStatusText)
                                    color: win.backend.bootStatusOk ? win.okColor : win.dangerColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        // Performance Profile Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: profCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: profCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                Label {
                                    text: qsTr("Performance Profile (%1)").arg(win.backend.perfProfile)
                                    color: win.backend.textPrimary
                                    font.pixelSize: 12
                                    font.bold: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: [
                                            {
                                                id: "eco",
                                                label: qsTr("Eco")
                                            },
                                            {
                                                id: "balanced",
                                                label: qsTr("Balanced")
                                            },
                                            {
                                                id: "performance",
                                                label: qsTr("Performance")
                                            },
                                            {
                                                id: "max",
                                                label: qsTr("Max")
                                            }
                                        ]
                                        delegate: ThorchButton {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            primary: win.backend.perfProfile === modelData.id
                                            onClicked: win.backend.setPerfProfile(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        // Quick System Actions
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: quickGrid.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            GridLayout {
                                id: quickGrid
                                anchors.fill: parent
                                anchors.margins: 10
                                columns: 2
                                uniformCellWidths: true
                                columnSpacing: 8
                                rowSpacing: 8

                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Hardware Settings")
                                    onClicked: win.backend.openHardwareSettings()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Reset Display Layout")
                                    onClicked: win.backend.runDisplaySetup()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Plasma Desktop Mode")
                                    onClicked: win.pendingSessionSwitch = "desktop"
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Plasma Mobile Mode")
                                    onClicked: win.pendingSessionSwitch = "mobile"
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    primary: win.backend.sshEnabled
                                    enabled: !win.backend.serviceToggleBusy
                                    text: win.backend.sshEnabled ? qsTr("SSH Server: ON") : qsTr("SSH Server: OFF")
                                    onClicked: win.backend.toggleSsh()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    primary: win.backend.usbNetworkEnabled
                                    enabled: !win.backend.serviceToggleBusy
                                    text: win.backend.usbNetworkEnabled ? qsTr("USB Network: ON") : qsTr("USB Network: OFF")
                                    onClicked: win.backend.toggleUsbNetwork()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Run First-Boot Setup")
                                    onClicked: win.backend.launchFirstboot()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    primary: win.backend.isSdBoot
                                    enabled: win.backend.isSdBoot
                                    text: qsTr("Install to Internal UFS...")
                                    onClicked: win.currentTab = 1
                                }
                            }
                        }

                        Label {
                            visible: win.backend.actionStatus.length > 0
                            Layout.fillWidth: true
                            text: win.backend.actionStatus
                            color: win.backend.accentColor
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                    }
                }

                // Tab 1: Internal Storage
                ScrollView {
                    id: storageScroll
                    clip: true
                    padding: 12
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: storageScroll.availableWidth
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            Label {
                                text: qsTr("Install to Internal Storage")
                                color: win.backend.textPrimary
                                font.pixelSize: 16
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            ThorchButton {
                                implicitHeight: 34
                                text: win.backend.storageProbing ? qsTr("Scanning...") : qsTr("Rescan")
                                enabled: !win.backend.storageProbing && !win.backend.installRunning
                                onClicked: win.backend.probeStorage()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: stCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.storageMode === "shrink_userdata" ? win.dangerColor : win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: stCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                Label {
                                    Layout.fillWidth: true
                                    color: win.backend.storageMode === "shrink_userdata" ? win.dangerColor : win.backend.textPrimary
                                    font.pixelSize: 12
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
                                            return qsTr("WARNING: Dual-boot setup on %1 will shrink and WIPE Android userdata (%2 GiB total). Back up Android data first!").arg(win.backend.storageDisk).arg(win.backend.storageUserdataOrigGib);
                                        return win.backend.storageReason.length > 0 ? win.backend.storageReason : qsTr("Internal install not available.");
                                    }
                                }

                                ColumnLayout {
                                    visible: win.backend.storageMode === "shrink_userdata"
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Android userdata size after resize: %1 GiB (range %2\u2013%3 GiB)").arg(win.keepGib).arg(win.backend.storageUserdataMinGib).arg(win.backend.storageUserdataMaxGib)
                                        color: win.backend.textMuted
                                        font.pixelSize: 11
                                        wrapMode: Text.Wrap
                                    }
                                    ThorchSlider {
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
                                    readonly property string requiredToken: win.backend.storageMode === "shrink_userdata" ? "WIPE ANDROID" : "INSTALL THORCH"

                                    ThorchTextField {
                                        id: installConfirm
                                        Layout.fillWidth: true
                                        enabled: !win.backend.installRunning
                                        placeholderText: qsTr("Type %1 to confirm").arg(parent.requiredToken)
                                    }

                                    ThorchButton {
                                        primary: win.backend.storageMode !== "shrink_userdata"
                                        danger: win.backend.storageMode === "shrink_userdata"
                                        text: win.backend.installRunning ? qsTr("Installing...") : (win.backend.storageMode === "shrink_userdata" ? qsTr("Wipe & Install") : qsTr("Install Now"))
                                        enabled: !win.backend.installRunning && installConfirm.text.trim() === parent.requiredToken
                                        onClicked: {
                                            installConfirm.text = "";
                                            win.backend.startInternalInstall(win.keepGib);
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: win.backend.installRunning || win.backend.installSucceeded
                                    Layout.fillWidth: true
                                    spacing: 6

                                    ThorchProgressBar {
                                        Layout.fillWidth: true
                                        from: 0.0
                                        to: 1.0
                                        value: win.backend.installProgress
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Label {
                                            Layout.fillWidth: true
                                            text: win.backend.installPhase
                                            color: win.backend.installSucceeded ? win.okColor : win.backend.accentColor
                                            font.pixelSize: 11
                                            wrapMode: Text.Wrap
                                        }

                                        ThorchButton {
                                            visible: win.backend.installSucceeded
                                            primary: true
                                            text: qsTr("Reboot")
                                            onClicked: win.backend.rebootSystem()
                                        }
                                    }
                                }

                                Label {
                                    visible: win.backend.installError.length > 0
                                    Layout.fillWidth: true
                                    text: win.backend.installError
                                    color: win.dangerColor
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.minimumHeight: 130
                            Layout.preferredHeight: 180
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ScrollView {
                                anchors.fill: parent
                                anchors.margins: 8
                                clip: true

                                TextArea {
                                    readOnly: true
                                    text: win.backend.installLog.length > 0 ? win.backend.installLog : qsTr("Installer log output will appear here.")
                                    color: win.backend.textMuted
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: TextEdit.Wrap
                                    background: null
                                }
                            }
                        }
                    }
                }

                // Tab 2: Bootloader / OpenABL
                ScrollView {
                    id: ablScroll
                    clip: true
                    padding: 12
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: ablScroll.availableWidth
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            Label {
                                text: qsTr("OpenABL & Boot Health")
                                color: win.backend.textPrimary
                                font.pixelSize: 16
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            ThorchButton {
                                implicitHeight: 34
                                text: win.backend.ablBusy ? qsTr("Working...") : qsTr("Check Status")
                                enabled: !win.backend.ablBusy
                                onClicked: win.backend.refreshAbl()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: ablCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: ablCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Slot state: %1   |   Running: %2   |   Shipped Kit: %3").arg(win.backend.ablState.length > 0 ? win.backend.ablState : qsTr("unknown")).arg(win.backend.ablRunningVersion.length > 0 ? win.backend.ablRunningVersion : qsTr("none")).arg(win.backend.ablShippedVersion)
                                    color: win.backend.ablState === "uptodate" ? win.okColor : win.backend.textPrimary
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("abl_a: %1   |   abl_b: %2   |   kit: %3").arg(win.backend.ablCurrentA).arg(win.backend.ablCurrentB).arg(win.backend.ablShippedSum)
                                    color: win.backend.textMuted
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ThorchButton {
                                        Layout.fillWidth: true
                                        text: qsTr("Verify /boot")
                                        enabled: !win.backend.ablBusy
                                        onClicked: win.backend.verifyBoot()
                                    }
                                    ThorchButton {
                                        Layout.fillWidth: true
                                        primary: true
                                        text: qsTr("Stage OpenABL Update")
                                        enabled: !win.backend.ablBusy && win.backend.ablRunningVersion.length > 0 && win.backend.ablState !== "uptodate"
                                        onClicked: win.backend.stageOpenAbl()
                                    }
                                }

                                RowLayout {
                                    visible: win.backend.ablState !== "uptodate"
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ThorchTextField {
                                        id: ablFlashConfirm
                                        Layout.fillWidth: true
                                        enabled: !win.backend.ablBusy
                                        placeholderText: qsTr("Type FLASH for direct abl_a / abl_b write")
                                    }

                                    ThorchButton {
                                        danger: true
                                        text: qsTr("Flash Direct")
                                        enabled: !win.backend.ablBusy && win.backend.ablState !== "uptodate" && ablFlashConfirm.text.trim() === "FLASH"
                                        onClicked: {
                                            ablFlashConfirm.text = "";
                                            win.backend.flashOpenAblDirect();
                                        }
                                    }
                                }

                                Label {
                                    visible: win.backend.ablError.length > 0
                                    Layout.fillWidth: true
                                    text: win.backend.ablError
                                    color: win.dangerColor
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.minimumHeight: 130
                            Layout.preferredHeight: 180
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ScrollView {
                                anchors.fill: parent
                                anchors.margins: 8
                                clip: true

                                TextArea {
                                    readOnly: true
                                    text: win.backend.ablLog.length > 0 ? win.backend.ablLog : qsTr("OpenABL verification and update output appears here.")
                                    color: win.backend.textMuted
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: TextEdit.Wrap
                                    background: null
                                }
                            }
                        }
                    }
                }

                // Tab 3: Controller Calibration
                ScrollView {
                    id: padScroll
                    clip: true
                    padding: 12
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: padScroll.availableWidth
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            Label {
                                text: qsTr("Gamepad Calibration")
                                color: win.backend.textPrimary
                                font.pixelSize: 16
                                font.bold: true
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            ThorchButton {
                                implicitHeight: 34
                                text: qsTr("Gamepad Tester")
                                onClicked: win.backend.openGamepadTester()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: padCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: padCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                Label {
                                    Layout.fillWidth: true
                                    text: win.backend.padAvailable ? qsTr("Controller ready (%1)   |   Saved: %2").arg(win.backend.padDriver).arg(win.backend.padSaved ? qsTr("Yes") : qsTr("Driver defaults")) : qsTr("Built-in controller not detected")
                                    color: win.backend.padAvailable ? win.okColor : win.dangerColor
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ColumnLayout {
                                        spacing: 4
                                        Label {
                                            text: qsTr("L (%1, %2)").arg(win.backend.padLx.toFixed(2)).arg(win.backend.padLy.toFixed(2))
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 86
                                            Layout.preferredHeight: 86
                                            radius: 43
                                            color: win.backend.surfaceElevated
                                            border.color: win.backend.borderHairline
                                            border.width: 1

                                            Rectangle {
                                                width: 14
                                                height: 14
                                                radius: 7
                                                color: win.backend.accentColor
                                                x: (parent.width - width) / 2 + win.backend.padLx * 34
                                                y: (parent.height - height) / 2 + win.backend.padLy * 34
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        spacing: 4
                                        Label {
                                            text: qsTr("R (%1, %2)").arg(win.backend.padRx.toFixed(2)).arg(win.backend.padRy.toFixed(2))
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 86
                                            Layout.preferredHeight: 86
                                            radius: 43
                                            color: win.backend.surfaceElevated
                                            border.color: win.backend.borderHairline
                                            border.width: 1

                                            Rectangle {
                                                width: 14
                                                height: 14
                                                radius: 7
                                                color: win.backend.accentColor
                                                x: (parent.width - width) / 2 + win.backend.padRx * 34
                                                y: (parent.height - height) / 2 + win.backend.padRy * 34
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Label {
                                            text: qsTr("LT: %1%").arg(Math.round(win.backend.padLt * 100))
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                        }
                                        ThorchProgressBar {
                                            Layout.fillWidth: true
                                            value: win.backend.padLt
                                        }
                                        Label {
                                            text: qsTr("RT: %1%").arg(Math.round(win.backend.padRt * 100))
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                        }
                                        ThorchProgressBar {
                                            Layout.fillWidth: true
                                            value: win.backend.padRt
                                        }
                                    }
                                }

                                Label {
                                    visible: win.backend.padBusy
                                    Layout.fillWidth: true
                                    text: win.controlPromptText()
                                    color: win.backend.accentColor
                                    font.pixelSize: 12
                                    font.bold: true
                                    wrapMode: Text.Wrap
                                }

                                ThorchProgressBar {
                                    visible: win.backend.padPhase === "capture"
                                    Layout.fillWidth: true
                                    value: win.backend.padHoldProgress
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ThorchButton {
                                        primary: true
                                        text: qsTr("Start Calibration")
                                        visible: !win.backend.padBusy
                                        enabled: win.backend.padAvailable
                                        onClicked: win.backend.startCalibration()
                                    }
                                    ThorchButton {
                                        primary: true
                                        text: qsTr("Save Calibration")
                                        visible: win.backend.padPhase === "review"
                                        onClicked: win.backend.saveCalibration()
                                    }
                                    ThorchButton {
                                        danger: true
                                        text: qsTr("Discard")
                                        visible: win.backend.padBusy
                                        onClicked: win.backend.discardCalibration()
                                    }
                                    ThorchButton {
                                        text: qsTr("Reset Defaults")
                                        visible: !win.backend.padBusy
                                        enabled: win.backend.padAvailable && win.backend.padDefaultsRecorded
                                        onClicked: win.backend.resetCalibration()
                                    }
                                    ThorchButton {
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
                                    color: win.backend.padError.length > 0 ? win.dangerColor : win.okColor
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: padHotkeysCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: padHotkeysCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Desktop Mouse & Window Hotkeys")
                                        color: win.backend.textPrimary
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                    ThorchButton {
                                        primary: win.backend.controllerMouseEnabled
                                        implicitHeight: 32
                                        text: win.backend.controllerMouseEnabled ? qsTr("Mouse: ON") : qsTr("Mouse: OFF")
                                        onClicked: win.backend.toggleControllerMouse()
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    visible: win.backend.magneticInstalled && !win.backend.magneticAvailable

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Target Assist & Smooth Scroll plugin is not loaded in KWin.")
                                        color: win.backend.textMuted
                                        font.pixelSize: 11
                                        wrapMode: Text.Wrap
                                    }

                                    ThorchButton {
                                        implicitHeight: 30
                                        leftPadding: 10
                                        rightPadding: 10
                                        enabled: !win.backend.magneticBusy
                                        text: qsTr("Load Plugin")
                                        onClicked: win.backend.loadMagneticPlugin()
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    visible: win.backend.magneticAvailable

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Target Assist (Magnetic Snapping)")
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        Label {
                                            visible: win.backend.magneticPreset === "custom"
                                            text: qsTr("Custom tuning active")
                                            color: win.backend.accentColor
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: [
                                                {
                                                    id: "off",
                                                    label: qsTr("Off")
                                                },
                                                {
                                                    id: "subtle",
                                                    label: qsTr("Subtle")
                                                },
                                                {
                                                    id: "balanced",
                                                    label: qsTr("Balanced")
                                                },
                                                {
                                                    id: "strong",
                                                    label: qsTr("Strong")
                                                }
                                            ]

                                            delegate: ThorchButton {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                implicitHeight: 30
                                                enabled: !win.backend.magneticBusy
                                                primary: win.backend.magneticPreset === modelData.id
                                                text: modelData.label
                                                onClicked: win.backend.setMagneticPreset(modelData.id)
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        ThorchButton {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            enabled: !win.backend.magneticBusy
                                            primary: win.backend.magneticScrollEnabled
                                            text: win.backend.magneticScrollEnabled ? qsTr("Smooth Scroll: ON") : qsTr("Smooth Scroll: OFF")
                                            onClicked: win.backend.setMagneticScrollEnabled(!win.backend.magneticScrollEnabled)
                                        }
                                        ThorchButton {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            enabled: !win.backend.magneticBusy
                                            text: win.backend.magneticScrollInverted ? qsTr("Direction: Inverted") : qsTr("Direction: Standard")
                                            onClicked: win.backend.setMagneticScrollInverted(!win.backend.magneticScrollInverted)
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        ThorchButton {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            enabled: !win.backend.magneticBusy
                                            primary: win.backend.magneticClickHaptics
                                            text: win.backend.magneticClickHaptics ? qsTr("Click Haptics: ON") : qsTr("Click Haptics: OFF")
                                            onClicked: win.backend.setMagneticClickHaptics(!win.backend.magneticClickHaptics)
                                        }
                                        ThorchButton {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            enabled: !win.backend.magneticBusy
                                            primary: win.backend.magneticClickStabilize
                                            text: win.backend.magneticClickStabilize ? qsTr("Anti-Drift: ON") : qsTr("Anti-Drift: OFF")
                                            onClicked: win.backend.setMagneticClickStabilize(!win.backend.magneticClickStabilize)
                                        }
                                        ThorchButton {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            enabled: !win.backend.magneticBusy
                                            primary: win.backend.magneticDualScreenPortal
                                            text: win.backend.magneticDualScreenPortal ? qsTr("Seam Portal: ON") : qsTr("Seam Portal: OFF")
                                            onClicked: win.backend.setMagneticDualScreenPortal(!win.backend.magneticDualScreenPortal)
                                        }
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    color: win.backend.textMuted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                    text: win.backend.magneticAvailable ? qsTr("Desktop Mouse Mode: Right Stick cursor with target assist, Left Stick smooth inertial scroll, D-Pad arrows, L1/R1 wheel, A/R2 left click, B/L2 right click, X middle click, Start Enter. Hotkeys: Y Swap Top/Bottom \u00B7 L3 Maximize \u00B7 R3 Toggle Mouse/Gamepad \u00B7 Select Keyboard \u00B7 AYN Control Center.") : qsTr("Desktop Mouse Mode: Right Stick cursor, D-Pad arrows, L1/R1 wheel, A/R2 left click, B/L2 right click, X middle click, Start Enter. Hotkeys: Y Swap Top/Bottom \u00B7 L3 Maximize \u00B7 R3 Toggle Mouse/Gamepad \u00B7 Select Keyboard \u00B7 AYN Control Center.")
                                }

                                Label {
                                    Layout.fillWidth: true
                                    visible: win.backend.actionStatus.length > 0
                                    text: win.backend.actionStatus
                                    color: win.backend.accentColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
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
                            color: win.backend.textPrimary
                            font.pixelSize: 16
                            font.bold: true
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: appsGrid.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            GridLayout {
                                id: appsGrid
                                anchors.fill: parent
                                anchors.margins: 10
                                columns: 2
                                uniformCellWidths: true
                                columnSpacing: 8
                                rowSpacing: 8

                                ThorchButton {
                                    Layout.fillWidth: true
                                    primary: true
                                    text: qsTr("Open Bazaar (App Store)")
                                    enabled: win.backend.bazaarAvailable
                                    onClicked: win.backend.launchBazaar()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Start SteamOS Mode")
                                    onClicked: win.backend.launchSteamOsMode()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    primary: true
                                    text: qsTr("Launch Steam")
                                    onClicked: win.backend.launchSteam()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Reinstall / Repair Steam + FEX")
                                    enabled: !win.backend.bootstrapRunning
                                    onClicked: win.backend.installGamingStack()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Launch Heroic")
                                    onClicked: win.backend.launchHeroic()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Reinstall / Repair Heroic")
                                    enabled: !win.backend.bootstrapRunning
                                    onClicked: win.backend.installHeroic()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    enabled: win.backend.waydroidInstallerAvailable
                                    text: win.backend.waydroidInstallerAvailable ? (win.backend.waydroidInstalled ? qsTr("Waydroid Setup / Reinstall") : qsTr("Install Waydroid")) : qsTr("Waydroid (Optional Pkg)")
                                    onClicked: win.backend.installWaydroid()
                                }
                                ThorchButton {
                                    Layout.fillWidth: true
                                    text: qsTr("Hardware Settings")
                                    onClicked: win.backend.openHardwareSettings()
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: protonCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: protonCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Label {
                                            text: qsTr("Community ARM64 Proton")
                                            color: win.backend.textPrimary
                                            font.pixelSize: 13
                                            font.bold: true
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: qsTr("Installed: %1").arg(win.backend.communityProtonSummary)
                                            color: win.backend.textMuted
                                            font.pixelSize: 11
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    ThorchButton {
                                        primary: true
                                        implicitHeight: 34
                                        text: qsTr("Install / Update")
                                        enabled: !win.backend.bootstrapRunning
                                        onClicked: win.backend.installCommunityProton()
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Installs Armada Proton, Proton-CachyOS (Adreno patched), and GE-Proton ARM64 into Steam. Restart Steam to select them per game. ProtonPlus is also available in Bazaar.")
                                    color: win.backend.textMuted
                                    font.pixelSize: 10
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        // Inline progress card when reinstalling Steam/Heroic from inside the Apps tab
                        Rectangle {
                            visible: win.backend.bootstrapRunning || win.backend.bootstrapSucceeded || win.backend.bootstrapError.length > 0
                            Layout.fillWidth: true
                            implicitHeight: inlineBootCol.implicitHeight + 20
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1
                            radius: 14

                            ColumnLayout {
                                id: inlineBootCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Label {
                                        Layout.fillWidth: true
                                        text: win.backend.bootstrapStepLabel.length > 0 ? win.backend.bootstrapStepLabel : win.backend.bootstrapTitle
                                        color: win.backend.bootstrapError.length > 0 ? win.dangerColor : (win.backend.bootstrapSucceeded ? win.okColor : win.backend.textPrimary)
                                        font.pixelSize: 12
                                        font.bold: true
                                        wrapMode: Text.Wrap
                                    }
                                    ThorchButton {
                                        implicitHeight: 30
                                        text: win.showInlineBootstrapLog ? qsTr("Hide Log") : qsTr("Log")
                                        onClicked: win.showInlineBootstrapLog = !win.showInlineBootstrapLog
                                    }
                                    ThorchButton {
                                        visible: win.backend.bootstrapRunning
                                        danger: true
                                        implicitHeight: 30
                                        text: qsTr("Cancel")
                                        onClicked: win.backend.cancelBootstrap()
                                    }
                                }

                                ThorchProgressBar {
                                    Layout.fillWidth: true
                                    from: 0.0
                                    to: 1.0
                                    value: win.backend.bootstrapProgress
                                }

                                Label {
                                    visible: win.backend.bootstrapError.length > 0
                                    Layout.fillWidth: true
                                    text: win.backend.bootstrapError
                                    color: win.dangerColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                Rectangle {
                                    visible: win.showInlineBootstrapLog || win.backend.bootstrapError.length > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 130
                                    radius: 10
                                    color: win.backend.surfaceElevated
                                    border.color: win.backend.borderHairline
                                    border.width: 1

                                    ScrollView {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        clip: true

                                        TextArea {
                                            readOnly: true
                                            text: win.backend.bootstrapLog.length > 0 ? win.backend.bootstrapLog : qsTr("Waiting for installer output...")
                                            color: win.backend.textMuted
                                            font.family: "monospace"
                                            font.pixelSize: 10
                                            wrapMode: TextEdit.Wrap
                                            background: null
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            visible: win.backend.actionStatus.length > 0
                            Layout.fillWidth: true
                            text: win.backend.actionStatus
                            color: win.backend.accentColor
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }
                }

                // Tab 5: OTA Updates & System Rollback
                ScrollView {
                    id: updatesScroll
                    clip: true
                    padding: 12
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: updatesScroll.availableWidth
                        spacing: 12

                        // Reboot Required / Rollback Pending Banner
                        Rectangle {
                            visible: win.backend.otaRebootRequired || win.backend.otaRollbackPending
                            Layout.fillWidth: true
                            implicitHeight: rebootBannerCol.implicitHeight + 24
                            radius: 14
                            color: win.backend.accentSoftColor
                            border.color: win.backend.accentColor
                            border.width: 1

                            RowLayout {
                                id: rebootBannerCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Label {
                                        Layout.fillWidth: true
                                        text: win.backend.otaRollbackPending ? qsTr("Rollback Ready — Reboot Required") : qsTr("Restart Required to Finish Update")
                                        color: win.backend.textPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: win.backend.otaRollbackPending ? qsTr("The restored system snapshot will boot on next restart. Installing updates is paused until reboot.") : qsTr("A new kernel or firmware update is staged. Restart to activate it.")
                                        color: win.backend.textMuted
                                        font.pixelSize: 11
                                        wrapMode: Text.Wrap
                                    }
                                }

                                ThorchButton {
                                    primary: true
                                    text: qsTr("Reboot Now")
                                    enabled: !win.backend.otaUpdating && !win.backend.otaRollbackBusy
                                    onClicked: win.backend.rebootSystem()
                                }
                            }
                        }

                        // System Updates Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: otaCardCol.implicitHeight + 24
                            radius: 14
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1

                            ColumnLayout {
                                id: otaCardCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("System Updates (repo.thorch.org)")
                                        color: win.backend.textPrimary
                                        font.pixelSize: 14
                                        font.bold: true
                                    }

                                    Rectangle {
                                        Layout.preferredHeight: 22
                                        Layout.preferredWidth: chBadgeTxt.implicitWidth + 14
                                        radius: 11
                                        color: win.backend.accentSoftColor
                                        border.color: win.backend.accentColor
                                        border.width: 1

                                        Text {
                                            id: chBadgeTxt
                                            anchors.centerIn: parent
                                            text: win.backend.otaChannel.toUpperCase() + " · " + win.backend.otaBaseMode
                                            color: win.backend.isLightTheme ? win.backend.accentColor : win.backend.textPrimary
                                            font.pixelSize: 10
                                            font.bold: true
                                        }
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: win.backend.otaBaseMode === "locked" ? qsTr("Signed Thorch repository + frozen base snapshot %1. Pre-update Btrfs snapshots protect every upgrade.").arg(win.backend.otaBaseSnapshot) : qsTr("Signed Thorch repository on rolling Arch Linux ARM base. Pre-update Btrfs snapshots protect every upgrade.")
                                    color: win.backend.textMuted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ThorchButton {
                                        primary: win.backend.otaPendingUpdates.length === 0
                                        text: win.backend.otaChecking ? qsTr("Checking...") : qsTr("Check for Updates")
                                        enabled: win.backend.otaAvailable && !win.backend.otaChecking && !win.backend.otaUpdating && !win.backend.otaRollbackBusy && !win.backend.otaChannelBusy
                                        onClicked: win.backend.checkOtaUpdates()
                                    }

                                    ThorchButton {
                                        visible: win.backend.otaPendingUpdates.length > 0 || win.backend.otaUpdating
                                        primary: true
                                        text: win.backend.otaUpdating ? qsTr("Installing...") : qsTr("Install %1 Update(s)").arg(win.backend.otaPendingUpdates.length)
                                        enabled: win.backend.otaAvailable && !win.backend.otaUpdating && !win.backend.otaChecking && !win.backend.otaRollbackPending && !win.backend.otaRollbackBusy && !win.backend.otaChannelBusy
                                        onClicked: win.backend.startOtaUpdate(false)
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Label {
                                        text: qsTr("Release Channel:")
                                        color: win.backend.textMuted
                                        font.pixelSize: 11
                                    }

                                    ThorchButton {
                                        implicitHeight: 32
                                        leftPadding: 10
                                        rightPadding: 10
                                        primary: win.backend.otaChannel === "nightly"
                                        text: qsTr("Nightly")
                                        enabled: win.backend.otaAvailable && !win.backend.otaUpdating && !win.backend.otaChecking && !win.backend.otaRollbackPending && !win.backend.otaRollbackBusy && !win.backend.otaChannelBusy
                                        onClicked: win.backend.switchOtaChannel("nightly")
                                    }

                                    ThorchButton {
                                        implicitHeight: 32
                                        leftPadding: 10
                                        rightPadding: 10
                                        primary: win.backend.otaChannel === "stable"
                                        text: qsTr("Stable")
                                        enabled: win.backend.otaAvailable && !win.backend.otaUpdating && !win.backend.otaChecking && !win.backend.otaRollbackPending && !win.backend.otaRollbackBusy && !win.backend.otaChannelBusy
                                        onClicked: win.backend.switchOtaChannel("stable")
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }
                                }

                                Label {
                                    visible: win.backend.otaError.length > 0
                                    Layout.fillWidth: true
                                    text: win.backend.otaError
                                    color: win.dangerColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                Label {
                                    visible: win.backend.otaCheckedOnce && win.backend.otaPendingUpdates.length === 0 && win.backend.otaError.length === 0 && !win.backend.otaUpdating
                                    Layout.fillWidth: true
                                    text: qsTr("System is up to date.")
                                    color: win.okColor
                                    font.pixelSize: 12
                                    font.bold: true
                                }

                                Label {
                                    visible: win.backend.otaKernelUpdate && win.backend.otaPendingUpdates.length > 0
                                    Layout.fillWidth: true
                                    text: qsTr("Includes a Linux kernel update (previous kernel fallback is preserved automatically).")
                                    color: win.backend.accentColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                ColumnLayout {
                                    visible: win.backend.otaPendingUpdates.length > 0
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Repeater {
                                        model: win.backend.otaPendingUpdates
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Label {
                                                Layout.fillWidth: true
                                                text: modelData.name
                                                color: win.backend.textPrimary
                                                font.pixelSize: 11
                                                font.bold: modelData.name === "linux-thorch"
                                                elide: Text.ElideRight
                                            }
                                            Label {
                                                text: (modelData.current ? modelData.current : qsTr("new")) + " -> " + modelData.latest
                                                color: win.backend.textMuted
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: win.backend.otaUpdating || win.backend.otaUpdateLog.length > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 140
                                    radius: 10
                                    color: win.backend.surfaceCanvas
                                    border.color: win.backend.borderHairline
                                    border.width: 1

                                    ScrollView {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        clip: true

                                        TextArea {
                                            readOnly: true
                                            text: win.backend.otaUpdateLog
                                            color: win.backend.textMuted
                                            font.family: "monospace"
                                            font.pixelSize: 10
                                            wrapMode: TextEdit.Wrap
                                            background: null
                                            onTextChanged: cursorPosition = length
                                        }
                                    }
                                }
                            }
                        }

                        // System Rollback / Btrfs Snapshots Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: snapCardCol.implicitHeight + 24
                            radius: 14
                            color: win.backend.surfaceCard
                            border.color: win.backend.borderHairline
                            border.width: 1

                            ColumnLayout {
                                id: snapCardCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("System Rollback (Btrfs Snapshots)")
                                    color: win.backend.textPrimary
                                    font.pixelSize: 14
                                    font.bold: true
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: win.backend.otaSnapshotsSupported ? qsTr("Rollbacks restore only the OS packages and kernel. Your /home files, games, saves, and Flatpaks are never touched.") : win.backend.otaSnapshotsReason
                                    color: win.backend.textMuted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                Label {
                                    visible: win.backend.otaRolledBackFrom.length > 0
                                    Layout.fillWidth: true
                                    text: qsTr("Currently running a restored snapshot (#%1). The next update clears this notice.").arg(win.backend.otaRolledBackFrom)
                                    color: win.backend.accentColor
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                Label {
                                    visible: win.backend.otaSnapshotsSupported && win.backend.otaSnapshots.length === 0
                                    Layout.fillWidth: true
                                    text: qsTr("No snapshots yet — one is created automatically before your first system update.")
                                    color: win.backend.textMuted
                                    font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }

                                ColumnLayout {
                                    visible: win.backend.otaSnapshotsSupported && win.backend.otaSnapshots.length > 0
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: win.backend.otaSnapshots
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: snapRow.implicitHeight + 16
                                            radius: 10
                                            color: win.backend.surfaceElevated
                                            border.color: win.backend.borderHairline
                                            border.width: 1

                                            RowLayout {
                                                id: snapRow
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 8

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: "#" + modelData.id + " · " + modelData.created + (modelData.kernel ? qsTr(" · Kernel") : "") + (modelData.pre_rollback ? qsTr(" · Pre-Rollback") : "") + (!modelData.ok ? qsTr(" · Incomplete Update") : "")
                                                        color: win.backend.textPrimary
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        elide: Text.ElideRight
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: modelData.targets && modelData.targets.length > 0 ? modelData.targets.join(", ") + (modelData.more > 0 ? qsTr(" (+%1 more)").arg(modelData.more) : "") : qsTr("System snapshot")
                                                        color: win.backend.textMuted
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                ThorchButton {
                                                    implicitHeight: 32
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    text: qsTr("Roll Back")
                                                    enabled: !win.backend.otaRollbackBusy && !win.backend.otaUpdating && !win.backend.otaChannelBusy
                                                    onClicked: {
                                                        win.pendingRollbackId = modelData.id;
                                                        win.pendingRollbackCreated = modelData.created;
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            visible: win.backend.actionStatus.length > 0
                            Layout.fillWidth: true
                            text: win.backend.actionStatus
                            color: win.backend.accentColor
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }

    // Confirmation overlay before rolling back to a Btrfs snapshot
    Item {
        anchors.fill: parent
        visible: win.pendingRollbackId.length > 0
        z: 105

        Rectangle {
            anchors.fill: parent
            color: win.backend.isLightTheme ? Qt.rgba(0.08, 0.10, 0.14, 0.44) : Qt.rgba(0, 0, 0, 0.72)
            MouseArea {
                anchors.fill: parent
                onClicked: win.pendingRollbackId = ""
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 360)
            implicitHeight: rbCol.implicitHeight + 32
            radius: 18
            color: win.backend.surfaceCard
            border.color: win.backend.borderHairline
            border.width: 1

            ColumnLayout {
                id: rbCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: qsTr("Roll Back to Snapshot #%1?").arg(win.pendingRollbackId)
                    color: win.backend.textPrimary
                    font.pixelSize: 16
                    font.bold: true
                }

                Label {
                    Layout.fillWidth: true
                    text: qsTr("Captured at %1. Only OS packages and kernel files will be restored — your /home data, games, saves, and Flatpaks stay untouched. A pre-rollback snapshot of your current system will also be saved.").arg(win.pendingRollbackCreated)
                    color: win.backend.textMuted
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ThorchButton {
                        Layout.fillWidth: true
                        text: qsTr("Cancel")
                        onClicked: win.pendingRollbackId = ""
                    }

                    ThorchButton {
                        Layout.fillWidth: true
                        primary: true
                        text: qsTr("Roll Back Now")
                        onClicked: {
                            const id = win.pendingRollbackId;
                            win.pendingRollbackId = "";
                            win.backend.rollbackToSnapshot(id);
                        }
                    }
                }
            }
        }
    }

    // Confirmation overlay before switching desktop/mobile session (closes running apps)
    Item {
        anchors.fill: parent
        visible: win.pendingSessionSwitch.length > 0
        z: 100

        Rectangle {
            anchors.fill: parent
            color: win.backend.isLightTheme ? Qt.rgba(0.08, 0.10, 0.14, 0.44) : Qt.rgba(0, 0, 0, 0.72)
            MouseArea {
                anchors.fill: parent
                onClicked: win.pendingSessionSwitch = ""
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 340)
            implicitHeight: sessCol.implicitHeight + 32
            radius: 18
            color: win.backend.surfaceCard
            border.color: win.backend.borderHairline
            border.width: 1

            ColumnLayout {
                id: sessCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: win.pendingSessionSwitch === "mobile" ? qsTr("Switch to Plasma Mobile?") : qsTr("Switch to Plasma Desktop?")
                    color: win.backend.textPrimary
                    font.pixelSize: 16
                    font.bold: true
                }

                Label {
                    Layout.fillWidth: true
                    text: qsTr("Switching sessions will restart the display manager and close all currently open apps.")
                    color: win.backend.textMuted
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ThorchButton {
                        Layout.fillWidth: true
                        text: qsTr("Cancel")
                        onClicked: win.pendingSessionSwitch = ""
                    }

                    ThorchButton {
                        Layout.fillWidth: true
                        primary: true
                        text: qsTr("Switch Now")
                        onClicked: {
                            const target = win.pendingSessionSwitch;
                            win.pendingSessionSwitch = "";
                            win.backend.switchSession(target);
                        }
                    }
                }
            }
        }
    }
}
