// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.thorch.controlcenter 1.0

Item {
    id: root

    property bool isOverlay: false
    property bool appsMenuOpen: false
    property ControlBackend backend: fallbackBackend

    signal closeRequested

    implicitWidth: 620
    implicitHeight: 512

    ControlBackend {
        id: fallbackBackend
        active: (root.backend === fallbackBackend) && root.visible
    }

    function perfLabel(mode) {
        switch (mode) {
        case "eco":
            return "Eco";
        case "balanced":
            return "Balanced";
        case "performance":
            return "Perf";
        case "max":
            return "Max";
        default:
            return "Custom";
        }
    }

    function fanLabel(mode) {
        switch (mode) {
        case "quiet":
            return "Quiet";
        case "moderate":
            return "Moderate";
        case "aggressive":
            return "Aggressive";
        case "auto":
            return "Moderate";
        default:
            return "Moderate";
        }
    }

    function triggerApp(appId) {
        root.appsMenuOpen = false;
        backend.launchApp(appId);
        if (root.isOverlay) {
            root.closeRequested();
        }
    }

    component PillSlider: Rectangle {
        id: sliderRoot
        property string label: ""
        property string iconName: "sun"
        property int value: 50
        property int minValue: 1
        property bool mutedState: false
        signal movedValue(int val)
        signal iconClicked

        implicitHeight: 34
        radius: 10
        color: root.backend.surfaceElevated
        border.color: root.backend.borderHairline
        border.width: 1
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(20, parent.width * Math.max(0, Math.min(1, sliderRoot.value / 100.0)))
            radius: sliderRoot.radius
            color: sliderRoot.mutedState ? root.backend.borderHairline : root.backend.accentColor
            opacity: sliderRoot.mutedState ? 0.35 : (root.backend.isLightTheme ? 0.22 : 0.28)
        }

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 3.5
            color: sliderRoot.mutedState ? root.backend.textMuted : root.backend.accentColor
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 6

            Item {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                GlyphIcon {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    name: sliderRoot.mutedState ? "mute" : sliderRoot.iconName
                    iconColor: sliderRoot.mutedState ? root.backend.textMuted : root.backend.textPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -4
                    onClicked: sliderRoot.iconClicked()
                }
            }

            Text {
                Layout.fillWidth: true
                text: sliderRoot.label
                color: root.backend.textPrimary
                font.pixelSize: 11
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                text: sliderRoot.mutedState ? "MUTE" : (sliderRoot.value + "%")
                color: root.backend.textPrimary
                font.pixelSize: 11
                font.bold: true
            }
        }

        MouseArea {
            anchors.fill: parent
            anchors.leftMargin: 28
            preventStealing: true
            function updateAtX(px) {
                const ratio = Math.max(0.0, Math.min(1.0, px / Math.max(1, width)));
                const v = Math.round(sliderRoot.minValue + ratio * (100 - sliderRoot.minValue));
                sliderRoot.movedValue(v);
            }
            onPressed: function (mouse) {
                updateAtX(mouse.x);
            }
            onPositionChanged: function (mouse) {
                if (pressed) {
                    updateAtX(mouse.x);
                }
            }
        }
    }

    component TileButton: Item {
        id: tileRoot
        property string label: ""
        property string iconName: "perf"
        property bool activeState: false
        property bool dangerState: false
        signal triggered

        ColumnLayout {
            anchors.fill: parent
            spacing: 4

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 42
                height: 42
                radius: 13
                color: tileRoot.dangerState ? (tileMouse.pressed ? "#DC2626" : root.backend.surfaceElevated) : (tileRoot.activeState ? root.backend.accentColor : (tileMouse.pressed ? root.backend.borderHairline : root.backend.surfaceElevated))
                border.color: tileRoot.dangerState ? "#EF4444" : (tileRoot.activeState ? root.backend.accentColor : root.backend.borderHairline)
                border.width: 1

                GlyphIcon {
                    anchors.centerIn: parent
                    width: 19
                    height: 19
                    name: tileRoot.iconName
                    iconColor: tileRoot.dangerState ? (tileMouse.pressed ? "#FFFFFF" : "#EF4444") : (tileRoot.activeState ? root.backend.accentTextColor : root.backend.textPrimary)
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: tileRoot.label
                color: tileRoot.activeState ? root.backend.textPrimary : root.backend.textMuted
                font.pixelSize: 10
                font.weight: tileRoot.activeState ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: tileMouse
            anchors.fill: parent
            onClicked: tileRoot.triggered()
        }
    }

    component DockButton: Rectangle {
        id: dockRoot
        property string label: ""
        property string iconName: "apps"
        property bool accentFill: false
        property bool dangerFill: false
        signal triggered

        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 11
        color: dockRoot.dangerFill ? (dockMouse.pressed ? "#B91C1C" : "#DC2626") : (dockRoot.accentFill ? root.backend.accentColor : (dockMouse.pressed ? root.backend.borderHairline : root.backend.surfaceElevated))
        border.color: dockRoot.dangerFill ? "#EF4444" : (dockRoot.accentFill ? root.backend.accentColor : root.backend.borderHairline)
        border.width: 1

        Row {
            anchors.centerIn: parent
            spacing: 7

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28
                radius: 9
                color: (dockRoot.accentFill || dockRoot.dangerFill) ? Qt.rgba(0, 0, 0, 0.16) : root.backend.accentSoftColor

                GlyphIcon {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    name: dockRoot.iconName
                    iconColor: dockRoot.dangerFill ? "#FFFFFF" : (dockRoot.accentFill ? root.backend.accentTextColor : root.backend.accentColor)
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: dockRoot.label
                color: dockRoot.dangerFill ? "#FFFFFF" : (dockRoot.accentFill ? root.backend.accentTextColor : root.backend.textPrimary)
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }

        MouseArea {
            id: dockMouse
            anchors.fill: parent
            onClicked: dockRoot.triggered()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.backend.surfaceCanvas

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            // Row 1: Hero Performance/Sliders (Left) + Swipeable Quick Tiles (Right)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 196
                spacing: 8

                // Left Hero Card
                Rectangle {
                    Layout.fillWidth: false
                    Layout.preferredWidth: Math.round((parent.width - 8) * 0.44)
                    Layout.fillHeight: true
                    radius: 14
                    color: root.backend.surfaceCard
                    border.color: root.backend.borderHairline
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 7

                        // Segmented Performance Picker (Eco | Bal | Perf | Max)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: 10
                            color: root.backend.surfaceElevated
                            border.color: root.backend.borderHairline
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 3
                                spacing: 3

                                Repeater {
                                    model: [
                                        {
                                            id: "eco",
                                            label: "Eco"
                                        },
                                        {
                                            id: "balanced",
                                            label: "Bal"
                                        },
                                        {
                                            id: "performance",
                                            label: "Perf"
                                        },
                                        {
                                            id: "max",
                                            label: "Max"
                                        }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        readonly property bool selected: root.backend.perfProfile === modelData.id
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 7
                                        color: selected ? root.backend.accentColor : "transparent"

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: selected ? root.backend.accentTextColor : root.backend.textMuted
                                            font.pixelSize: 10
                                            font.bold: selected
                                            font.weight: selected ? Font.Bold : Font.DemiBold
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: root.backend.setPerfProfile(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        PillSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            label: "Top"
                            iconName: "sun"
                            value: root.backend.topBrightnessPercent
                            onMovedValue: function (v) {
                                root.backend.setTopBrightness(v);
                            }
                        }

                        PillSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            label: "Bottom"
                            iconName: "sun"
                            value: root.backend.bottomBrightnessPercent
                            onMovedValue: function (v) {
                                root.backend.setBottomBrightness(v);
                            }
                        }

                        PillSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            label: "Volume"
                            iconName: "volume"
                            minValue: 0
                            value: root.backend.volumePercent
                            mutedState: root.backend.volumeMuted
                            onMovedValue: function (v) {
                                root.backend.setVolume(v);
                            }
                            onIconClicked: root.backend.toggleMute()
                        }
                    }
                }

                // Right Quick Toggles / Window Management Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 14
                    color: root.backend.surfaceCard
                    border.color: root.backend.borderHairline
                    border.width: 1
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4

                        SwipeView {
                            id: tilePages
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            currentIndex: 0

                            // Page 1: System & Input Quick Controls
                            Item {
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 4
                                    rowSpacing: 6
                                    columnSpacing: 6

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: root.fanLabel(root.backend.fanProfile)
                                        iconName: "fan"
                                        activeState: root.backend.fanProfile !== "quiet"
                                        onTriggered: root.backend.cycleFanProfile()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Ctrl Mouse"
                                        iconName: "mouse"
                                        activeState: root.backend.controllerMouseEnabled
                                        onTriggered: root.backend.toggleControllerMouse()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Keyboard"
                                        iconName: "keyboard"
                                        activeState: false
                                        onTriggered: {
                                            if (root.isOverlay) {
                                                root.closeRequested();
                                            }
                                            root.backend.toggleKeyboard();
                                        }
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: root.backend.isLightTheme ? "Light" : (root.backend.themeId === "oled-black" ? "OLED" : "Slate")
                                        iconName: "sun"
                                        activeState: root.backend.isLightTheme
                                        onTriggered: root.backend.cycleTheme()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Wi-Fi"
                                        iconName: "wifi"
                                        activeState: root.backend.wifiEnabled
                                        onTriggered: root.backend.toggleWifi()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Bluetooth"
                                        iconName: "bluetooth"
                                        activeState: root.backend.bluetoothEnabled
                                        onTriggered: root.backend.toggleBluetooth()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Stick LED"
                                        iconName: "rgb"
                                        activeState: root.backend.rgbMode !== "off"
                                        onTriggered: root.backend.toggleRgb()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Swap Win"
                                        iconName: "swap"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("swap-screens")
                                    }
                                }
                            }

                            // Page 2: Window Management, Audio & Sleep
                            Item {
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 4
                                    rowSpacing: 6
                                    columnSpacing: 6

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Send Top"
                                        iconName: "move-top"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("move-active-top")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Send Bot"
                                        iconName: "move-bot"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("move-active-bottom")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Snap Left"
                                        iconName: "snap-left"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("snap-left")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Snap Right"
                                        iconName: "snap-right"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("snap-right")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Maximize"
                                        iconName: "maximize"
                                        activeState: false
                                        onTriggered: root.backend.windowAction("toggle-maximize")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Close Win"
                                        iconName: "close"
                                        dangerState: true
                                        onTriggered: root.backend.windowAction("close-active")
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: root.backend.volumeMuted ? "Unmute" : "Mute"
                                        iconName: root.backend.volumeMuted ? "mute" : "volume"
                                        activeState: root.backend.volumeMuted
                                        onTriggered: root.backend.toggleMute()
                                    }

                                    TileButton {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        label: "Sleep"
                                        iconName: "sleep"
                                        activeState: false
                                        onTriggered: {
                                            if (root.isOverlay) {
                                                root.closeRequested();
                                            }
                                            root.backend.suspendSystem();
                                        }
                                    }
                                }
                            }
                        }

                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            Repeater {
                                model: 2
                                Rectangle {
                                    width: tilePages.currentIndex === index ? 18 : 6
                                    height: 5
                                    radius: 2.5
                                    color: tilePages.currentIndex === index ? root.backend.accentColor : root.backend.borderHairline
                                    Behavior on width {
                                        NumberAnimation {
                                            duration: 140
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        onClicked: tilePages.currentIndex = index
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Row 2: Live Hardware Telemetry Strip
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 124
                spacing: 8

                // Temp + Fan Cards
                RowLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: Math.round((parent.width - 8) * 0.42)
                    Layout.fillHeight: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 14
                        color: root.backend.surfaceCard
                        border.color: root.backend.borderHairline
                        border.width: 1

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 5
                                GlyphIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 14
                                    height: 14
                                    name: "temp"
                                    iconColor: root.backend.tempCelsius >= 80 ? "#EF4444" : (root.backend.tempCelsius >= 65 ? "#F59E0B" : "#10B981")
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "TEMP"
                                    color: root.backend.textMuted
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.5
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.backend.tempCelsius + "\u00B0C"
                                color: root.backend.textPrimary
                                font.pixelSize: 26
                                font.bold: true
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.backend.tempCelsius >= 80 ? "HOT" : (root.backend.tempCelsius >= 65 ? "WARM" : "COOL")
                                color: root.backend.tempCelsius >= 80 ? "#EF4444" : (root.backend.tempCelsius >= 65 ? "#F59E0B" : "#10B981")
                                font.pixelSize: 10
                                font.bold: true
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 14
                        color: root.backend.surfaceCard
                        border.color: root.backend.borderHairline
                        border.width: 1

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.backend.cycleFanProfile()
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 5
                                GlyphIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 14
                                    height: 14
                                    name: "fan"
                                    iconColor: root.backend.accentColor
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "FAN"
                                    color: root.backend.textMuted
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.5
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.backend.fanPercent + "%"
                                color: root.backend.textPrimary
                                font.pixelSize: 26
                                font.bold: true
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.backend.fanRpm > 0 ? (root.backend.fanRpm + " RPM") : root.fanLabel(root.backend.fanProfile).toUpperCase()
                                color: root.backend.textMuted
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                // 4 Ring Gauges: CPU, GPU, PWR, RAM
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.round((parent.width - 8) * 0.58)
                    Layout.fillHeight: true
                    radius: 14
                    color: root.backend.surfaceCard
                    border.color: root.backend.borderHairline
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 4

                        RingGauge {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            valueText: root.backend.cpuFreqGhz.toFixed(2)
                            unitText: "GHz"
                            labelText: "CPU"
                            progress: Math.max(0.08, Math.min(1.0, root.backend.cpuUtilRatio > 0.02 ? root.backend.cpuUtilRatio : (root.backend.cpuFreqGhz / 3.2)))
                            accentColor: root.backend.accentColor
                            trackColor: root.backend.surfaceElevated
                            valueColor: root.backend.textPrimary
                            mutedColor: root.backend.textMuted
                        }

                        RingGauge {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            valueText: root.backend.gpuFreqMhz.toString()
                            unitText: "MHz"
                            labelText: "GPU"
                            progress: Math.max(0.08, Math.min(1.0, root.backend.gpuFreqMhz / Math.max(200, root.backend.gpuMaxMhz)))
                            accentColor: root.backend.isLightTheme ? "#0284C7" : "#38BDF8"
                            trackColor: root.backend.surfaceElevated
                            valueColor: root.backend.textPrimary
                            mutedColor: root.backend.textMuted
                        }

                        RingGauge {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            valueText: root.backend.powerWatts.toFixed(1)
                            unitText: "W"
                            labelText: "PWR"
                            progress: Math.max(0.08, Math.min(1.0, Math.abs(root.backend.powerWatts) / 18.0))
                            accentColor: root.backend.powerWatts < 0 ? "#8B5CF6" : "#10B981"
                            trackColor: root.backend.surfaceElevated
                            valueColor: root.backend.textPrimary
                            mutedColor: root.backend.textMuted
                        }

                        RingGauge {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            valueText: root.backend.ramUsedGb.toFixed(1)
                            unitText: "GB"
                            labelText: "RAM"
                            progress: Math.max(0.08, Math.min(1.0, root.backend.ramUsedGb / Math.max(1.0, root.backend.ramTotalGb)))
                            accentColor: "#10B981"
                            trackColor: root.backend.surfaceElevated
                            valueColor: root.backend.textPrimary
                            mutedColor: root.backend.textMuted
                        }
                    }
                }
            }

            // Row 3: Quick Launcher & Action Dock
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 68
                radius: 14
                color: root.backend.surfaceCard
                border.color: root.backend.borderHairline
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    DockButton {
                        label: "Apps"
                        iconName: "apps"
                        accentFill: root.appsMenuOpen
                        onTriggered: root.appsMenuOpen = !root.appsMenuOpen
                    }

                    DockButton {
                        label: "Tasks"
                        iconName: "tasks"
                        onTriggered: {
                            root.backend.openOverview();
                            if (root.isOverlay) {
                                root.closeRequested();
                            }
                        }
                    }

                    DockButton {
                        label: "Tools"
                        iconName: "tools"
                        onTriggered: root.triggerApp("thorch-tools")
                    }

                    DockButton {
                        label: "Settings"
                        iconName: "settings"
                        onTriggered: root.triggerApp("thorch-hardware-settings")
                    }

                    DockButton {
                        visible: root.isOverlay
                        label: "Hide"
                        iconName: "close"
                        dangerFill: true
                        onTriggered: root.closeRequested()
                    }
                }
            }
        }

        // Bottom-Screen Quick App Launcher Popup (contained cleanly within DSI-1)
        Rectangle {
            anchors.fill: parent
            visible: root.appsMenuOpen
            color: root.backend.isLightTheme ? "#99141921" : "#CC090C12"

            MouseArea {
                anchors.fill: parent
                onClicked: root.appsMenuOpen = false
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width - 28, 560)
                height: Math.min(parent.height - 28, 360)
                radius: 16
                color: root.backend.surfaceCard
                border.color: root.backend.borderHairline
                border.width: 1

                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            Layout.fillWidth: true
                            text: "Quick Apps"
                            color: root.backend.textPrimary
                            font.pixelSize: 16
                            font.bold: true
                        }

                        Rectangle {
                            width: 32
                            height: 32
                            radius: 16
                            color: root.backend.surfaceElevated
                            border.color: root.backend.borderHairline
                            border.width: 1

                            GlyphIcon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                name: "close"
                                iconColor: root.backend.textPrimary
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.appsMenuOpen = false
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 4
                        rowSpacing: 10
                        columnSpacing: 10

                        Repeater {
                            model: [
                                {
                                    id: "steam",
                                    title: "Steam",
                                    sub: "Gaming",
                                    badge: "#1D4ED8",
                                    glyph: "S"
                                },
                                {
                                    id: "heroic",
                                    title: "Heroic",
                                    sub: "Epic / GOG",
                                    badge: "#0369A1",
                                    glyph: "H"
                                },
                                {
                                    id: "bazaar",
                                    title: "Bazaar",
                                    sub: "Flatpak Apps",
                                    badge: "#0F766E",
                                    glyph: "B"
                                },
                                {
                                    id: "thorch-tools",
                                    title: "Thorch Tools",
                                    sub: "System Setup",
                                    badge: "#6D28D9",
                                    glyph: "T"
                                },
                                {
                                    id: "thorch-hardware-settings",
                                    title: "HW Settings",
                                    sub: "CPU / GPU",
                                    badge: "#B45309",
                                    glyph: "HW"
                                },
                                {
                                    id: "konsole",
                                    title: "Konsole",
                                    sub: "Terminal",
                                    badge: "#334155",
                                    glyph: ">_"
                                },
                                {
                                    id: "dolphin",
                                    title: "Files",
                                    sub: "Dolphin",
                                    badge: "#0284C7",
                                    glyph: "F"
                                },
                                {
                                    id: "firefox",
                                    title: "Firefox",
                                    sub: "Browser",
                                    badge: "#C2410C",
                                    glyph: "W"
                                }
                            ]

                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 12
                                color: appMouse.pressed ? root.backend.borderHairline : root.backend.surfaceElevated
                                border.color: root.backend.borderHairline
                                border.width: 1

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    spacing: 5

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 40
                                        height: 40
                                        radius: 11
                                        color: modelData.badge

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.glyph
                                            color: "#FFFFFF"
                                            font.pixelSize: 15
                                            font.bold: true
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.title
                                        color: root.backend.textPrimary
                                        font.pixelSize: 12
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.sub
                                        color: root.backend.textMuted
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: appMouse
                                    anchors.fill: parent
                                    onClicked: root.triggerApp(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
