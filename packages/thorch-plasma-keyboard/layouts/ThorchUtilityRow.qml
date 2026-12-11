// SPDX-License-Identifier: GPL-3.0-only

import QtQuick
import QtQuick.VirtualKeyboard.Components

KeyboardRow {
    property string leftPageTarget: "symbols"
    property string leftPageObjectName: "thorchSymbolsPageKey"

    objectName: "thorchUtilityRow"

    ThorchPageKey {
        objectName: parent.leftPageObjectName
        targetPage: parent.leftPageTarget
        weight: 11
    }

    ThorchModifierKey {
        objectName: "thorchControlModifierKey"
        modifier: Qt.ControlModifier
        displayText: "Ctrl"
        weight: 9
    }

    ThorchModifierKey {
        objectName: "thorchAltModifierKey"
        modifier: Qt.AltModifier
        displayText: "Alt"
        weight: 8
    }

    ThorchKey {
        objectName: "thorchSpaceKey"
        key: Qt.Key_Space
        baseText: " "
        displayText: "Space"
        repeat: true
        weight: 29
    }

    ThorchPageKey {
        objectName: "thorchNavigationPageKey"
        targetPage: "navigation"
        weight: 9
    }

    ThorchSwapScreenKey {
        objectName: "thorchSwapScreenKey"
        weight: 8
    }

    ThorchSettingsKey {
        objectName: "thorchKeyboardSettingsKey"
        weight: 7
    }

    ThorchHideKey {
        objectName: "thorchHideKey"
        weight: 8
    }

    ThorchKey {
        objectName: "thorchEnterKey"
        key: Qt.Key_Return
        displayText: "Enter"
        functionKey: true
        weight: 11
        thorchAccent: 2
    }
}
