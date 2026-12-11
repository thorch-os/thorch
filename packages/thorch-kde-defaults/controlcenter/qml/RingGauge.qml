// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

Item {
    id: root

    property string valueText: "0"
    property string unitText: ""
    property string labelText: "METRIC"
    property real progress: 0
    property color accentColor: "#3B82F6"
    property color trackColor: "#242B35"
    property color valueColor: "#F2F5F9"
    property color mutedColor: "#9AA4B2"

    implicitWidth: 82
    implicitHeight: 96
    onProgressChanged: ringCanvas.requestPaint()
    onAccentColorChanged: ringCanvas.requestPaint()
    onTrackColorChanged: ringCanvas.requestPaint()

    Item {
        id: ringBox

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(0, Math.min(parent.width - 6, parent.height - 20))
        height: width

        Canvas {
            id: ringCanvas

            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                const w = width;
                const h = height;
                ctx.reset();
                ctx.clearRect(0, 0, w, h);
                const cx = w / 2;
                const cy = h / 2;
                const lineW = Math.max(4, Math.round(w * 0.095));
                const radius = (Math.min(w, h) - lineW) / 2 - 2;
                if (radius <= 0)
                    return;

                const startAngle = -Math.PI / 2;
                const clamped = Math.max(0, Math.min(1, root.progress));
                ctx.lineCap = "round";
                ctx.lineWidth = lineW;
                ctx.beginPath();
                ctx.strokeStyle = root.trackColor;
                ctx.arc(cx, cy, radius, 0, Math.PI * 2);
                ctx.stroke();
                if (clamped > 0.01) {
                    ctx.beginPath();
                    ctx.strokeStyle = root.accentColor;
                    ctx.arc(cx, cy, radius, startAngle, startAngle + clamped * Math.PI * 2);
                    ctx.stroke();
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: 0

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.valueText
                color: root.valueColor
                font.pixelSize: Math.max(14, Math.round(ringBox.width * 0.22))
                font.bold: true
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.unitText
                color: root.mutedColor
                font.pixelSize: Math.max(10, Math.round(ringBox.width * 0.12))
                font.weight: Font.Medium
            }
        }
    }

    Text {
        anchors.top: ringBox.bottom
        anchors.topMargin: 4
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.labelText
        color: root.mutedColor
        font.pixelSize: 12
        font.weight: Font.DemiBold
        font.letterSpacing: 0.5
    }
}
