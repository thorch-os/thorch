// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.thorch.controlcenter 1.0

Item {
    id: root

    property var backend
    property bool isOverlay: false
    property int currentTab: 0
    property bool brightnessTargetBottom: false
    property string appFilter: "Pinned"

    signal closeRequested

    readonly property color bgCanvas: backend ? backend.surfaceCanvas : "#13161B"
    readonly property color bgCard: backend ? backend.surfaceCard : "#1B2028"
    readonly property color bgElevated: backend ? backend.surfaceElevated : "#242B35"
    readonly property color borderSubtle: backend ? backend.borderHairline : "#2E3745"
    readonly property color fgPrimary: backend ? backend.textPrimary : "#F2F5F9"
    readonly property color fgMuted: backend ? backend.textMuted : "#9AA4B2"
    readonly property color accent: backend ? backend.accentColor : "#3B82F6"
    readonly property color accentSoft: backend ? backend.accentSoftColor : Qt.rgba(0.23, 0.51, 0.96, 0.20)
    readonly property color accentText: backend ? backend.accentTextColor : "#FFFFFF"
    readonly property bool isLight: backend ? backend.isLightTheme : false

    readonly property color colGreen: "#10B981"
    readonly property color colAmber: "#F59E0B"
    readonly property color colDanger: "#EF4444"
    readonly property color colCyan: "#0EA5E9"
    readonly property color colMagenta: "#EC4899"

    function themeShortLabel(id) {
        if (id === "paper-light") {
            return "Light";
        }
        if (id === "oled-black") {
            return "OLED";
        }
        return "Dark";
    }

    function fanShortLabel(mode) {
        if (mode === "quiet") {
            return "Quiet";
        }
        if (mode === "aggressive") {
            return "Max";
        }
        return "Auto";
    }

    function filteredApps() {
        const list = root.backend ? root.backend.installedApps : [];
        if (root.appFilter === "All") {
            return list;
        }
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            const item = list[i];
            if (root.appFilter === "Pinned") {
                if (item.pinned) {
                    out.push(item);
                }
            } else if (item.category === root.appFilter) {
                out.push(item);
            }
        }
        if (root.appFilter === "Pinned" && out.length === 0) {
            return list.slice(0, 9);
        }
        return out;
    }

    function openSettingsSheet(target) {
        if (root.backend) {
            root.backend.openToggleSettings(target);
        }
        if (root.isOverlay) {
            root.closeRequested();
        }
    }

    function launchAppEntry(execCmd, onBottom) {
        if (root.backend) {
            root.backend.launchAppOnScreen(execCmd, onBottom);
        }
        if (root.isOverlay) {
            root.closeRequested();
        }
    }

    onCurrentTabChanged: {
        if (!root.backend) {
            return;
        }
        if (currentTab === 1) {
            root.backend.refreshApps();
        } else if (currentTab === 2) {
            root.backend.refreshWindows();
        }
    }

    // Reusable giant iOS-style vertical capsule slider
    component VerticalCapsuleSlider: Item {
        id: vslider
        property int value: 50
        property int minValue: 0
        property string glyphName: "sun"
        property string footerText: ""
        property bool footerInteractive: false
        property bool mutedState: false

        signal valueEdited(int nextValue)
        signal topIconClicked
        signal footerClicked
        signal footerHeld

        readonly property real fraction: Math.max(0.0, Math.min(1.0, value / 100.0))
        readonly property bool highFill: fraction > 0.62
        readonly property bool lowFill: fraction > 0.24

        Rectangle {
            id: capsuleTrack
            anchors.fill: parent
            radius: 26
            color: root.bgCard
            border.color: sliderMouse.pressed ? root.accent : root.borderSubtle
            border.width: sliderMouse.pressed ? 2 : 1
            clip: true

            // Smooth fill rising from bottom
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.round(parent.height * vslider.fraction)
                radius: 24
                color: vslider.mutedState ? root.bgElevated : root.accent
                opacity: vslider.mutedState ? 0.85 : (root.isLight ? 0.92 : 0.88)

                Behavior on height {
                    enabled: !sliderMouse.pressed
                    NumberAnimation {
                        duration: 120
                        easing.type: Easing.OutQuad
                    }
                }
            }

            // Drag area across the full vertical capsule
            MouseArea {
                id: sliderMouse
                anchors.fill: parent
                preventStealing: true

                function updateFromY(mouseY) {
                    const pad = 16;
                    const usable = Math.max(1, height - pad * 2);
                    const norm = 1.0 - Math.max(0.0, Math.min(1.0, (mouseY - pad) / usable));
                    const next = Math.max(vslider.minValue, Math.min(100, Math.round(norm * 100)));
                    if (next !== vslider.value) {
                        vslider.valueEdited(next);
                    }
                }

                onPressed: function (mouse) {
                    updateFromY(mouse.y);
                }
                onPositionChanged: function (mouse) {
                    if (pressed) {
                        updateFromY(mouse.y);
                    }
                }
            }

            // Top icon tap zone (e.g. mute toggle on volume)
            Item {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 68

                GlyphIcon {
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    name: vslider.glyphName
                    iconColor: (vslider.highFill && !vslider.mutedState) ? root.accentText : (root.isLight ? root.accent : root.fgPrimary)
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: vslider.topIconClicked()
                }
            }

            // Bottom percentage + pill label (Top/Bot or Vol/Muted)
            Column {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 14
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: vslider.value + "%"
                    color: (vslider.lowFill && !vslider.mutedState) ? root.accentText : root.fgPrimary
                    font.pixelSize: 19
                    font.bold: true
                }

                Rectangle {
                    visible: vslider.footerText.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(58, footerLabel.implicitWidth + 16)
                    height: 26
                    radius: 13
                    color: (vslider.lowFill && !vslider.mutedState) ? Qt.rgba(0, 0, 0, 0.24) : root.bgElevated
                    border.color: (vslider.lowFill && !vslider.mutedState) ? Qt.rgba(1, 1, 1, 0.28) : root.borderSubtle
                    border.width: 1

                    Text {
                        id: footerLabel
                        anchors.centerIn: parent
                        text: vslider.footerText
                        color: (vslider.lowFill && !vslider.mutedState) ? root.accentText : root.fgPrimary
                        font.pixelSize: 12
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        pressAndHoldInterval: 500
                        onClicked: {
                            if (vslider.footerInteractive) {
                                vslider.footerClicked();
                            }
                        }
                        onPressAndHold: vslider.footerHeld()
                    }
                }
            }
        }
    }

    // Reusable giant holdable toggle square (Concept 3 style)
    component BigToggleTile: Rectangle {
        id: tile
        property string glyphName: "wifi"
        property string titleText: ""
        property string subText: ""
        property bool activeState: false
        property bool showHoldDots: true

        signal tapped
        signal held

        radius: 22
        color: activeState ? root.accent : root.bgCard
        border.color: activeState ? root.accent : (tileMouse.pressed ? root.accent : root.borderSubtle)
        border.width: tileMouse.pressed ? 2 : 1
        scale: tileMouse.pressed ? 0.96 : 1.0

        Behavior on scale {
            NumberAnimation {
                duration: 90
                easing.type: Easing.OutQuad
            }
        }

        // Subtle "···" hold-for-settings indicator in top-right
        Row {
            visible: tile.showHoldDots
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 11
            anchors.rightMargin: 12
            spacing: 3
            opacity: tile.activeState ? 0.72 : 0.45

            Repeater {
                model: 3
                Rectangle {
                    width: 3.5
                    height: 3.5
                    radius: 1.75
                    color: tile.activeState ? root.accentText : root.fgMuted
                }
            }
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 14
            spacing: 4

            GlyphIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 28
                height: 28
                name: tile.glyphName
                iconColor: tile.activeState ? root.accentText : root.fgPrimary
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tile.titleText
                color: tile.activeState ? root.accentText : root.fgPrimary
                font.pixelSize: 15
                font.bold: true
                elide: Text.ElideRight
            }

            Text {
                visible: tile.subText.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tile.subText
                color: tile.activeState ? Qt.rgba(root.accentText.r, root.accentText.g, root.accentText.b, 0.85) : root.fgMuted
                font.pixelSize: 11
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: tileMouse
            anchors.fill: parent
            pressAndHoldInterval: 500
            property bool didHold: false
            onPressed: didHold = false
            onPressAndHold: {
                didHold = true;
                tile.held();
            }
            onClicked: {
                if (!didHold) {
                    tile.tapped();
                }
            }
        }
    }

    // Background canvas
    Rectangle {
        anchors.fill: parent
        color: root.bgCanvas
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Main page stack (fills everything above the 54px bottom tab bar)
        StackLayout {
            id: tabStack
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.currentTab

            // ================================================================
            // TAB 0: DECK (Concept 3 — Giant Vertical Sliders + Bold Tiles)
            // ================================================================
            Item {
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Column 1: Two Giant iOS Vertical Capsule Sliders (Brightness + Volume)
                    RowLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 174
                        Layout.fillWidth: false
                        spacing: 10

                        VerticalCapsuleSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            minValue: 1
                            glyphName: "sun"
                            value: root.backend ? (root.brightnessTargetBottom ? root.backend.bottomBrightnessPercent : root.backend.topBrightnessPercent) : 100
                            footerText: root.brightnessTargetBottom ? "Bot" : "Top"
                            footerInteractive: true
                            onValueEdited: function (nextValue) {
                                if (!root.backend) {
                                    return;
                                }
                                if (root.brightnessTargetBottom) {
                                    root.backend.setBottomBrightness(nextValue);
                                } else {
                                    root.backend.setTopBrightness(nextValue);
                                }
                            }
                            onTopIconClicked: root.brightnessTargetBottom = !root.brightnessTargetBottom
                            onFooterClicked: root.brightnessTargetBottom = !root.brightnessTargetBottom
                            onFooterHeld: root.openSettingsSheet("display")
                        }

                        VerticalCapsuleSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            minValue: 0
                            glyphName: (root.backend && root.backend.volumeMuted) ? "mute" : "volume"
                            value: root.backend ? root.backend.volumePercent : 50
                            mutedState: root.backend ? root.backend.volumeMuted : false
                            footerText: (root.backend && root.backend.volumeMuted) ? "Muted" : "Vol"
                            footerInteractive: true
                            onValueEdited: function (nextValue) {
                                if (root.backend) {
                                    root.backend.setVolume(nextValue);
                                }
                            }
                            onTopIconClicked: {
                                if (root.backend) {
                                    root.backend.toggleMute();
                                }
                            }
                            onFooterClicked: {
                                if (root.backend) {
                                    root.backend.toggleMute();
                                }
                            }
                            onFooterHeld: root.openSettingsSheet("audio")
                        }
                    }

                    // Column 2: 2x2 Giant Toggles (Hold -> Settings) + Performance/Fan Card
                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 244
                        Layout.fillWidth: false
                        spacing: 10

                        GridLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 236
                            columns: 2
                            columnSpacing: 10
                            rowSpacing: 10

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: (root.backend && root.backend.wifiConnected) ? "wifi" : "wifi-off"
                                titleText: "Wi-Fi"
                                subText: {
                                    if (!root.backend || !root.backend.wifiEnabled) {
                                        return "Off";
                                    }
                                    if (root.backend.wifiConnected) {
                                        return root.backend.wifiSsid.length > 0 ? root.backend.wifiSsid : "Connected";
                                    }
                                    return "Not linked";
                                }
                                activeState: root.backend ? root.backend.wifiConnected : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.toggleWifi();
                                    }
                                }
                                onHeld: root.openSettingsSheet("wifi")
                            }

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: "bluetooth"
                                titleText: "Bluetooth"
                                subText: (root.backend && root.backend.bluetoothEnabled) ? "On" : "Off"
                                activeState: root.backend ? root.backend.bluetoothEnabled : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.toggleBluetooth();
                                    }
                                }
                                onHeld: root.openSettingsSheet("bluetooth")
                            }

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: "mouse"
                                titleText: "Mouse"
                                subText: (root.backend && root.backend.controllerMouseEnabled) ? "Cursor" : "Gamepad"
                                activeState: root.backend ? root.backend.controllerMouseEnabled : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.toggleControllerMouse();
                                    }
                                }
                                onHeld: root.openSettingsSheet("mouse")
                            }

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: "keyboard"
                                titleText: "Keyboard"
                                subText: "Show / Hide"
                                activeState: false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.toggleKeyboard();
                                    }
                                    if (root.isOverlay) {
                                        root.closeRequested();
                                    }
                                }
                                onHeld: root.openSettingsSheet("keyboard")
                            }
                        }

                        // Performance & Fan Card
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 22
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                // Header: Fan speed & Temp + clickable Fan Profile pill (hold -> Hardware KCM)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    GlyphIcon {
                                        width: 17
                                        height: 17
                                        name: "fan"
                                        iconColor: root.accent
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: (root.backend ? root.backend.fanPercent : 0) + "% · " + (root.backend ? root.backend.tempCelsius : 0) + "°C"
                                        color: root.fgPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        height: 28
                                        width: fanPillLabel.implicitWidth + 18
                                        radius: 14
                                        color: root.bgElevated
                                        border.color: fanPillMouse.pressed ? root.accent : root.borderSubtle
                                        border.width: 1

                                        Text {
                                            id: fanPillLabel
                                            anchors.centerIn: parent
                                            text: "Fan: " + root.fanShortLabel(root.backend ? root.backend.fanProfile : "moderate")
                                            color: root.fgPrimary
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        MouseArea {
                                            id: fanPillMouse
                                            anchors.fill: parent
                                            pressAndHoldInterval: 500
                                            property bool didHold: false
                                            onPressed: didHold = false
                                            onPressAndHold: {
                                                didHold = true;
                                                root.openSettingsSheet("fan");
                                            }
                                            onClicked: {
                                                if (!didHold && root.backend) {
                                                    root.backend.cycleFanProfile();
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2x2 Big Performance Profile Pills
                                GridLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    columns: 2
                                    columnSpacing: 8
                                    rowSpacing: 8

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
                                            id: perfBtn
                                            required property var modelData
                                            readonly property bool selected: root.backend && root.backend.perfProfile === modelData.id

                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: 16
                                            color: selected ? root.accent : root.bgElevated
                                            border.color: selected ? root.accent : (perfMouse.pressed ? root.accent : root.borderSubtle)
                                            border.width: 1

                                            Text {
                                                anchors.centerIn: parent
                                                text: perfBtn.modelData.label
                                                color: perfBtn.selected ? root.accentText : root.fgPrimary
                                                font.pixelSize: 15
                                                font.bold: true
                                            }

                                            MouseArea {
                                                id: perfMouse
                                                anchors.fill: parent
                                                pressAndHoldInterval: 500
                                                property bool didHold: false
                                                onPressed: didHold = false
                                                onPressAndHold: {
                                                    didHold = true;
                                                    root.openSettingsSheet("perf");
                                                }
                                                onClicked: {
                                                    if (!didHold && root.backend) {
                                                        root.backend.setPerfProfile(perfBtn.modelData.id);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Column 3: Smart Handheld Utility Stack (Swap Screens, Snap L|R, Theme|LED)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        // Block 1: Big Swap Screens Action
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 152
                            radius: 22
                            color: root.bgCard
                            border.color: swapMouse.pressed ? root.accent : root.borderSubtle
                            border.width: swapMouse.pressed ? 2 : 1
                            scale: swapMouse.pressed ? 0.96 : 1.0

                            Behavior on scale {
                                NumberAnimation {
                                    duration: 90
                                    easing.type: Easing.OutQuad
                                }
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 6

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 48
                                    height: 48
                                    radius: 16
                                    color: root.accentSoft

                                    GlyphIcon {
                                        anchors.centerIn: parent
                                        width: 26
                                        height: 26
                                        name: "swap"
                                        iconColor: root.accent
                                    }
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Swap Screen"
                                    color: root.fgPrimary
                                    font.pixelSize: 15
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Top ↔ Bot"
                                    color: root.fgMuted
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }

                            MouseArea {
                                id: swapMouse
                                anchors.fill: parent
                                pressAndHoldInterval: 500
                                property bool didHold: false
                                onPressed: didHold = false
                                onPressAndHold: {
                                    didHold = true;
                                    if (root.backend) {
                                        root.backend.windowAction("move-active-bottom");
                                    }
                                }
                                onClicked: {
                                    if (!didHold && root.backend) {
                                        root.backend.windowAction("swap-screens");
                                    }
                                }
                            }
                        }

                        // Block 2: Window Snap L | R (Hold -> Toggle Maximize)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 132
                            radius: 22
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "Window Snap"
                                    color: root.fgMuted
                                    font.pixelSize: 11
                                    font.bold: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 8

                                    Repeater {
                                        model: [
                                            {
                                                cmd: "snap-left",
                                                glyph: "snap-left",
                                                label: "Left"
                                            },
                                            {
                                                cmd: "snap-right",
                                                glyph: "snap-right",
                                                label: "Right"
                                            }
                                        ]

                                        Rectangle {
                                            id: snapHalfBtn
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: 16
                                            color: root.bgElevated
                                            border.color: snapHalfMouse.pressed ? root.accent : root.borderSubtle
                                            border.width: 1

                                            Column {
                                                anchors.centerIn: parent
                                                spacing: 4

                                                GlyphIcon {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    width: 24
                                                    height: 24
                                                    name: snapHalfBtn.modelData.glyph
                                                    iconColor: root.fgPrimary
                                                }

                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: snapHalfBtn.modelData.label
                                                    color: root.fgPrimary
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                }
                                            }

                                            MouseArea {
                                                id: snapHalfMouse
                                                anchors.fill: parent
                                                pressAndHoldInterval: 500
                                                property bool didHold: false
                                                onPressed: didHold = false
                                                onPressAndHold: {
                                                    didHold = true;
                                                    if (root.backend) {
                                                        root.backend.windowAction("toggle-maximize");
                                                    }
                                                }
                                                onClicked: {
                                                    if (!didHold && root.backend) {
                                                        root.backend.windowAction(snapHalfBtn.modelData.cmd);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Block 3: Theme | Stick LED (Hold -> Appearance / Hardware KCM)
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 10

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: "theme"
                                titleText: root.themeShortLabel(root.backend ? root.backend.themeId : "slate-dark")
                                subText: "Theme"
                                activeState: false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.cycleTheme();
                                    }
                                }
                                onHeld: root.openSettingsSheet("theme")
                            }

                            BigToggleTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                glyphName: "rgb"
                                titleText: "LED"
                                subText: (root.backend && root.backend.rgbMode !== "off") ? "On" : "Off"
                                activeState: root.backend ? (root.backend.rgbMode !== "off") : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.toggleRgb();
                                    }
                                }
                                onHeld: root.openSettingsSheet("rgb")
                            }
                        }
                    }
                }
            }

            // ================================================================
            // TAB 1: APPS (Big Bottom-Screen App Launcher — Opens on DSI-1!)
            // ================================================================
            Item {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: ["Pinned", "All", "Games", "Web", "System"]

                            Rectangle {
                                id: catPill
                                required property string modelData
                                readonly property bool selected: root.appFilter === modelData

                                height: 34
                                width: Math.max(66, catTxt.implicitWidth + 22)
                                radius: 17
                                color: selected ? root.accent : root.bgCard
                                border.color: selected ? root.accent : root.borderSubtle
                                border.width: 1

                                Text {
                                    id: catTxt
                                    anchors.centerIn: parent
                                    text: catPill.modelData
                                    color: catPill.selected ? root.accentText : root.fgPrimary
                                    font.pixelSize: 13
                                    font.bold: true
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.appFilter = catPill.modelData
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "Tap: Bot · Hold: Top"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }

                    GridView {
                        id: appsGridView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: Math.floor(width / 3)
                        cellHeight: 112
                        model: root.filteredApps()

                        delegate: Item {
                            id: appCell
                            required property var modelData
                            width: appsGridView.cellWidth
                            height: appsGridView.cellHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 5
                                radius: 20
                                color: root.bgCard
                                border.color: appCellMouse.pressed ? root.accent : root.borderSubtle
                                border.width: appCellMouse.pressed ? 2 : 1
                                scale: appCellMouse.pressed ? 0.96 : 1.0

                                Behavior on scale {
                                    NumberAnimation {
                                        duration: 90
                                        easing.type: Easing.OutQuad
                                    }
                                }

                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - 14
                                    spacing: 8

                                    Item {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 46
                                        height: 46

                                        Image {
                                            id: appIconImg
                                            anchors.fill: parent
                                            visible: status === Image.Ready
                                            source: appCell.modelData.iconUrl || ""
                                            sourceSize.width: 92
                                            sourceSize.height: 92
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: appIconImg.status !== Image.Ready
                                            radius: 14
                                            color: root.accentSoft
                                            border.color: root.accent
                                            border.width: 1

                                            Text {
                                                anchors.centerIn: parent
                                                text: appCell.modelData.name ? appCell.modelData.name.substring(0, 1).toUpperCase() : "A"
                                                color: root.accent
                                                font.pixelSize: 22
                                                font.bold: true
                                            }
                                        }
                                    }

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        text: appCell.modelData.name || ""
                                        color: root.fgPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: appCellMouse
                                    anchors.fill: parent
                                    pressAndHoldInterval: 500
                                    property bool didHold: false
                                    onPressed: didHold = false
                                    onPressAndHold: {
                                        didHold = true;
                                        root.launchAppEntry(appCell.modelData.exec, false);
                                    }
                                    onClicked: {
                                        if (!didHold) {
                                            root.launchAppEntry(appCell.modelData.exec, true);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // TAB 2: WINDOWS (Touch Task Switcher with Giant Close & Move!)
            // ================================================================
            Item {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "Open Windows"
                            color: root.fgPrimary
                            font.pixelSize: 16
                            font.bold: true
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: [
                                {
                                    cmd: "swap-screens",
                                    label: "Swap"
                                },
                                {
                                    cmd: "snap-left",
                                    label: "Snap L"
                                },
                                {
                                    cmd: "snap-right",
                                    label: "Snap R"
                                },
                                {
                                    cmd: "overview",
                                    label: "Overview"
                                }
                            ]

                            Rectangle {
                                id: winQuickBtn
                                required property var modelData
                                height: 34
                                width: Math.max(66, winQuickTxt.implicitWidth + 20)
                                radius: 17
                                color: root.bgCard
                                border.color: winQuickMouse.pressed ? root.accent : root.borderSubtle
                                border.width: 1

                                Text {
                                    id: winQuickTxt
                                    anchors.centerIn: parent
                                    text: winQuickBtn.modelData.label
                                    color: root.fgPrimary
                                    font.pixelSize: 12
                                    font.bold: true
                                }

                                MouseArea {
                                    id: winQuickMouse
                                    anchors.fill: parent
                                    onClicked: {
                                        if (!root.backend) {
                                            return;
                                        }
                                        if (winQuickBtn.modelData.cmd === "overview") {
                                            root.backend.openOverview();
                                            if (root.isOverlay) {
                                                root.closeRequested();
                                            }
                                        } else {
                                            root.backend.windowAction(winQuickBtn.modelData.cmd);
                                            root.backend.refreshWindows();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ListView {
                        id: windowsList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 8
                        model: root.backend ? root.backend.openWindows : []

                        Text {
                            anchors.centerIn: parent
                            visible: windowsList.count === 0
                            text: "No open app windows"
                            color: root.fgMuted
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }

                        delegate: Rectangle {
                            id: winRow
                            required property var modelData
                            width: windowsList.width
                            height: 68
                            radius: 18
                            color: root.bgCard
                            border.color: modelData.active ? root.accent : root.borderSubtle
                            border.width: modelData.active ? 2 : 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 10
                                spacing: 10

                                Rectangle {
                                    width: 46
                                    height: 26
                                    radius: 13
                                    color: winRow.modelData.output === "DSI-1" ? root.accentSoft : root.bgElevated
                                    border.color: winRow.modelData.output === "DSI-1" ? root.accent : root.borderSubtle
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: winRow.modelData.output === "DSI-1" ? "BOT" : "TOP"
                                        color: winRow.modelData.output === "DSI-1" ? root.accent : root.fgPrimary
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: winRow.modelData.title || "Window"
                                        color: root.fgPrimary
                                        font.pixelSize: 14
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: (winRow.modelData.app || "") + (winRow.modelData.active ? " · Active" : "")
                                        color: root.fgMuted
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                // Focus button
                                Rectangle {
                                    width: 68
                                    height: 44
                                    radius: 14
                                    color: root.bgElevated
                                    border.color: focusMouse.pressed ? root.accent : root.borderSubtle
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Focus"
                                        color: root.fgPrimary
                                        font.pixelSize: 12
                                        font.bold: true
                                    }

                                    MouseArea {
                                        id: focusMouse
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.focusWindow(winRow.modelData.id);
                                            }
                                            if (root.isOverlay) {
                                                root.closeRequested();
                                            }
                                        }
                                    }
                                }

                                // Move Top/Bot button
                                Rectangle {
                                    width: 48
                                    height: 44
                                    radius: 14
                                    color: root.accentSoft
                                    border.color: root.accent
                                    border.width: 1

                                    GlyphIcon {
                                        anchors.centerIn: parent
                                        width: 22
                                        height: 22
                                        name: "swap"
                                        iconColor: root.accent
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.moveWindow(winRow.modelData.id);
                                            }
                                        }
                                    }
                                }

                                // Prominent Red Close Button
                                Rectangle {
                                    width: 48
                                    height: 44
                                    radius: 14
                                    color: Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.18)
                                    border.color: root.colDanger
                                    border.width: 1

                                    GlyphIcon {
                                        anchors.centerIn: parent
                                        width: 20
                                        height: 20
                                        name: "close"
                                        iconColor: root.colDanger
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.closeWindow(winRow.modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // TAB 3: VITALS (Big Readable Hardware Gauges & Fan Curve)
            // ================================================================
            Item {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Top card: 4 Huge Ring Gauges
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 196
                        radius: 22
                        color: root.bgCard
                        border.color: root.borderSubtle
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            RingGauge {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                labelText: "CPU"
                                valueText: root.backend ? root.backend.cpuFreqGhz.toFixed(2) : "0.00"
                                unitText: "GHz"
                                progress: root.backend ? Math.max(0.08, Math.min(1.0, root.backend.cpuFreqGhz / 3.3)) : 0.1
                                accentColor: root.accent
                                trackColor: root.bgElevated
                                valueColor: root.fgPrimary
                                mutedColor: root.fgMuted
                            }

                            RingGauge {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                labelText: "GPU"
                                valueText: root.backend ? String(root.backend.gpuFreqMhz) : "0"
                                unitText: "MHz"
                                progress: root.backend && root.backend.gpuMaxMhz > 0 ? Math.max(0.08, Math.min(1.0, root.backend.gpuFreqMhz / root.backend.gpuMaxMhz)) : 0.1
                                accentColor: root.colCyan
                                trackColor: root.bgElevated
                                valueColor: root.fgPrimary
                                mutedColor: root.fgMuted
                            }

                            RingGauge {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                labelText: "PWR"
                                valueText: root.backend ? Math.abs(root.backend.powerWatts).toFixed(1) : "0.0"
                                unitText: "W"
                                progress: root.backend ? Math.max(0.06, Math.min(1.0, Math.abs(root.backend.powerWatts) / 14.0)) : 0.08
                                accentColor: root.colAmber
                                trackColor: root.bgElevated
                                valueColor: root.fgPrimary
                                mutedColor: root.fgMuted
                            }

                            RingGauge {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                labelText: "RAM"
                                valueText: root.backend ? root.backend.ramUsedGb.toFixed(1) : "0.0"
                                unitText: "GB"
                                progress: root.backend && root.backend.ramTotalGb > 0 ? Math.max(0.06, Math.min(1.0, root.backend.ramUsedGb / root.backend.ramTotalGb)) : 0.08
                                accentColor: root.colGreen
                                trackColor: root.bgElevated
                                valueColor: root.fgPrimary
                                mutedColor: root.fgMuted
                            }
                        }
                    }

                    // Middle Row: Temp, Fan, Net/Battery big stat cards
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 132
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "TEMPERATURE"
                                    color: root.fgMuted
                                    font.pixelSize: 11
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (root.backend ? root.backend.tempCelsius : 0) + "°C"
                                    color: root.fgPrimary
                                    font.pixelSize: 32
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (root.backend && root.backend.tempCelsius >= 80) ? "WARM" : "COOL"
                                    color: (root.backend && root.backend.tempCelsius >= 80) ? root.colAmber : root.colGreen
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "FAN SPEED"
                                    color: root.fgMuted
                                    font.pixelSize: 11
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (root.backend ? root.backend.fanPercent : 0) + "%"
                                    color: root.fgPrimary
                                    font.pixelSize: 32
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (root.backend ? root.backend.fanRpm : 0) + " RPM"
                                    color: root.fgMuted
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "BATTERY · NET"
                                    color: root.fgMuted
                                    font.pixelSize: 11
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (root.backend ? root.backend.batteryPercent : 0) + "%"
                                    color: (root.backend && root.backend.batteryCharging) ? root.colGreen : root.fgPrimary
                                    font.pixelSize: 32
                                    font.bold: true
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.backend ? root.backend.netRateText : "0 KB/s"
                                    color: root.fgMuted
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    // Bottom Card: Fan Curve Picker + Hardware Settings shortcut
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 20
                        color: root.bgCard
                        border.color: root.borderSubtle
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            Repeater {
                                model: [
                                    {
                                        id: "quiet",
                                        label: "Fan: Quiet"
                                    },
                                    {
                                        id: "moderate",
                                        label: "Fan: Auto"
                                    },
                                    {
                                        id: "aggressive",
                                        label: "Fan: Max"
                                    }
                                ]

                                Rectangle {
                                    id: fanSelBtn
                                    required property var modelData
                                    readonly property bool selected: root.backend && (root.backend.fanProfile === modelData.id || (modelData.id === "moderate" && root.backend.fanProfile === "auto"))

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 16
                                    color: selected ? root.accent : root.bgElevated
                                    border.color: selected ? root.accent : root.borderSubtle
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: fanSelBtn.modelData.label
                                        color: fanSelBtn.selected ? root.accentText : root.fgPrimary
                                        font.pixelSize: 14
                                        font.bold: true
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.setFanProfile(fanSelBtn.modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // TAB 4: SYSTEM (Themes, Settings Launchers on DSI-1, Power)
            // ================================================================
            Item {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Theme Selector Card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 112
                        radius: 22
                        color: root.bgCard
                        border.color: root.borderSubtle
                        border.width: 1

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            Text {
                                text: "Appearance Theme"
                                color: root.fgMuted
                                font.pixelSize: 12
                                font.bold: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 8

                                Repeater {
                                    model: [
                                        {
                                            id: "slate-dark",
                                            label: "Slate Dark"
                                        },
                                        {
                                            id: "paper-light",
                                            label: "Paper Light"
                                        },
                                        {
                                            id: "oled-black",
                                            label: "OLED Black"
                                        }
                                    ]

                                    Rectangle {
                                        id: themeBtn
                                        required property var modelData
                                        readonly property bool selected: root.backend && root.backend.themeId === modelData.id

                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 16
                                        color: selected ? root.accent : root.bgElevated
                                        border.color: selected ? root.accent : root.borderSubtle
                                        border.width: 1

                                        Text {
                                            anchors.centerIn: parent
                                            text: themeBtn.modelData.label
                                            color: themeBtn.selected ? root.accentText : root.fgPrimary
                                            font.pixelSize: 14
                                            font.bold: true
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                if (root.backend) {
                                                    root.backend.setTheme(themeBtn.modelData.id);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Tools & Settings 2x2 Grid (all open directly on DSI-1!)
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 2
                        columnSpacing: 10
                        rowSpacing: 10

                        Repeater {
                            model: [
                                {
                                    target: "theme",
                                    glyph: "tools",
                                    label: "Thorch Tools",
                                    sub: "Accent, Steam, Proton, ABL"
                                },
                                {
                                    target: "fan",
                                    glyph: "perf",
                                    label: "Hardware Settings",
                                    sub: "CPU, GPU, Fan, Stick RGB"
                                },
                                {
                                    target: "keyboard",
                                    glyph: "keyboard",
                                    label: "Keyboard Settings",
                                    sub: "Screen, height & rows"
                                },
                                {
                                    target: "systemsettings",
                                    glyph: "settings",
                                    label: "System Settings",
                                    sub: "KDE Plasma preferences"
                                }
                            ]

                            Rectangle {
                                id: sysCard
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 20
                                color: root.bgCard
                                border.color: sysMouse.pressed ? root.accent : root.borderSubtle
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 12

                                    Rectangle {
                                        width: 46
                                        height: 46
                                        radius: 15
                                        color: root.accentSoft

                                        GlyphIcon {
                                            anchors.centerIn: parent
                                            width: 24
                                            height: 24
                                            name: sysCard.modelData.glyph
                                            iconColor: root.accent
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            Layout.fillWidth: true
                                            text: sysCard.modelData.label
                                            color: root.fgPrimary
                                            font.pixelSize: 15
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: sysCard.modelData.sub
                                            color: root.fgMuted
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                MouseArea {
                                    id: sysMouse
                                    anchors.fill: parent
                                    onClicked: root.openSettingsSheet(sysCard.modelData.target)
                                }
                            }
                        }
                    }

                    // Power Row: Sleep | Reboot | Power Off
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 74
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: root.bgCard
                            border.color: sleepMouse.pressed ? root.accent : root.borderSubtle
                            border.width: 1

                            Row {
                                anchors.centerIn: parent
                                spacing: 10

                                GlyphIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 22
                                    name: "sleep"
                                    iconColor: root.fgPrimary
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Sleep"
                                    color: root.fgPrimary
                                    font.pixelSize: 15
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                id: sleepMouse
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend) {
                                        root.backend.suspendSystem();
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: root.bgCard
                            border.color: rebootMouse.pressed ? root.colAmber : root.borderSubtle
                            border.width: 1

                            Row {
                                anchors.centerIn: parent
                                spacing: 10

                                GlyphIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 22
                                    name: "reboot"
                                    iconColor: root.colAmber
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Reboot"
                                    color: root.fgPrimary
                                    font.pixelSize: 15
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                id: rebootMouse
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend) {
                                        root.backend.rebootSystem();
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.14)
                            border.color: root.colDanger
                            border.width: 1

                            Row {
                                anchors.centerIn: parent
                                spacing: 10

                                GlyphIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 22
                                    name: "power"
                                    iconColor: root.colDanger
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Power Off"
                                    color: root.colDanger
                                    font.pixelSize: 15
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend) {
                                        root.backend.poweroffSystem();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ====================================================================
        // BOTTOM 5-TAB THUMB BAR (Concept 3 style — 54px tall, full width)
        // ====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            color: root.bgCard

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: root.borderSubtle
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                Repeater {
                    model: [
                        {
                            idx: 0,
                            glyph: "deck",
                            label: "Deck"
                        },
                        {
                            idx: 1,
                            glyph: "apps",
                            label: "Apps"
                        },
                        {
                            idx: 2,
                            glyph: "tasks",
                            label: "Windows"
                        },
                        {
                            idx: 3,
                            glyph: "vitals",
                            label: "Vitals"
                        },
                        {
                            idx: 4,
                            glyph: "settings",
                            label: "System"
                        }
                    ]

                    Item {
                        id: tabItem
                        required property var modelData
                        readonly property bool active: root.currentTab === modelData.idx

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            visible: tabItem.active
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 40
                            height: 3
                            radius: 1.5
                            color: root.accent
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 3

                            GlyphIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 21
                                height: 21
                                name: tabItem.modelData.glyph
                                iconColor: tabItem.active ? root.accent : root.fgMuted
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: tabItem.modelData.label
                                color: tabItem.active ? root.accent : root.fgMuted
                                font.pixelSize: 11
                                font.bold: tabItem.active
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.currentTab = tabItem.modelData.idx
                        }
                    }
                }
            }
        }
    }
}
