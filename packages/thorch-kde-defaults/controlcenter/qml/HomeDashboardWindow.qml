// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import org.thorch.controlcenter 1.0

Window {
    id: homeWindow

    width: 620
    height: 512
    visible: false
    color: thorchShell.backend.surfaceCanvas
    title: "Thorch Bottom Dashboard"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    ControlDashboard {
        anchors.fill: parent
        isOverlay: false
        shellVisible: homeWindow.visible
        backend: thorchShell.backend
        currentTab: thorchShell.currentTab
        onTabSelected: function (idx) {
            thorchShell.currentTab = idx;
        }
    }
}
