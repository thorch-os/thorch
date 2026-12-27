// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property var backend
    property string activeSection: "appearance"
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

    readonly property string rgbMode: backend ? backend.rgbMode : "off"
    readonly property bool rgbRainbow: rgbMode === "effect" && backend.rgbEffect === "rainbow"
    readonly property bool rgbTwoColors: rgbMode === "gradient" || (rgbMode === "effect" && (backend.rgbEffect === "wave" || backend.rgbEffect === "spiral"))
    property bool rgbEditSecond: false
    readonly property string rgbEditHex: backend ? (rgbTwoColors && rgbEditSecond ? backend.rgbGradientHex : backend.rgbStaticHex) : "#0080FF"
    property real rgbHue: 0
    property real rgbSaturation: 1

    signal openExternalSettings(string target)
    signal powerActionRequested(string action)

    function nearestPreset(val, presets) {
        let best = presets[0];
        let bestDist = Math.abs(val - best);
        for (let i = 1; i < presets.length; ++i) {
            const d = Math.abs(val - presets[i]);
            if (d < bestDist) {
                bestDist = d;
                best = presets[i];
            }
        }
        return best;
    }

    function applyRgb(changes) {
        if (backend)
            backend.setRgbState(changes.mode ?? backend.rgbMode, changes.brightness ?? backend.rgbBrightness, changes.color ?? backend.rgbStaticHex, changes.color2 ?? backend.rgbGradientHex, changes.effect ?? backend.rgbEffect, changes.speed ?? backend.rgbEffectSpeed);
    }

    // Colors stay in the current two-color or effect mode; battery and off switch to static.
    function applyRgbColor(hex) {
        if (!backend)
            return;

        const changes = {
            "brightness": Math.max(64, backend.rgbBrightness)
        };
        if (rgbMode !== "gradient" && rgbMode !== "effect")
            changes.mode = "static";

        changes[rgbTwoColors && rgbEditSecond ? "color2" : "color"] = hex;
        applyRgb(changes);
    }

    function applyRgbSliders() {
        applyRgbColor(Qt.hsva(rgbHue, rgbSaturation, 1, 1).toString().toUpperCase());
    }

    function syncRgbSliders() {
        const c = Qt.color(rgbEditHex);
        // Greys have no hue, so keep the last one.
        if (c.hsvHue >= 0)
            rgbHue = c.hsvHue;

        rgbSaturation = c.hsvSaturation;
    }

    onRgbEditHexChanged: syncRgbSliders()
    Component.onCompleted: syncRgbSliders()
    onActiveSectionChanged: rightScroll.contentY = 0

    RowLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 10

        // ====================================================================
        // LEFT NAVIGATION RAIL (7 Built-In Thorch Settings Categories)
        // ====================================================================
        Rectangle {
            Layout.preferredWidth: 152
            Layout.fillHeight: true
            radius: 20
            color: root.bgCard
            border.color: root.borderSubtle
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 4

                Repeater {
                    model: [
                        {
                            "id": "appearance",
                            "glyph": "theme",
                            "label": "Appearance"
                        },
                        {
                            "id": "performance",
                            "glyph": "perf",
                            "label": "Performance"
                        },
                        {
                            "id": "cooling",
                            "glyph": "fan",
                            "label": "Cooling & LED"
                        },
                        {
                            "id": "haptics",
                            "glyph": "haptics",
                            "label": "Haptics"
                        },
                        {
                            "id": "keyboard",
                            "glyph": "keyboard",
                            "label": "Keyboard"
                        },
                        {
                            "id": "trackpad",
                            "glyph": "trackpad",
                            "label": "Trackpad"
                        },
                        {
                            "id": "power",
                            "glyph": "power",
                            "label": "Power & More"
                        }
                    ]

                    Rectangle {
                        id: navBtn

                        required property var modelData
                        readonly property bool selected: root.activeSection === modelData.id

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 13
                        color: selected ? root.accentSoft : "transparent"
                        border.color: selected ? root.accent : "transparent"
                        border.width: selected ? 1 : 0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 9

                            GlyphIcon {
                                Layout.preferredWidth: 17
                                Layout.preferredHeight: 17
                                name: navBtn.modelData.glyph
                                iconColor: navBtn.selected ? root.accent : root.fgMuted
                            }

                            Text {
                                Layout.fillWidth: true
                                text: navBtn.modelData.label
                                color: navBtn.selected ? (root.isLight ? root.accent : root.fgPrimary) : root.fgMuted
                                font.pixelSize: 12
                                font.bold: navBtn.selected
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (root.backend)
                                    root.backend.hapticClick();

                                root.activeSection = navBtn.modelData.id;
                            }
                        }
                    }
                }
            }
        }

        // ====================================================================
        // RIGHT SCROLLABLE SETTINGS PANE
        // ====================================================================
        Flickable {
            id: rightScroll

            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: paneStack.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: paneStack

                width: rightScroll.width
                spacing: 8

                // ------------------------------------------------------------
                // SECTION 1: APPEARANCE & DISPLAY
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "appearance"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Theme"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "slate-dark",
                                        "label": "Slate Dark"
                                    },
                                    {
                                        "id": "oled-black",
                                        "label": "OLED Black"
                                    },
                                    {
                                        "id": "paper-light",
                                        "label": "Paper Light"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.themeId === modelData.id : false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setTheme(modelData.id);
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Accent Color & Wallpaper"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: 6
                            rowSpacing: 6

                            Repeater {
                                model: [
                                    {
                                        "name": "Aurora",
                                        "hex": "#12B59A"
                                    },
                                    {
                                        "name": "Cobalt",
                                        "hex": "#4C82FB"
                                    },
                                    {
                                        "name": "Iris",
                                        "hex": "#8B6CF6"
                                    },
                                    {
                                        "name": "Crimson",
                                        "hex": "#E54D6E"
                                    },
                                    {
                                        "name": "Ember",
                                        "hex": "#E07838"
                                    },
                                    {
                                        "name": "Frost",
                                        "hex": "#7E90A8"
                                    }
                                ]

                                Rectangle {
                                    id: swatchBtn

                                    required property var modelData
                                    readonly property bool selected: root.backend ? root.backend.accentHex === modelData.hex : false

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 36
                                    radius: 12
                                    color: selected ? root.accentSoft : root.bgElevated
                                    border.color: selected ? root.accent : root.borderSubtle
                                    border.width: selected ? 1.5 : 1

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 7

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 13
                                            height: 13
                                            radius: 6.5
                                            color: swatchBtn.modelData.hex
                                            border.color: Qt.rgba(1, 1, 1, 0.35)
                                            border.width: 1
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: swatchBtn.modelData.name
                                            color: root.fgPrimary
                                            font.pixelSize: 12
                                            font.bold: swatchBtn.selected
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.hapticClick();
                                                root.backend.setAccentColor(swatchBtn.modelData.hex);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Displays"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Top Refresh: " + (root.backend ? root.backend.topRefreshHz : 120) + " Hz"
                                selected: root.backend ? root.backend.topRefreshHz >= 100 : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleTopRefreshRate();
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Night Light: " + ((root.backend && root.backend.nightLightEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.nightLightEnabled : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleNightLight();
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Keep Awake: " + ((root.backend && root.backend.caffeineEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.caffeineEnabled : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleCaffeine();
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Display Arrangement…"
                                selected: false
                                onTapped: root.openExternalSettings("display")
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 2: PERFORMANCE & CPU/GPU
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "performance"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Performance Profile"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "eco",
                                        "label": "Eco"
                                    },
                                    {
                                        "id": "balanced",
                                        "label": "Balanced"
                                    },
                                    {
                                        "id": "performance",
                                        "label": "Perf"
                                    },
                                    {
                                        "id": "max",
                                        "label": "Max"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.perfProfile === modelData.id : false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setPerfProfile(modelData.id);
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            color: root.fgMuted
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            text: {
                                const p = root.backend ? root.backend.perfProfile : "balanced";
                                if (p === "eco")
                                    return "Battery saver: large CPU cap, 550 MHz GPU cap, quiet fan.";

                                if (p === "performance")
                                    return "Full stock clocks with 3.19 GHz Prime boost and 680 MHz GPU.";

                                if (p === "max")
                                    return "Performance governors with locked 680 MHz GPU floor.";

                                return "Daily balanced clocks, 680 MHz GPU, moderate fan curve.";
                            }
                        }
                    }

                    SettingsGroup {
                        title: "CPU Clock Cap (Underclock)"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "none",
                                        "label": "Full"
                                    },
                                    {
                                        "id": "small",
                                        "label": "Small"
                                    },
                                    {
                                        "id": "medium",
                                        "label": "Medium"
                                    },
                                    {
                                        "id": "large",
                                        "label": "Large"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.cpuUnderclock === modelData.id : false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setCpuUnderclock(modelData.id);
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Boost & Scheduler"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "CPU Boost: " + ((root.backend && root.backend.cpuBoostEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.cpuBoostEnabled : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setCpuBoost(!root.backend.cpuBoostEnabled);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "scx_lavd: " + ((root.backend && root.backend.lavdEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.lavdEnabled : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleLavd();
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 3: COOLING & THUMBSTICK RGB
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "cooling"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Fan Curve"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "quiet",
                                        "label": "Quiet"
                                    },
                                    {
                                        "id": "moderate",
                                        "label": "Auto"
                                    },
                                    {
                                        "id": "aggressive",
                                        "label": "Max"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? (root.backend.fanProfile === modelData.id || (modelData.id === "moderate" && root.backend.fanProfile === "auto")) : false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setFanProfile(modelData.id);
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "Sensor:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Hottest Core"
                                selected: root.backend ? root.backend.fanSensorMode !== "average" : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setFanSensorMode("max");
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Average"
                                selected: root.backend ? root.backend.fanSensorMode === "average" : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setFanSensorMode("average");
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Thumbstick RGB LEDs"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "battery",
                                        "label": "Battery"
                                    },
                                    {
                                        "id": "static",
                                        "label": "Static"
                                    },
                                    {
                                        "id": "gradient",
                                        "label": "Gradient"
                                    },
                                    {
                                        "id": "effect",
                                        "label": "Effect"
                                    },
                                    {
                                        "id": "off",
                                        "label": "Off"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.rgbMode === modelData.id : false
                                    onTapped: root.applyRgb({
                                        "mode": modelData.id
                                    })
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "Level:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Repeater {
                                model: [
                                    {
                                        "label": "25%",
                                        "val": 64
                                    },
                                    {
                                        "label": "50%",
                                        "val": 128
                                    },
                                    {
                                        "label": "75%",
                                        "val": 192
                                    },
                                    {
                                        "label": "100%",
                                        "val": 255
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? (root.nearestPreset(root.backend.rgbBrightness, [64, 128, 192, 255]) === modelData.val) : false
                                    onTapped: root.applyRgb({
                                        "mode": root.rgbMode === "off" ? "static" : root.rgbMode,
                                        "brightness": modelData.val
                                    })
                                }
                            }
                        }

                        RowLayout {
                            visible: root.rgbMode === "effect"
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "breathing",
                                        "label": "Breathing"
                                    },
                                    {
                                        "id": "rainbow",
                                        "label": "Rainbow"
                                    },
                                    {
                                        "id": "wave",
                                        "label": "Wave"
                                    },
                                    {
                                        "id": "spiral",
                                        "label": "Spiral"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.rgbEffect === modelData.id : false
                                    onTapped: root.applyRgb({
                                        "effect": modelData.id
                                    })
                                }
                            }
                        }

                        RowLayout {
                            visible: root.rgbMode === "effect"
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "Speed:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Repeater {
                                model: [
                                    {
                                        "label": "Slow",
                                        "val": 2
                                    },
                                    {
                                        "label": "Medium",
                                        "val": 5
                                    },
                                    {
                                        "label": "Fast",
                                        "val": 8
                                    },
                                    {
                                        "label": "Max",
                                        "val": 10
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? (root.nearestPreset(root.backend.rgbEffectSpeed, [2, 5, 8, 10]) === modelData.val) : false
                                    onTapped: root.applyRgb({
                                        "speed": modelData.val
                                    })
                                }
                            }
                        }

                        RowLayout {
                            visible: root.rgbTwoColors
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "First Color"
                                selected: !root.rgbEditSecond
                                onTapped: root.rgbEditSecond = false
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Second Color"
                                selected: root.rgbEditSecond
                                onTapped: root.rgbEditSecond = true
                            }
                        }

                        RowLayout {
                            visible: !root.rgbRainbow
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: ["#0080FF", "#12B59A", "#8B6CF6", "#E54D6E", "#F59E0B", "#FFFFFF"]

                                Rectangle {
                                    id: rgbDot

                                    required property string modelData
                                    readonly property bool selected: root.rgbMode !== "off" && root.rgbMode !== "battery" && root.rgbEditHex === modelData

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 30
                                    radius: 10
                                    color: selected ? root.accentSoft : root.bgElevated
                                    border.color: selected ? root.accent : root.borderSubtle
                                    border.width: selected ? 1.5 : 1

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 16
                                        height: 16
                                        radius: 8
                                        color: rgbDot.modelData
                                        border.color: Qt.rgba(0, 0, 0, 0.25)
                                        border.width: 1
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.backend) {
                                                root.backend.hapticClick();
                                                root.applyRgbColor(rgbDot.modelData);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColorStrip {
                            visible: !root.rgbRainbow
                            label: "Hue"
                            value: root.rgbHue
                            stops: ["#FF0000", "#FFFF00", "#00FF00", "#00FFFF", "#0000FF", "#FF00FF", "#FF0000"]
                            handleColor: Qt.hsva(root.rgbHue, 1, 1, 1)
                            // A hue of 1 is red again and would jump the handle back to the left.
                            onMoved: position => root.rgbHue = Math.min(position, 0.998)
                            onReleased: root.applyRgbSliders()
                        }

                        ColorStrip {
                            visible: !root.rgbRainbow
                            label: "Saturation"
                            value: root.rgbSaturation
                            stops: ["#FFFFFF", Qt.hsva(root.rgbHue, 1, 1, 1)]
                            handleColor: Qt.hsva(root.rgbHue, root.rgbSaturation, 1, 1)
                            onMoved: position => root.rgbSaturation = position
                            onReleased: root.applyRgbSliders()
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 4: HAPTICS (CLICKS & KEYBOARD TAPS)
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "haptics"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Click Feedback (UI, Mouse & Trackpad)"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Click Haptics: " + ((root.backend && root.backend.clickHapticsEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.clickHapticsEnabled : true
                                emitHaptic: false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleClickHaptics();
                                }
                            }

                            SegPill {
                                Layout.preferredWidth: 88
                                text: "Test"
                                selected: false
                                emitHaptic: false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.hapticClick();
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            enabled: !root.backend || root.backend.clickHapticsEnabled
                            opacity: (root.backend && !root.backend.clickHapticsEnabled) ? 0.45 : 1

                            Repeater {
                                model: [
                                    {
                                        "id": "light",
                                        "label": "Light"
                                    },
                                    {
                                        "id": "medium",
                                        "label": "Medium"
                                    },
                                    {
                                        "id": "strong",
                                        "label": "Strong"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.clickHapticsStrength === modelData.id : (modelData.id === "medium")
                                    emitHaptic: false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setClickHapticsStrength(modelData.id);
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Keyboard Tap Feedback (OSK & Bottom Keyboard)"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Key Taps: " + ((root.backend && root.backend.keyboardHapticsEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.keyboardHapticsEnabled : true
                                emitHaptic: false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleKeyboardHaptics();
                                }
                            }

                            SegPill {
                                Layout.preferredWidth: 88
                                text: "Test"
                                selected: false
                                emitHaptic: false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.hapticKeyTap(false);
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            enabled: !root.backend || root.backend.keyboardHapticsEnabled
                            opacity: (root.backend && !root.backend.keyboardHapticsEnabled) ? 0.45 : 1

                            Repeater {
                                model: [
                                    {
                                        "id": "light",
                                        "label": "Light"
                                    },
                                    {
                                        "id": "medium",
                                        "label": "Medium"
                                    },
                                    {
                                        "id": "strong",
                                        "label": "Strong"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.keyboardHapticsStrength === modelData.id : (modelData.id === "medium")
                                    emitHaptic: false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setKeyboardHapticsStrength(modelData.id);
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            enabled: !root.backend || root.backend.keyboardHapticsEnabled
                            opacity: (root.backend && !root.backend.keyboardHapticsEnabled) ? 0.45 : 1

                            Text {
                                text: "Pulse:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Repeater {
                                model: [8, 12, 18, 25]

                                SegPill {
                                    required property int modelData

                                    Layout.fillWidth: true
                                    text: modelData + " ms"
                                    selected: root.backend ? (root.nearestPreset(root.backend.keyboardHapticsMs, [8, 12, 18, 25]) === modelData) : (modelData === 12)
                                    emitHaptic: false
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setKeyboardHapticsMs(modelData);
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 5: ON-SCREEN & BOTTOM KEYBOARD SETTINGS
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "keyboard"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "On-Screen Keyboard Screen"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            Repeater {
                                model: [
                                    {
                                        "id": "DSI-1",
                                        "label": "Bottom (DSI-1)"
                                    },
                                    {
                                        "id": "DSI-2",
                                        "label": "Top (DSI-2)"
                                    },
                                    {
                                        "id": "auto",
                                        "label": "Follow Active"
                                    },
                                    {
                                        "id": "opposite",
                                        "label": "Opposite Active"
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? root.backend.oskPanelOutput === modelData.id : (modelData.id === "DSI-1")
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setOskPanelOutput(modelData.id);
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "On-Screen Keyboard Size & Layout"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "Height:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Repeater {
                                model: [50, 65, 80, 100]

                                SegPill {
                                    required property int modelData

                                    Layout.fillWidth: true
                                    text: modelData + "%"
                                    selected: root.backend ? root.backend.oskPanelHeightPercent === modelData : (modelData === 65)
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setOskPanelHeightPercent(modelData);
                                    }
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Width: " + ((root.backend && !root.backend.oskFillWidth) ? "Compact" : "Full")
                                selected: root.backend ? root.backend.oskFillWidth : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setOskFillWidth(!root.backend.oskFillWidth);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Auto-Caps: " + ((root.backend && root.backend.oskAutoCap) ? "On" : "Off")
                                selected: root.backend ? root.backend.oskAutoCap : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setOskAutoCap(!root.backend.oskAutoCap);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "OSK Numbers: " + ((root.backend && root.backend.oskShowNumberRow) ? "On" : "Off")
                                selected: root.backend ? root.backend.oskShowNumberRow : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setOskShowNumberRow(!root.backend.oskShowNumberRow);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "OSK F-Row: " + ((root.backend && root.backend.oskShowFunctionRow) ? "On" : "Off")
                                selected: root.backend ? root.backend.oskShowFunctionRow : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setOskShowFunctionRow(!root.backend.oskShowFunctionRow);
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Bottom-Shell Keyboard Tab"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Number Row: " + ((root.backend && root.backend.laptopShowNumberRow) ? "On" : "Off")
                                selected: root.backend ? root.backend.laptopShowNumberRow : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopShowNumberRow(!root.backend.laptopShowNumberRow);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Function Row: " + ((root.backend && root.backend.laptopShowFunctionRow) ? "On" : "Off")
                                selected: root.backend ? root.backend.laptopShowFunctionRow : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopShowFunctionRow(!root.backend.laptopShowFunctionRow);
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 6: TRACKPAD & INPUT
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "trackpad"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Trackpad Pointer Speed"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    {
                                        "label": "0.8×",
                                        "val": 0.85
                                    },
                                    {
                                        "label": "1.2×",
                                        "val": 1.25
                                    },
                                    {
                                        "label": "1.7×",
                                        "val": 1.7
                                    },
                                    {
                                        "label": "2.2×",
                                        "val": 2.2
                                    }
                                ]

                                SegPill {
                                    required property var modelData

                                    Layout.fillWidth: true
                                    text: modelData.label
                                    selected: root.backend ? Math.abs(root.backend.laptopTrackpadSpeed - modelData.val) < 0.18 : (modelData.val === 1.25)
                                    onTapped: {
                                        if (root.backend)
                                            root.backend.setLaptopTrackpadSpeed(modelData.val);
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Trackpad & Mouse Options"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Tap to Click: " + ((root.backend && root.backend.laptopTapToClick) ? "On" : "Off")
                                selected: root.backend ? root.backend.laptopTapToClick : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopTapToClick(!root.backend.laptopTapToClick);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Natural Scroll: " + ((root.backend && root.backend.laptopNaturalScroll) ? "On" : "Off")
                                selected: root.backend ? root.backend.laptopNaturalScroll : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopNaturalScroll(!root.backend.laptopNaturalScroll);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Mouse Buttons: " + ((root.backend && root.backend.laptopShowMouseButtons) ? "On" : "Off")
                                selected: root.backend ? root.backend.laptopShowMouseButtons : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopShowMouseButtons(!root.backend.laptopShowMouseButtons);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Stick Mouse: " + ((root.backend && root.backend.controllerMouseEnabled) ? "On" : "Off")
                                selected: root.backend ? root.backend.controllerMouseEnabled : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.toggleControllerMouse();
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Keyboard + Trackpad Layout Mode"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Full Tabs"
                                selected: root.backend ? !root.backend.laptopSplitMode : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopSplitMode(false);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Split (KB Top)"
                                selected: root.backend ? (root.backend.laptopSplitMode && root.backend.laptopKeyboardOnTop) : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.setLaptopKeyboardOnTop(true);
                                        root.backend.setLaptopSplitMode(true);
                                    }
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Split (Pad Top)"
                                selected: root.backend ? (root.backend.laptopSplitMode && !root.backend.laptopKeyboardOnTop) : false
                                onTapped: {
                                    if (root.backend) {
                                        root.backend.setLaptopKeyboardOnTop(false);
                                        root.backend.setLaptopSplitMode(true);
                                    }
                                }
                            }
                        }

                        RowLayout {
                            visible: root.backend ? root.backend.laptopSplitMode : false
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "Pad Size:"
                                color: root.fgMuted
                                font.pixelSize: 11
                                font.bold: true
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Small"
                                selected: root.backend ? root.backend.laptopTrackpadRatio < 0.36 : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopTrackpadRatio(0.32);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Medium"
                                selected: root.backend ? (root.backend.laptopTrackpadRatio >= 0.36 && root.backend.laptopTrackpadRatio <= 0.45) : true
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopTrackpadRatio(0.4);
                                }
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Large"
                                selected: root.backend ? root.backend.laptopTrackpadRatio > 0.45 : false
                                onTapped: {
                                    if (root.backend)
                                        root.backend.setLaptopTrackpadRatio(0.5);
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // SECTION 7: POWER & EXTERNAL DESKTOP TOOLS
                // ------------------------------------------------------------
                ColumnLayout {
                    visible: root.activeSection === "power"
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsGroup {
                        title: "Power Controls"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 54
                                radius: 16
                                color: root.bgElevated
                                border.color: sleepM.pressed ? root.accent : root.borderSubtle
                                border.width: 1

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    GlyphIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 19
                                        height: 19
                                        name: "sleep"
                                        iconColor: root.fgPrimary
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Sleep"
                                        color: root.fgPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                    }
                                }

                                MouseArea {
                                    id: sleepM

                                    anchors.fill: parent
                                    onClicked: {
                                        if (root.backend) {
                                            root.backend.hapticHeavy();
                                            root.backend.suspendSystem();
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 54
                                radius: 16
                                color: root.bgElevated
                                border.color: rebootM.pressed ? root.colAmber : root.borderSubtle
                                border.width: 1

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    GlyphIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 19
                                        height: 19
                                        name: "reboot"
                                        iconColor: root.colAmber
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Reboot"
                                        color: root.fgPrimary
                                        font.pixelSize: 13
                                        font.bold: true
                                    }
                                }

                                MouseArea {
                                    id: rebootM

                                    anchors.fill: parent
                                    onClicked: {
                                        if (root.backend)
                                            root.backend.hapticHeavy();

                                        root.powerActionRequested("reboot");
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 54
                                radius: 16
                                color: Qt.rgba(root.colDanger.r, root.colDanger.g, root.colDanger.b, 0.14)
                                border.color: root.colDanger
                                border.width: 1

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    GlyphIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 19
                                        height: 19
                                        name: "power"
                                        iconColor: root.colDanger
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Power Off"
                                        color: root.colDanger
                                        font.pixelSize: 13
                                        font.bold: true
                                    }
                                }

                                MouseArea {
                                    id: powerM

                                    anchors.fill: parent
                                    onClicked: {
                                        if (root.backend)
                                            root.backend.hapticHeavy();

                                        root.powerActionRequested("poweroff");
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        title: "Desktop Settings & Tools"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            SegPill {
                                Layout.fillWidth: true
                                text: "Wi-Fi Networks…"
                                selected: false
                                onTapped: root.openExternalSettings("wifi")
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Bluetooth Devices…"
                                selected: false
                                onTapped: root.openExternalSettings("bluetooth")
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Audio & Devices…"
                                selected: false
                                onTapped: root.openExternalSettings("audio")
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Gaming & ABL Tools…"
                                selected: false
                                onTapped: root.openExternalSettings("theme")
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "Advanced Hardware…"
                                selected: false
                                onTapped: root.openExternalSettings("fan")
                            }

                            SegPill {
                                Layout.fillWidth: true
                                text: "KDE System Settings…"
                                selected: false
                                onTapped: root.openExternalSettings("systemsettings")
                            }
                        }
                    }
                }
            }
        }
    }

    component SettingsGroup: Rectangle {
        id: grp

        property string title: ""
        default property alias body: grpBody.data

        Layout.fillWidth: true
        implicitHeight: grpCol.implicitHeight + 22
        radius: 18
        color: root.bgCard
        border.color: root.borderSubtle
        border.width: 1

        ColumnLayout {
            id: grpCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 11
            spacing: 8

            Text {
                visible: grp.title.length > 0
                text: grp.title
                color: root.fgMuted
                font.pixelSize: 11
                font.bold: true
                font.letterSpacing: 0.4
            }

            ColumnLayout {
                id: grpBody

                Layout.fillWidth: true
                spacing: 7
            }
        }
    }

    component ColorStrip: RowLayout {
        id: strip

        property string label: ""
        property real value: 0
        property var stops: []
        property color handleColor: "#FFFFFF"

        signal moved(real position)
        signal released

        Layout.fillWidth: true
        spacing: 6

        Text {
            Layout.preferredWidth: 62
            text: strip.label
            color: root.fgMuted
            font.pixelSize: 11
            font.bold: true
        }

        Item {
            id: track

            Layout.fillWidth: true
            Layout.preferredHeight: 35

            Row {
                id: bar

                anchors.verticalCenter: parent.verticalCenter
                x: 13
                width: parent.width - 26

                Repeater {
                    model: Math.max(0, strip.stops.length - 1)

                    Rectangle {
                        id: segment

                        required property int index

                        width: bar.width / (strip.stops.length - 1)
                        height: 14

                        gradient: Gradient {
                            orientation: Gradient.Horizontal

                            GradientStop {
                                position: 0
                                color: strip.stops[segment.index]
                            }

                            GradientStop {
                                position: 1
                                color: strip.stops[segment.index + 1]
                            }
                        }
                    }
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: strip.value * bar.width
                width: 26
                height: 26
                radius: 13
                color: strip.handleColor
                border.color: root.fgPrimary
                border.width: 2
            }

            MouseArea {
                function move(position) {
                    strip.moved(Math.max(0, Math.min(1, (position - bar.x) / bar.width)));
                }

                anchors.fill: parent
                preventStealing: true
                onPressed: mouse => move(mouse.x)
                onPositionChanged: mouse => move(mouse.x)
                onReleased: {
                    if (root.backend)
                        root.backend.hapticClick();

                    strip.released();
                }
                onCanceled: root.syncRgbSliders()
            }
        }
    }

    component SegPill: Rectangle {
        id: sp

        property string text: ""
        property bool selected: false
        property bool emitHaptic: true

        signal tapped

        Layout.preferredHeight: 35
        radius: 11
        color: selected ? root.accent : (spMouse.pressed ? root.accentSoft : root.bgElevated)
        border.color: (selected || spMouse.pressed) ? root.accent : root.borderSubtle
        border.width: 1

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            horizontalAlignment: Text.AlignHCenter
            text: sp.text
            color: sp.selected ? root.accentText : root.fgPrimary
            font.pixelSize: 12
            font.bold: sp.selected || spMouse.pressed
            elide: Text.ElideRight
        }

        MouseArea {
            id: spMouse

            anchors.fill: parent
            onClicked: {
                if (sp.emitHaptic && root.backend)
                    root.backend.hapticClick();

                sp.tapped();
            }
        }
    }
}
