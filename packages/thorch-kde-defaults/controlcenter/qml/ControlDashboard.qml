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
    property string appFilter: "Pinned"
    property var contextApp: null
    property string powerConfirmAction: ""
    readonly property color bgCanvas: backend ? backend.surfaceCanvas : "#13161B"
    readonly property color bgCard: backend ? backend.surfaceCard : "#1B2028"
    readonly property color bgElevated: backend ? backend.surfaceElevated : "#242B35"
    readonly property color borderSubtle: backend ? backend.borderHairline : "#2E3745"
    readonly property color fgPrimary: backend ? backend.textPrimary : "#F2F5F9"
    readonly property color fgMuted: backend ? backend.textMuted : "#9AA4B2"
    readonly property color accent: backend ? backend.accentColor : "#3B82F6"
    readonly property color accentSoft: backend ? backend.accentSoftColor : Qt.rgba(0.23, 0.51, 0.96, 0.2)
    readonly property color accentText: backend ? backend.accentTextColor : "#FFFFFF"
    readonly property bool isLight: backend ? backend.isLightTheme : false
    readonly property color colGreen: "#10B981"
    readonly property color colAmber: "#F59E0B"
    readonly property color colDanger: "#EF4444"
    readonly property color colCyan: "#0EA5E9"
    readonly property color colMagenta: "#EC4899"

    signal closeRequested
    signal tabSelected(int idx)

    function themeShortLabel(id) {
        if (id === "paper-light")
            return "Light";

        if (id === "oled-black")
            return "OLED";

        return "Dark";
    }

    function perfShortLabel(mode) {
        if (mode === "eco")
            return "Eco";

        if (mode === "performance")
            return "Perf";

        if (mode === "max")
            return "Max";

        return "Bal";
    }

    function fanShortLabel(mode) {
        if (mode === "quiet")
            return "Quiet";

        if (mode === "aggressive")
            return "Max";

        return "Auto";
    }

    function runWindowCommand(cmd) {
        if (root.backend)
            root.backend.windowAction(cmd);

        if (root.isOverlay)
            root.closeRequested();
    }

    function isGameApp(item) {
        return item && item.category === "Games";
    }

    function filteredApps() {
        const list = root.backend ? root.backend.installedApps : [];
        if (root.appFilter === "All")
            return list;

        const out = [];
        for (let i = 0; i < list.length; ++i) {
            const item = list[i];
            if (root.appFilter === "Pinned") {
                if (item.pinned)
                    out.push(item);
            } else if (item.category === root.appFilter) {
                out.push(item);
            }
        }
        if (root.appFilter === "Pinned" && out.length === 0)
            return list.slice(0, 9);

        return out;
    }

    function openSettingsSheet(target) {
        if (root.backend)
            root.backend.openToggleSettings(target);

        if (root.isOverlay)
            root.closeRequested();
    }

    function launchAppEntry(execCmd, onBottom) {
        if (root.backend)
            root.backend.launchAppOnScreen(execCmd, onBottom);

        if (root.isOverlay)
            root.closeRequested();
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
            // TAB 0: DECK (Split Top/Bot Brightness + Volume + Paginated
            // Mobile Quick Toggles + Single-Row Window Controls Dock)
            // ================================================================
            Item {
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Left: Split Top/Bottom Brightness + Full-Height Volume Capsules
                    RowLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 156
                        Layout.fillWidth: false
                        spacing: 8

                        // Column 1: Split Brightness (Top Screen above, Bottom Screen below)
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            VerticalCapsuleSlider {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                compact: true
                                minValue: 1
                                glyphName: "sun"
                                value: root.backend ? root.backend.topBrightnessPercent : 100
                                footerText: "Top"
                                topIconInteractive: false
                                footerInteractive: false
                                hasFooterHold: true
                                onValueEdited: function (nextValue) {
                                    if (root.backend)
                                        root.backend.setTopBrightness(nextValue);
                                }
                                onFooterHeld: root.openSettingsSheet("display")
                            }

                            VerticalCapsuleSlider {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                compact: true
                                minValue: 1
                                glyphName: "sun"
                                value: root.backend ? root.backend.bottomBrightnessPercent : 100
                                footerText: "Bot"
                                topIconInteractive: false
                                footerInteractive: false
                                hasFooterHold: true
                                onValueEdited: function (nextValue) {
                                    if (root.backend)
                                        root.backend.setBottomBrightness(nextValue);
                                }
                                onFooterHeld: root.openSettingsSheet("display")
                            }
                        }

                        // Column 2: Full-Height Volume Capsule
                        VerticalCapsuleSlider {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            compact: false
                            minValue: 0
                            glyphName: (root.backend && root.backend.volumeMuted) ? "mute" : "volume"
                            value: root.backend ? root.backend.volumePercent : 50
                            mutedState: root.backend ? root.backend.volumeMuted : false
                            footerText: (root.backend && root.backend.volumeMuted) ? "Muted" : "Vol"
                            topIconInteractive: true
                            footerInteractive: true
                            hasFooterHold: true
                            onValueEdited: function (nextValue) {
                                if (root.backend)
                                    root.backend.setVolume(nextValue);
                            }
                            onTopIconClicked: {
                                if (root.backend)
                                    root.backend.toggleMute();
                            }
                            onFooterClicked: {
                                if (root.backend)
                                    root.backend.toggleMute();
                            }
                            onFooterHeld: root.openSettingsSheet("audio")
                        }
                    }

                    // Right: Paginated Mobile Quick Toggles + Bottom Single-Row Window Controls
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        // Paginated 3x3 Mobile Quick Toggles (Swipe left/right or tap page dots)
                        SwipeView {
                            id: togglePager

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            currentIndex: 0

                            // Page 1: Daily Essentials (3x3 compact mobile tiles)
                            Item {
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 3
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: (root.backend && root.backend.wifiEnabled) ? "wifi" : "wifi-off"
                                        titleText: "Wi-Fi"
                                        subText: {
                                            if (!root.backend || !root.backend.wifiEnabled)
                                                return "Off";

                                            if (root.backend.wifiConnected)
                                                return root.backend.wifiSsid.length > 0 ? root.backend.wifiSsid : "Connected";

                                            return "Searching";
                                        }
                                        activeState: root.backend ? root.backend.wifiEnabled : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleWifi();
                                        }
                                        onHeld: root.openSettingsSheet("wifi")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "bluetooth"
                                        titleText: "Bluetooth"
                                        subText: (root.backend && root.backend.bluetoothEnabled) ? "On" : "Off"
                                        activeState: root.backend ? root.backend.bluetoothEnabled : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleBluetooth();
                                        }
                                        onHeld: root.openSettingsSheet("bluetooth")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "mouse"
                                        titleText: "Mouse"
                                        subText: (root.backend && root.backend.controllerMouseEnabled) ? "Cursor" : "Gamepad"
                                        activeState: root.backend ? root.backend.controllerMouseEnabled : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleControllerMouse();
                                        }
                                        onHeld: root.openSettingsSheet("mouse")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "keyboard"
                                        titleText: "Keyboard"
                                        subText: "Show / Hide"
                                        activeState: false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleKeyboard();

                                            if (root.isOverlay)
                                                root.closeRequested();
                                        }
                                        onHeld: root.openSettingsSheet("keyboard")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "perf"
                                        titleText: "Perf"
                                        subText: root.perfShortLabel(root.backend ? root.backend.perfProfile : "balanced")
                                        activeState: root.backend ? (root.backend.perfProfile === "performance" || root.backend.perfProfile === "max") : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.cyclePerfProfile();
                                        }
                                        onHeld: root.openSettingsSheet("perf")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "fan"
                                        titleText: "Fan"
                                        subText: root.fanShortLabel(root.backend ? root.backend.fanProfile : "moderate") + " · " + (root.backend ? root.backend.fanPercent : 0) + "%"
                                        activeState: root.backend ? (root.backend.fanProfile === "aggressive") : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.cycleFanProfile();
                                        }
                                        onHeld: root.openSettingsSheet("fan")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "caffeine"
                                        titleText: "Caffeine"
                                        subText: (root.backend && root.backend.caffeineEnabled) ? "Awake" : "Off"
                                        activeState: root.backend ? root.backend.caffeineEnabled : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleCaffeine();
                                        }
                                        onHeld: root.openSettingsSheet("caffeine")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "theme"
                                        titleText: "Theme"
                                        subText: root.themeShortLabel(root.backend ? root.backend.themeId : "slate-dark")
                                        activeState: false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.cycleTheme();
                                        }
                                        onHeld: root.openSettingsSheet("theme")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "rgb"
                                        titleText: "Stick LED"
                                        subText: {
                                            if (!root.backend || root.backend.rgbMode === "off")
                                                return "Off";

                                            return root.backend.rgbMode === "static" ? "Static" : "Battery";
                                        }
                                        activeState: root.backend ? (root.backend.rgbMode !== "off") : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleRgb();
                                        }
                                        onHeld: root.openSettingsSheet("rgb")
                                    }
                                }
                            }

                            // Page 2: Handheld Display, Audio, Privacy & Utility Controls (zero duplicates)
                            Item {
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 3
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "hz"
                                        titleText: "Top Hz"
                                        subText: (root.backend ? root.backend.topRefreshHz : 120) + " Hz"
                                        activeState: root.backend ? (root.backend.topRefreshHz >= 100) : true
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleTopRefreshRate();
                                        }
                                        onHeld: root.openSettingsSheet("display")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "kb-screen"
                                        titleText: "KB Screen"
                                        subText: (root.backend && root.backend.keyboardOnTop) ? "Top" : "Bottom"
                                        activeState: root.backend ? root.backend.keyboardOnTop : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleKeyboardScreen();
                                        }
                                        onHeld: root.openSettingsSheet("keyboard")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: (root.backend && root.backend.micMuted) ? "mic-off" : "mic"
                                        titleText: "Mic"
                                        subText: (root.backend && root.backend.micMuted) ? "Muted" : "Live"
                                        activeState: root.backend ? !root.backend.micMuted : true
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleMicMute();
                                        }
                                        onHeld: root.openSettingsSheet("mic")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "nightlight"
                                        titleText: "Night Light"
                                        subText: (root.backend && root.backend.nightLightEnabled) ? "Warm" : "Off"
                                        activeState: root.backend ? root.backend.nightLightEnabled : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleNightLight();
                                        }
                                        onHeld: root.openSettingsSheet("nightlight")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "airplane"
                                        titleText: "Airplane"
                                        subText: (root.backend && root.backend.airplaneMode) ? "On" : "Off"
                                        activeState: root.backend ? root.backend.airplaneMode : false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.toggleAirplaneMode();
                                        }
                                        onHeld: root.openSettingsSheet("airplane")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "camera"
                                        titleText: "Screenshot"
                                        subText: "Top Screen"
                                        showHoldDots: false
                                        activeState: false
                                        onTapped: {
                                            if (root.isOverlay)
                                                root.closeRequested();

                                            if (root.backend)
                                                root.backend.takeScreenshot();
                                        }
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "tasks"
                                        titleText: "Overview"
                                        subText: "All Apps"
                                        activeState: false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.openOverview();

                                            if (root.isOverlay)
                                                root.closeRequested();
                                        }
                                        onHeld: {
                                            root.currentTab = 2;
                                            root.tabSelected(2);
                                        }
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "tools"
                                        titleText: "Tools"
                                        subText: "Thorch Hub"
                                        activeState: false
                                        onTapped: root.openSettingsSheet("theme")
                                        onHeld: root.openSettingsSheet("systemsettings")
                                    }

                                    QuickToggleTile {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        glyphName: "sleep"
                                        titleText: "Sleep"
                                        subText: "Suspend"
                                        activeState: false
                                        onTapped: {
                                            if (root.backend)
                                                root.backend.suspendSystem();
                                        }
                                        onHeld: {
                                            root.currentTab = 4;
                                            root.tabSelected(4);
                                        }
                                    }
                                }
                            }
                        }

                        // Tappable Pagination Indicator Dots
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            Layout.preferredHeight: 14

                            Row {
                                anchors.centerIn: parent
                                spacing: 8

                                Repeater {
                                    model: togglePager.count

                                    Item {
                                        id: dotWrap

                                        required property int index
                                        readonly property bool current: togglePager.currentIndex === index

                                        width: current ? 24 : 12
                                        height: 14

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: dotWrap.current ? 20 : 6
                                            height: 6
                                            radius: 3
                                            color: dotWrap.current ? root.accent : root.borderSubtle

                                            Behavior on width {
                                                NumberAnimation {
                                                    duration: 140
                                                    easing.type: Easing.OutQuad
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: togglePager.currentIndex = dotWrap.index
                                        }
                                    }
                                }
                            }
                        }

                        // Single-Row Screen & Window Control Dock (underneath toggles, next to Volume)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            Layout.preferredHeight: 64
                            radius: 18
                            color: root.bgCard
                            border.color: root.borderSubtle
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 6

                                Repeater {
                                    model: [
                                        {
                                            "cmd": "swap-screens",
                                            "holdCmd": "move-active-bottom",
                                            "glyph": "swap",
                                            "label": "Swap",
                                            "danger": false
                                        },
                                        {
                                            "cmd": "snap-left",
                                            "holdCmd": "move-active-top",
                                            "glyph": "snap-left",
                                            "label": "Left",
                                            "danger": false
                                        },
                                        {
                                            "cmd": "snap-right",
                                            "holdCmd": "toggle-fullscreen",
                                            "glyph": "snap-right",
                                            "label": "Right",
                                            "danger": false
                                        },
                                        {
                                            "cmd": "toggle-maximize",
                                            "holdCmd": "overview",
                                            "glyph": "maximize",
                                            "label": "Max",
                                            "danger": false
                                        },
                                        {
                                            "cmd": "close-active",
                                            "holdCmd": "windows-tab",
                                            "glyph": "close",
                                            "label": "Close",
                                            "danger": true
                                        }
                                    ]

                                    Rectangle {
                                        id: winDockBtn

                                        required property var modelData

                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 13
                                        color: modelData.danger ? Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.14) : root.bgElevated
                                        border.color: winDockMouse.pressed ? (modelData.danger ? root.colDanger : root.accent) : (modelData.danger ? Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.45) : root.borderSubtle)
                                        border.width: 1
                                        scale: winDockMouse.pressed ? 0.95 : 1

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 3

                                            GlyphIcon {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: 19
                                                height: 19
                                                name: winDockBtn.modelData.glyph
                                                iconColor: winDockBtn.modelData.danger ? root.colDanger : root.fgPrimary
                                            }

                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: winDockBtn.modelData.label
                                                color: winDockBtn.modelData.danger ? root.colDanger : root.fgPrimary
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                        }

                                        MouseArea {
                                            id: winDockMouse

                                            property bool didHold: false

                                            anchors.fill: parent
                                            pressAndHoldInterval: 480
                                            onPressed: didHold = false
                                            onPressAndHold: {
                                                didHold = true;
                                                const hc = winDockBtn.modelData.holdCmd;
                                                if (hc === "overview") {
                                                    if (root.backend)
                                                        root.backend.openOverview();

                                                    if (root.isOverlay)
                                                        root.closeRequested();
                                                } else if (hc === "windows-tab") {
                                                    root.currentTab = 2;
                                                    root.tabSelected(2);
                                                } else {
                                                    root.runWindowCommand(hc);
                                                }
                                            }
                                            onClicked: {
                                                if (!didHold)
                                                    root.runWindowCommand(winDockBtn.modelData.cmd);
                                            }
                                        }

                                        Behavior on scale {
                                            NumberAnimation {
                                                duration: 80
                                                easing.type: Easing.OutQuad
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
            // TAB 1: APPS (Big Bottom-Screen App Launcher — Opens on DSI-1!)
            // ================================================================
            Item {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 34
                        spacing: 6

                        Repeater {
                            model: ["Pinned", "All", "Games", "Web", "System"]

                            Rectangle {
                                id: catPill

                                required property string modelData
                                readonly property bool selected: root.appFilter === modelData

                                Layout.preferredHeight: 34
                                Layout.preferredWidth: Math.max(66, catTxt.implicitWidth + 22)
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
                            text: "Tap: Open · Hold: Menu"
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
                                scale: appCellMouse.pressed ? 0.96 : 1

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

                                    property bool didHold: false

                                    anchors.fill: parent
                                    pressAndHoldInterval: 450
                                    onPressed: didHold = false
                                    onPressAndHold: {
                                        didHold = true;
                                        root.contextApp = appCell.modelData;
                                    }
                                    onClicked: {
                                        if (!didHold)
                                            root.launchAppEntry(appCell.modelData.exec, !root.isGameApp(appCell.modelData));
                                    }
                                }

                                Behavior on scale {
                                    NumberAnimation {
                                        duration: 90
                                        easing.type: Easing.OutQuad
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
                        Layout.fillHeight: false
                        Layout.preferredHeight: 34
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
                                    "cmd": "swap-screens",
                                    "label": "Swap"
                                },
                                {
                                    "cmd": "snap-left",
                                    "label": "Snap L"
                                },
                                {
                                    "cmd": "snap-right",
                                    "label": "Snap R"
                                },
                                {
                                    "cmd": "overview",
                                    "label": "Overview"
                                }
                            ]

                            Rectangle {
                                id: winQuickBtn

                                required property var modelData

                                Layout.preferredHeight: 34
                                Layout.preferredWidth: Math.max(66, winQuickTxt.implicitWidth + 20)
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
                                        if (!root.backend)
                                            return;

                                        if (winQuickBtn.modelData.cmd === "overview") {
                                            root.backend.openOverview();
                                            if (root.isOverlay)
                                                root.closeRequested();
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

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend)
                                        root.backend.focusWindow(winRow.modelData.id);

                                    if (root.isOverlay)
                                        root.closeRequested();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 10
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 46
                                    Layout.preferredHeight: 26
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
                                        text: (winRow.modelData.app || "") + (winRow.modelData.minimized ? " · Minimized" : (winRow.modelData.active ? " · Active" : ""))
                                        color: root.fgMuted
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                // Move Top/Bot button
                                Rectangle {
                                    Layout.preferredWidth: 52
                                    Layout.preferredHeight: 44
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
                                            if (root.backend)
                                                root.backend.moveWindow(winRow.modelData.id);
                                        }
                                    }
                                }

                                // Prominent Red Close Button
                                Rectangle {
                                    Layout.preferredWidth: 52
                                    Layout.preferredHeight: 44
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
                                            if (root.backend)
                                                root.backend.closeWindow(winRow.modelData.id);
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
                        Layout.fillHeight: false
                        Layout.preferredHeight: 192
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
                                progress: root.backend ? Math.max(0.08, Math.min(1, root.backend.cpuFreqGhz / 3.3)) : 0.1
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
                                progress: root.backend && root.backend.gpuMaxMhz > 0 ? Math.max(0.08, Math.min(1, root.backend.gpuFreqMhz / root.backend.gpuMaxMhz)) : 0.1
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
                                progress: root.backend ? Math.max(0.06, Math.min(1, Math.abs(root.backend.powerWatts) / 14)) : 0.08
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
                                progress: root.backend && root.backend.ramTotalGb > 0 ? Math.max(0.06, Math.min(1, root.backend.ramUsedGb / root.backend.ramTotalGb)) : 0.08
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
                        Layout.fillHeight: false
                        Layout.preferredHeight: 130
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
                                        "id": "quiet",
                                        "label": "Fan: Quiet"
                                    },
                                    {
                                        "id": "moderate",
                                        "label": "Fan: Auto"
                                    },
                                    {
                                        "id": "aggressive",
                                        "label": "Fan: Max"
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
                                            if (root.backend)
                                                root.backend.setFanProfile(fanSelBtn.modelData.id);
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
                        Layout.fillHeight: false
                        Layout.preferredHeight: 104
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
                                            "id": "slate-dark",
                                            "label": "Slate Dark"
                                        },
                                        {
                                            "id": "paper-light",
                                            "label": "Paper Light"
                                        },
                                        {
                                            "id": "oled-black",
                                            "label": "OLED Black"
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
                                                if (root.backend)
                                                    root.backend.setTheme(themeBtn.modelData.id);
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
                                    "target": "theme",
                                    "glyph": "tools",
                                    "label": "Thorch Tools",
                                    "sub": "Accent, Steam, Proton, ABL"
                                },
                                {
                                    "target": "fan",
                                    "glyph": "perf",
                                    "label": "Hardware Settings",
                                    "sub": "CPU, GPU, Fan, Stick RGB"
                                },
                                {
                                    "target": "keyboard",
                                    "glyph": "keyboard",
                                    "label": "Keyboard Settings",
                                    "sub": "Screen, height & rows"
                                },
                                {
                                    "target": "systemsettings",
                                    "glyph": "settings",
                                    "label": "System Settings",
                                    "sub": "KDE Plasma preferences"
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
                                        Layout.preferredWidth: 46
                                        Layout.preferredHeight: 46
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
                        Layout.fillHeight: false
                        Layout.preferredHeight: 68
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
                                    if (root.backend)
                                        root.backend.suspendSystem();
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
                                onClicked: root.powerConfirmAction = "reboot"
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
                                onClicked: root.powerConfirmAction = "poweroff"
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
                            "idx": 0,
                            "glyph": "deck",
                            "label": "Deck"
                        },
                        {
                            "idx": 1,
                            "glyph": "apps",
                            "label": "Apps"
                        },
                        {
                            "idx": 2,
                            "glyph": "tasks",
                            "label": "Windows"
                        },
                        {
                            "idx": 3,
                            "glyph": "vitals",
                            "label": "Vitals"
                        },
                        {
                            "idx": 4,
                            "glyph": "settings",
                            "label": "System"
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
                            onClicked: {
                                root.currentTab = tabItem.modelData.idx;
                                root.tabSelected(tabItem.modelData.idx);
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // APP LONG-PRESS CONTEXT MENU (Pin / Unpin, Open on Bottom, Open on Top)
    // ========================================================================
    Item {
        id: appContextOverlay

        anchors.fill: parent
        visible: root.contextApp !== null
        z: 50

        Rectangle {
            anchors.fill: parent
            color: root.isLight ? Qt.rgba(0.08, 0.1, 0.14, 0.42) : Qt.rgba(0, 0, 0, 0.68)

            MouseArea {
                anchors.fill: parent
                onClicked: root.contextApp = null
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 340)
            implicitHeight: ctxCol.implicitHeight + 28
            radius: 24
            color: root.bgCard
            border.color: root.borderSubtle
            border.width: 1

            ColumnLayout {
                id: ctxCol

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 40
                    spacing: 12

                    Item {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40

                        Image {
                            id: ctxIconImg

                            anchors.fill: parent
                            visible: status === Image.Ready
                            source: root.contextApp && root.contextApp.iconUrl ? root.contextApp.iconUrl : ""
                            sourceSize.width: 80
                            sourceSize.height: 80
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: ctxIconImg.status !== Image.Ready
                            radius: 12
                            color: root.accentSoft
                            border.color: root.accent
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: root.contextApp && root.contextApp.name ? root.contextApp.name.substring(0, 1).toUpperCase() : "A"
                                color: root.accent
                                font.pixelSize: 18
                                font.bold: true
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.contextApp && root.contextApp.name ? root.contextApp.name : ""
                        color: root.fgPrimary
                        font.pixelSize: 16
                        font.bold: true
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    readonly property bool isPrimaryChoice: !root.isGameApp(root.contextApp)

                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 48
                    radius: 15
                    color: isPrimaryChoice ? root.accent : root.bgElevated
                    border.color: isPrimaryChoice ? root.accent : (openBotMouse.pressed ? root.accent : root.borderSubtle)
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Open on Bottom Screen"
                        color: parent.isPrimaryChoice ? root.accentText : root.fgPrimary
                        font.pixelSize: 14
                        font.bold: true
                    }

                    MouseArea {
                        id: openBotMouse

                        anchors.fill: parent
                        onClicked: {
                            const app = root.contextApp;
                            root.contextApp = null;
                            if (app)
                                root.launchAppEntry(app.exec, true);
                        }
                    }
                }

                Rectangle {
                    readonly property bool isPrimaryChoice: root.isGameApp(root.contextApp)

                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 48
                    radius: 15
                    color: isPrimaryChoice ? root.accent : root.bgElevated
                    border.color: isPrimaryChoice ? root.accent : (openTopMouse.pressed ? root.accent : root.borderSubtle)
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Open on Top Screen"
                        color: parent.isPrimaryChoice ? root.accentText : root.fgPrimary
                        font.pixelSize: 14
                        font.bold: true
                    }

                    MouseArea {
                        id: openTopMouse

                        anchors.fill: parent
                        onClicked: {
                            const app = root.contextApp;
                            root.contextApp = null;
                            if (app)
                                root.launchAppEntry(app.exec, false);
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 48
                    radius: 15
                    color: root.bgElevated
                    border.color: pinAppMouse.pressed ? root.accent : root.borderSubtle
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: (root.contextApp && root.contextApp.pinned) ? "Unpin from Favorites" : "Pin to Favorites"
                        color: root.fgPrimary
                        font.pixelSize: 14
                        font.bold: true
                    }

                    MouseArea {
                        id: pinAppMouse

                        anchors.fill: parent
                        onClicked: {
                            const app = root.contextApp;
                            root.contextApp = null;
                            if (app && root.backend)
                                root.backend.togglePinApp(app.id);
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 42
                    radius: 14
                    color: "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: root.fgMuted
                        font.pixelSize: 13
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.contextApp = null
                    }
                }
            }
        }
    }

    // ========================================================================
    // POWER CONFIRMATION DIALOG (Guards accidental Reboot / Power Off taps)
    // ========================================================================
    Item {
        id: powerConfirmOverlay

        anchors.fill: parent
        visible: root.powerConfirmAction.length > 0
        z: 60

        Rectangle {
            anchors.fill: parent
            color: root.isLight ? Qt.rgba(0.08, 0.1, 0.14, 0.44) : Qt.rgba(0, 0, 0, 0.72)

            MouseArea {
                anchors.fill: parent
                onClicked: root.powerConfirmAction = ""
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 72, 330)
            implicitHeight: pwrCol.implicitHeight + 32
            radius: 24
            color: root.bgCard
            border.color: root.borderSubtle
            border.width: 1

            ColumnLayout {
                id: pwrCol

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 36
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 36
                        Layout.preferredHeight: 36
                        radius: 12
                        color: root.powerConfirmAction === "poweroff" ? Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.18) : Qt.rgba(root.colAmber.r, root.colAmber.g, root.colAmber.b, 0.18)

                        GlyphIcon {
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            name: root.powerConfirmAction === "poweroff" ? "power" : "reboot"
                            iconColor: root.powerConfirmAction === "poweroff" ? root.colDanger : root.colAmber
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.powerConfirmAction === "poweroff" ? "Power Off Thor?" : "Reboot Thor?"
                        color: root.fgPrimary
                        font.pixelSize: 16
                        font.bold: true
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: root.powerConfirmAction === "poweroff" ? "Any unsaved game progress or open documents will be closed." : "Your AYN Thor will restart cleanly."
                    color: root.fgMuted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 46
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 14
                        color: root.bgElevated
                        border.color: root.borderSubtle
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "Cancel"
                            color: root.fgPrimary
                            font.pixelSize: 14
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.powerConfirmAction = ""
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 14
                        color: root.powerConfirmAction === "poweroff" ? root.colDanger : root.colAmber

                        Text {
                            anchors.centerIn: parent
                            text: root.powerConfirmAction === "poweroff" ? "Power Off" : "Reboot"
                            color: root.powerConfirmAction === "poweroff" ? "#FFFFFF" : "#0F141C"
                            font.pixelSize: 14
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                const action = root.powerConfirmAction;
                                root.powerConfirmAction = "";
                                if (root.backend) {
                                    if (action === "poweroff")
                                        root.backend.poweroffSystem();
                                    else if (action === "reboot")
                                        root.backend.rebootSystem();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Reusable iOS-style vertical capsule slider (supports full-height and compact half-height split)
    component VerticalCapsuleSlider: Item {
        id: vslider

        property int value: 50
        property int minValue: 0
        property string glyphName: "sun"
        property string footerText: ""
        property bool topIconInteractive: false
        property bool footerInteractive: false
        property bool hasFooterHold: true
        property bool mutedState: false
        property bool compact: false
        readonly property real fraction: Math.max(0, Math.min(1, value / 100))
        readonly property real fillHeightPx: Math.round(height * fraction)
        readonly property real topZoneCenterFromBottom: height - (compact ? 21 : 32)
        readonly property bool highFill: fillHeightPx >= topZoneCenterFromBottom
        readonly property bool lowFill: fillHeightPx >= (compact ? 42 : 56)

        signal valueEdited(int nextValue)
        signal topIconClicked
        signal footerClicked
        signal footerHeld

        Rectangle {
            id: capsuleTrack

            anchors.fill: parent
            radius: vslider.compact ? 22 : 26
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
                radius: vslider.compact ? 20 : 24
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

                function updateFromY(mouseY) {
                    const pad = vslider.compact ? 10 : 16;
                    const usable = Math.max(1, height - pad * 2);
                    const norm = 1 - Math.max(0, Math.min(1, (mouseY - pad) / usable));
                    const next = Math.max(vslider.minValue, Math.min(100, Math.round(norm * 100)));
                    if (next !== vslider.value)
                        vslider.valueEdited(next);
                }

                anchors.fill: parent
                preventStealing: true
                onPressed: function (mouse) {
                    updateFromY(mouse.y);
                }
                onPositionChanged: function (mouse) {
                    if (pressed)
                        updateFromY(mouse.y);
                }
            }

            // Top icon tap zone (only intercepts touch when topIconInteractive is true)
            Item {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: vslider.compact ? 42 : 64

                GlyphIcon {
                    anchors.centerIn: parent
                    width: vslider.compact ? 20 : 26
                    height: vslider.compact ? 20 : 26
                    name: vslider.glyphName
                    iconColor: (vslider.highFill && !vslider.mutedState) ? root.accentText : (root.isLight ? root.accent : root.fgPrimary)
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: vslider.topIconInteractive
                    onClicked: vslider.topIconClicked()
                }
            }

            // Bottom percentage + pill label (Top/Bot or Vol/Muted)
            Column {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: vslider.compact ? 9 : 14
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: vslider.compact ? 4 : 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: vslider.value + "%"
                    color: (vslider.lowFill && !vslider.mutedState) ? root.accentText : root.fgPrimary
                    font.pixelSize: vslider.compact ? 15 : 18
                    font.bold: true
                }

                Rectangle {
                    visible: vslider.footerText.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(vslider.compact ? 46 : 56, footerLabel.implicitWidth + 14)
                    height: vslider.compact ? 22 : 26
                    radius: vslider.compact ? 11 : 13
                    color: (vslider.lowFill && !vslider.mutedState) ? Qt.rgba(0, 0, 0, 0.24) : root.bgElevated
                    border.color: (vslider.lowFill && !vslider.mutedState) ? Qt.rgba(1, 1, 1, 0.28) : root.borderSubtle
                    border.width: 1

                    Text {
                        id: footerLabel

                        anchors.centerIn: parent
                        text: vslider.footerText
                        color: (vslider.lowFill && !vslider.mutedState) ? root.accentText : root.fgPrimary
                        font.pixelSize: vslider.compact ? 11 : 12
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: vslider.footerInteractive || vslider.hasFooterHold
                        pressAndHoldInterval: 500
                        onClicked: {
                            if (vslider.footerInteractive)
                                vslider.footerClicked();
                        }
                        onPressAndHold: vslider.footerHeld()
                    }
                }
            }
        }
    }

    // Compact mobile-phone-style quick toggle squircle (half the height of old giant pills)
    component QuickToggleTile: Rectangle {
        id: tile

        property string glyphName: "wifi"
        property string titleText: ""
        property string subText: ""
        property bool activeState: false
        property bool showHoldDots: true

        signal tapped
        signal held

        radius: 18
        color: activeState ? root.accent : root.bgCard
        border.color: activeState ? root.accent : (tileMouse.pressed ? root.accent : root.borderSubtle)
        border.width: tileMouse.pressed ? 2 : 1
        scale: tileMouse.pressed ? 0.96 : 1

        // Subtle "···" hold-for-settings indicator in top-right
        Row {
            visible: tile.showHoldDots
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 8
            anchors.rightMargin: 9
            spacing: 2.5
            opacity: tile.activeState ? 0.72 : 0.45

            Repeater {
                model: 3

                Rectangle {
                    width: 3
                    height: 3
                    radius: 1.5
                    color: tile.activeState ? root.accentText : root.fgMuted
                }
            }
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 12
            spacing: 3

            GlyphIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 22
                height: 22
                name: tile.glyphName
                iconColor: tile.activeState ? root.accentText : root.fgPrimary
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tile.titleText
                color: tile.activeState ? root.accentText : root.fgPrimary
                font.pixelSize: 13
                font.bold: true
                elide: Text.ElideRight
            }

            Text {
                visible: tile.subText.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tile.subText
                color: tile.activeState ? Qt.rgba(root.accentText.r, root.accentText.g, root.accentText.b, 0.86) : root.fgMuted
                font.pixelSize: 10
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: tileMouse

            property bool didHold: false

            anchors.fill: parent
            pressAndHoldInterval: 480
            onPressed: didHold = false
            onPressAndHold: {
                didHold = true;
                tile.held();
            }
            onClicked: {
                if (!didHold)
                    tile.tapped();
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: 90
                easing.type: Easing.OutQuad
            }
        }
    }
}
