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

  readonly property bool powerSupported: powerLimit > 0
  readonly property int memPercent: memTotal > 0 ? Math.round(memUsed / memTotal * 100) : 0

  function refresh() {
    if (!queryProc.running) queryProc.running = true
  }

  function parseNumber(value) {
    var n = parseFloat(String(value).trim())
    return isFinite(n) ? n : 0
  }

  function formatGiB(mib) {
    return (mib / 1024).toFixed(1)
  }

  implicitWidth: gpuPresent ? button.implicitWidth : 0
  implicitHeight: gpuPresent ? button.implicitHeight : 0

  Component.onCompleted: refresh()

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
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.gpuPresent ? "󰢮 " + root.temp + "°" : ""
    slotSize: Style.bar.iconSlot * 2
    tooltipText: root.gpuPresent
      ? root.gpuName + " · " + root.util + "% · " + root.formatGiB(root.memUsed) + " GiB"
      : ""
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(520))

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
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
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
              text: root.gpuPresent
                ? (root.util + "% UTIL · " + root.temp + "°C · " + root.clock + " MHz").toUpperCase()
                : "NO GPU DETECTED"
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }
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
        // GP10x parts such as the MX150 return [N/A] for power.draw and
        // power.limit, which parses to 0 and leaves a permanently empty 0 W
        // meter. Fall back to the core clock, which those parts do report.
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
        color: Color.accent
        Behavior on width { NumberAnimation { duration: 250 } }
      }
    }
  }
}
