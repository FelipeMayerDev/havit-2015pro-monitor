import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.felipemayerdev.havit-2015pro-monitor"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Headset state. percent < 0 means no reading (headset off or dongle missing).
  property int percent: -1
  property bool charging: false
  property bool dongle: false
  property bool pwMuted: false          // PipeWire source mute
  property bool popupOpen: false
  // Headset settings, read from the dongle along with the battery
  property bool hasState: false
  property bool hwMicMute: false
  property int micVol: 0
  property bool monitorOn: false
  property int monitorVol: 0
  property int speakerVol: 0
  property string mode: "off"           // off | surround | eq:N | eq:custom | effect:N
  property var pending: []              // "key=value" changes waiting for the dongle
  readonly property bool micMuted: pwMuted || hwMicMute
  property bool noAccess: false

  readonly property bool online: percent >= 0
  readonly property int lowAt: 20
  readonly property bool low: online && !charging && percent <= lowAt
  // Low battery: the theme's alert red, light at 20% darkening towards 0%, pulsing.
  readonly property real drain: low ? 1 - percent / lowAt : 0
  // Hue from the theme; lightness set here so light and dark alert colours both read as red.
  readonly property color lowRed: Qt.hsla(Commons.Color.urgent.hslHue, Math.max(0.65, Commons.Color.urgent.hslSaturation),
                                          0.62 - 0.34 * drain, 1)
  property real pulse: 0
  SequentialAnimation on pulse {
    running: root.low && Style.duration(1) > 0
    loops: Animation.Infinite
    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
    NumberAnimation { to: 0; duration: 900; easing.type: Easing.InOutSine }
    onRunningChanged: if (!running) root.pulse = 0
  }
  readonly property color ringColor: low ? Qt.hsla(lowRed.hslHue, lowRed.hslSaturation, lowRed.hslLightness + 0.14 * pulse, 1)
                                          : Commons.Color.accent
  readonly property string headsetCmd: decodeURIComponent(String(Qt.resolvedUrl("bin/h2015")).replace(/^file:\/\//, ""))
  // First H2015 capture source; pactl has no glob, so resolve the name each time.
  readonly property string micSource: "$(pactl list short sources | awk '/H2015/ && !/monitor/ {print $2; exit}')"

  visible: dongle
  function close() { popupOpen = false }

  // Muting uses the headset's own mute; unmuting clears it and PipeWire's too.
  function toggleMic() {
    if (micMuted) {
      if (pwMuted) { root.bar.run("pactl set-source-mute " + micSource + " 0"); micRefresh.restart() }
      if (hwMicMute) setHeadset("mic.mute", 0)
    } else if (hasState) {
      setHeadset("mic.mute", 1)
    } else {
      root.bar.run("pactl set-source-mute " + micSource + " 1"); micRefresh.restart()
    }
  }

  // Queue a change, show it at once, and send it with the next dongle session.
  function setHeadset(key, value) {
    pending = pending.filter(p => p.split("=")[0] !== key).concat([key + "=" + value])
    if (key === "mic.mute") hwMicMute = !!value
    else if (key === "mic.vol") micVol = value
    else if (key === "monitor") monitorOn = !!value
    else if (key === "monitor.vol") monitorVol = value
    else if (key === "speaker.vol") speakerVol = value
    else if (key === "mode") mode = value
    syncHeadset()
  }

  function syncHeadset() {
    if (headsetProc.running) return      // re-run when it finishes
    headsetProc.command = pending.length ? [headsetCmd, "--set"].concat(pending) : [headsetCmd, "--state"]
    pending = []
    headsetProc.running = true
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ── card building blocks ─────────────────────────────────────────────
  component SectionLabel: Text {
    textFormat: Text.PlainText
    color: Util.alpha(Commons.Color.popups.text, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.letterSpacing: 1.5
    font.capitalization: Font.AllUppercase
  }

  // A pill that selects a sound mode.
  component ModeChip: Rectangle {
    id: chip
    required property string value
    required property string label
    readonly property bool selected: root.mode === value
    implicitWidth: chipText.implicitWidth + Style.space(20)
    implicitHeight: chipText.implicitHeight + Style.space(10)
    radius: Style.cornerRadius > 0 ? height / 2 : 0
    color: selected ? root.ringColor
         : chipMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.12)
         : Util.alpha(Commons.Color.popups.text, 0.06)
    Behavior on color { enabled: !root.low; ColorAnimation { duration: Style.duration(140) } }  // the pulse retargets every frame
    Text {
      id: chipText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: chip.label
      color: chip.selected ? Commons.Color.popups.background : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (!chip.selected) root.setHeadset("mode", chip.value)
    }
  }

  // Icon, label, value and a 0-100 slider that writes on release.
  component LevelRow: ColumnLayout {
    id: level
    required property string icon
    required property string label
    required property string key
    required property int value
    property bool enabled: true
    spacing: Style.space(4)
    opacity: enabled ? 1 : 0.4
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)
      Text {
        textFormat: Text.PlainText
        text: level.icon
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.title
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: level.label
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Text {
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(Math.round(slider.liveValue))
        color: Util.alpha(Commons.Color.popups.text, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
    PanelSlider {
      id: slider
      Layout.fillWidth: true
      implicitHeight: Style.space(20)
      enabled: level.enabled
      minimum: 0; maximum: 100; step: 1; integer: true
      value: level.value
      fillColor: root.ringColor
      knobColor: Commons.Color.popups.text
      onReleased: v => root.setHeadset(level.key, Math.round(v))
    }
  }

  // omarchy-shell havit-h2015 toggle | open | close | toggleMic  (bindable to keys)
  ShellIpc {
    target: "havit-h2015"
    function toggle(): void { root.popupOpen = !root.popupOpen }
    function open(): void { root.popupOpen = true }
    function close(): void { root.popupOpen = false }
    function toggleMic(): void { root.toggleMic() }
  }

  // ── data ──────────────────────────────────────────────────────────────
  Process {
    id: headsetProc
    onRunningChanged: if (!running && root.pending.length) root.syncHeadset()
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        let r
        try { r = JSON.parse(text) } catch (e) { r = { error: "bad output" } }
        root.dongle = r.error !== "dongle not found"
        root.noAccess = /Permission denied/.test(r.error || "")
        const ok = typeof r.percent === "number" && r.percent >= 0 && r.percent <= 100
        root.percent = ok ? Math.round(r.percent) : -1
        root.charging = ok && r.charging === true
        root.hasState = ok && !!r.mic && !!r.speaker
        if (!root.hasState || root.pending.length) return   // newer local changes win
        root.hwMicMute = r.mic.mute === true
        root.micVol = Math.max(0, Math.min(100, r.mic.vol | 0))
        root.monitorOn = r.mic.monitor === true
        root.monitorVol = Math.max(0, Math.min(100, r.mic.monitorVol | 0))
        root.speakerVol = Math.max(0, Math.min(100, r.speaker.vol | 0))
        root.mode = /^(off|surround|eq:[0-4]|eq:custom|effect:[0-3])$/.test(r.mode) ? r.mode : "off"
      }
    }
  }

  // ponytail: polls the dongle (one handshake per read). Faster while charging or
  // open, and while the dongle is in but the headset is off, so switching it on shows up.
  Timer {
    id: pollTimer
    interval: root.dongle && !root.online ? 10000 : root.charging || root.popupOpen ? 15000 : 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.syncHeadset()
  }

  // Plugging or pulling the dongle is a USB serial event: read it at once rather than
  // at the next poll. The short wait lets udev finish (port permissions) first.
  Process {
    id: usbWatch
    running: true
    command: ["udevadm", "monitor", "--udev", "--subsystem-match=tty"]
    stdout: SplitParser {
      onRead: line => { if (line.indexOf("ttyACM") !== -1) usbSettle.restart() }
    }
    onRunningChanged: if (!running) usbRewatch.start()
  }
  Timer { id: usbRewatch; interval: 5000; onTriggered: usbWatch.running = true }
  Timer { id: usbSettle; interval: 1200; onTriggered: { root.syncHeadset(); pollTimer.restart() } }

  Process {
    id: micProc
    command: ["sh", "-c", "pactl get-source-mute " + root.micSource]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.pwMuted = /yes/i.test(text)
    }
  }

  Timer { id: micRefresh; interval: 150; onTriggered: if (!micProc.running) micProc.running = true }

  // Mute changes from anywhere (keyboard, other apps) arrive as source events.
  Process {
    id: subscribeProc
    running: true
    command: ["pactl", "subscribe"]
    stdout: SplitParser {
      onRead: line => { if (line.indexOf("source") !== -1) micRefresh.restart() }
    }
    onRunningChanged: if (!running) resubscribe.start()
  }
  Timer { id: resubscribe; interval: 5000; onTriggered: subscribeProc.running = true }

  Component.onCompleted: micRefresh.start()

  // ── bar ───────────────────────────────────────────────────────────────
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.low || root.micMuted
    activeColor: root.low ? root.ringColor : (root.bar ? root.bar.urgent : Commons.Color.urgent)
    text: (root.micMuted ? "\u{F036D} " : "")
          + (root.charging ? "\u{F0241}" : "\u{F02CE}")
          + (root.online ? " " + Commons.I18n.formatNumber(root.percent) + "%" : "")
    tooltipText: root.online ? strings.t("tooltip").arg(Commons.I18n.formatNumber(root.percent) + "%")
                             : root.noAccess ? strings.t("noAccess") : strings.t("tooltipOffline")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton || mouseButton === Qt.MiddleButton) root.toggleMic()
      else root.popupOpen = !root.popupOpen
    }
  }

  // ── card ──────────────────────────────────────────────────────────────
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(root.hasState ? Style.space(624) : Style.space(300))
    contentHeight: popup.fittedContentHeight(card.implicitHeight)

    // Blurred particles rising from the card's bottom edge, in the battery's colour.
    // Reaches past the content padding to the card's own edge.
    Item {
      id: embers
      z: -1
      anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
      anchors.leftMargin: -popup.padding; anchors.rightMargin: -popup.padding; anchors.bottomMargin: -popup.padding
      height: Style.space(120)
      clip: true
      readonly property color tint: root.online ? root.ringColor : Util.alpha(Commons.Color.popups.text, 0.5)
      readonly property bool animate: root.popupOpen && root.online && Style.duration(1) > 0
      readonly property real inset: Style.cornerRadius        // keep clear of rounded corners
      function rnd(i, k) { const v = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return v - Math.floor(v) }

      // floor glow
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 1.0; color: Util.alpha(embers.tint, root.online ? (root.charging ? 0.22 : 0.14) : 0.05) }
        }
      }

      Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 0.7; blurMax: 20 }

        Repeater {
          model: 22
          Rectangle {
            id: dot
            required property int index
            readonly property real size: Style.space(4 + embers.rnd(index, 1) * 14)
            readonly property real baseX: embers.inset + embers.rnd(index, 2) * (embers.width - 2 * embers.inset - size)
            readonly property real rise: embers.height * (0.45 + embers.rnd(index, 3) * 0.55)
            readonly property real peak: 0.4 + embers.rnd(index, 4) * 0.5
            property real phase: 0
            readonly property real t: (phase + embers.rnd(index, 5)) % 1
            // idle: a few slow embers; charging: all of them, faster; low battery: restless
            visible: root.charging || root.low || index % 2 === 0
            width: size; height: size; radius: size / 2
            color: embers.tint
            x: baseX + Math.sin(t * Math.PI * 2 + index) * Style.space(10)
            y: embers.height - size / 2 - t * rise
            opacity: Math.sin(t * Math.PI) * peak
            NumberAnimation on phase {
              running: embers.animate
              from: 0; to: 1; loops: Animation.Infinite
              duration: (root.charging ? 2600 : root.low ? 3400 : 5200) * (0.7 + embers.rnd(dot.index, 6) * 0.8)
            }
          }
        }
      }
    }

    // Two columns: the battery on the left, the headset's controls on the right.
    RowLayout {
      id: card
      width: parent.width
      spacing: Style.space(24)

      ColumnLayout {
      Layout.preferredWidth: Style.space(300)
      Layout.maximumWidth: Style.space(300)
      Layout.alignment: Qt.AlignTop
      spacing: Style.space(14)

      // Header
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)
        Column {
          Layout.fillWidth: true
          spacing: Style.space(2)
          Text {
            textFormat: Text.PlainText
            text: strings.t("name")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          Text {
            textFormat: Text.PlainText
            text: root.noAccess ? strings.t("noAccess") : !root.online ? strings.t("offline") : root.charging ? strings.t("charging") : strings.t("connected")
            color: root.charging ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.6)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
        Rectangle {
          implicitWidth: Style.space(8); implicitHeight: implicitWidth; radius: width / 2
          color: root.online ? root.ringColor : Util.alpha(Commons.Color.popups.text, 0.3)
        }
      }

      // Hero: photo inside a battery ring
      Item {
        id: hero
        Layout.fillWidth: true
        Layout.preferredHeight: Style.space(200)
        readonly property real d: Math.min(width, height)
        readonly property real stroke: Style.space(8)
        readonly property real r: d / 2 - stroke

        // Soft glow, breathing while charging
        Rectangle {
          anchors.centerIn: parent
          width: hero.d * 0.78; height: width; radius: width / 2
          color: root.ringColor
          opacity: root.online ? 0.10 : 0.04
          SequentialAnimation on opacity {
            running: root.charging && root.popupOpen && Style.duration(1) > 0
            loops: Animation.Infinite
            NumberAnimation { to: 0.26; duration: 1100; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.08; duration: 1100; easing.type: Easing.InOutSine }
          }
        }

        // Liquid inside the ring: its level is the battery, its motion the state.
        // Charging churns with rising bubbles, low battery sloshes in the alert
        // colour, an idle headset rolls slowly, an offline one lies flat.
        Canvas {
          id: wave
          anchors.centerIn: parent
          width: (hero.r - hero.stroke / 2) * 2; height: width
          property real phase: 0
          readonly property real level: root.online ? root.percent / 100 : 0.08
          readonly property real amp: !root.online ? 0 : root.charging ? 0.05 : root.low ? 0.04 : 0.025
          readonly property color tint: root.online ? root.ringColor : Commons.Color.popups.text
          property real shownLevel: level
          Behavior on shownLevel { NumberAnimation { duration: Style.duration(900); easing.type: Easing.OutCubic } }

          NumberAnimation on phase {
            running: root.popupOpen && root.online && Style.duration(1) > 0
            from: 0; to: Math.PI * 2; loops: Animation.Infinite
            duration: root.charging ? 1600 : root.low ? 2600 : 4200
          }
          onPhaseChanged: requestPaint()
          onShownLevelChanged: requestPaint()
          onTintChanged: requestPaint()
          onAmpChanged: requestPaint()

          onPaint: {
            const ctx = getContext("2d"), w = width, h = height
            ctx.reset()
            ctx.save()
            ctx.beginPath(); ctx.arc(w / 2, h / 2, w / 2, 0, Math.PI * 2); ctx.clip()
            const base = h * (1 - shownLevel)
            const layers = [{ a: 0.16, k: 1.0, off: 0 }, { a: 0.30, k: 1.6, off: 2.1 }]
            for (const L of layers) {
              ctx.beginPath(); ctx.moveTo(0, h)
              for (let x = 0; x <= w; x += 3) {
                const t = x / w * Math.PI * 2 * L.k
                ctx.lineTo(x, base + Math.sin(t + phase * (L.k > 1 ? -1 : 1) + L.off) * amp * h)
              }
              ctx.lineTo(w, h); ctx.closePath()
              ctx.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, root.online ? L.a : L.a * 0.4)
              ctx.fill()
            }
            // bubbles while charging: fixed lanes, each rising at its own speed
            if (root.charging) {
              for (let i = 0; i < 7; i++) {
                const p = (phase / (Math.PI * 2) * (1 + i % 3 * 0.4) + i * 0.37) % 1
                const y = h - p * (h - base)
                const x = w * (0.18 + 0.64 * ((i * 0.61) % 1)) + Math.sin(p * 9 + i) * 3
                ctx.beginPath(); ctx.arc(x, y, 1.5 + i % 3, 0, Math.PI * 2)
                ctx.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.55 * (1 - p))
                ctx.fill()
              }
            }
            ctx.restore()
          }
        }

        Shape {
          id: ring
          anchors.fill: parent
          preferredRendererType: Shape.CurveRenderer
          // Track
          ShapePath {
            strokeColor: Util.alpha(Commons.Color.popups.text, 0.10)
            strokeWidth: hero.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: hero.r; radiusY: hero.r; startAngle: 0; sweepAngle: 360 }
          }
          // Level
          ShapePath {
            strokeColor: root.ringColor
            strokeWidth: hero.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
              centerX: ring.width / 2; centerY: ring.height / 2; radiusX: hero.r; radiusY: hero.r
              startAngle: -90
              sweepAngle: root.online ? Math.max(1, root.percent * 3.6) : 0
              Behavior on sweepAngle { NumberAnimation { duration: Style.duration(600); easing.type: Easing.OutCubic } }
            }
          }
        }

        // Charging: a bright comet orbiting the ring
        Item {
          anchors.fill: parent
          visible: root.charging
          RotationAnimation on rotation {
            running: root.charging && root.popupOpen && Style.duration(1) > 0
            from: 0; to: 360; duration: 2200; loops: Animation.Infinite
          }
          Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: hero.stroke
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              strokeColor: Qt.lighter(root.ringColor, 1.5)
              PathAngleArc { centerX: hero.width / 2; centerY: hero.height / 2; radiusX: hero.r; radiusY: hero.r; startAngle: -90; sweepAngle: 28 }
            }
          }
        }

        // Pixel-art headset spinning in 3D: a stack of dark silhouettes behind
        // the sprite, shifted with the turn, reads as thickness.
        Item {
          id: spinner
          anchors.centerIn: parent
          height: (hero.r - hero.stroke) * 1.55
          width: height * 98 / 136
          opacity: root.online ? 1 : 0.45
          Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }

          readonly property real px: width / 98          // one sprite pixel
          readonly property bool animate: root.popupOpen && Style.duration(1) > 0
          property real angle: 0
          readonly property real sinA: Math.sin(angle * Math.PI / 180)

          NumberAnimation on angle {
            running: spinner.animate
            from: 0; to: 360; loops: Animation.Infinite
            duration: root.charging ? 3000 : 6000
          }
          // gentle float while charging
          SequentialAnimation on anchors.verticalCenterOffset {
            running: root.charging && spinner.animate
            loops: Animation.Infinite
            NumberAnimation { to: -Style.space(4); duration: 1100; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0; duration: 1100; easing.type: Easing.InOutSine }
          }

          Repeater {
            model: 4
            Image {
              required property int index
              anchors.fill: parent
              source: Qt.resolvedUrl("assets/headset-pixel-side.png")
              smooth: false
              z: -index - 1
              transform: [
                Rotation { origin.x: spinner.width / 2; axis { x: 0; y: 1; z: 0 } angle: spinner.angle },
                Translate { x: -(index + 1) * spinner.px * spinner.sinA }
              ]
            }
          }
          Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("assets/headset-pixel.png")
            smooth: false
            z: 1
            transform: Rotation { origin.x: spinner.width / 2; axis { x: 0; y: 1; z: 0 } angle: spinner.angle }
          }
        }

        // Charging badge
        Rectangle {
          visible: root.charging
          x: hero.width / 2 + hero.r * 0.55
          y: hero.height / 2 + hero.r * 0.45
          width: Style.space(30); height: width; radius: width / 2
          color: Commons.Color.accent
          border.width: Style.space(3)
          border.color: Commons.Color.popups.background
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F0241}"
            color: Commons.Color.popups.background
            font.family: Style.font.family
            font.pixelSize: Style.font.title
          }
        }
      }

      // Big number
      Column {
        Layout.alignment: Qt.AlignHCenter
        spacing: 0
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.online ? Commons.I18n.formatNumber(root.percent) + "%" : "—"
          color: root.low ? Commons.Color.urgent : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.displayLarge * 1.3
          font.bold: true
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: strings.t("battery")
          color: Util.alpha(Commons.Color.popups.text, 0.55)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.5
          font.capitalization: Font.AllUppercase
        }
      }

      }

      ColumnLayout {
      visible: root.hasState
      Layout.preferredWidth: Style.space(300)
      Layout.maximumWidth: Style.space(300)
      Layout.alignment: Qt.AlignTop
      spacing: Style.space(14)

      // Sound mode: one of off / 7.1 / an EQ preset / an effect, as the headset allows
      ColumnLayout {
        Layout.fillWidth: true
        visible: root.hasState
        spacing: Style.space(8)
        SectionLabel { text: strings.t("sound") }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          ModeChip { value: "off"; label: strings.t("mode.off") }
          ModeChip { value: "surround"; label: strings.t("mode.surround") }
        }
        SectionLabel { text: strings.t("equalizer"); Layout.topMargin: Style.space(2) }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Repeater {
            model: ["classical", "jazz", "rock", "folk", "pop"]
            ModeChip { required property string modelData; required property int index
                       value: "eq:" + index; label: strings.t("eq." + modelData) }
          }
          ModeChip { visible: root.mode === "eq:custom"; value: "eq:custom"; label: strings.t("eq.custom") }
        }
        SectionLabel { text: strings.t("effects"); Layout.topMargin: Style.space(2) }
        Flow {
          Layout.fillWidth: true
          spacing: Style.space(6)
          Repeater {
            model: ["outdoor", "living-room", "theater", "game"]
            ModeChip { required property string modelData; required property int index
                       value: "effect:" + index; label: strings.t("effect." + modelData) }
          }
        }
      }

      // Levels
      ColumnLayout {
        Layout.fillWidth: true
        visible: root.hasState
        spacing: Style.space(10)
        SectionLabel { text: strings.t("levels") }
        LevelRow { Layout.fillWidth: true; icon: "\u{F02CE}"; label: strings.t("headsetVol"); key: "speaker.vol"; value: root.speakerVol }
        LevelRow { Layout.fillWidth: true; icon: "\u{F036C}"; label: strings.t("micVol"); key: "mic.vol"; value: root.micVol }
      }

      // Mic row
      Rectangle {
        Layout.fillWidth: true
        implicitHeight: micRow.implicitHeight + Style.space(20)
        radius: Style.cornerRadius > 0 ? Style.space(10) : 0
        // opaque, so the embers pass behind it rather than through it
        color: Qt.tint(Commons.Color.popups.background, root.micMuted ? Util.alpha(Commons.Color.urgent, 0.12) : Util.alpha(Commons.Color.popups.text, 0.05))
        Behavior on color { ColorAnimation { duration: Style.duration(180) } }

        RowLayout {
          id: micRow
          anchors.fill: parent
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(10)
          Text {
            textFormat: Text.PlainText
            text: root.micMuted ? "\u{F036D}" : "\u{F036C}"
            color: root.micMuted ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
          }
          Column {
            Layout.fillWidth: true
            Text {
              textFormat: Text.PlainText
              text: strings.t("mic")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            Text {
              textFormat: Text.PlainText
              text: root.micMuted ? strings.t("micMuted") : strings.t("micOn")
              color: root.micMuted ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.55)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
          ToggleSwitch {
            checked: !root.micMuted
            onToggled: root.toggleMic()
          }
        }
      }

      // Mic monitoring (sidetone): hear your own voice in the headset
      Rectangle {
        Layout.fillWidth: true
        visible: root.hasState
        implicitHeight: monitorCol.implicitHeight + Style.space(20)
        radius: Style.cornerRadius > 0 ? Style.space(10) : 0
        color: Qt.tint(Commons.Color.popups.background, Util.alpha(Commons.Color.popups.text, 0.05))
        ColumnLayout {
          id: monitorCol
          anchors.fill: parent
          anchors.margins: Style.space(10)
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(6)
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)
            Text {
              textFormat: Text.PlainText
              text: "\u{F07C5}"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
            }
            Column {
              Layout.fillWidth: true
              Text {
                textFormat: Text.PlainText
                text: strings.t("monitor")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                text: strings.t("monitorHint")
                color: Util.alpha(Commons.Color.popups.text, 0.55)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
            ToggleSwitch {
              checked: root.monitorOn
              onToggled: root.setHeadset("monitor", root.monitorOn ? 0 : 1)
            }
          }
          LevelRow {
            Layout.fillWidth: true
            Layout.rightMargin: Style.space(6)
            enabled: root.monitorOn
            icon: "\u{F057E}"; label: strings.t("monitorVol"); key: "monitor.vol"; value: root.monitorVol
          }
        }
      }
      }
    }
  }
}
