// SPDX-License-Identifier: GPL-3.0-only

import QtQuick
import QtQuick.Window
import QtQuick.VirtualKeyboard
import QtQuick.VirtualKeyboard.Components

Key {
    id: keyItem

    property int thorchAccent: 1

    displayText: "Hide"
    noKeyEvent: true
    functionKey: true

    onClicked: {
        const targetWindow = keyItem.Window.window;
        const hideFn = targetWindow ? targetWindow["hideKeyboard"] : null;
        if (typeof hideFn === "function") {
            hideFn.call(targetWindow);
        } else {
            keyboard.doKeyboardFunction(QtVirtualKeyboard.KeyboardFunction.HideInputPanel);
        }
    }
}
