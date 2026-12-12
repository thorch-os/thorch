// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property var backend
    // "trackpad" (Tab 1) or "keyboard" (Tab 2); when backend.laptopSplitMode is
    // enabled, either tab displays the reversible clamshell Keyboard + Trackpad split.
    property string viewMode: "keyboard"
    property bool activeTab: false

    readonly property bool isLight: backend ? backend.isLightTheme : false
    readonly property bool isOled: backend ? backend.themeId === "oled-black" : false
    readonly property color bgCanvas: backend ? backend.surfaceCanvas : "#13161B"
    readonly property color bgCard: backend ? backend.surfaceCard : "#1B2028"
    readonly property color bgElevated: backend ? backend.surfaceElevated : "#242B35"
    readonly property color borderSubtle: backend ? backend.borderHairline : "#2E3745"
    readonly property color fgPrimary: backend ? backend.textPrimary : "#F2F5F9"
    readonly property color fgMuted: backend ? backend.textMuted : "#9AA4B2"
    readonly property color accent: backend ? backend.accentColor : "#3B82F6"
    readonly property color accentSoft: backend ? backend.accentSoftColor : Qt.rgba(0.23, 0.51, 0.96, 0.2)
    readonly property color accentText: backend ? backend.accentTextColor : "#FFFFFF"

    // Thorch OSK-matched palette (mirrors BreezeConstants.qml)
    readonly property color keyNormalBg: isLight ? "#FFFFFF" : (isOled ? "#12161B" : "#1E242E")
    readonly property color keyModBg: isLight ? "#DCE3EC" : (isOled ? "#181E25" : "#252D38")
    readonly property color keyActionBg: Qt.rgba(accent.r, accent.g, accent.b, isLight ? 0.16 : 0.22)
    readonly property color keyPressedBg: Qt.rgba(accent.r, accent.g, accent.b, isLight ? 0.24 : 0.34)
    readonly property color keyNormalBorder: isLight ? "#CFD8E3" : (isOled ? "#262E37" : "#2E3745")
    readonly property color keyModBorder: Qt.rgba(accent.r, accent.g, accent.b, isLight ? 0.35 : 0.42)
    readonly property color keyActionBorder: Qt.rgba(accent.r, accent.g, accent.b, isLight ? 0.70 : 0.78)

    readonly property bool splitMode: backend ? backend.laptopSplitMode : false
    readonly property bool keyboardOnTop: backend ? backend.laptopKeyboardOnTop : true
    readonly property real trackpadRatio: backend ? backend.laptopTrackpadRatio : 0.40
    readonly property real trackpadSpeed: backend ? backend.laptopTrackpadSpeed : 1.25
    readonly property bool tapToClick: backend ? backend.laptopTapToClick : true
    readonly property bool naturalScroll: backend ? backend.laptopNaturalScroll : true
    readonly property bool showMouseButtons: backend ? backend.laptopShowMouseButtons : true
    readonly property bool showNumberRow: backend ? backend.laptopShowNumberRow : true
    readonly property bool showFunctionRow: backend ? backend.laptopShowFunctionRow : false

    readonly property bool showKeyboard: splitMode || viewMode === "keyboard"
    readonly property bool showTrackpad: splitMode || viewMode === "trackpad"
    readonly property bool compactKeys: splitMode

    property string page: "abc" // "abc" | "sym" | "symMore" | "nav"
    property int heldModifiers: 0
    property int stickyModifiers: 0
    property bool capsLock: false
    property bool modUsedWhileHeld: false
    property real lastShiftTapMs: 0
    readonly property int effectiveModifiers: heldModifiers | stickyModifiers
    readonly property bool manualShiftActive: (effectiveModifiers & 1) !== 0
    readonly property bool shiftActive: manualShiftActive || capsLock
    readonly property bool ctrlActive: (effectiveModifiers & 2) !== 0
    readonly property bool altActive: (effectiveModifiers & 4) !== 0
    readonly property bool superActive: (effectiveModifiers & 8) !== 0
    property var repeatKeySpec: null

    signal openSystemSection(string sectionId)

    function clearModifiers() {
        heldModifiers = 0;
        stickyModifiers = 0;
        capsLock = false;
        modUsedWhileHeld = false;
        stickyResetTimer.stop();
    }

    function pressModifier(bit) {
        modUsedWhileHeld = false;
        heldModifiers |= bit;
        if (backend)
            backend.hapticKeyTap(true);
    }

    function releaseModifier(bit) {
        heldModifiers &= ~bit;
        if (modUsedWhileHeld) {
            if (heldModifiers === 0)
                modUsedWhileHeld = false;

            return;
        }
        if (bit === 1) {
            const now = Date.now();
            if (capsLock) {
                capsLock = false;
                stickyModifiers &= ~1;
            } else if ((stickyModifiers & 1) !== 0 && (now - lastShiftTapMs) <= 360) {
                capsLock = true;
                stickyModifiers &= ~1;
            } else {
                stickyModifiers ^= 1;
                if ((stickyModifiers & 1) !== 0)
                    stickyResetTimer.restart();
            }
            lastShiftTapMs = now;
        } else {
            stickyModifiers ^= bit;
            if (stickyModifiers !== 0)
                stickyResetTimer.restart();
        }
    }

    function sendKey(keyName, shiftKeyName, isLetter, emphasized) {
        if (!backend)
            return;

        if (heldModifiers !== 0)
            modUsedWhileHeld = true;

        const nonShiftMods = (heldModifiers | stickyModifiers) & ~1;
        const manualShift = ((heldModifiers | stickyModifiers) & 1) !== 0;
        let targetKey = keyName;
        let modsToSend = nonShiftMods;
        if (shiftKeyName && shiftKeyName.length > 0 && manualShift) {
            targetKey = shiftKeyName;
        } else if (isLetter) {
            if (manualShift || capsLock)
                modsToSend |= 1;
        } else if (manualShift) {
            modsToSend |= 1;
        }
        backend.laptopTapKey(targetKey, modsToSend, emphasized === true);
        if (stickyModifiers !== 0) {
            stickyModifiers = 0;
            stickyResetTimer.stop();
        }
    }

    function sendQuickChord(chordName) {
        if (!backend)
            return;

        backend.laptopChord(chordName);
        if (stickyModifiers !== 0) {
            stickyModifiers = 0;
            stickyResetTimer.stop();
        }
    }

    function startKeyRepeat(keyName, shiftKeyName, isLetter, emphasized) {
        repeatKeySpec = {
            "keyName": keyName,
            "shiftKeyName": shiftKeyName,
            "isLetter": isLetter,
            "emphasized": emphasized
        };
        keyRepeatTick.stop();
        keyRepeatDelay.restart();
    }

    function stopKeyRepeat() {
        repeatKeySpec = null;
        keyRepeatDelay.stop();
        keyRepeatTick.stop();
    }

    onActiveTabChanged: {
        if (!activeTab) {
            stopKeyRepeat();
            clearModifiers();
            padTouch.resetState();
            if (backend)
                backend.laptopReleaseAll();
        }
    }

    onPageChanged: stopKeyRepeat()

    onSplitModeChanged: {
        stopKeyRepeat();
        padTouch.resetState();
        if (backend)
            backend.laptopReleaseAll();
    }

    Component.onDestruction: {
        stopKeyRepeat();
        padTouch.resetState();
        if (backend)
            backend.laptopReleaseAll();
    }

    Timer {
        id: stickyResetTimer

        interval: 8000
        onTriggered: root.stickyModifiers = 0
    }

    Timer {
        id: keyRepeatDelay

        interval: 420
        repeat: false
        onTriggered: {
            if (root.repeatKeySpec)
                keyRepeatTick.start();
        }
    }

    Timer {
        id: keyRepeatTick

        interval: 55
        repeat: true
        onTriggered: {
            if (!root.repeatKeySpec) {
                stop();
                return;
            }
            const s = root.repeatKeySpec;
            root.sendKey(s.keyName, s.shiftKeyName, s.isLetter, s.emphasized);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 7
        spacing: 6

        // ====================================================================
        // SLIM CONTEXTUAL HEADER BAR (30px)
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            Layout.fillHeight: false
            spacing: 6

            // Trackpad-only mode: Quick pointer speed selector
            Rectangle {
                visible: !root.showKeyboard
                Layout.preferredHeight: 30
                Layout.preferredWidth: speedRow.implicitWidth + 6
                radius: 11
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                Row {
                    id: speedRow

                    anchors.centerIn: parent
                    spacing: 3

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

                        Rectangle {
                            id: spdPill

                            required property var modelData
                            readonly property bool selected: Math.abs(root.trackpadSpeed - modelData.val) < 0.18

                            width: 40
                            height: 24
                            radius: 8
                            color: selected ? root.accent : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: spdPill.modelData.label
                                color: spdPill.selected ? root.accentText : root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend) {
                                        root.backend.hapticClick();
                                        root.backend.setLaptopTrackpadSpeed(spdPill.modelData.val);
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Keyboard / Split mode: Page switcher (ABC · 123 · #+= · Nav)
            Rectangle {
                visible: root.showKeyboard
                Layout.preferredHeight: 30
                Layout.preferredWidth: pageRow.implicitWidth + 6
                radius: 11
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                Row {
                    id: pageRow

                    anchors.centerIn: parent
                    spacing: 3

                    Repeater {
                        model: [
                            {
                                "id": "abc",
                                "label": "ABC"
                            },
                            {
                                "id": "sym",
                                "label": "123"
                            },
                            {
                                "id": "symMore",
                                "label": "#+="
                            },
                            {
                                "id": "nav",
                                "label": "Nav"
                            }
                        ]

                        Rectangle {
                            id: pagePill

                            required property var modelData
                            readonly property bool selected: root.page === modelData.id

                            width: 44
                            height: 24
                            radius: 8
                            color: selected ? root.accent : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: pagePill.modelData.label
                                color: pagePill.selected ? root.accentText : root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend)
                                        root.backend.hapticClick();

                                    root.page = pagePill.modelData.id;
                                }
                            }
                        }
                    }
                }
            }

            // Active modifier status badge
            Rectangle {
                visible: root.showKeyboard && (root.capsLock || root.ctrlActive || root.altActive || root.superActive || ((root.effectiveModifiers & 1) !== 0))
                Layout.preferredHeight: 26
                Layout.preferredWidth: modChipText.implicitWidth + 14
                radius: 9
                color: root.accentSoft
                border.color: root.accent
                border.width: 1

                Text {
                    id: modChipText

                    anchors.centerIn: parent
                    color: root.isLight ? root.accent : root.fgPrimary
                    font.pixelSize: 10
                    font.bold: true
                    text: {
                        const parts = [];
                        if (root.capsLock)
                            parts.push("CAPS");
                        else if ((root.effectiveModifiers & 1) !== 0)
                            parts.push("SHIFT");

                        if (root.ctrlActive)
                            parts.push("CTRL");

                        if (root.altActive)
                            parts.push("ALT");

                        if (root.superActive)
                            parts.push("SUPER");

                        return parts.join("+");
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.backend)
                            root.backend.hapticClick();

                        root.clearModifiers();
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }

            // Trackpad-only mode: 1-tap dismiss pill when KWin's system OSK is open
            Rectangle {
                visible: !root.showKeyboard && root.backend && root.backend.systemKeyboardVisible
                Layout.preferredHeight: 30
                Layout.preferredWidth: hideKbRow.implicitWidth + 14
                radius: 11
                color: hideKbMouse.pressed ? root.accent : root.accentSoft
                border.color: root.accent
                border.width: 1

                Row {
                    id: hideKbRow

                    anchors.centerIn: parent
                    spacing: 4

                    GlyphIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 13
                        height: 13
                        name: "keyboard"
                        iconColor: hideKbMouse.pressed ? root.accentText : root.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Hide KB"
                        color: hideKbMouse.pressed ? root.accentText : root.fgPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                MouseArea {
                    id: hideKbMouse

                    anchors.fill: parent
                    onClicked: {
                        if (root.backend) {
                            root.backend.hapticClick();
                            root.backend.dismissSystemKeyboard();
                        }
                    }
                }
            }

            // Flip vertical order pill (only shown when Split Laptop mode is active)
            Rectangle {
                visible: root.splitMode
                Layout.preferredHeight: 30
                Layout.preferredWidth: flipRow.implicitWidth + 14
                radius: 11
                color: flipMouse.pressed ? root.accentSoft : root.bgCard
                border.color: flipMouse.pressed ? root.accent : root.borderSubtle
                border.width: 1

                Row {
                    id: flipRow

                    anchors.centerIn: parent
                    spacing: 4

                    GlyphIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 13
                        height: 13
                        name: "swap-vertical"
                        iconColor: root.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.keyboardOnTop ? "KB Top" : "Pad Top"
                        color: root.fgPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                MouseArea {
                    id: flipMouse

                    anchors.fill: parent
                    onClicked: {
                        if (root.backend)
                            root.backend.toggleLaptopLayoutOrder();
                    }
                }
            }

            // Split Clamshell Mode toggle pill
            Rectangle {
                Layout.preferredHeight: 30
                Layout.preferredWidth: splitPillRow.implicitWidth + 16
                radius: 11
                color: root.splitMode ? root.accent : (splitMouse.pressed ? root.accentSoft : root.bgCard)
                border.color: (root.splitMode || splitMouse.pressed) ? root.accent : root.borderSubtle
                border.width: 1

                Row {
                    id: splitPillRow

                    anchors.centerIn: parent
                    spacing: 5

                    GlyphIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14
                        height: 14
                        name: "laptop"
                        iconColor: root.splitMode ? root.accentText : root.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Split"
                        color: root.splitMode ? root.accentText : root.fgPrimary
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                MouseArea {
                    id: splitMouse

                    anchors.fill: parent
                    onClicked: {
                        if (root.backend)
                            root.backend.toggleLaptopSplitMode();
                    }
                }
            }

            // Direct jump into built-in System -> Keyboard / Trackpad settings
            Rectangle {
                Layout.preferredHeight: 30
                Layout.preferredWidth: 34
                radius: 11
                color: cfgMouse.pressed ? root.accentSoft : root.bgCard
                border.color: cfgMouse.pressed ? root.accent : root.borderSubtle
                border.width: 1

                GlyphIcon {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    name: "settings"
                    iconColor: root.fgPrimary
                }

                MouseArea {
                    id: cfgMouse

                    anchors.fill: parent
                    onClicked: {
                        if (root.backend)
                            root.backend.hapticClick();

                        root.openSystemSection(root.viewMode === "trackpad" ? "trackpad" : "keyboard");
                    }
                }
            }
        }

        // ====================================================================
        // MAIN WORKSPACE (Full-Size Trackpad, Full-Size OSK Keyboard, or Split)
        // ====================================================================
        Item {
            id: splitArea

            readonly property real gap: 6
            readonly property real usableH: Math.max(120, height - gap)
            readonly property real padH: root.splitMode ? Math.round(usableH * root.trackpadRatio) : height
            readonly property real kbH: root.splitMode ? (usableH - padH) : height

            Layout.fillWidth: true
            Layout.fillHeight: true

            // ================================================================
            // KEYBOARD PANE (Thorch OSK-Matched Proportions & Styling)
            // ================================================================
            Rectangle {
                id: keyboardPane

                visible: root.showKeyboard
                x: 0
                y: root.splitMode ? (root.keyboardOnTop ? 0 : (splitArea.padH + splitArea.gap)) : 0
                width: splitArea.width
                height: splitArea.kbH
                radius: 14
                color: root.isOled ? "#000000" : root.bgCanvas
                border.color: root.borderSubtle
                border.width: 1

                // ------------------------------------------------------------
                // PAGE: ABC (Lazy-loaded; matches thorch-plasma-keyboard)
                // ------------------------------------------------------------
                Loader {
                    anchors.fill: parent
                    active: root.showKeyboard && root.page === "abc"
                    sourceComponent: Component {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 4
                            spacing: root.compactKeys ? 4 : 5

                            // Optional Function Row (Esc + F1..F12)
                            RowLayout {
                                visible: root.showFunctionRow && !root.compactKeys
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredHeight: 36
                                spacing: 3

                                LaptopKey {
                                    keyName: "esc"
                                    label: "Esc"
                                    keyRole: 1
                                    compactText: true
                                    emphasized: true
                                    weight: 1.2
                                }

                                Repeater {
                                    model: ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData.toLowerCase()
                                        label: modelData
                                        keyRole: 1
                                        compactText: true
                                        weight: 1
                                    }
                                }
                            }

                            // Optional Number Row (`~ and 1! .. 0) — exact OSK parity)
                            RowLayout {
                                visible: root.showNumberRow
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: [
                                        {
                                            "k": "`",
                                            "s": "~"
                                        },
                                        {
                                            "k": "1",
                                            "s": "!"
                                        },
                                        {
                                            "k": "2",
                                            "s": "@"
                                        },
                                        {
                                            "k": "3",
                                            "s": "#"
                                        },
                                        {
                                            "k": "4",
                                            "s": "$"
                                        },
                                        {
                                            "k": "5",
                                            "s": "%"
                                        },
                                        {
                                            "k": "6",
                                            "s": "^"
                                        },
                                        {
                                            "k": "7",
                                            "s": "&"
                                        },
                                        {
                                            "k": "8",
                                            "s": "*"
                                        },
                                        {
                                            "k": "9",
                                            "s": "("
                                        },
                                        {
                                            "k": "0",
                                            "s": ")"
                                        }
                                    ]

                                    LaptopKey {
                                        required property var modelData

                                        keyName: modelData.k
                                        shiftKeyName: modelData.s
                                        label: root.manualShiftActive ? modelData.s : modelData.k
                                        subLabel: root.manualShiftActive ? modelData.k : modelData.s
                                    }
                                }
                            }

                            // Row 1: Q W E R T Y U I O P
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: root.shiftActive ? modelData.toUpperCase() : modelData
                                        isLetter: true
                                    }
                                }
                            }

                            // Row 2: Tab + A S D F G H J K L (flush full-width)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                LaptopKey {
                                    keyName: "tab"
                                    label: "Tab"
                                    keyRole: 1
                                    compactText: true
                                    emphasized: true
                                    weight: 1.25
                                }

                                Repeater {
                                    model: ["a", "s", "d", "f", "g", "h", "j", "k", "l"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: root.shiftActive ? modelData.toUpperCase() : modelData
                                        isLetter: true
                                    }
                                }
                            }

                            // Row 3: Shift + Z X C V B N M + Backspace (exact OSK proportions)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ModifierKey {
                                    modifierBit: 1
                                    label: root.capsLock ? "⇪" : "⇧"
                                    highlighted: root.shiftActive
                                    locked: root.capsLock
                                    weight: 1.4
                                }

                                Repeater {
                                    model: ["z", "x", "c", "v", "b", "n", "m"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: root.shiftActive ? modelData.toUpperCase() : modelData
                                        isLetter: true
                                    }
                                }

                                LaptopKey {
                                    keyName: "backspace"
                                    label: "⌫"
                                    keyRole: 2
                                    emphasized: true
                                    repeatable: true
                                    weight: 1.6
                                }
                            }

                            // Row 4: Thorch Utility Row (123 · Ctrl · Alt · , · Space · . · Nav · Enter)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "123"
                                    weight: 1.15
                                    onTriggered: root.page = "sym"
                                }

                                ModifierKey {
                                    modifierBit: 2
                                    label: "Ctrl"
                                    highlighted: root.ctrlActive
                                    weight: 0.95
                                }

                                ModifierKey {
                                    modifierBit: 4
                                    label: "Alt"
                                    highlighted: root.altActive
                                    weight: 0.85
                                }

                                LaptopKey {
                                    keyName: ","
                                    shiftKeyName: "<"
                                    label: root.manualShiftActive ? "<" : ","
                                    subLabel: root.manualShiftActive ? "," : "<"
                                    weight: 0.8
                                }

                                LaptopKey {
                                    keyName: "space"
                                    label: "Space"
                                    compactText: true
                                    emphasized: true
                                    repeatable: true
                                    weight: 2.9
                                }

                                LaptopKey {
                                    keyName: "."
                                    shiftKeyName: ">"
                                    label: root.manualShiftActive ? ">" : "."
                                    subLabel: root.manualShiftActive ? "." : ">"
                                    weight: 0.8
                                }

                                ActionKey {
                                    label: "Nav"
                                    weight: 0.95
                                    onTriggered: root.page = "nav"
                                }

                                LaptopKey {
                                    keyName: "enter"
                                    label: "Enter"
                                    keyRole: 2
                                    compactText: true
                                    emphasized: true
                                    weight: 1.35
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // PAGE: 123 SYMBOLS (Lazy-loaded; matches Thorch OSK symbolsLayout)
                // ------------------------------------------------------------
                Loader {
                    anchors.fill: parent
                    active: root.showKeyboard && root.page === "sym"
                    sourceComponent: Component {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 4
                            spacing: root.compactKeys ? 4 : 5

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "#+="
                                    weight: 1.6
                                    onTriggered: root.page = "symMore"
                                }

                                Repeater {
                                    model: [".", ",", "?", "!", "'", "="]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                        weight: 1.1
                                    }
                                }

                                LaptopKey {
                                    keyName: "backspace"
                                    label: "⌫"
                                    keyRole: 2
                                    emphasized: true
                                    repeatable: true
                                    weight: 1.8
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "ABC"
                                    weight: 1.25
                                    onTriggered: root.page = "abc"
                                }

                                ModifierKey {
                                    modifierBit: 2
                                    label: "Ctrl"
                                    highlighted: root.ctrlActive
                                    weight: 1
                                }

                                ModifierKey {
                                    modifierBit: 4
                                    label: "Alt"
                                    highlighted: root.altActive
                                    weight: 0.9
                                }

                                LaptopKey {
                                    keyName: "space"
                                    label: "Space"
                                    compactText: true
                                    emphasized: true
                                    repeatable: true
                                    weight: 3.3
                                }

                                ActionKey {
                                    label: "Nav"
                                    weight: 1
                                    onTriggered: root.page = "nav"
                                }

                                LaptopKey {
                                    keyName: "enter"
                                    label: "Enter"
                                    keyRole: 2
                                    compactText: true
                                    emphasized: true
                                    weight: 1.45
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // PAGE: #+= MORE SYMBOLS (Lazy-loaded; matches Thorch OSK symbolsMoreLayout)
                // ------------------------------------------------------------
                Loader {
                    anchors.fill: parent
                    active: root.showKeyboard && root.page === "symMore"
                    sourceComponent: Component {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 4
                            spacing: root.compactKeys ? 4 : 5

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                Repeater {
                                    model: ["_", "\\", "|", "~", "<", ">", "`", "'", "\"", "/"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "123"
                                    weight: 1.6
                                    onTriggered: root.page = "sym"
                                }

                                Repeater {
                                    model: [".", ",", "?", "!", ":", ";"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData
                                        label: modelData
                                        weight: 1.1
                                    }
                                }

                                LaptopKey {
                                    keyName: "backspace"
                                    label: "⌫"
                                    keyRole: 2
                                    emphasized: true
                                    repeatable: true
                                    weight: 1.8
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "ABC"
                                    weight: 1.25
                                    onTriggered: root.page = "abc"
                                }

                                ModifierKey {
                                    modifierBit: 2
                                    label: "Ctrl"
                                    highlighted: root.ctrlActive
                                    weight: 1
                                }

                                ModifierKey {
                                    modifierBit: 4
                                    label: "Alt"
                                    highlighted: root.altActive
                                    weight: 0.9
                                }

                                LaptopKey {
                                    keyName: "space"
                                    label: "Space"
                                    compactText: true
                                    emphasized: true
                                    repeatable: true
                                    weight: 3.3
                                }

                                ActionKey {
                                    label: "Nav"
                                    weight: 1
                                    onTriggered: root.page = "nav"
                                }

                                LaptopKey {
                                    keyName: "enter"
                                    label: "Enter"
                                    keyRole: 2
                                    compactText: true
                                    emphasized: true
                                    weight: 1.45
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // PAGE: NAV (Lazy-loaded Arrows, F1–F12, Home/End & Quick Chords)
                // ------------------------------------------------------------
                Loader {
                    anchors.fill: parent
                    active: root.showKeyboard && root.page === "nav"
                    sourceComponent: Component {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 4
                            spacing: root.compactKeys ? 4 : 5

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 3

                                Repeater {
                                    model: ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"]

                                    LaptopKey {
                                        required property string modelData

                                        keyName: modelData.toLowerCase()
                                        label: modelData
                                        keyRole: 1
                                        compactText: true
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                LaptopKey {
                                    keyName: "esc"
                                    label: "Esc"
                                    keyRole: 1
                                    compactText: true
                                    emphasized: true
                                }

                                LaptopKey {
                                    keyName: "tab"
                                    label: "Tab"
                                    keyRole: 1
                                    compactText: true
                                    emphasized: true
                                }

                                LaptopKey {
                                    keyName: "home"
                                    label: "Home"
                                    keyRole: 1
                                    compactText: true
                                }

                                LaptopKey {
                                    keyName: "up"
                                    label: "▲"
                                    keyRole: 2
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "end"
                                    label: "End"
                                    keyRole: 1
                                    compactText: true
                                }

                                LaptopKey {
                                    keyName: "pgup"
                                    label: "PgUp"
                                    keyRole: 1
                                    compactText: true
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "del"
                                    label: "Del"
                                    keyRole: 1
                                    compactText: true
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "backspace"
                                    label: "⌫"
                                    keyRole: 2
                                    emphasized: true
                                    repeatable: true
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ModifierKey {
                                    modifierBit: 8
                                    label: "Super"
                                    highlighted: root.superActive
                                }

                                ActionKey {
                                    label: "Cut"
                                    compactText: true
                                    emitHaptic: false
                                    onTriggered: root.sendQuickChord("cut")
                                }

                                LaptopKey {
                                    keyName: "left"
                                    label: "◀"
                                    keyRole: 2
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "down"
                                    label: "▼"
                                    keyRole: 2
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "right"
                                    label: "▶"
                                    keyRole: 2
                                    repeatable: true
                                }

                                LaptopKey {
                                    keyName: "pgdn"
                                    label: "PgDn"
                                    keyRole: 1
                                    compactText: true
                                    repeatable: true
                                }

                                ActionKey {
                                    label: "Copy"
                                    compactText: true
                                    emitHaptic: false
                                    onTriggered: root.sendQuickChord("copy")
                                }

                                ActionKey {
                                    label: "Paste"
                                    compactText: true
                                    emitHaptic: false
                                    onTriggered: root.sendQuickChord("paste")
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                ActionKey {
                                    label: "ABC"
                                    weight: 1.25
                                    onTriggered: root.page = "abc"
                                }

                                ModifierKey {
                                    modifierBit: 2
                                    label: "Ctrl"
                                    highlighted: root.ctrlActive
                                    weight: 1.05
                                }

                                ModifierKey {
                                    modifierBit: 4
                                    label: "Alt"
                                    highlighted: root.altActive
                                    weight: 1
                                }

                                ModifierKey {
                                    modifierBit: 1
                                    label: "Shift"
                                    highlighted: root.shiftActive
                                    locked: root.capsLock
                                    weight: 1.15
                                }

                                ActionKey {
                                    label: "Undo"
                                    compactText: true
                                    emitHaptic: false
                                    weight: 1.15
                                    onTriggered: root.sendQuickChord("undo")
                                }

                                ActionKey {
                                    label: "Sel All"
                                    compactText: true
                                    emitHaptic: false
                                    weight: 1.25
                                    onTriggered: root.sendQuickChord("select-all")
                                }

                                ActionKey {
                                    label: "123"
                                    weight: 1
                                    onTriggered: root.page = "sym"
                                }

                                LaptopKey {
                                    keyName: "enter"
                                    label: "Enter"
                                    keyRole: 2
                                    compactText: true
                                    emphasized: true
                                    weight: 1.4
                                }
                            }
                        }
                    }
                }

                Behavior on y {
                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                }
            }

            // ================================================================
            // TRACKPAD / MOUSE PANE (Full-Screen Glass Trackpad or Split)
            // ================================================================
            Rectangle {
                id: trackpadPane

                visible: root.showTrackpad
                x: 0
                y: root.splitMode ? (root.keyboardOnTop ? (splitArea.kbH + splitArea.gap) : 0) : 0
                width: splitArea.width
                height: splitArea.padH
                radius: 18
                color: root.bgCard
                border.color: padTouch.activeTouchCount > 0 ? root.accent : root.borderSubtle
                border.width: padTouch.activeTouchCount > 0 ? 1.5 : 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    // Precision Glass Trackpad Surface
                    Item {
                        id: padSurface

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // Subtle inner specular frame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 8
                            radius: 12
                            color: "transparent"
                            border.color: root.isLight ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.04)
                            border.width: 1
                        }

                        // Minimalist centered watermark (fades smoothly while touching)
                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            opacity: padTouch.activeTouchCount > 0 ? 0.12 : 0.6

                            GlyphIcon {
                                visible: !root.splitMode
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 28
                                height: 28
                                name: "trackpad"
                                iconColor: padTouch.dragHolding ? root.accent : root.fgMuted
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: padTouch.dragHolding ? "DRAGGING" : ((root.backend && !root.backend.virtualInputAvailable) ? "Virtual input unavailable (/dev/uinput)" : "TRACKPAD")
                                color: padTouch.dragHolding ? root.accent : root.fgMuted
                                font.pixelSize: root.splitMode ? 11 : 13
                                font.bold: true
                                font.letterSpacing: 1.4
                            }

                            Text {
                                visible: !padTouch.dragHolding && (!root.backend || root.backend.virtualInputAvailable)
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: (root.tapToClick ? "1F Move & Tap" : "1F Move") + "  ·  2F Scroll & Right-Click  ·  3F Mid"
                                color: root.fgMuted
                                font.pixelSize: root.splitMode ? 10 : 11
                            }

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 120
                                }
                            }
                        }

                        // 3 static pre-allocated touch feedback halos (zero item churn at 120 Hz)
                        Rectangle {
                            id: halo0

                            visible: false
                            width: padTouch.dragHolding ? 38 : 28
                            height: width
                            radius: width / 2
                            color: root.accentSoft
                            border.color: root.accent
                            border.width: 1.5
                        }

                        Rectangle {
                            id: halo1

                            visible: false
                            width: 28
                            height: 28
                            radius: 14
                            color: root.accentSoft
                            border.color: root.accent
                            border.width: 1.5
                        }

                        Rectangle {
                            id: halo2

                            visible: false
                            width: 28
                            height: 28
                            radius: 14
                            color: root.accentSoft
                            border.color: root.accent
                            border.width: 1.5
                        }

                        MultiPointTouchArea {
                            id: padTouch

                            property int activeTouchCount: 0
                            property int peakCount: 0
                            property int prevCount: 0
                            property real pressMs: 0
                            property real maxDisplacement: 0
                            property real lastCx: 0
                            property real lastCy: 0
                            property real lastTapMs: 0
                            property bool pendingDrag: false
                            property bool dragHolding: false
                            property var startById: ({})

                            function updateHalos(touchPoints) {
                                const halos = [halo0, halo1, halo2];
                                for (let i = 0; i < halos.length; ++i) {
                                    if (touchPoints && i < touchPoints.length) {
                                        halos[i].x = touchPoints[i].x - halos[i].width / 2;
                                        halos[i].y = touchPoints[i].y - halos[i].height / 2;
                                        halos[i].visible = true;
                                    } else {
                                        halos[i].visible = false;
                                    }
                                }
                            }

                            function resetState() {
                                activeTouchCount = 0;
                                updateHalos(null);
                                if (dragHolding && root.backend)
                                    root.backend.laptopSetPointerButton(0, false);

                                dragHolding = false;
                                pendingDrag = false;
                                lastTapMs = 0;
                                peakCount = 0;
                                prevCount = 0;
                                maxDisplacement = 0;
                                startById = ({});
                            }

                            function handlePoints(touchPoints) {
                                const n = touchPoints.length;
                                activeTouchCount = n;
                                updateHalos(touchPoints);
                                if (n === 0) {
                                    const elapsed = Date.now() - pressMs;
                                    if (dragHolding) {
                                        dragHolding = false;
                                        lastTapMs = 0;
                                        if (root.backend)
                                            root.backend.laptopSetPointerButton(0, false);
                                    } else if (elapsed <= 280 && maxDisplacement <= 18 && peakCount > 0 && root.backend) {
                                        if (peakCount === 1 && root.tapToClick) {
                                            root.backend.laptopClickPointer(0);
                                            lastTapMs = Date.now();
                                        } else if (peakCount === 2) {
                                            lastTapMs = 0;
                                            root.backend.laptopClickPointer(1);
                                        } else if (peakCount >= 3) {
                                            lastTapMs = 0;
                                            root.backend.laptopClickPointer(2);
                                        }
                                    } else {
                                        lastTapMs = 0;
                                    }
                                    peakCount = 0;
                                    prevCount = 0;
                                    maxDisplacement = 0;
                                    pendingDrag = false;
                                    startById = ({});
                                    return;
                                }
                                let sumX = 0;
                                let sumY = 0;
                                for (let i = 0; i < n; ++i) {
                                    const pt = touchPoints[i];
                                    sumX += pt.x;
                                    sumY += pt.y;
                                    const key = String(pt.pointId);
                                    if (startById[key] === undefined) {
                                        startById[key] = {
                                            "x": pt.x,
                                            "y": pt.y
                                        };
                                    } else {
                                        const s = startById[key];
                                        const disp = Math.hypot(pt.x - s.x, pt.y - s.y);
                                        if (disp > maxDisplacement)
                                            maxDisplacement = disp;
                                    }
                                }
                                const cx = sumX / n;
                                const cy = sumY / n;
                                if (peakCount === 0) {
                                    peakCount = n;
                                    prevCount = n;
                                    pressMs = Date.now();
                                    maxDisplacement = 0;
                                    lastCx = cx;
                                    lastCy = cy;
                                    pendingDrag = (n === 1 && root.tapToClick && (pressMs - lastTapMs) <= 280);
                                    if (root.backend)
                                        root.backend.laptopTouchStarted();

                                    return;
                                }
                                if (n !== prevCount) {
                                    if (n > peakCount)
                                        peakCount = n;

                                    prevCount = n;
                                    lastCx = cx;
                                    lastCy = cy;
                                    if (n > 1)
                                        pendingDrag = false;

                                    return;
                                }
                                const dx = cx - lastCx;
                                const dy = cy - lastCy;
                                lastCx = cx;
                                lastCy = cy;
                                const step = Math.hypot(dx, dy);
                                if (step > 360)
                                    return;

                                if (!root.backend)
                                    return;

                                if (n === 1) {
                                    // Require 14px net displacement before turning a double-tap into drag-hold
                                    // so rapid double-clicks and triple-clicks never misfire into text selection.
                                    if (pendingDrag && !dragHolding && maxDisplacement > 14) {
                                        dragHolding = true;
                                        pendingDrag = false;
                                        root.backend.laptopSetPointerButton(0, true);
                                    }
                                    root.backend.laptopMovePointer(dx, dy);
                                } else if (n === 2) {
                                    root.backend.laptopScrollPointer(dx, dy);
                                }
                            }

                            anchors.fill: parent
                            mouseEnabled: false
                            minimumTouchPoints: 1
                            maximumTouchPoints: 3
                            onTouchUpdated: function (touchPoints) {
                                handlePoints(touchPoints);
                            }
                            onCanceled: resetState()
                            onVisibleChanged: {
                                if (!visible)
                                    resetState();
                            }
                        }
                    }

                    // Divider above mouse buttons
                    Rectangle {
                        visible: root.showMouseButtons
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: root.borderSubtle
                    }

                    // Dedicated Multi-Touch L / M / R Click Bar
                    RowLayout {
                        visible: root.showMouseButtons
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.splitMode ? 36 : 46
                        Layout.fillHeight: false
                        spacing: 0

                        TrackpadButton {
                            buttonIndex: 0
                            label: "Left Click"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 42
                        }

                        Rectangle {
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            color: root.borderSubtle
                        }

                        TrackpadButton {
                            buttonIndex: 2
                            label: "Middle"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 16
                        }

                        Rectangle {
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            color: root.borderSubtle
                        }

                        TrackpadButton {
                            buttonIndex: 1
                            label: "Right Click"
                            Layout.fillWidth: true
                            Layout.preferredWidth: 42
                        }
                    }
                }

                Behavior on y {
                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }

    // ========================================================================
    // THORCH OSK-MATCHED MULTI-TOUCH KEY & TRACKPAD BUTTON COMPONENTS
    // ========================================================================
    component LaptopKey: Rectangle {
        id: lkey

        property string keyName: ""
        property string shiftKeyName: ""
        property string label: ""
        property string subLabel: ""
        property bool isLetter: false
        property bool emphasized: false
        property bool repeatable: false
        property bool compactText: false
        property int keyRole: 0 // 0=normal, 1=modifier/secondary, 2=action/accent
        property real weight: 1
        property bool isPressed: false

        function releaseKey() {
            if (!lkey.isPressed)
                return;

            lkey.isPressed = false;
            if (lkey.repeatable)
                root.stopKeyRepeat();
        }

        onVisibleChanged: {
            if (!visible)
                releaseKey();
        }

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: Math.round(weight * 44)
        radius: root.compactKeys ? 8 : 10
        color: {
            if (isPressed)
                return root.keyPressedBg;

            if (keyRole === 2)
                return root.keyActionBg;

            if (keyRole === 1)
                return root.keyModBg;

            return root.keyNormalBg;
        }
        border.color: {
            if (isPressed)
                return root.accent;

            if (keyRole === 2)
                return root.keyActionBorder;

            if (keyRole === 1)
                return root.keyModBorder;

            return root.keyNormalBorder;
        }
        border.width: isPressed ? 1.5 : 1
        scale: isPressed ? 0.96 : 1

        // Subtle OSK top specular sheen (matches BreezeKeyPanel.qml)
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 2
            anchors.leftMargin: parent.radius
            anchors.rightMargin: parent.radius
            height: 1
            color: root.isLight ? Qt.rgba(1, 1, 1, 0.65) : Qt.rgba(1, 1, 1, 0.06)
        }

        Text {
            visible: lkey.subLabel.length > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: root.compactKeys ? 2 : 4
            anchors.rightMargin: root.compactKeys ? 4 : 6
            text: lkey.subLabel
            color: root.fgMuted
            font.pixelSize: root.compactKeys ? 9 : 11
            font.weight: Font.Medium
        }

        Text {
            anchors.centerIn: parent
            text: lkey.label
            color: root.fgPrimary
            font.pixelSize: {
                if (lkey.compactText)
                    return root.compactKeys ? 11 : 14;

                if (lkey.label.length > 2)
                    return root.compactKeys ? 12 : 15;

                return root.compactKeys ? 15 : 20;
            }
            font.weight: lkey.label.length > 1 ? Font.Medium : Font.DemiBold
        }

        MultiPointTouchArea {
            anchors.fill: parent
            mouseEnabled: false
            minimumTouchPoints: 1
            maximumTouchPoints: 1
            onTouchUpdated: function (touchPoints) {
                if (touchPoints.length > 0) {
                    if (!lkey.isPressed) {
                        lkey.isPressed = true;
                        root.sendKey(lkey.keyName, lkey.shiftKeyName, lkey.isLetter, lkey.emphasized);
                        if (lkey.repeatable)
                            root.startKeyRepeat(lkey.keyName, lkey.shiftKeyName, lkey.isLetter, lkey.emphasized);
                    }
                } else if (lkey.isPressed) {
                    lkey.releaseKey();
                }
            }
            onCanceled: lkey.releaseKey()
        }

        Behavior on scale {
            NumberAnimation {
                duration: 55
                easing.type: Easing.OutQuad
            }
        }
    }

    component ModifierKey: Rectangle {
        id: mkey

        property int modifierBit: 1
        property string label: "Shift"
        property bool highlighted: false
        property bool locked: false
        property real weight: 1
        property bool isPressed: false

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: Math.round(weight * 44)
        radius: root.compactKeys ? 8 : 10
        color: {
            if (locked)
                return root.accent;

            if (isPressed || highlighted)
                return root.keyPressedBg;

            return root.keyModBg;
        }
        border.color: (locked || isPressed || highlighted) ? root.accent : root.keyModBorder
        border.width: (locked || isPressed || highlighted) ? 1.5 : 1
        scale: isPressed ? 0.96 : 1

        // Active latched modifier dot (matches BreezeKeyPanel.qml)
        Rectangle {
            visible: mkey.highlighted && !mkey.locked
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: root.compactKeys ? 4 : 6
            width: 6
            height: 6
            radius: 3
            color: root.accent
        }

        Text {
            anchors.centerIn: parent
            text: mkey.label
            color: mkey.locked ? root.accentText : root.fgPrimary
            font.pixelSize: mkey.label.length > 2 ? (root.compactKeys ? 11 : 14) : (root.compactKeys ? 15 : 19)
            font.weight: Font.DemiBold
        }

        onVisibleChanged: {
            if (!visible && mkey.isPressed) {
                mkey.isPressed = false;
                root.heldModifiers &= ~mkey.modifierBit;
            }
        }

        MultiPointTouchArea {
            anchors.fill: parent
            mouseEnabled: false
            minimumTouchPoints: 1
            maximumTouchPoints: 1
            onTouchUpdated: function (touchPoints) {
                if (touchPoints.length > 0) {
                    if (!mkey.isPressed) {
                        mkey.isPressed = true;
                        root.pressModifier(mkey.modifierBit);
                    }
                } else if (mkey.isPressed) {
                    mkey.isPressed = false;
                    root.releaseModifier(mkey.modifierBit);
                }
            }
            onCanceled: {
                mkey.isPressed = false;
                root.heldModifiers &= ~mkey.modifierBit;
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: 55
                easing.type: Easing.OutQuad
            }
        }
    }

    component ActionKey: Rectangle {
        id: akey

        property string label: ""
        property bool compactText: false
        property bool emitHaptic: true
        property real weight: 1
        property bool isPressed: false

        signal triggered

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: Math.round(weight * 44)
        radius: root.compactKeys ? 8 : 10
        color: isPressed ? root.keyPressedBg : root.keyModBg
        border.color: isPressed ? root.accent : root.keyModBorder
        border.width: isPressed ? 1.5 : 1
        scale: isPressed ? 0.96 : 1

        Text {
            anchors.centerIn: parent
            text: akey.label
            color: root.fgPrimary
            font.pixelSize: akey.compactText ? (root.compactKeys ? 11 : 13) : (root.compactKeys ? 12 : 14)
            font.weight: Font.DemiBold
        }

        onVisibleChanged: {
            if (!visible)
                akey.isPressed = false;
        }

        MultiPointTouchArea {
            anchors.fill: parent
            mouseEnabled: false
            minimumTouchPoints: 1
            maximumTouchPoints: 1
            onTouchUpdated: function (touchPoints) {
                if (touchPoints.length > 0) {
                    if (!akey.isPressed) {
                        akey.isPressed = true;
                        if (akey.emitHaptic && root.backend)
                            root.backend.hapticKeyTap(true);

                        akey.isPressed = false;
                        akey.triggered();
                    }
                } else {
                    akey.isPressed = false;
                }
            }
            onCanceled: akey.isPressed = false
        }

        Behavior on scale {
            NumberAnimation {
                duration: 55
                easing.type: Easing.OutQuad
            }
        }
    }

    component TrackpadButton: Rectangle {
        id: tbtn

        property int buttonIndex: 0
        property string label: "Left"
        property bool isPressed: false

        function releaseButton() {
            if (!tbtn.isPressed)
                return;

            tbtn.isPressed = false;
            if (root.backend)
                root.backend.laptopSetPointerButton(tbtn.buttonIndex, false);
        }

        Layout.fillHeight: true
        color: isPressed ? root.accentSoft : root.bgElevated

        Text {
            anchors.centerIn: parent
            text: tbtn.label
            color: tbtn.isPressed ? root.accent : root.fgMuted
            font.pixelSize: root.splitMode ? 11 : 12
            font.bold: true
        }

        onVisibleChanged: {
            if (!visible)
                tbtn.releaseButton();
        }

        Connections {
            function onActiveTabChanged() {
                if (!root.activeTab)
                    tbtn.releaseButton();
            }

            function onSplitModeChanged() {
                tbtn.releaseButton();
            }

            target: root
        }

        MultiPointTouchArea {
            anchors.fill: parent
            mouseEnabled: false
            minimumTouchPoints: 1
            maximumTouchPoints: 1
            onTouchUpdated: function (touchPoints) {
                if (touchPoints.length > 0) {
                    if (!tbtn.isPressed) {
                        tbtn.isPressed = true;
                        if (root.backend)
                            root.backend.laptopSetPointerButton(tbtn.buttonIndex, true);
                    }
                } else {
                    tbtn.releaseButton();
                }
            }
            onCanceled: tbtn.releaseButton()
        }
    }
}
