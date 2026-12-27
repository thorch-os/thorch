import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import "components" as Components
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support 2.0 as P5Support

KCM.SimpleKCM {
    id: page

    property bool loading: true
    property bool actionRunning: false
    property bool preservePendingOnRefresh: false
    property string appliedSectionOnRefresh: ""
    property string actionError: ""
    property string statusError: ""
    property string pendingAction: ""
    property string pendingActionSection: ""
    readonly property var defaultPolicy0Khz: [307200, 441600, 556800, 672000, 787200, 902400, 1.0176e+06, 1.1328e+06, 1.248e+06, 1.3632e+06, 1.4592e+06, 1.5552e+06, 1.6704e+06, 1.7856e+06, 1.9008e+06, 2.016e+06]
    readonly property var defaultPolicy3Khz: [499200, 614400, 729600, 844800, 960000, 1.0752e+06, 1.2096e+06, 1.3248e+06, 1.44e+06, 1.5552e+06, 1.6704e+06, 1.8048e+06, 1.92e+06, 2.0544e+06, 2.1888e+06, 2.3232e+06, 2.4576e+06, 2.592e+06, 2.7072e+06, 2.8032e+06]
    readonly property var defaultPolicy7Khz: [595200, 729600, 864000, 979200, 1.1136e+06, 1.2288e+06, 1.3632e+06, 1.4784e+06, 1.6128e+06, 1.728e+06, 1.8432e+06, 1.9776e+06, 2.0928e+06, 2.2272e+06, 2.3616e+06, 2.4768e+06, 2.6112e+06, 2.7264e+06, 2.8416e+06, 2.9568e+06, 3.1872e+06]
    readonly property var defaultGpuMhz: [125, 220, 295, 348, 401, 475, 550, 615, 680]
    property var cpuAvailPolicy0: defaultPolicy0Khz
    property var cpuAvailPolicy3: defaultPolicy3Khz
    property var cpuAvailPolicy7: defaultPolicy7Khz
    property var gpuAvailMhz: defaultGpuMhz
    property string perfProfile: "balanced"
    property string cpuUnderclock: "small"
    property int cpuMaxPolicy0: 2.016e+06
    property int cpuMaxPolicy3: 2.3232e+06
    property int cpuMaxPolicy7: 2.4768e+06
    property int gpuMinMhz: 125
    property int gpuMaxMhz: 680
    property string scheduler: "lavd"
    property string cpuBoost: "1"
    property string cpuGovernor: "schedutil"
    property string gpuGovernor: "simple_ondemand"
    property string fanProfile: "moderate"
    property string fanSensorMode: "max"
    property string rgbMode: "battery"
    property int rgbBrightness: 255
    property int rgbStaticR: 0
    property int rgbStaticG: 128
    property int rgbStaticB: 255
    property int rgbGradientR2: 255
    property int rgbGradientG2: 0
    property int rgbGradientB2: 128
    property string rgbEffect: "breathing"
    property int rgbEffectSpeed: 5
    property string hapticsClicks: "1"
    property string hapticsStrength: "medium"
    property string pendingPerfProfile: "balanced"
    property string pendingCpuUnderclock: "small"
    property int pendingCpuMaxPolicy0: 2.016e+06
    property int pendingCpuMaxPolicy3: 2.3232e+06
    property int pendingCpuMaxPolicy7: 2.4768e+06
    property int pendingGpuMinMhz: 125
    property int pendingGpuMaxMhz: 680
    property string pendingScheduler: "lavd"
    property string pendingCpuBoost: "1"
    property string pendingCpuGovernor: "schedutil"
    property string pendingGpuGovernor: "simple_ondemand"
    property string pendingFanProfile: "moderate"
    property string pendingFanSensorMode: "max"
    property string pendingRgbMode: "battery"
    property int pendingRgbBrightness: 255
    property int pendingRgbStaticR: 0
    property int pendingRgbStaticG: 128
    property int pendingRgbStaticB: 255
    property int pendingRgbGradientR2: 255
    property int pendingRgbGradientG2: 0
    property int pendingRgbGradientB2: 128
    property string pendingRgbEffect: "breathing"
    property int pendingRgbEffectSpeed: 5
    property string pendingHapticsClicks: "1"
    property string pendingHapticsStrength: "medium"
    readonly property string controlCommand: "thorch-hardwarectl"
    readonly property string statusCommand: controlCommand + " status-json"
    readonly property string normalizedFanProfile: fanProfile === "auto" ? "moderate" : fanProfile
    readonly property bool profileDirty: pendingPerfProfile !== perfProfile
    readonly property bool clocksDirty: pendingCpuUnderclock !== cpuUnderclock || (pendingCpuUnderclock === "custom" && (pendingCpuMaxPolicy0 !== cpuMaxPolicy0 || pendingCpuMaxPolicy3 !== cpuMaxPolicy3 || pendingCpuMaxPolicy7 !== cpuMaxPolicy7))
    readonly property bool gpuClocksDirty: pendingGpuMinMhz !== gpuMinMhz || pendingGpuMaxMhz !== gpuMaxMhz
    readonly property bool schedulerDirty: pendingScheduler !== scheduler
    readonly property bool cpuDirty: pendingCpuBoost !== cpuBoost
    readonly property bool governorsDirty: pendingCpuGovernor !== cpuGovernor || pendingGpuGovernor !== gpuGovernor
    readonly property bool coolingDirty: pendingFanProfile !== normalizedFanProfile || pendingFanSensorMode !== fanSensorMode
    readonly property bool lightingDirty: pendingRgbMode !== rgbMode || pendingRgbBrightness !== rgbBrightness || pendingRgbStaticR !== rgbStaticR || pendingRgbStaticG !== rgbStaticG || pendingRgbStaticB !== rgbStaticB || pendingRgbGradientR2 !== rgbGradientR2 || pendingRgbGradientG2 !== rgbGradientG2 || pendingRgbGradientB2 !== rgbGradientB2 || pendingRgbEffect !== rgbEffect || pendingRgbEffectSpeed !== rgbEffectSpeed
    readonly property bool hapticsDirty: pendingHapticsClicks !== hapticsClicks || pendingHapticsStrength !== hapticsStrength
    readonly property bool rgbUsesPrimaryColor: pendingRgbMode === "static" || pendingRgbMode === "gradient" || (pendingRgbMode === "effect" && pendingRgbEffect !== "rainbow")
    readonly property bool rgbUsesSecondColor: pendingRgbMode === "gradient" || (pendingRgbMode === "effect" && (pendingRgbEffect === "wave" || pendingRgbEffect === "spiral"))

    function arrayOrDefault(candidate, fallback) {
        return Array.isArray(candidate) && candidate.length > 0 ? candidate : fallback;
    }

    function indexForValue(list, target) {
        if (!Array.isArray(list) || list.length === 0)
            return 0;

        let bestIdx = 0;
        let bestDiff = Math.abs(list[0] - target);
        for (let i = 1; i < list.length; ++i) {
            const diff = Math.abs(list[i] - target);
            if (diff < bestDiff) {
                bestDiff = diff;
                bestIdx = i;
            }
        }
        return bestIdx;
    }

    function formatKhz(khz) {
        if (khz >= 1e+06)
            return (khz / 1e+06).toFixed(2) + " GHz";

        return Math.round(khz / 1000) + " MHz";
    }

    function presetCpuTargets(preset, avail0, avail3, avail7, boostOn) {
        const p0Max = avail0[avail0.length - 1];
        const p3Max = avail3[avail3.length - 1];
        const p7Max = avail7[avail7.length - 1];
        switch (preset) {
        case "small":
            return [2.016e+06, 2.3232e+06, 2.4768e+06];
        case "medium":
            return [1.5552e+06, 2.0544e+06, 2.0928e+06];
        case "large":
            return [1.4592e+06, 1.7856e+06, 1.8432e+06];
        case "none":
        default:
            return [p0Max, p3Max, boostOn ? p7Max : 2.9568e+06];
        }
    }

    function parseStatus(stdout) {
        const payload = JSON.parse(stdout);
        const cpuAvailObj = payload.cpu_available_khz || {};
        cpuAvailPolicy0 = arrayOrDefault(cpuAvailObj.policy0, defaultPolicy0Khz);
        cpuAvailPolicy3 = arrayOrDefault(cpuAvailObj.policy3, defaultPolicy3Khz);
        cpuAvailPolicy7 = arrayOrDefault(cpuAvailObj.policy7, defaultPolicy7Khz);
        gpuAvailMhz = arrayOrDefault(payload.gpu_available_mhz, defaultGpuMhz);
        perfProfile = payload.perf_profile || "balanced";
        cpuUnderclock = payload.cpu_underclock || "small";
        const presetTargets = presetCpuTargets(cpuUnderclock, cpuAvailPolicy0, cpuAvailPolicy3, cpuAvailPolicy7, payload.cpu_boost_enabled !== false);
        const curMaxObj = payload.cpu_current_max_khz || {};
        const p0Cfg = Number(payload.cpu_max_policy0 || 0);
        const p3Cfg = Number(payload.cpu_max_policy3 || 0);
        const p7Cfg = Number(payload.cpu_max_policy7 || 0);
        cpuMaxPolicy0 = p0Cfg > 0 ? p0Cfg : Number(curMaxObj.policy0 || presetTargets[0]);
        cpuMaxPolicy3 = p3Cfg > 0 ? p3Cfg : Number(curMaxObj.policy3 || presetTargets[1]);
        cpuMaxPolicy7 = p7Cfg > 0 ? p7Cfg : Number(curMaxObj.policy7 || presetTargets[2]);
        const gMinCfg = Number(payload.gpu_min_mhz || 0);
        const gMaxCfg = Number(payload.gpu_max_mhz || 0);
        const gpuCurObj = payload.gpu_current_mhz || {};
        gpuMinMhz = gMinCfg > 0 ? gMinCfg : Number(gpuCurObj.min || gpuAvailMhz[0]);
        gpuMaxMhz = gMaxCfg > 0 ? gMaxCfg : Number(gpuCurObj.max || gpuAvailMhz[gpuAvailMhz.length - 1]);
        scheduler = payload.scheduler;
        cpuBoost = payload.cpu_boost_enabled ? "1" : "0";
        cpuGovernor = payload.cpu_governor;
        gpuGovernor = payload.gpu_governor;
        fanProfile = payload.fan_profile;
        fanSensorMode = payload.fan_sensor_mode;
        rgbMode = payload.rgb_mode;
        rgbBrightness = payload.rgb_brightness;
        rgbStaticR = payload.rgb_static_r;
        rgbStaticG = payload.rgb_static_g;
        rgbStaticB = payload.rgb_static_b;
        rgbGradientR2 = payload.rgb_gradient_r2 ?? 255;
        rgbGradientG2 = payload.rgb_gradient_g2 ?? 0;
        rgbGradientB2 = payload.rgb_gradient_b2 ?? 128;
        rgbEffect = payload.rgb_effect || "breathing";
        rgbEffectSpeed = payload.rgb_effect_speed || 5;
        hapticsClicks = payload.haptics_clicks_enabled === false ? "0" : "1";
        hapticsStrength = payload.haptics_strength || "medium";
        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "clocks" || appliedSectionOnRefresh === "gpuClocks" || appliedSectionOnRefresh === "cpu" || appliedSectionOnRefresh === "governors")
            pendingPerfProfile = perfProfile;

        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "clocks") {
            pendingCpuUnderclock = cpuUnderclock;
            pendingCpuMaxPolicy0 = cpuMaxPolicy0;
            pendingCpuMaxPolicy3 = cpuMaxPolicy3;
            pendingCpuMaxPolicy7 = cpuMaxPolicy7;
        }
        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "gpuClocks") {
            pendingGpuMinMhz = gpuMinMhz;
            pendingGpuMaxMhz = gpuMaxMhz;
        }
        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "scheduler")
            pendingScheduler = scheduler;

        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "cpu")
            pendingCpuBoost = cpuBoost;

        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "governors") {
            pendingCpuGovernor = cpuGovernor;
            pendingGpuGovernor = gpuGovernor;
        }
        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "profile" || appliedSectionOnRefresh === "cooling") {
            pendingFanProfile = fanProfile === "auto" ? "moderate" : fanProfile;
            pendingFanSensorMode = fanSensorMode;
        }
        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "lighting")
            revertLighting();

        if (!preservePendingOnRefresh || appliedSectionOnRefresh === "haptics") {
            pendingHapticsClicks = hapticsClicks;
            pendingHapticsStrength = hapticsStrength;
        }
        preservePendingOnRefresh = false;
        appliedSectionOnRefresh = "";
    }

    function refreshStatus(preservePending, appliedSection) {
        preservePendingOnRefresh = preservePending === true;
        appliedSectionOnRefresh = preservePendingOnRefresh ? (appliedSection || "") : "";
        if (loading)
            statusError = "";

        statusSource.connectSource(statusCommand);
    }

    function runAction(command, actionName, actionSection) {
        actionError = "";
        actionRunning = true;
        pendingAction = actionName;
        pendingActionSection = actionSection;
        actionTimeoutTimer.restart();
        actionSource.connectSource(command);
    }

    function saveProfile() {
        runAction(controlCommand + " set profile " + pendingPerfProfile, qsTr("performance profile"), "profile");
    }

    function saveClocks() {
        if (pendingCpuUnderclock === "custom")
            runAction(controlCommand + " set cpu-clocks " + pendingCpuMaxPolicy0 + " " + pendingCpuMaxPolicy3 + " " + pendingCpuMaxPolicy7, qsTr("CPU cluster clocks"), "clocks");
        else
            runAction(controlCommand + " set cpu-underclock " + pendingCpuUnderclock, qsTr("CPU clock preset"), "clocks");
    }

    function saveGpuClocks() {
        runAction(controlCommand + " set gpu-clocks " + pendingGpuMinMhz + " " + pendingGpuMaxMhz, qsTr("GPU clocks"), "gpuClocks");
    }

    function saveCpu() {
        runAction(controlCommand + " set cpu-boost " + (pendingCpuBoost === "1" ? "on" : "off"), qsTr("CPU boost"), "cpu");
    }

    function saveScheduler() {
        runAction(controlCommand + " set scheduler " + pendingScheduler, qsTr("game scheduler"), "scheduler");
    }

    function saveGovernors() {
        runAction(controlCommand + " set governors " + pendingCpuGovernor + " " + pendingGpuGovernor, qsTr("governors"), "governors");
    }

    function saveCooling() {
        runAction(controlCommand + " set fan-state " + pendingFanProfile + " " + pendingFanSensorMode, qsTr("cooling"), "cooling");
    }

    function saveLighting() {
        runAction(controlCommand + " set rgb-state " + pendingRgbMode + " " + pendingRgbBrightness + " " + pendingRgbStaticR + " " + pendingRgbStaticG + " " + pendingRgbStaticB + " " + pendingRgbGradientR2 + " " + pendingRgbGradientG2 + " " + pendingRgbGradientB2 + " " + pendingRgbEffect + " " + pendingRgbEffectSpeed, qsTr("lighting"), "lighting");
    }

    function saveHaptics() {
        runAction(controlCommand + " set haptics-state " + (pendingHapticsClicks === "1" ? "on" : "off") + " " + pendingHapticsStrength, qsTr("haptics"), "haptics");
    }

    function revertProfile() {
        pendingPerfProfile = perfProfile;
    }

    function revertClocks() {
        pendingCpuUnderclock = cpuUnderclock;
        pendingCpuMaxPolicy0 = cpuMaxPolicy0;
        pendingCpuMaxPolicy3 = cpuMaxPolicy3;
        pendingCpuMaxPolicy7 = cpuMaxPolicy7;
    }

    function revertGpuClocks() {
        pendingGpuMinMhz = gpuMinMhz;
        pendingGpuMaxMhz = gpuMaxMhz;
    }

    function revertCpu() {
        pendingCpuBoost = cpuBoost;
    }

    function revertScheduler() {
        pendingScheduler = scheduler;
    }

    function revertGovernors() {
        pendingCpuGovernor = cpuGovernor;
        pendingGpuGovernor = gpuGovernor;
    }

    function revertCooling() {
        pendingFanProfile = normalizedFanProfile;
        pendingFanSensorMode = fanSensorMode;
    }

    function revertLighting() {
        pendingRgbMode = rgbMode;
        pendingRgbBrightness = rgbBrightness;
        pendingRgbStaticR = rgbStaticR;
        pendingRgbStaticG = rgbStaticG;
        pendingRgbStaticB = rgbStaticB;
        pendingRgbGradientR2 = rgbGradientR2;
        pendingRgbGradientG2 = rgbGradientG2;
        pendingRgbGradientB2 = rgbGradientB2;
        pendingRgbEffect = rgbEffect;
        pendingRgbEffectSpeed = rgbEffectSpeed;
    }

    function revertHaptics() {
        pendingHapticsClicks = hapticsClicks;
        pendingHapticsStrength = hapticsStrength;
    }

    title: qsTr("Thorch Hardware")
    Component.onCompleted: refreshStatus(false)

    Timer {
        id: actionTimeoutTimer

        interval: 20000
        repeat: false
        onTriggered: {
            if (page.actionRunning) {
                page.actionRunning = false;
                page.actionError = qsTr("Timed out waiting for %1 to finish.").arg(page.pendingAction);
                page.refreshStatus(true, "");
            }
        }
    }

    P5Support.DataSource {
        id: statusSource

        engine: "executable"
        onNewData: (sourceName, data) => {
            disconnectSource(sourceName);
            page.loading = false;
            if (data.stdout === undefined || data.stdout.trim().length === 0) {
                page.statusError = qsTr("Could not read current hardware settings.");
                return;
            }
            try {
                page.parseStatus(data.stdout.trim());
                page.statusError = "";
            } catch (error) {
                page.statusError = qsTr("Hardware settings output could not be parsed.");
            }
        }
    }

    P5Support.DataSource {
        id: actionSource

        engine: "executable"
        onNewData: (sourceName, data) => {
            disconnectSource(sourceName);
            actionTimeoutTimer.stop();
            page.actionRunning = false;
            const exitCode = data["exit code"] !== undefined ? Number(data["exit code"]) : 0;
            if (exitCode !== 0) {
                const stderrText = data.stderr !== undefined ? data.stderr.trim() : "";
                page.actionError = stderrText.length > 0 ? stderrText : qsTr("Updating %1 did not complete.").arg(page.pendingAction);
            } else {
                page.actionError = "";
            }
            page.refreshStatus(true, exitCode === 0 ? page.pendingActionSection : "");
        }
    }

    ColumnLayout {
        width: Math.min(page.availableWidth, Kirigami.Units.gridUnit * 38)
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true

            QQC2.Label {
                Layout.fillWidth: true
                color: Kirigami.Theme.disabledTextColor
                text: qsTr("Defaults apply at boot. Changes here persist and take effect right away.")
                wrapMode: Text.Wrap
            }

            QQC2.Button {
                icon.name: "view-refresh"
                text: qsTr("Refresh")
                onClicked: page.refreshStatus(false)
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            text: page.statusError.length > 0 ? page.statusError : page.actionError
            type: Kirigami.MessageType.Error
            visible: text.length > 0
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            text: qsTr("Saving %1…").arg(page.pendingAction)
            type: Kirigami.MessageType.Information
            visible: page.actionRunning
        }

        Components.SectionBlock {
            title: qsTr("Performance profile")
            description: qsTr("One-tap SM8550 clock, governor, GPU, and fan presets matching Armada & Pocknix.")

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 34 ? 4 : 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingPerfProfile
                    description: qsTr("1.84 GHz · 550 MHz · Quiet")
                    optionValue: "eco"
                    text: qsTr("Eco")
                    onClicked: page.pendingPerfProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingPerfProfile
                    description: qsTr("2.48 GHz · 680 MHz · Daily")
                    optionValue: "balanced"
                    text: qsTr("Balanced")
                    onClicked: page.pendingPerfProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingPerfProfile
                    description: qsTr("3.19 GHz · 680 MHz · Aggro")
                    optionValue: "performance"
                    text: qsTr("Performance")
                    onClicked: page.pendingPerfProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingPerfProfile
                    description: qsTr("Locked Boost & GPU 680 MHz")
                    optionValue: "max"
                    text: qsTr("Max")
                    onClicked: page.pendingPerfProfile = optionValue
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                color: Kirigami.Theme.disabledTextColor
                text: qsTr("Active caps: Little %1 · Big %2 · Prime %3 · GPU %4–%5 MHz").arg(page.formatKhz(page.cpuMaxPolicy0)).arg(page.formatKhz(page.cpuMaxPolicy3)).arg(page.formatKhz(page.cpuMaxPolicy7)).arg(page.gpuMinMhz).arg(page.gpuMaxMhz)
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.Label {
                    Layout.fillWidth: true
                    color: Kirigami.Theme.highlightColor
                    text: qsTr("Custom profile active (clocks/governors manually tuned)")
                    visible: page.pendingPerfProfile === "custom"
                    wrapMode: Text.Wrap
                }

                Item {
                    Layout.fillWidth: true
                    visible: page.pendingPerfProfile !== "custom"
                }

                QQC2.Button {
                    enabled: page.profileDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertProfile()
                }

                QQC2.Button {
                    enabled: page.profileDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Apply profile")
                    onClicked: page.saveProfile()
                }
            }
        }

        Components.SectionBlock {
            title: qsTr("CPU & GPU clocks")
            description: qsTr("Tune SM8550 cluster underclock levels, per-cluster caps, and Adreno 740 clock range.")

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("CPU clock level")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 34 ? 5 : 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingCpuUnderclock
                    description: qsTr("3.19 GHz")
                    optionValue: "none"
                    text: qsTr("Stock / Boost")
                    onClicked: page.pendingCpuUnderclock = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuUnderclock
                    description: qsTr("2.48 GHz")
                    optionValue: "small"
                    text: qsTr("Small UC")
                    onClicked: page.pendingCpuUnderclock = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuUnderclock
                    description: qsTr("2.09 GHz")
                    optionValue: "medium"
                    text: qsTr("Medium UC")
                    onClicked: page.pendingCpuUnderclock = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuUnderclock
                    description: qsTr("1.84 GHz")
                    optionValue: "large"
                    text: qsTr("Large UC")
                    onClicked: page.pendingCpuUnderclock = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuUnderclock
                    description: qsTr("Per-cluster")
                    optionValue: "custom"
                    text: qsTr("Custom")
                    onClicked: page.pendingCpuUnderclock = optionValue
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                visible: page.pendingCpuUnderclock === "custom"

                RowLayout {
                    Layout.fillWidth: true

                    QQC2.Label {
                        Layout.fillWidth: true
                        font.bold: true
                        text: qsTr("Little cluster max (CPU 0–2)")
                    }

                    QQC2.Label {
                        text: page.formatKhz(page.pendingCpuMaxPolicy0)
                    }
                }

                QQC2.Slider {
                    id: policy0Slider

                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(0, page.cpuAvailPolicy0.length - 1)
                    stepSize: 1
                    onMoved: page.pendingCpuMaxPolicy0 = page.cpuAvailPolicy0[Math.round(value)]

                    Binding {
                        target: policy0Slider
                        property: "value"
                        value: page.indexForValue(page.cpuAvailPolicy0, page.pendingCpuMaxPolicy0)
                        when: !policy0Slider.pressed
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    QQC2.Label {
                        Layout.fillWidth: true
                        font.bold: true
                        text: qsTr("Big cluster max (CPU 3–6)")
                    }

                    QQC2.Label {
                        text: page.formatKhz(page.pendingCpuMaxPolicy3)
                    }
                }

                QQC2.Slider {
                    id: policy3Slider

                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(0, page.cpuAvailPolicy3.length - 1)
                    stepSize: 1
                    onMoved: page.pendingCpuMaxPolicy3 = page.cpuAvailPolicy3[Math.round(value)]

                    Binding {
                        target: policy3Slider
                        property: "value"
                        value: page.indexForValue(page.cpuAvailPolicy3, page.pendingCpuMaxPolicy3)
                        when: !policy3Slider.pressed
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    QQC2.Label {
                        Layout.fillWidth: true
                        font.bold: true
                        text: qsTr("Prime core max (CPU 7)")
                    }

                    QQC2.Label {
                        text: page.formatKhz(page.pendingCpuMaxPolicy7) + (page.pendingCpuMaxPolicy7 >= 3.1e+06 ? qsTr(" (Boost)") : "")
                    }
                }

                QQC2.Slider {
                    id: policy7Slider

                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(0, page.cpuAvailPolicy7.length - 1)
                    stepSize: 1
                    onMoved: page.pendingCpuMaxPolicy7 = page.cpuAvailPolicy7[Math.round(value)]

                    Binding {
                        target: policy7Slider
                        property: "value"
                        value: page.indexForValue(page.cpuAvailPolicy7, page.pendingCpuMaxPolicy7)
                        when: !policy7Slider.pressed
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.clocksDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertClocks()
                }

                QQC2.Button {
                    enabled: page.clocksDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveClocks()
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("GPU clock range (Adreno 740)")
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.Label {
                    Layout.fillWidth: true
                    text: qsTr("GPU minimum clock")
                }

                QQC2.Label {
                    font.bold: true
                    text: page.pendingGpuMinMhz + " MHz"
                }
            }

            QQC2.Slider {
                id: gpuMinSlider

                Layout.fillWidth: true
                from: 0
                to: Math.max(0, page.gpuAvailMhz.length - 1)
                stepSize: 1
                onMoved: {
                    const nextMin = page.gpuAvailMhz[Math.round(value)];
                    page.pendingGpuMinMhz = nextMin;
                    if (nextMin > page.pendingGpuMaxMhz)
                        page.pendingGpuMaxMhz = nextMin;
                }

                Binding {
                    target: gpuMinSlider
                    property: "value"
                    value: page.indexForValue(page.gpuAvailMhz, page.pendingGpuMinMhz)
                    when: !gpuMinSlider.pressed
                }
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.Label {
                    Layout.fillWidth: true
                    text: qsTr("GPU maximum clock")
                }

                QQC2.Label {
                    font.bold: true
                    text: page.pendingGpuMaxMhz + " MHz"
                }
            }

            QQC2.Slider {
                id: gpuMaxSlider

                Layout.fillWidth: true
                from: 0
                to: Math.max(0, page.gpuAvailMhz.length - 1)
                stepSize: 1
                onMoved: {
                    const nextMax = page.gpuAvailMhz[Math.round(value)];
                    page.pendingGpuMaxMhz = nextMax;
                    if (nextMax < page.pendingGpuMinMhz)
                        page.pendingGpuMinMhz = nextMax;
                }

                Binding {
                    target: gpuMaxSlider
                    property: "value"
                    value: page.indexForValue(page.gpuAvailMhz, page.pendingGpuMaxMhz)
                    when: !gpuMaxSlider.pressed
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.gpuClocksDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertGpuClocks()
                }

                QQC2.Button {
                    enabled: page.gpuClocksDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveGpuClocks()
                }
            }
        }

        Components.SectionBlock {
            title: qsTr("Performance")
            description: qsTr("Choose the game scheduler, CPU boost, and default CPU/GPU governors.")

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Game scheduler")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 20 ? 2 : 1
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingScheduler
                    description: qsTr("Smoother frame pacing")
                    optionValue: "lavd"
                    text: qsTr("LAVD")
                    onClicked: page.pendingScheduler = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingScheduler
                    description: qsTr("Kernel default")
                    optionValue: "regular"
                    text: qsTr("Regular")
                    onClicked: page.pendingScheduler = optionValue
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.schedulerDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertScheduler()
                }

                QQC2.Button {
                    enabled: page.schedulerDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveScheduler()
                }
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.Label {
                    Layout.fillWidth: true
                    text: qsTr("CPU boost (3.19 GHz prime OPP)")
                    wrapMode: Text.Wrap
                }

                QQC2.Switch {
                    checked: page.pendingCpuBoost === "1"
                    onToggled: page.pendingCpuBoost = checked ? "1" : "0"
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.cpuDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertCpu()
                }

                QQC2.Button {
                    enabled: page.cpuDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveCpu()
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("CPU governor")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 28 ? 3 : 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingCpuGovernor
                    description: qsTr("Max clocks")
                    optionValue: "performance"
                    text: qsTr("Performance")
                    onClicked: page.pendingCpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuGovernor
                    description: qsTr("Scheduler")
                    optionValue: "schedutil"
                    text: qsTr("Schedutil")
                    onClicked: page.pendingCpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuGovernor
                    description: qsTr("Load-based")
                    optionValue: "ondemand"
                    text: qsTr("Ondemand")
                    onClicked: page.pendingCpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuGovernor
                    description: qsTr("Low clocks")
                    optionValue: "powersave"
                    text: qsTr("Powersave")
                    onClicked: page.pendingCpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingCpuGovernor
                    description: qsTr("No write")
                    optionValue: "auto"
                    text: qsTr("Auto")
                    onClicked: page.pendingCpuGovernor = optionValue
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("GPU governor")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 28 ? 3 : 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingGpuGovernor
                    description: qsTr("Max clocks")
                    optionValue: "performance"
                    text: qsTr("Performance")
                    onClicked: page.pendingGpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingGpuGovernor
                    description: qsTr("Load-based")
                    optionValue: "simple_ondemand"
                    text: qsTr("Ondemand")
                    onClicked: page.pendingGpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingGpuGovernor
                    description: qsTr("Low clocks")
                    optionValue: "powersave"
                    text: qsTr("Powersave")
                    onClicked: page.pendingGpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingGpuGovernor
                    description: qsTr("Manual")
                    optionValue: "userspace"
                    text: qsTr("Userspace")
                    onClicked: page.pendingGpuGovernor = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingGpuGovernor
                    description: qsTr("No write")
                    optionValue: "auto"
                    text: qsTr("Auto")
                    onClicked: page.pendingGpuGovernor = optionValue
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.governorsDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertGovernors()
                }

                QQC2.Button {
                    enabled: page.governorsDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveGovernors()
                }
            }
        }

        Components.SectionBlock {
            title: qsTr("Cooling")
            description: qsTr("Set how quickly the fan reacts and which thermal reading drives the profile.")

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Fan profile")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 34 ? 4 : 2
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingFanProfile
                    description: qsTr("Later ramp")
                    optionValue: "quiet"
                    text: qsTr("Quiet")
                    onClicked: page.pendingFanProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingFanProfile
                    description: qsTr("Balanced")
                    optionValue: "moderate"
                    text: qsTr("Balanced")
                    onClicked: page.pendingFanProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingFanProfile
                    description: qsTr("Earlier cooling")
                    optionValue: "aggressive"
                    text: qsTr("Aggressive")
                    onClicked: page.pendingFanProfile = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingFanProfile
                    description: qsTr("Config thresholds")
                    optionValue: "custom"
                    text: qsTr("Custom")
                    onClicked: page.pendingFanProfile = optionValue
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Temperature source")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 20 ? 2 : 1
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingFanSensorMode
                    description: qsTr("Hottest sensor wins")
                    optionValue: "max"
                    text: qsTr("Hottest")
                    onClicked: page.pendingFanSensorMode = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingFanSensorMode
                    description: qsTr("Average temperature")
                    optionValue: "average"
                    text: qsTr("Average")
                    onClicked: page.pendingFanSensorMode = optionValue
                }
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                text: qsTr("Custom fan thresholds still live in /etc/thorch/hardware.conf for now.")
                type: Kirigami.MessageType.Information
                visible: page.pendingFanProfile === "custom"
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.coolingDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertCooling()
                }

                QQC2.Button {
                    enabled: page.coolingDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveCooling()
                }
            }
        }

        Components.SectionBlock {
            title: qsTr("Lighting")
            description: qsTr("Control the Thor stick LEDs without fighting later user changes.")

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Mode")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 28 ? 3 : 1
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingRgbMode
                    description: qsTr("LEDs dark")
                    optionValue: "off"
                    text: qsTr("Off")
                    onClicked: page.pendingRgbMode = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingRgbMode
                    description: qsTr("Battery status")
                    optionValue: "battery"
                    text: qsTr("Battery")
                    onClicked: page.pendingRgbMode = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingRgbMode
                    description: qsTr("Manual color")
                    optionValue: "static"
                    text: qsTr("Static")
                    onClicked: page.pendingRgbMode = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingRgbMode
                    description: qsTr("Blend two colors")
                    optionValue: "gradient"
                    text: qsTr("Gradient")
                    onClicked: page.pendingRgbMode = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingRgbMode
                    description: qsTr("Animated")
                    optionValue: "effect"
                    text: qsTr("Effect")
                    onClicked: page.pendingRgbMode = optionValue
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Brightness")
            }

            Components.ColorChannelControl {
                accentColor: Kirigami.Theme.highlightColor
                label: qsTr("LED brightness")
                value: page.pendingRgbBrightness
                onValueEdited: value => {
                    return page.pendingRgbBrightness = value;
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                visible: page.pendingRgbMode === "effect"

                QQC2.Label {
                    Layout.fillWidth: true
                    font.bold: true
                    text: qsTr("Effect")
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= Kirigami.Units.gridUnit * 28 ? 4 : 2
                    columnSpacing: Kirigami.Units.smallSpacing
                    rowSpacing: Kirigami.Units.smallSpacing

                    Components.ChoiceButton {
                        currentValue: page.pendingRgbEffect
                        description: qsTr("Pulse one color")
                        optionValue: "breathing"
                        text: qsTr("Breathing")
                        onClicked: page.pendingRgbEffect = optionValue
                    }

                    Components.ChoiceButton {
                        currentValue: page.pendingRgbEffect
                        description: qsTr("Cycle all hues")
                        optionValue: "rainbow"
                        text: qsTr("Rainbow")
                        onClicked: page.pendingRgbEffect = optionValue
                    }

                    Components.ChoiceButton {
                        currentValue: page.pendingRgbEffect
                        description: qsTr("Sweep two colors")
                        optionValue: "wave"
                        text: qsTr("Wave")
                        onClicked: page.pendingRgbEffect = optionValue
                    }

                    Components.ChoiceButton {
                        currentValue: page.pendingRgbEffect
                        description: qsTr("Rotate two colors")
                        optionValue: "spiral"
                        text: qsTr("Spiral")
                        onClicked: page.pendingRgbEffect = optionValue
                    }
                }

                Components.ColorChannelControl {
                    accentColor: Kirigami.Theme.highlightColor
                    from: 1
                    label: qsTr("Effect speed")
                    to: 10
                    value: page.pendingRgbEffectSpeed
                    onValueEdited: value => {
                        return page.pendingRgbEffectSpeed = value;
                    }
                }
            }

            Components.ColorEditor {
                blue: page.pendingRgbStaticB
                brightness: page.pendingRgbBrightness
                green: page.pendingRgbStaticG
                red: page.pendingRgbStaticR
                title: page.rgbUsesSecondColor ? qsTr("First color") : qsTr("Color")
                visible: page.rgbUsesPrimaryColor
                onColorEdited: (red, green, blue) => {
                    page.pendingRgbStaticR = red;
                    page.pendingRgbStaticG = green;
                    page.pendingRgbStaticB = blue;
                }
            }

            Components.ColorEditor {
                blue: page.pendingRgbGradientB2
                brightness: page.pendingRgbBrightness
                green: page.pendingRgbGradientG2
                red: page.pendingRgbGradientR2
                title: qsTr("Second color")
                visible: page.rgbUsesSecondColor
                onColorEdited: (red, green, blue) => {
                    page.pendingRgbGradientR2 = red;
                    page.pendingRgbGradientG2 = green;
                    page.pendingRgbGradientB2 = blue;
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.lightingDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertLighting()
                }

                QQC2.Button {
                    enabled: page.lightingDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveLighting()
                }
            }
        }

        Components.SectionBlock {
            title: qsTr("Haptics")
            description: qsTr("Crisp LRA click feedback for Bottom Shell controls, Laptop Trackpad, and Controller Mouse clicks. Keyboard tap vibration is configured in Keyboard Settings.")

            QQC2.Label {
                Layout.fillWidth: true
                font.bold: true
                text: qsTr("Click feedback")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= Kirigami.Units.gridUnit * 20 ? 2 : 1
                columnSpacing: Kirigami.Units.smallSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Components.ChoiceButton {
                    currentValue: page.pendingHapticsClicks
                    description: qsTr("Tactile click on taps & mouse clicks")
                    optionValue: "1"
                    text: qsTr("On")
                    onClicked: page.pendingHapticsClicks = optionValue
                }

                Components.ChoiceButton {
                    currentValue: page.pendingHapticsClicks
                    description: qsTr("Disable click vibration")
                    optionValue: "0"
                    text: qsTr("Off")
                    onClicked: page.pendingHapticsClicks = optionValue
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                visible: page.pendingHapticsClicks === "1"

                QQC2.Label {
                    Layout.fillWidth: true
                    font.bold: true
                    text: qsTr("Click strength")
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= Kirigami.Units.gridUnit * 28 ? 3 : 1
                    columnSpacing: Kirigami.Units.smallSpacing
                    rowSpacing: Kirigami.Units.smallSpacing

                    Components.ChoiceButton {
                        currentValue: page.pendingHapticsStrength
                        description: qsTr("Subtle tap")
                        optionValue: "light"
                        text: qsTr("Light")
                        onClicked: page.pendingHapticsStrength = optionValue
                    }

                    Components.ChoiceButton {
                        currentValue: page.pendingHapticsStrength
                        description: qsTr("Crisp click")
                        optionValue: "medium"
                        text: qsTr("Medium")
                        onClicked: page.pendingHapticsStrength = optionValue
                    }

                    Components.ChoiceButton {
                        currentValue: page.pendingHapticsStrength
                        description: qsTr("Firm detent")
                        optionValue: "strong"
                        text: qsTr("Strong")
                        onClicked: page.pendingHapticsStrength = optionValue
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight

                QQC2.Button {
                    enabled: page.hapticsDirty && !page.actionRunning
                    text: qsTr("Revert")
                    onClicked: page.revertHaptics()
                }

                QQC2.Button {
                    enabled: page.hapticsDirty && !page.actionRunning
                    icon.name: "dialog-ok-apply"
                    text: qsTr("Save")
                    onClicked: page.saveHaptics()
                }
            }
        }
    }
}
