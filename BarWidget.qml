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
  property bool micMuted: false
  property bool popupOpen: false
  property bool noAccess: false

  readonly property bool online: percent >= 0
  readonly property bool low: online && !charging && percent <= 15
  readonly property color ringColor: low ? Commons.Color.urgent : Commons.Color.accent
  readonly property string batteryCmd: decodeURIComponent(String(Qt.resolvedUrl("bin/h2015-battery")).replace(/^file:\/\//, ""))
  // First H2015 capture source; pactl has no glob, so resolve the name each time.
  readonly property string micSource: "$(pactl list short sources | awk '/H2015/ && !/monitor/ {print $2; exit}')"

  visible: dongle
  function close() { popupOpen = false }

  function toggleMic() {
    root.bar.run("pactl set-source-mute " + micSource + " toggle")
    micRefresh.restart()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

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
    id: batteryProc
    command: [root.batteryCmd]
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
      }
    }
  }

  // ponytail: polls the dongle (one handshake per read); charging refreshes faster.
  Timer {
    interval: root.charging || root.popupOpen ? 15000 : 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!batteryProc.running) batteryProc.running = true
  }

  Process {
    id: micProc
    command: ["sh", "-c", "pactl get-source-mute " + root.micSource]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.micMuted = /yes/i.test(text)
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
    contentWidth: popup.fittedContentWidth(Style.space(300))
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

    ColumnLayout {
      id: card
      width: parent.width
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
          color: root.online ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.3)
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
    }
  }
}
