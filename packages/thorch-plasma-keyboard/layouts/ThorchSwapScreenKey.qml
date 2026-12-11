// SPDX-License-Identifier: GPL-3.0-only

import QtQuick
import QtQuick.Window
import QtQuick.VirtualKeyboard.Components

Key {
    id: keyItem

    property int thorchAccent: 1

    displayText: "⇅"
    noKeyEvent: true
    functionKey: true

    onClicked: {
        const targetWindow = keyItem.Window.window;
        const swapFn = targetWindow ? targetWindow["swapPanelOutput"] : null;
        if (typeof swapFn === "function") {
            swapFn.call(targetWindow);
        }
    }
}
