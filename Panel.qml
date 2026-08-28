import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons

Panel {
  id: root
  moduleName: "dimapanov.nvidia"
  ipcTarget: "dimapanov.nvidia"

  property bool gpuPresent: false
  property string gpuName: ""
  property int util: 0
  property real memUsed: 0    // MiB
  property real memTotal: 0   // MiB
  property int temp: 0        // °C
  property real powerDraw: 0  // W
  property real powerLimit: 0 // W
  property int clock: 0       // MHz
  property int clockMax: 0    // MHz
  property string igpuName: ""

  // Which GPU newly launched apps render on. Driven by omarchy-gpu-mode, which
  // sets the PRIME offload variables in the systemd user environment that
  // uwsm-app hands to every app Omarchy starts.
  property string gpuMode: ""
  property bool modeBusy: false
  property bool modeAvailable: false
  // Resolved from the plugin's own folder so the helper ships with the plugin
  // instead of depending on something the user happens to have in PATH.
  readonly property string pluginDir: {
    var u = String(Qt.resolvedUrl("."))
    if (u.indexOf("file://") === 0) u = u.substring(7)
    return u.charAt(u.length - 1) === "/" ? u : u + "/"
  }
  readonly property string modeTool: pluginDir + "scripts/gpu-mode"

  // ---- Optimus offload detection -------------------------------------------
  // On a hybrid laptop the dGPU sits idle at its floor clock with ~1 MiB
  // allocated until something is actually offloaded onto it. Any one of three
  // signals is enough, because none of them fires reliably on its own:
  // a light Vulkan client shows 0% util and ~2 MiB but jumps to boost clock,
  // while an OpenGL client allocates memory without ever appearing in
  // --query-compute-apps.
  property bool gpuActive: false
  property int idleStreak: 0
  readonly property int idlePollsToSleep: 3
  readonly property int activeClockFloor: clockMax > 0 ? Math.round(clockMax * 0.45) : 800
  // A second, non-NVIDIA display device. Without one there is nothing to switch
  // between: the card always renders, so the whole active/asleep distinction
  // and the mode selector are meaningless and stay hidden.
  readonly property bool hybrid: igpuName !== ""
  readonly property bool modeSwitchVisible: hybrid && modeAvailable

  // Idle VRAM is ~1 MiB when the card is only an offload target, but hundreds
  // of MiB when it also drives a display. Learn the floor instead of assuming
  // it, so the widget does not report "rendering" forever on such a machine.
  property real memFloor: -1

  // The clock alone stays boosted for a few seconds after the last client
  // exits, so it only counts as activity when memory is allocated too.
  readonly property bool rawActive: gpuPresent && hybrid
    && (memUsed >= memFloor + 8
        || util >= 1
        || (clock >= activeClockFloor && memUsed > memFloor))

  readonly property bool powerSupported: powerLimit > 0
  readonly property int memPercent: memTotal > 0 ? Math.round(memUsed / memTotal * 100) : 0
  readonly property color liveColor: root.bar ? root.bar.urgent : Color.urgent
  readonly property color pulseDim: Qt.darker(root.liveColor, 2.4)
  property color pulseColor: root.liveColor
  readonly property color idleColor: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.4)

  function refresh() {
    if (!queryProc.running) queryProc.running = true
  }

  function readMode() {
    if (modeProc.running) return
    modeProc.command = [root.modeTool, "status"]
    modeProc.running = true
  }

  // omarchy-gpu-mode prints the resulting mode for every subcommand, so the
  // same process handles both reading and writing.
  function setMode(mode) {
    if (modeProc.running || mode === root.gpuMode) return
    root.modeBusy = true
    modeProc.command = [root.modeTool, mode]
    modeProc.running = true
  }

  function parseNumber(value) {
    var n = parseFloat(String(value).trim())
    return isFinite(n) ? n : 0
  }

  function formatGiB(mib) {
    return (mib / 1024).toFixed(1)
  }

  // "NVIDIA GeForce MX150" -> "MX150", "Intel UHD Graphics 620" -> "Intel UHD 620".
  // The pills are half a panel wide, so the marketing words have to go or the
  // part number - the only bit that identifies the chip - gets elided away.
  function shortName(name) {
    var out = String(name || "")
      .replace(/\bNVIDIA\b/gi, "")
      .replace(/\bGeForce\b/gi, "")
      .replace(/\bCorporation\b/gi, "")
      .replace(/\bGraphics\b/gi, "")
      .replace(/\s+/g, " ")
      .trim()
    return out !== "" ? out : String(name || "")
  }

  // Debounce the transition to idle so a game dropping to a quiet frame does
  // not make the bar glyph flicker between the two states.
  function updateActivity() {
    if (root.memFloor < 0 || root.memUsed < root.memFloor) root.memFloor = root.memUsed
    if (root.rawActive) {
      root.idleStreak = 0
      root.gpuActive = true
    } else {
      root.idleStreak++
      if (root.idleStreak >= root.idlePollsToSleep) root.gpuActive = false
    }
  }

  implicitWidth: gpuPresent ? button.implicitWidth : 0
  implicitHeight: gpuPresent ? button.implicitHeight : 0

  Component.onCompleted: {
    refresh()
    igpuProc.running = true
    readMode()
  }

  // The mode can be changed from a terminal too, so re-read it on every open
  // rather than trusting the cached value.
  onOpenedChanged: if (opened) readMode()

  Process {
    id: modeProc
    command: [root.modeTool, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var mode = String(text || "").trim()
        if (mode === "nvidia" || mode === "intel" || mode === "auto") {
          root.gpuMode = mode
          root.modeAvailable = true
        }
        root.modeBusy = false
      }
    }
  }

  // Keep both the bar glyph and the open panel fresh.
  Timer {
    interval: 2000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: queryProc
    command: ["nvidia-smi",
      "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw,power.limit,clocks.current.graphics,clocks.max.graphics",
      "--format=csv,noheader,nounits"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (raw === "") {
          root.gpuPresent = false
          root.gpuActive = false
          return
        }
        var parts = raw.split(",")
        for (var i = 0; i < parts.length; i++) parts[i] = parts[i].trim()

        root.gpuPresent = true
        root.gpuName = parts[0] || ""
        root.util = Math.round(root.parseNumber(parts[1]))
        root.memUsed = root.parseNumber(parts[2])
        root.memTotal = root.parseNumber(parts[3])
        root.temp = Math.round(root.parseNumber(parts[4]))
        root.powerDraw = root.parseNumber(parts[5])
        root.powerLimit = root.parseNumber(parts[6])
        root.clock = Math.round(root.parseNumber(parts[7]))
        root.clockMax = Math.round(root.parseNumber(parts[8]))
        root.updateActivity()
      }
    }
  }

  // One-shot: name the other display device, which is also what decides whether
  // this machine is hybrid at all.
  Process {
    id: igpuProc
    command: [root.modeTool, "igpu"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.igpuName = String(text || "").trim()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.gpuPresent ? "󰢮 " + root.temp + "°" : ""
    slotSize: Style.bar.iconSlot * 2
    // Lit in the urgent colour only while the dGPU is actually rendering, and
    // faded via WidgetButton's own `dimmed` handling while it sleeps. Do not
    // bind `opacity` here: WidgetButton already binds it and installs a
    // Behavior on it, and a second Behavior on the same property is rejected.
    active: root.hybrid && root.gpuActive
    activeColor: root.pulseColor
    dimmed: root.hybrid && !root.gpuActive
    tooltipText: !root.gpuPresent ? ""
      : !root.hybrid
        ? root.gpuName + " · " + root.util + "% · " + root.formatGiB(root.memUsed) + " GiB"
      : root.gpuActive
        ? root.gpuName + " — ACTIVE · " + root.util + "% · "
          + root.formatGiB(root.memUsed) + " GiB · " + root.clock + " MHz"
        : root.gpuName + " — idle · rendering on " + (root.igpuName || "integrated GPU")
    onPressed: function(b) { root.toggle() }
  }

  // Slow breathe while the dGPU is awake: the glyph swings between the theme's
  // urgent colour and a dark version of it, which reads clearly in peripheral
  // vision without being a hard blink. Colour is used rather than opacity
  // because WidgetButton owns the opacity property.
  SequentialAnimation {
    id: pulse
    running: root.gpuPresent && root.hybrid && root.gpuActive
    loops: Animation.Infinite
    ColorAnimation {
      target: root; property: "pulseColor"
      from: root.liveColor; to: root.pulseDim
      duration: 800; easing.type: Easing.InOutSine
    }
    ColorAnimation {
      target: root; property: "pulseColor"
      from: root.pulseDim; to: root.liveColor
      duration: 800; easing.type: Easing.InOutSine
    }
    onRunningChanged: if (!running) root.pulseColor = root.liveColor
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(720))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: panelColumn
        width: parent.width
        spacing: Style.space(14)

        // ---------- Hero: GPU icon · name/status ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

          Text {
            id: heroIcon
            text: "󰢮"
            color: root.hybrid && root.gpuActive ? root.liveColor : root.idleColor
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { ColorAnimation { duration: 220 } }
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              text: root.gpuName || "NVIDIA GPU"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              text: !root.gpuPresent ? "NO GPU DETECTED"
                : !root.hybrid
                  ? (root.util + "% UTIL · " + root.temp + "°C · " + root.clock + " MHz")
                : root.gpuActive
                  ? "RENDERING · " + root.util + "% · " + root.temp + "°C · " + root.clock + " MHz"
                  : "ASLEEP · " + root.temp + "°C · " + root.clock + " MHz"
              color: root.hybrid && root.gpuActive ? root.liveColor : Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
              Behavior on color { ColorAnimation { duration: 220 } }
            }
          }
        }

        // ---------- Which GPU is drawing right now (hybrid machines only) ----
        PanelSeparator {
          visible: root.hybrid
          foreground: root.bar.foreground
        }

        PanelSectionHeader {
          visible: root.hybrid
          text: "ACTIVE RENDERER"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Row {
          visible: root.hybrid
          width: parent.width
          spacing: Style.space(8)

          RendererPill {
            width: (parent.width - Style.space(8)) / 2
            label: root.shortName(root.igpuName) || "INTEGRATED"
            lit: !root.gpuActive
          }

          RendererPill {
            width: (parent.width - Style.space(8)) / 2
            label: root.shortName(root.gpuName) || "NVIDIA"
            lit: root.gpuActive
            breathing: true
          }
        }

        // ---------- Force a GPU for anything launched from now on ----------
        // Hidden unless the machine is hybrid and the helper actually ran, so
        // a broken install shows nothing rather than dead buttons.
        PanelSeparator {
          visible: root.modeSwitchVisible
          foreground: root.bar.foreground
        }

        PanelSectionHeader {
          visible: root.modeSwitchVisible
          text: "GPU FOR NEW APPS"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        ButtonGroup {
          id: modeGroup
          visible: root.modeSwitchVisible
          width: parent.width
          enabled: !root.modeBusy
          opacity: root.modeBusy ? 0.5 : 1.0
          options: [
            { value: "auto",   label: "AUTO",   tooltip: "Omarchy's default: OpenGL on the dGPU, Vulkan left to the app" },
            { value: "intel",  label: "INTEL",  tooltip: "Keep the dGPU out of it — OpenGL and Vulkan both on the integrated GPU" },
            { value: "nvidia", label: "NVIDIA", tooltip: "Force OpenGL and Vulkan onto the dGPU for every app started from now on" }
          ]
          value: root.gpuMode
          foreground: root.bar.foreground
          background: Color.popups.background
          accent: Color.accent
          fontFamily: root.bar.fontFamily
          focusable: false
          onChanged: function(v) { root.setMode(v) }

          Behavior on opacity { NumberAnimation { duration: 150 } }
        }

        Text {
          visible: root.modeSwitchVisible
          width: parent.width
          text: root.gpuMode === "auto"
            ? "AUTO forces nothing — Linux has no per-app arbitration, so each app picks for itself from what the session already exports. Applies to apps launched from now on."
            : "Applies to apps launched from now on. Already-running apps and the compositor keep the GPU they started on."
          color: Qt.darker(root.bar.foreground, 1.5)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        // ---------- Utilization ----------
        PanelSeparator {
          foreground: root.bar.foreground
        }

        MeterRow {
          width: parent.width
          label: "UTILIZATION"
          fraction: root.util / 100
          valueText: root.util + "%"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        // ---------- Memory ----------
        MeterRow {
          width: parent.width
          label: "MEMORY"
          fraction: root.memTotal > 0 ? root.memUsed / root.memTotal : 0
          valueText: root.formatGiB(root.memUsed) + " / " + root.formatGiB(root.memTotal) + " GiB"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        // ---------- Temperature ----------
        MeterRow {
          width: parent.width
          label: "TEMPERATURE"
          fraction: Math.max(0, Math.min(1, root.temp / 100))
          valueText: root.temp + "°C"
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        // ---------- Power, or clock where the GPU reports no power telemetry --
        // GP10x parts such as the MX150 return [N/A] for power.draw/power.limit,
        // which would leave a permanently empty 0 W meter. Fall back to the
        // core clock, which those parts do report and which is the clearest
        // sign that work has been offloaded onto the card.
        MeterRow {
          width: parent.width
          label: root.powerSupported ? "POWER" : "CORE CLOCK"
          fraction: root.powerSupported
            ? Math.max(0, Math.min(1, root.powerDraw / root.powerLimit))
            : (root.clockMax > 0 ? Math.max(0, Math.min(1, root.clock / root.clockMax)) : 0)
          valueText: root.powerSupported
            ? root.powerDraw.toFixed(0) + " / " + root.powerLimit.toFixed(0) + " W"
            : root.clock + (root.clockMax > 0 ? " / " + root.clockMax + " MHz" : " MHz")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Item {
          width: parent.width
          height: Style.space(4)
        }
      }
    }
  }

  component RendererPill: Rectangle {
    id: pill
    property string label: ""
    property bool lit: false
    property bool breathing: false

    height: Style.space(30)
    radius: Style.cornerRadius
    color: "transparent"
    border.width: 1
    border.color: pill.lit
      ? (pill.breathing ? root.liveColor : root.bar.foreground)
      : Qt.darker(root.bar.foreground, 2.2)

    Behavior on border.color { ColorAnimation { duration: 220 } }

    Rectangle {
      id: dot
      width: Style.space(7)
      height: width
      radius: width / 2
      anchors.left: parent.left
      anchors.leftMargin: Style.space(9)
      anchors.verticalCenter: parent.verticalCenter
      color: pill.lit
        ? (pill.breathing ? root.liveColor : root.bar.foreground)
        : Qt.darker(root.bar.foreground, 2.2)
      Behavior on color { ColorAnimation { duration: 220 } }

      SequentialAnimation {
        running: pill.lit && pill.breathing
        loops: Animation.Infinite
        NumberAnimation {
          target: dot; property: "opacity"
          from: 1.0; to: 0.25; duration: 750; easing.type: Easing.InOutSine
        }
        NumberAnimation {
          target: dot; property: "opacity"
          to: 1.0; duration: 750; easing.type: Easing.InOutSine
        }
        onRunningChanged: if (!running) dot.opacity = 1.0
      }
    }

    Text {
      anchors.left: dot.right
      anchors.leftMargin: Style.space(8)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: pill.label.toUpperCase()
      color: pill.lit ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.8)
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 0.8
      elide: Text.ElideRight
      Behavior on color { ColorAnimation { duration: 220 } }
    }
  }

  component MeterRow: Column {
    id: meterRow
    property string label: ""
    property real fraction: 0
    property string valueText: ""
    property color foreground: Color.foreground
    property string fontFamily: ""

    spacing: Style.space(6)

    Item {
      width: parent.width
      implicitHeight: Math.max(meterHeader.implicitHeight, meterValue.implicitHeight)

      PanelSectionHeader {
        id: meterHeader
        text: meterRow.label
        foreground: meterRow.foreground
        fontFamily: meterRow.fontFamily
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: meterValue
        text: meterRow.valueText
        color: Qt.darker(meterRow.foreground, 1.4)
        font.family: meterRow.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    CursorSurface {
      width: parent.width
      height: Style.space(18)
      bordered: true
      foreground: meterRow.foreground
      radius: Style.cornerRadius

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(4)
        width: Math.max(radius, (parent.width - Style.space(8)) * Math.max(0, Math.min(1, meterRow.fraction)))
        radius: Math.max(1, Style.cornerRadius - Style.space(2))
        // Tint the fill while the dGPU is awake so the whole panel reads as live.
        color: root.hybrid && root.gpuActive ? root.liveColor : Color.accent
        Behavior on width { NumberAnimation { duration: 250 } }
        Behavior on color { ColorAnimation { duration: 220 } }
      }
    }
  }
}
