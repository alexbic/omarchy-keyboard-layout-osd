pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui

BorderSurface {
  id: card
  readonly property var paletteRoles: Commons.Color.popups
  readonly property var typeScale: Commons.Style.font
  required property string pluginVersion
  property string label: ""
  property bool shown: false
  property var selection: null
  signal action(string name, int index)

  function handleKey(event) {
    if (!selection) return
    event.accepted = true
    if (event.key === Qt.Key_Escape) action("cancel", -1)
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) action("commit", -1)
    else if (event.key === Qt.Key_Left) action("back", -1)
    else if (event.key === Qt.Key_Right) action("next", -1)
    else if (!event.isAutoRepeat) {
      if (event.key === Qt.Key_C || event.nativeScanCode === 54 ||
          event.key === Qt.Key_Up || event.key === Qt.Key_Down) action("mode", -1)
      else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4) action("pick", event.key - Qt.Key_1)
      else if (event.nativeScanCode >= 10 && event.nativeScanCode <= 13) action("pick", event.nativeScanCode - 10)
    }
  }

  // Keep the outgoing row alive while it folds into the compact label.
  property var menu: null
  onSelectionChanged: if (selection) menu = selection
  readonly property int count: menu ? menu.order.length : 0
  readonly property int cursor: menu ? menu.cursor : 0
  readonly property int cell: Commons.Style.space(66)
  readonly property int compactWidth: Commons.Style.space(170)
  readonly property int fullWidth: controls.width
  property real expansion: selection ? 1 : 0

  width: compactWidth + (fullWidth - compactWidth) * expansion
  height: Commons.Style.space(130) - Commons.Style.space(38) * expansion
  color: Commons.Util.alpha(Commons.Color.background, 0.92)
  borderSpec: Commons.Border.surfaceSpec("popups", "border", card.paletteRoles.border, Math.max(1, Commons.Style.space(2)))
  radius: Commons.Style.cornerRadius
  opacity: shown ? 1 : 0
  scale: 0.97 + 0.03 * opacity
  clip: true

  Behavior on expansion {
    NumberAnimation { duration: Commons.Style.duration(card.selection ? 250 : 180); easing.type: Easing.OutCubic }
  }
  Behavior on opacity {
    NumberAnimation { duration: Commons.Style.duration(card.shown ? 200 : 180); easing.type: Easing.OutCubic }
  }

  // Two slots let the new label appear immediately, even mid-transition.
  property bool useSecond: false
  onLabelChanged: {
    if (!label) return
    const current = useSecond ? second : first
    if (current.text === label) return
    const next = useSecond ? first : second
    next.text = label
    useSecond = !useSecond
  }

  component CompactLabel: Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    color: card.paletteRoles.text
    font.family: card.typeScale.family
    font.pixelSize: card.typeScale.displayLarge + Commons.Style.space(8)
    font.bold: true
    Behavior on opacity {
      enabled: card.opacity > 0 && !card.selection
      NumberAnimation { duration: Commons.Style.duration(130); easing.type: Easing.InOutSine }
    }
  }

  component IconButton: Rectangle {
    id: button
    required property string command
    required property string symbol
    required property string description
    readonly property bool isMode: command === "mode"
    readonly property color ink: isMode || hit.containsMouse ? Commons.Color.accent : card.paletteRoles.text

    width: Commons.Style.space(isMode ? 42 : 36)
    height: width
    radius: Commons.Style.space(9)
    color: Commons.Util.alpha(ink, hit.pressed ? 0.22 : hit.containsMouse ? 0.13 : 0)
    Behavior on color { ColorAnimation { duration: Commons.Style.duration(100) } }
    Accessible.role: Accessible.Button
    Accessible.name: description
    Accessible.onPressAction: card.action(command, -1)

    Canvas {
      anchors.centerIn: parent
      width: Commons.Style.space(button.isMode ? 25 : 16)
      height: width
      opacity: button.isMode || hit.containsMouse ? 1 : 0.7
      Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(100) } }
      property color stroke: button.ink
      property string icon: button.symbol
      onStrokeChanged: requestPaint()
      onIconChanged: requestPaint()
      onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.scale(width / 20, height / 20)
        ctx.strokeStyle = stroke
        ctx.lineWidth = button.isMode ? 1.8 : 2
        ctx.lineCap = "round"
        ctx.lineJoin = "round"
        ctx.beginPath()
        if (icon === "cycle") {
          ctx.arc(10, 10, 7, 0.15, 1.8 * Math.PI)
          ctx.moveTo(15.7, 1.6)
          ctx.lineTo(15.7, 6)
          ctx.lineTo(11.3, 6)
        } else if (icon === "mru") {
          ctx.moveTo(2.5, 6)
          ctx.lineTo(17.5, 6)
          ctx.lineTo(14, 2.5)
          ctx.moveTo(17.5, 14)
          ctx.lineTo(2.5, 14)
          ctx.lineTo(6, 17.5)
        } else if (icon === "commit") {
          ctx.moveTo(17, 4)
          ctx.lineTo(17, 12)
          ctx.lineTo(3, 12)
          ctx.moveTo(7, 8)
          ctx.lineTo(3, 12)
          ctx.lineTo(7, 16)
        } else {
          ctx.moveTo(5, 5)
          ctx.lineTo(15, 15)
          ctx.moveTo(5, 15)
          ctx.lineTo(15, 5)
        }
        ctx.stroke()
      }
    }
    MouseArea {
      id: hit
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: card.action(button.command, -1)
    }
  }

  Item {
    anchors.fill: parent
    opacity: card.label ? 1 - card.expansion : 0
    Behavior on opacity {
      enabled: !!card.selection
      NumberAnimation { duration: Commons.Style.duration(100); easing.type: Easing.OutCubic }
    }
    CompactLabel { id: first; opacity: card.useSecond ? 0 : 1 }
    CompactLabel { id: second; opacity: card.useSecond ? 1 : 0 }
  }

  Row {
    id: controls
    visible: opacity > 0
    enabled: !!card.selection
    opacity: card.expansion
    anchors.centerIn: parent
    spacing: Commons.Style.space(4)
    leftPadding: Commons.Style.space(16)
    rightPadding: Commons.Style.space(5)

    Item {
      anchors.verticalCenter: parent.verticalCenter
      width: card.cell * card.count
      height: Commons.Style.space(56)
      Row {
        Repeater {
          model: card.count
          delegate: Item {
            id: language
            required property int index
            readonly property bool selected: index === card.cursor
            width: card.cell
            height: Commons.Style.space(56)
            opacity: selected || hover.hovered ? 1 : 0.68
            Accessible.role: Accessible.RadioButton
            Accessible.name: card.menu.order[index].title
            Accessible.checked: selected
            Accessible.onPressAction: card.action("pick", index)
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: card.action("pick", language.index) }
            Text {
              anchors.centerIn: parent
              width: parent.width - Commons.Style.space(6)
              horizontalAlignment: Text.AlignHCenter
              text: card.menu.order[language.index].label
              textFormat: Text.PlainText
              font.family: card.typeScale.family
              font.pixelSize: card.typeScale.display
              fontSizeMode: Text.HorizontalFit
              font.bold: true
              color: language.selected ? Commons.Color.accent : card.paletteRoles.text
              Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
            }
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(140) } }
          }
        }
      }
      Rectangle {
        property real position: card.cursor
        anchors.bottom: parent.bottom
        width: card.cell / 2
        height: Commons.Style.space(3)
        radius: height / 2
        color: Commons.Color.accent
        x: card.cell * (position + 0.5) - width / 2
        Behavior on position {
          enabled: card.expansion > 0
          NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic }
        }
      }
    }

    IconButton {
      anchors.verticalCenter: parent.verticalCenter
      command: "mode"
      symbol: card.menu ? card.menu.mode : "mru"
      description: symbol === "cycle" ? qsTr("Cycle") : qsTr("Pair")
      Text {
        anchors.top: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width + Commons.Style.space(8)
        horizontalAlignment: Text.AlignHCenter
        text: "v" + card.pluginVersion
        textFormat: Text.PlainText
        font.family: card.typeScale.family
        font.pixelSize: card.typeScale.bodySmall
        fontSizeMode: Text.HorizontalFit
        color: card.paletteRoles.text
        opacity: 0.68
      }
    }
    Column {
      leftPadding: Commons.Style.space(8)
      spacing: Commons.Style.space(10)
      IconButton { command: "cancel"; symbol: command; description: qsTr("Cancel") }
      IconButton { command: "commit"; symbol: command; description: qsTr("Apply") }
    }
  }
}
