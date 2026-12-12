// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: root

    property var backend
    readonly property color bgCard: backend ? backend.surfaceCard : "#1B2028"
    readonly property color bgElevated: backend ? backend.surfaceElevated : "#242B35"
    readonly property color borderSubtle: backend ? backend.borderHairline : "#2E3745"
    readonly property color fgPrimary: backend ? backend.textPrimary : "#F2F5F9"
    readonly property color fgMuted: backend ? backend.textMuted : "#9AA4B2"
    readonly property color accent: backend ? backend.accentColor : "#3B82F6"
    readonly property color accentSoft: backend ? backend.accentSoftColor : Qt.rgba(0.23, 0.51, 0.96, 0.2)
    readonly property bool isLight: backend ? backend.isLightTheme : false
    readonly property color colGreen: "#10B981"
    readonly property color colAmber: "#F59E0B"
    readonly property color colDanger: "#EF4444"
    readonly property color colCyan: "#0EA5E9"
    readonly property color colPurple: "#8B6CF6"

    signal openSystemSection(string sectionId)

    function perfLabel(mode) {
        if (mode === "eco")
            return "Eco";

        if (mode === "performance")
            return "Perf";

        if (mode === "max")
            return "Max";

        if (mode === "custom")
            return "Custom";

        return "Balanced";
    }

    function fanLabel(mode) {
        if (mode === "quiet")
            return "Quiet";

        if (mode === "aggressive")
            return "Max";

        return "Auto";
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // ====================================================================
        // ROW 1: LIVE COMPUTE SPARKLINES (CPU & GPU)
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 148
            spacing: 8

            // CPU Telemetry Card
            Rectangle {
                readonly property int utilPct: root.backend ? Math.round(root.backend.cpuUtilRatio * 100) : 0

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "CPU"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        StatusBadge {
                            text: parent.parent.parent.utilPct + "%"
                            badgeColor: root.accent
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (root.backend ? root.backend.cpuFreqGhz.toFixed(2) : "0.00") + " GHz"
                            color: root.fgPrimary
                            font.pixelSize: 16
                            font.bold: true
                        }
                    }

                    SparklineChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        samples: root.backend ? root.backend.cpuHistory : []
                        lineColor: root.accent
                        gridColor: root.borderSubtle
                    }

                    // SM8550 Silver / Gold / Prime cluster clocks
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        ClusterPill {
                            Layout.fillWidth: true
                            tag: "S"
                            freqGhz: root.backend ? root.backend.cpuSilverGhz : 0
                        }

                        ClusterPill {
                            Layout.fillWidth: true
                            tag: "G"
                            freqGhz: root.backend ? root.backend.cpuGoldGhz : 0
                        }

                        ClusterPill {
                            Layout.fillWidth: true
                            tag: "P"
                            freqGhz: root.backend ? root.backend.cpuPrimeGhz : 0
                        }
                    }
                }
            }

            // GPU Telemetry Card
            Rectangle {
                readonly property int gpuPct: (root.backend && root.backend.gpuMaxMhz > 0) ? Math.min(100, Math.round((root.backend.gpuFreqMhz * 100) / root.backend.gpuMaxMhz)) : 0

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "GPU"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        StatusBadge {
                            text: parent.parent.parent.gpuPct + "%"
                            badgeColor: root.colCyan
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (root.backend ? root.backend.gpuFreqMhz : 0) + " MHz"
                            color: root.fgPrimary
                            font.pixelSize: 16
                            font.bold: true
                        }
                    }

                    SparklineChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        samples: root.backend ? root.backend.gpuHistory : []
                        lineColor: root.colCyan
                        gridColor: root.borderSubtle
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: "Adreno 740 · cap " + (root.backend ? root.backend.gpuMaxMhz : 680) + " MHz"
                            color: root.fgMuted
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: perfChipTxt.implicitWidth + 12
                            radius: 7
                            color: root.bgElevated
                            border.color: root.borderSubtle
                            border.width: 1

                            Text {
                                id: perfChipTxt

                                anchors.centerIn: parent
                                text: root.perfLabel(root.backend ? root.backend.perfProfile : "balanced")
                                color: root.fgPrimary
                                font.pixelSize: 10
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend)
                                        root.backend.hapticClick();

                                    root.openSystemSection("performance");
                                }
                            }
                        }
                    }
                }
            }
        }

        // ====================================================================
        // ROW 2: DEDICATED BATTERY & POWER CARD + DEDICATED THERMALS & FAN CARD
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 148
            spacing: 8

            // Battery & Power Card (Dedicated — no Network mixed in)
            Rectangle {
                readonly property bool charging: root.backend ? root.backend.batteryCharging : false
                readonly property int pct: root.backend ? root.backend.batteryPercent : 100
                readonly property real watts: root.backend ? root.backend.powerWatts : 0
                readonly property color batAccent: charging ? root.colGreen : (pct <= 15 ? root.colDanger : root.colAmber)

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "BATTERY"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        StatusBadge {
                            text: parent.parent.parent.charging ? "Charging" : "Battery"
                            badgeColor: parent.parent.parent.batAccent
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            visible: root.backend ? root.backend.batteryEtaText.length > 0 : false
                            text: root.backend ? root.backend.batteryEtaText : ""
                            color: root.fgMuted
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: parent.parent.parent.pct + "%"
                            color: parent.parent.parent.charging ? root.colGreen : root.fgPrimary
                            font.pixelSize: 26
                            font.bold: true
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: false
                            spacing: 1

                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: (parent.parent.parent.parent.charging ? "+" : "") + Math.abs(parent.parent.parent.parent.watts).toFixed(1) + " W"
                                color: parent.parent.parent.parent.batAccent
                                font.pixelSize: 14
                                font.bold: true
                            }

                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: {
                                    const v = root.backend ? root.backend.batteryVoltageV : 0;
                                    const t = root.backend ? root.backend.batteryTempCelsius : 0;
                                    const parts = [];
                                    if (v > 0.1)
                                        parts.push(v.toFixed(2) + "V");

                                    if (t > 1)
                                        parts.push(t.toFixed(0) + "°C");

                                    return parts.join(" · ");
                                }
                                color: root.fgMuted
                                font.pixelSize: 10
                            }
                        }
                    }

                    // Slim charge level bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 5
                        radius: 2.5
                        color: root.bgElevated

                        Rectangle {
                            width: Math.max(6, Math.round(parent.width * Math.max(0, Math.min(1, parent.parent.parent.pct / 100))))
                            height: parent.height
                            radius: 2.5
                            color: parent.parent.parent.batAccent
                        }
                    }

                    SparklineChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        samples: root.backend ? root.backend.powerHistory : []
                        lineColor: parent.parent.batAccent
                        gridColor: root.borderSubtle
                    }
                }
            }

            // Thermals & Cooling Card (Pure Telemetry — Fan Config lives in System tab)
            Rectangle {
                readonly property int socTemp: root.backend ? root.backend.tempCelsius : 0
                readonly property color thermColor: socTemp >= 82 ? root.colDanger : (socTemp >= 68 ? root.colAmber : root.colGreen)
                readonly property string thermState: socTemp >= 82 ? "Hot" : (socTemp >= 68 ? "Warm" : "Cool")

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "THERMALS"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        StatusBadge {
                            text: parent.parent.parent.thermState
                            badgeColor: parent.parent.parent.thermColor
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        // Tappable fan profile chip -> jumps to System -> Cooling
                        Rectangle {
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: fanModeTxt.implicitWidth + 12
                            radius: 7
                            color: root.bgElevated
                            border.color: root.borderSubtle
                            border.width: 1

                            Text {
                                id: fanModeTxt

                                anchors.centerIn: parent
                                text: "Fan: " + root.fanLabel(root.backend ? root.backend.fanProfile : "moderate")
                                color: root.fgPrimary
                                font.pixelSize: 10
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (root.backend)
                                        root.backend.hapticClick();

                                    root.openSystemSection("cooling");
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: parent.parent.parent.socTemp + "°C"
                            color: root.fgPrimary
                            font.pixelSize: 26
                            font.bold: true
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: false
                            spacing: 1

                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: "Fan " + (root.backend ? root.backend.fanPercent : 0) + "%"
                                color: root.fgPrimary
                                font.pixelSize: 13
                                font.bold: true
                            }

                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: (root.backend ? root.backend.fanRpm : 0) + " RPM"
                                color: root.fgMuted
                                font.pixelSize: 10
                            }
                        }
                    }

                    // Slim thermal headroom bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 5
                        radius: 2.5
                        color: root.bgElevated

                        Rectangle {
                            width: Math.max(6, Math.round(parent.width * Math.max(0, Math.min(1, parent.parent.parent.socTemp / 95))))
                            height: parent.height
                            radius: 2.5
                            color: parent.parent.parent.thermColor
                        }
                    }

                    SparklineChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        samples: root.backend ? root.backend.tempHistory : []
                        lineColor: parent.parent.thermColor
                        gridColor: root.borderSubtle
                    }
                }
            }
        }

        // ====================================================================
        // ROW 3: MEMORY & STORAGE CARD + DEDICATED NETWORK CARD
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 126
            spacing: 8

            // Memory & Storage Card
            Rectangle {
                readonly property real ramFrac: (root.backend && root.backend.ramTotalGb > 0) ? Math.min(1, root.backend.ramUsedGb / root.backend.ramTotalGb) : 0
                readonly property real diskFrac: (root.backend && root.backend.storageTotalGb > 0) ? Math.min(1, root.backend.storageUsedGb / root.backend.storageTotalGb) : 0

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "MEMORY & DISK"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            visible: root.backend ? root.backend.uptimeText.length > 0 : false
                            text: "Up " + (root.backend ? root.backend.uptimeText : "")
                            color: root.fgMuted
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }

                    // RAM meter
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: "RAM"
                                color: root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Text {
                                visible: root.backend ? root.backend.swapUsedGb >= 0.05 : false
                                text: "· ZRAM " + (root.backend ? root.backend.swapUsedGb.toFixed(1) : "0.0") + "G"
                                color: root.fgMuted
                                font.pixelSize: 10
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            Text {
                                text: (root.backend ? root.backend.ramUsedGb.toFixed(1) : "0.0") + " / " + (root.backend ? root.backend.ramTotalGb.toFixed(1) : "0.0") + " GB"
                                color: root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            radius: 3
                            color: root.bgElevated

                            Rectangle {
                                width: Math.max(6, Math.round(parent.width * parent.parent.parent.parent.ramFrac))
                                height: parent.height
                                radius: 3
                                color: root.colGreen
                            }
                        }
                    }

                    // Disk meter
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: "Storage"
                                color: root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            Text {
                                text: (root.backend ? root.backend.storageUsedGb.toFixed(0) : "0") + " / " + (root.backend ? root.backend.storageTotalGb.toFixed(0) : "0") + " GB"
                                color: root.fgPrimary
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            radius: 3
                            color: root.bgElevated

                            Rectangle {
                                width: Math.max(6, Math.round(parent.width * parent.parent.parent.parent.diskFrac))
                                height: parent.height
                                radius: 3
                                color: root.colPurple
                            }
                        }
                    }
                }
            }

            // Dedicated Network Card
            Rectangle {
                readonly property bool online: root.backend ? (root.backend.netIpAddress.length > 0 || root.backend.wifiConnected) : false

                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: root.bgCard
                border.color: root.borderSubtle
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "NETWORK"
                            color: root.fgMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 0.8
                        }

                        Rectangle {
                            width: 7
                            height: 7
                            radius: 3.5
                            color: parent.parent.parent.online ? root.colGreen : root.fgMuted
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            text: {
                                if (!root.backend)
                                    return "Offline";

                                if (root.backend.wifiSsid.length > 0)
                                    return root.backend.wifiSsid;

                                if (root.backend.netIpAddress.length > 0)
                                    return root.backend.netIfaceName.length > 0 ? root.backend.netIfaceName : "Connected";

                                return "Offline";
                            }
                            color: root.fgPrimary
                            font.pixelSize: 11
                            font.bold: true
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 12
                            color: root.bgElevated
                            border.color: root.borderSubtle
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 2

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "↓ DOWN"
                                    color: root.colCyan
                                    font.pixelSize: 9
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.backend ? root.backend.netDownRateText : "0 KB/s"
                                    color: root.fgPrimary
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 12
                            color: root.bgElevated
                            border.color: root.borderSubtle
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 2

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "↑ UP"
                                    color: root.accent
                                    font.pixelSize: 9
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.backend ? root.backend.netUpRateText : "0 KB/s"
                                    color: root.fgPrimary
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: {
                            if (!root.backend || root.backend.netIpAddress.length === 0)
                                return "No active IPv4 address";

                            return (root.backend.netIfaceName.length > 0 ? (root.backend.netIfaceName + " · ") : "") + root.backend.netIpAddress;
                        }
                        color: root.fgMuted
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    component StatusBadge: Rectangle {
        property string text: ""
        property color badgeColor: root.accent

        Layout.preferredHeight: 19
        Layout.preferredWidth: badgeTxt.implicitWidth + 10
        radius: 7
        color: Qt.rgba(badgeColor.r, badgeColor.g, badgeColor.b, root.isLight ? 0.16 : 0.2)
        border.color: Qt.rgba(badgeColor.r, badgeColor.g, badgeColor.b, 0.5)
        border.width: 1

        Text {
            id: badgeTxt

            anchors.centerIn: parent
            text: parent.text
            color: root.isLight ? parent.badgeColor : root.fgPrimary
            font.pixelSize: 10
            font.bold: true
        }
    }

    component ClusterPill: Rectangle {
        property string tag: "S"
        property real freqGhz: 0

        Layout.preferredHeight: 21
        radius: 7
        color: root.bgElevated
        border.color: root.borderSubtle
        border.width: 1

        Row {
            anchors.centerIn: parent
            spacing: 4

            Text {
                text: parent.parent.tag
                color: root.accent
                font.pixelSize: 10
                font.bold: true
            }

            Text {
                text: parent.parent.freqGhz > 0 ? (parent.parent.freqGhz.toFixed(2) + "G") : "--"
                color: root.fgPrimary
                font.pixelSize: 10
                font.bold: true
            }
        }
    }

    component SparklineChart: Item {
        id: spark

        property var samples: []
        property color lineColor: root.accent
        property color gridColor: root.borderSubtle
        property var linePoints: []
        property var fillPoints: []
        property bool hasCurve: false
        property real headX: 0
        property real headY: 0

        function rebuildPath() {
            const w = width;
            const h = height;
            const count = (samples && samples.length !== undefined) ? samples.length : 0;
            if (!visible || w <= 4 || h <= 4 || count < 2) {
                hasCurve = false;
                linePoints = [];
                fillPoints = [];
                return;
            }
            const padTop = 3;
            const padBot = 2;
            const plotH = Math.max(4, h - padTop - padBot);
            const maxSlots = 36;
            const stepX = w / (maxSlots - 1);
            const startX = w - (count - 1) * stepX;

            const line = [];
            const area = [];
            area.push(Qt.point(startX, h));
            for (let i = 0; i < count; ++i) {
                const v = Math.max(0, Math.min(1, Number(samples[i]) || 0));
                const px = startX + i * stepX;
                const py = padTop + (1 - v) * plotH;
                const pt = Qt.point(px, py);
                line.push(pt);
                area.push(pt);
            }
            const lastPt = line[line.length - 1];
            area.push(Qt.point(lastPt.x, h));
            area.push(Qt.point(startX, h));
            headX = lastPt.x;
            headY = lastPt.y;
            linePoints = line;
            fillPoints = area;
            hasCurve = true;
        }

        clip: true
        onSamplesChanged: rebuildPath()
        onWidthChanged: rebuildPath()
        onHeightChanged: rebuildPath()
        onVisibleChanged: {
            if (visible)
                rebuildPath();
        }
        Component.onCompleted: rebuildPath()

        // Subtle mid & bottom gridlines (pure scene-graph Rectangles, instant theme sync)
        Rectangle {
            x: 0
            y: Math.round(parent.height * 0.5)
            width: parent.width
            height: 1
            color: Qt.rgba(spark.gridColor.r, spark.gridColor.g, spark.gridColor.b, 0.45)
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Qt.rgba(spark.gridColor.r, spark.gridColor.g, spark.gridColor.b, 0.45)
        }

        // Pure GPU vector curve + gradient fill (zero Canvas / QImage CPU rasterization)
        Shape {
            visible: spark.hasCurve
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"

                fillGradient: LinearGradient {
                    x1: 0
                    y1: 3
                    x2: 0
                    y2: spark.height

                    GradientStop {
                        position: 0
                        color: Qt.rgba(spark.lineColor.r, spark.lineColor.g, spark.lineColor.b, 0.34)
                    }

                    GradientStop {
                        position: 1
                        color: Qt.rgba(spark.lineColor.r, spark.lineColor.g, spark.lineColor.b, 0.02)
                    }
                }

                PathPolyline {
                    path: spark.fillPoints
                }
            }

            ShapePath {
                strokeColor: spark.lineColor
                strokeWidth: 2
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                capStyle: ShapePath.RoundCap

                PathPolyline {
                    path: spark.linePoints
                }
            }
        }

        // Crisp live head dot
        Rectangle {
            visible: spark.hasCurve
            x: spark.headX - 3
            y: spark.headY - 3
            width: 6
            height: 6
            radius: 3
            color: spark.lineColor
        }
    }
}
