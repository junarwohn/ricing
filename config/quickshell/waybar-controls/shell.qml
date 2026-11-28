import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Wayland

ShellRoot {
    id: root

    property string activeControl: ""
    property var popupScreen: null
    property var volumeOsdScreen: null
    property var chosenNetwork: null
    property bool needsPassword: false
    property string networkMessage: ""
    property int brightness: 0
    property int maxBrightness: 0
    property int pendingBrightness: -1
    property var monitorSamples: []
    property var monitorMeta: ({})
    property int monitorRevision: 0
    readonly property var latestSample: monitorSamples.length > 0 ? monitorSamples[monitorSamples.length - 1] : null
    readonly property var wifiDevice: Networking.devices.values.find(device => device.type === DeviceType.Wifi) ?? null
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink?.audio ?? null

    function toggleControl(control: string): void {
        if (control !== "wifi" && control !== "brightness" && control !== "volume" && control !== "monitor")
            return;
        if (activeControl === control) {
            activeControl = "";
            return;
        }
        popupScreen = Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) ?? null;
        chosenNetwork = null;
        needsPassword = false;
        networkMessage = "";
        activeControl = control;
        if (control === "brightness")
            readBrightness.running = true;
        else if (control === "monitor" && !readMonitor.running)
            readMonitor.running = true;
        Qt.callLater(() => popupContents.forceActiveFocus());
    }

    function fmtMetric(val, suffix, digits): string {
        if (val === null || val === undefined || !Number.isFinite(val))
            return "--";
        return digits > 0 ? Number(val).toFixed(digits) + suffix : Math.round(Number(val)) + suffix;
    }

    function drawChartSeries(ctx, w, h, samples, key, minV, maxV, strokeColor, fillColor): void {
        if (!samples || samples.length === 0)
            return;
        const maxSlots = 100;
        const count = samples.length;
        const startSlot = Math.max(0, maxSlots - count);
        const span = Math.max(1, maxV - minV);
        const toX = idx => ((startSlot + idx) / (maxSlots - 1)) * w;
        const toY = val => {
            const clamped = Math.max(minV, Math.min(maxV, val));
            return h - ((clamped - minV) / span) * (h - 6) - 3;
        };

        // Collect contiguous valid segments so missing sensors break the line cleanly
        const segments = [];
        let seg = [];
        for (let i = 0; i < count; ++i) {
            const v = samples[i]?.[key];
            if (v !== null && v !== undefined && Number.isFinite(v)) {
                seg.push({ x: toX(i), y: toY(v) });
            } else if (seg.length > 0) {
                segments.push(seg);
                seg = [];
            }
        }
        if (seg.length > 0)
            segments.push(seg);

        for (let s = 0; s < segments.length; ++s) {
            const pts = segments[s];
            if (fillColor && pts.length >= 2) {
                ctx.beginPath();
                ctx.moveTo(pts[0].x, h);
                for (let j = 0; j < pts.length; ++j)
                    ctx.lineTo(pts[j].x, pts[j].y);
                ctx.lineTo(pts[pts.length - 1].x, h);
                ctx.closePath();
                ctx.fillStyle = fillColor;
                ctx.fill();
            }
            ctx.beginPath();
            ctx.strokeStyle = strokeColor;
            ctx.lineWidth = 1.8;
            ctx.lineJoin = "round";
            ctx.lineCap = "round";
            if (pts.length === 1) {
                ctx.fillStyle = strokeColor;
                ctx.arc(pts[0].x, pts[0].y, 2.2, 0, Math.PI * 2);
                ctx.fill();
            } else {
                ctx.moveTo(pts[0].x, pts[0].y);
                for (let j = 1; j < pts.length; ++j)
                    ctx.lineTo(pts[j].x, pts[j].y);
                ctx.stroke();
            }
        }
    }

    function selectNetwork(network): void {
        if (network.connected || network.stateChanging)
            return;
        chosenNetwork = network;
        networkMessage = "";
        needsPassword = false;
        if (network.known || network.security === WifiSecurityType.Open || network.security === WifiSecurityType.Owe) {
            network.connect();
        } else if ([WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(network.security)) {
            needsPassword = true;
        } else {
            networkMessage = "이 네트워크는 고급 설정에서 연결할 수 있습니다.";
        }
    }

    function setBrightness(level: real): void {
        brightness = Math.round(level);
        pendingBrightness = brightness;
        writePendingBrightness();
    }

    function writePendingBrightness(): void {
        if (writeBrightness.running || pendingBrightness < 0)
            return;
        writeBrightness.command = ["brightnessctl", "-q", "-c", "backlight", "set", pendingBrightness + "%"];
        pendingBrightness = -1;
        writeBrightness.running = true;
    }

    IpcHandler {
        target: "controls"
        function toggle(control: string): void { root.toggleControl(control); }
        function showVolume(): void {
            root.volumeOsdScreen = Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) ?? null;
            volumeOsdTimer.restart();
        }
    }

    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }

    Binding {
        target: root.wifiDevice
        property: "scannerEnabled"
        value: root.activeControl === "wifi" && Networking.wifiEnabled
        when: root.wifiDevice !== null
    }

    Connections {
        target: root.chosenNetwork
        function onConnectionFailed(reason) {
            root.networkMessage = "연결하지 못했습니다. 설정을 확인하고 다시 시도하세요.";
        }
        function onConnectedChanged() {
            if (root.chosenNetwork?.connected) {
                root.needsPassword = false;
                root.networkMessage = "";
            }
        }
    }

    Process {
        id: readBrightness
        command: ["brightnessctl", "-m", "-c", "backlight", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const current = Number(text.trim());
                if (text.trim() !== "" && Number.isFinite(current) && root.maxBrightness > 0 && !writeBrightness.running)
                    root.brightness = Math.round(current / root.maxBrightness * 100);
            }
        }
    }

    Process {
        running: true
        command: ["brightnessctl", "-c", "backlight", "max"]
        stdout: StdioCollector {
            onStreamFinished: {
                const maximum = Number(text.trim());
                if (maximum > 0)
                    root.maxBrightness = maximum;
            }
        }
    }

    Process {
        id: writeBrightness
        onExited: {
            root.writePendingBrightness();
            if (!running)
                readBrightness.running = true;
        }
    }

    Process {
        id: readMonitor
        command: [Quickshell.env("HOME") + "/.local/bin/gram-monitor-feed", "--dump"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (raw === "")
                    return;
                try {
                    const data = JSON.parse(raw);
                    root.monitorSamples = Array.isArray(data.samples) ? data.samples : [];
                    root.monitorMeta = data.meta ?? {};
                    root.monitorRevision += 1;
                } catch (e) {
                }
            }
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.activeControl === "monitor"
        onTriggered: {
            if (!readMonitor.running)
                readMonitor.running = true;
        }
    }

    Timer {
        interval: 1200
        repeat: true
        running: root.activeControl === "brightness"
        onTriggered: {
            if (!writeBrightness.running)
                readBrightness.running = true;
        }
    }

    Timer {
        id: volumeOsdTimer
        interval: 1300
    }

    PanelWindow {
        id: volumeOsd
        screen: root.volumeOsdScreen
        visible: volumeOsdTimer.running && root.audio !== null
        color: "transparent"
        implicitWidth: 240
        implicitHeight: 64
        anchors.top: true
        margins.top: 10
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.namespace: "volume-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {
            intersection: Intersection.Subtract
            width: volumeOsd.width
            height: volumeOsd.height
        }

        Rectangle {
            anchors.fill: parent
            color: "#211b31"
            border.color: "#675878"
            radius: 14

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 13
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        Layout.fillWidth: true
                        text: root.audio?.muted ? "볼륨 · 음소거" : "볼륨"
                        color: "#eee8fa"
                        font.family: "Noto Sans CJK KR"
                        font.pixelSize: 13
                    }

                    Text {
                        text: Math.round((root.audio?.volume ?? 0) * 100) + "%"
                        color: "#eee8fa"
                        font.pixelSize: 14
                        font.bold: true
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    color: "#514561"
                    radius: height / 2

                    Rectangle {
                        width: parent.width * Math.min(1, Math.max(0, root.audio?.volume ?? 0))
                        height: parent.height
                        color: root.audio?.muted ? "#83748e" : "#cbb8fc"
                        radius: height / 2
                    }
                }
            }
        }
    }

    HyprlandFocusGrab {
        active: popup.visible
        windows: [popup]
        onCleared: root.activeControl = ""
    }

    PanelWindow {
        id: popup
        screen: root.popupScreen
        visible: root.activeControl !== ""
        color: "transparent"
        implicitWidth: root.activeControl === "monitor" ? 416 : 348
        implicitHeight: popupContents.implicitHeight
        anchors { top: true; right: true }
        margins { top: 6; right: 10 }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0

        WlrLayershell.namespace: "waybar-controls"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Pane {
            id: popupContents
            anchors.fill: parent
            padding: 16
            focus: true
            Keys.onEscapePressed: root.activeControl = ""

            palette.window: "#211b31"
            palette.windowText: "#eee8fa"
            palette.text: "#eee8fa"
            palette.base: "#2c243d"
            palette.button: "#332947"
            palette.buttonText: "#eee8fa"
            palette.highlight: "#cbb8fc"
            palette.highlightedText: "#261d3a"
            font.family: "Noto Sans CJK KR"
            font.pixelSize: 13

            background: Rectangle {
                color: "#211b31"
                border.color: "#675878"
                radius: 12
            }

            contentItem: ColumnLayout {
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        text: root.activeControl === "wifi" ? "Wi-Fi"
                            : root.activeControl === "brightness" ? "화면 밝기"
                            : root.activeControl === "monitor" ? "시스템 · 발열 모니터 (5분)" : "볼륨"
                        font.pixelSize: 16
                        font.bold: true
                    }
                    Switch {
                        visible: root.activeControl === "wifi"
                        enabled: Networking.wifiHardwareEnabled
                        checked: Networking.wifiEnabled
                        Accessible.name: "Wi-Fi"
                        onToggled: Networking.wifiEnabled = checked
                    }
                    ToolButton {
                        text: "✕"
                        Accessible.name: "닫기"
                        onClicked: root.activeControl = ""
                    }
                }
                Loader {
                    Layout.fillWidth: true
                    sourceComponent: root.activeControl === "wifi" ? wifiPanel
                        : root.activeControl === "brightness" ? brightnessPanel
                        : root.activeControl === "volume" ? volumePanel
                        : root.activeControl === "monitor" ? monitorPanel : null
                }
            }
        }
    }

    Component {
        id: wifiPanel
        ColumnLayout {
            spacing: 8

            Label {
                visible: !Networking.wifiEnabled || accessPoints.count === 0
                text: !Networking.wifiHardwareEnabled ? "Wi-Fi 장치가 꺼져 있습니다."
                    : !Networking.wifiEnabled ? "Wi-Fi가 꺼져 있습니다."
                    : "주변 네트워크를 찾고 있습니다."
                color: "#c5b9d2"
            }
            ListView {
                id: accessPoints
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(count, 6) * 36
                visible: Networking.wifiEnabled && count > 0
                model: root.wifiDevice?.networks ?? null
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                delegate: ItemDelegate {
                    id: item
                    required property var modelData
                    width: ListView.view.width
                    height: 36
                    text: modelData.name || "숨겨진 네트워크"
                    highlighted: modelData.connected
                    onClicked: root.selectNetwork(modelData)

                    contentItem: RowLayout {
                        spacing: 10
                        Label {
                            Layout.fillWidth: true
                            text: item.text
                            elide: Text.ElideRight
                            font.bold: item.highlighted
                            color: item.highlighted ? "#ded1ff" : "#eee8fa"
                        }
                        Label {
                            color: "#c5b9d2"
                            text: item.modelData.connected ? "연결됨"
                                : item.modelData.stateChanging ? "연결 중"
                                : Math.round(item.modelData.signalStrength * 100) + "%"
                        }
                    }
                }
            }
            RowLayout {
                visible: root.needsPassword
                TextField {
                    id: passwordField
                    Layout.fillWidth: true
                    placeholderText: "Wi-Fi 비밀번호"
                    echoMode: TextInput.Password
                    onAccepted: if (connectButton.enabled) connectButton.clicked()
                    onVisibleChanged: {
                        clear();
                        if (visible)
                            forceActiveFocus();
                    }
                }
                Button {
                    id: connectButton
                    text: "연결"
                    enabled: passwordField.length > 0 && root.chosenNetwork !== null && !root.chosenNetwork.stateChanging
                    onClicked: {
                        root.networkMessage = "";
                        root.chosenNetwork.connectWithPsk(passwordField.text);
                        passwordField.clear();
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.networkMessage
                color: "#edafbb"
                wrapMode: Text.WordWrap
            }
            Button {
                text: "네트워크 고급 설정"
                onClicked: {
                    root.activeControl = "";
                    Quickshell.execDetached(["hyprctl", "eval", 'hl.exec_cmd("nm-connection-editor", { float = true, center = true })']);
                }
            }
        }
    }

    Component {
        id: brightnessPanel
        RowLayout {
            Slider {
                id: brightnessSlider
                Layout.fillWidth: true
                visible: root.maxBrightness > 0
                from: 2
                to: 100
                stepSize: 1
                value: root.brightness
                Accessible.name: "화면 밝기"
                onPressedChanged: if (!pressed) root.setBrightness(value)
                onMoved: if (!pressed) root.setBrightness(value)
            }
            Label {
                text: root.maxBrightness > 0 ? Math.round(brightnessSlider.value) + "%" : "사용 가능한 밝기 장치 없음"
                Layout.minimumWidth: 37
                horizontalAlignment: Text.AlignRight
            }
        }
    }

    Component {
        id: volumePanel
        ColumnLayout {
            spacing: 8
            Label {
                Layout.fillWidth: true
                text: root.sink?.description || "오디오 출력 없음"
                color: "#c5b9d2"
                elide: Text.ElideRight
            }
            RowLayout {
                Slider {
                    id: volumeSlider
                    Layout.fillWidth: true
                    from: 0
                    to: 1
                    stepSize: 0.01
                    enabled: root.audio !== null
                    value: root.audio?.volume ?? 0
                    Accessible.name: "볼륨"
                    onMoved: if (root.audio) root.audio.volume = value
                }
                Label {
                    text: Math.round(volumeSlider.value * 100) + "%"
                    Layout.minimumWidth: 37
                    horizontalAlignment: Text.AlignRight
                }
                Button {
                    text: root.audio?.muted ? "음소거 해제" : "음소거"
                    enabled: root.audio !== null
                    onClicked: root.audio.muted = !root.audio.muted
                }
            }
        }
    }

    Component {
        id: monitorPanel
        ColumnLayout {
            spacing: 10

            // Top summary cards
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 8
                    color: "#2c243d"
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "CPU"
                            font.pixelSize: 10
                            color: "#b8a9c9"
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.fmtMetric(root.latestSample?.cpu, "%", 1)
                            font.pixelSize: 13
                            font.bold: true
                            color: "#cbb8fc"
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 8
                    color: "#2c243d"
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "패키지"
                            font.pixelSize: 10
                            color: "#b8a9c9"
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.fmtMetric(root.latestSample?.pkg, "°C", 1)
                            font.pixelSize: 13
                            font.bold: true
                            color: (root.latestSample?.pkg ?? 0) >= 85 ? "#ffb3bd"
                                : (root.latestSample?.pkg ?? 0) >= 75 ? "#f5a97f" : "#f1ca93"
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 8
                    color: (root.latestSample?.sen1 ?? 0) >= 75 ? "#3b2334" : "#2c243d"
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "SEN1"
                            font.pixelSize: 10
                            color: "#b8a9c9"
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.fmtMetric(root.latestSample?.sen1, "°C", 1)
                            font.pixelSize: 13
                            font.bold: true
                            color: (root.latestSample?.sen1 ?? 0) >= 80 ? "#ff8fa3"
                                : (root.latestSample?.sen1 ?? 0) >= 75 ? "#ffb3bd" : "#eee8fa"
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 8
                    color: "#2c243d"
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "RAM"
                            font.pixelSize: 10
                            color: "#b8a9c9"
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.fmtMetric(root.latestSample?.ram, "%", 1)
                            font.pixelSize: 13
                            font.bold: true
                            color: "#bce3cb"
                        }
                    }
                }
            }

            // Temperature chart: Package + SEN1 (30~100°C with 75/80°C reference lines)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 92
                radius: 8
                color: "#29213a"
                border.color: "#43365a"

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: "온도 (30~100°C)"
                            font.pixelSize: 11
                            color: "#c5b9d2"
                            Layout.fillWidth: true
                        }
                        Label {
                            text: "■ 패키지"
                            font.pixelSize: 10
                            color: "#f1ca93"
                        }
                        Label {
                            text: "■ SEN1 (75/80°C)"
                            font.pixelSize: 10
                            color: "#ffb3bd"
                        }
                    }

                    Canvas {
                        id: tempCanvas
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        property int rev: root.monitorRevision
                        onRevChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);

                            // Reference lines at 75°C (SEN1 hot) and 80°C (SEN1 crit)
                            const refs = [
                                { val: 75, color: "rgba(241, 202, 147, 0.35)" },
                                { val: 80, color: "rgba(255, 143, 163, 0.50)" }
                            ];
                            for (let r = 0; r < refs.length; ++r) {
                                const y = height - ((refs[r].val - 30) / 70) * (height - 6) - 3;
                                ctx.beginPath();
                                ctx.strokeStyle = refs[r].color;
                                ctx.lineWidth = 1;
                                ctx.moveTo(0, y);
                                ctx.lineTo(width, y);
                                ctx.stroke();
                            }

                            root.drawChartSeries(ctx, width, height, root.monitorSamples, "pkg", 30, 100, "#f1ca93", "rgba(241, 202, 147, 0.14)");
                            root.drawChartSeries(ctx, width, height, root.monitorSamples, "sen1", 30, 100, "#ffb3bd", null);
                        }
                    }
                }
            }

            // CPU chart
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 74
                radius: 8
                color: "#29213a"
                border.color: "#43365a"

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: "CPU 사용률 (0~100%)"
                            font.pixelSize: 11
                            color: "#c5b9d2"
                            Layout.fillWidth: true
                        }
                        Label {
                            text: root.monitorSamples.length + "샘플 · 3초 간격"
                            font.pixelSize: 10
                            color: "#9a8bb0"
                        }
                    }

                    Canvas {
                        id: cpuCanvas
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        property int rev: root.monitorRevision
                        onRevChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            root.drawChartSeries(ctx, width, height, root.monitorSamples, "cpu", 0, 100, "#cbb8fc", "rgba(203, 184, 252, 0.16)");
                        }
                    }
                }
            }

            // RAM chart
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 74
                radius: 8
                color: "#29213a"
                border.color: "#43365a"

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: "RAM 사용률 (0~100%)"
                            font.pixelSize: 11
                            color: "#c5b9d2"
                            Layout.fillWidth: true
                        }
                        Label {
                            text: root.fmtMetric(root.monitorMeta?.ram_used_gb, "G", 1) + " / " + root.fmtMetric(root.monitorMeta?.ram_total_gb, "G", 1)
                            font.pixelSize: 10
                            color: "#9a8bb0"
                        }
                    }

                    Canvas {
                        id: ramCanvas
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        property int rev: root.monitorRevision
                        onRevChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            root.drawChartSeries(ctx, width, height, root.monitorSamples, "ram", 0, 100, "#bce3cb", "rgba(188, 227, 203, 0.16)");
                        }
                    }
                }
            }

            // Thermal diagnostic summary
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: diagCol.implicitHeight + 14
                radius: 8
                color: "#29213a"

                ColumnLayout {
                    id: diagCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: "GPE 0x6E: " + root.fmtMetric(root.latestSample?.gpe, "/s", 1)
                                + ((root.latestSample?.gpe ?? 0) >= 50 ? " (폭주 주의)" : "")
                            font.pixelSize: 11
                            color: (root.latestSample?.gpe ?? 0) >= 50 ? "#ffb3bd" : "#c5b9d2"
                            Layout.fillWidth: true
                        }
                        Label {
                            text: "DPTF: " + (root.monitorMeta?.int3400_mode ?? "--")
                            font.pixelSize: 11
                            color: root.monitorMeta?.int3400_mode === "disabled" ? "#f1ca93" : "#bce3cb"
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        font.pixelSize: 11
                        color: "#a99bc0"
                        elide: Text.ElideRight
                        text: "EPP " + (root.monitorMeta?.epp ?? "--")
                            + " · max " + (root.monitorMeta?.max_perf_pct ?? "--") + "%"
                            + " · PL " + (root.monitorMeta?.pl1_w !== undefined && root.monitorMeta?.pl1_w !== null ? Math.round(root.monitorMeta.pl1_w) : "--")
                            + "/" + (root.monitorMeta?.pl2_w !== undefined && root.monitorMeta?.pl2_w !== null ? Math.round(root.monitorMeta.pl2_w) : "--") + "W"
                            + " · Fan " + (root.monitorMeta?.fan_mode ?? "--")
                            + (root.monitorMeta?.fan_state ? " (" + root.monitorMeta.fan_state + ")" : "")
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Button {
                    text: "btop 열기"
                    onClicked: {
                        root.activeControl = "";
                        Quickshell.execDetached(["kitty", "-e", "btop"]);
                    }
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: root.monitorMeta?.nvme_max !== undefined && root.monitorMeta?.nvme_max !== null
                        ? "NVMe " + Number(root.monitorMeta.nvme_max).toFixed(1) + "°C" : ""
                    font.pixelSize: 11
                    color: "#9a8bb0"
                }
            }
        }
    }
}
