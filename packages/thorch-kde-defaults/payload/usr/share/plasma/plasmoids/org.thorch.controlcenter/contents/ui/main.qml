// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.thorch.controlcenter 1.0

PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    Layout.minimumWidth: 520
    Layout.minimumHeight: 420

    ControlBackend {
        id: widgetBackend
        active: root.expanded
    }

    fullRepresentation: Item {
        implicitWidth: 620
        implicitHeight: 512

        ControlDashboard {
            id: dashboard
            anchors.fill: parent
            isOverlay: false
            backend: widgetBackend
            onTabSelected: idx => {
                dashboard.currentTab = idx;
            }
        }
    }
}
