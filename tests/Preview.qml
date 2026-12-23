pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "LayoutModel.js" as Model

ShellRoot {
  KeyboardOsd { id: osd; overlayEnabled: false }

  FloatingWindow {
    id: preview
    title: "Keyboard Layout OSD " + osd.pluginVersion + " · Тест"
    implicitWidth: 720
    implicitHeight: 630
    color: "#17212d"
    onClosed: Qt.quit()

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      property bool held: false
      property int heldKey: 0
      // Learn the two sides in this window, without persisting hardware data.
      property string learning: ""
      property string candidate: ""
      property bool optionReady: false
      property bool firstReleased: false
      property bool doubleShift: true
      // Window-only KVM test. Never persist or print keyboard events.
      property int shiftPresses: 0
      property int shiftReleases: 0
      property int shiftPairs: 0
      property double lastShift: 0
      property int shiftGap: -1
      property string switchName: "Shift"
      property string switchId: ""
      property string optionId: ""
      property string conflict: ""
      readonly property string prompt: learning === "Option" && candidate && !optionReady
                                       ? "Отпустите правую Option и нажмите Enter"
                                       : (candidate ? "2 / 2    Нажмите левую клавишу " :
                                                   "1 / 2    Нажмите правую клавишу ") + learning
      property bool commandDown: false
      property bool optionDown: false
      property bool switching: false
      property string feedback: ""
      readonly property bool chord: commandDown && optionDown

      function modifierId(event) {
        // A remapped Super can arrive with a nonstandard scan code. Use both
        // fields so distinct keysyms also work when the scan code is zero.
        if (![Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Alt,
              Qt.Key_AltGr, Qt.Key_Shift].includes(event.key)) return ""
        return event.key + "/" + event.nativeScanCode
      }
      function learn(name) {
        forceActiveFocus()
        cancel()
        commandDown = false
        optionDown = false
        feedback = ""
        conflict = ""
        candidate = ""
        optionReady = false
        firstReleased = false
        shiftPair.stop()
        learning = name
      }
      function sample(event) {
        if (event.key === Qt.Key_Escape) {
          learn("")
          return
        }
        const isOption = learning === "Option"
        if (isOption) {
          // A single KVM gesture can generate several modifier events.
          // Keep the left sample closed until the user explicitly advances.
          if (candidate && !optionReady) {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) optionReady = true
            return
          }
          if (event.key !== Qt.Key_Alt && event.key !== Qt.Key_AltGr) return
        }
        const id = modifierId(event)
        if (!id || (learning === "Shift") !== (event.key === Qt.Key_Shift)) return
        // Advance on key-down only. A missing or translated release must
        // never leave calibration waiting for a key that is already up.
        feedback = ""
        if (!candidate) {
          candidate = id
          firstReleased = false
          return
        }
        if (candidate === id || (!firstReleased && !isOption)) {
          const why = candidate === id ? "Обе клавиши дают один сигнал." : "Окно не получило отпускание."
          if (isOption) {
            optionId = "disabled"
            conflict = why + " Проверка сочетания отключена."
          } else {
            switchId = ""
            doubleShift = false
            conflict = why + " Попробуйте «Двойной Shift»."
          }
        } else if (isOption && candidate === switchId) {
          conflict = "Этот сигнал уже назначен на переключение языка."
        } else if (isOption) {
          optionId = candidate
          hint("Правая Option распознана. Можно проверить сочетание.")
        } else {
          switchId = candidate
          switchName = learning
          doubleShift = false
          if (optionId === switchId) optionId = "disabled"
          hint("Готово. Теперь нажмите правую клавишу " + switchName + " для смены языка.")
        }
        candidate = ""
        learning = ""
      }
      function matchesRelease(event, id) {
        if (!id || id === "disabled") return false
        if (event.nativeScanCode && id.endsWith("/" + event.nativeScanCode)) return true
        // Qt may report a generic Shift release without a side-specific code.
        return id === modifierId(event) ||
               (event.key === Qt.Key_Shift && id.startsWith(Qt.Key_Shift + "/"))
      }
      function useDoubleShift() {
        learn("")
        doubleShift = true
        switchName = "Shift"
        switchId = ""
        hint("Нажмите Shift дважды подряд, без других клавиш.")
      }
      Timer {
        id: shiftPair
        property int downCode: -1
        property bool second: false
        interval: 400
      }
      Timer { id: shiftEcho; interval: 25 }
      function isOptionKey(event, id) {
        if (!id || id === switchId) return false
        if (optionId) return id === optionId
        return (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr) &&
               (event.nativeScanCode === 108 || event.nativeScanCode === 100)
      }
      function hint(message) {
        feedback = message
        clearHint.restart()
      }
      Timer {
        id: clearHint
        interval: 2800
        onTriggered: keys.feedback = ""
      }

      function action(name) {
        osd.handleEvent("custom", "alexbic.keyboard-osd:" + name)
      }
      Timer {
        id: hold
        interval: 700
        onTriggered: keys.action("settings")
      }
      function cancel() {
        hold.stop()
        switching = false
        held = false
        heldKey = 0
        osd.menuAction("cancel")
      }
      function press(event) {
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Shift) {
          const now = Date.now()
          shiftGap = lastShift && now - lastShift < 5000 ? now - lastShift : -1
          lastShift = now
          shiftPresses++
        }
        if (learning) {
          sample(event)
          return
        }
        if (osd.expanded) {
          previewCard.handleKey(event)
          return
        }
        if (doubleShift) {
          if (event.key === Qt.Key_Shift && !(event.modifiers & ~Qt.ShiftModifier) && !optionDown && !held && !osd.selection) {
            if (shiftEcho.running) return
            if (shiftPair.running && shiftPair.downCode !== -1) {
              if (shiftPair.downCode !== event.nativeScanCode) shiftPair.stop()
              return
            }
            shiftPair.second = shiftPair.running
            shiftPair.downCode = event.nativeScanCode
            shiftPair.restart()
            return
          }
          shiftPair.stop()
        }
        const id = modifierId(event)
        const trigger = !!switchId && id === switchId
        if (trigger) commandDown = true
        if (isOptionKey(event, id)) {
          optionDown = true
          hint("Окно получило правый Option")
        }
        if (chord) {
          if (switching || held || osd.selection) cancel()
          hint("Обе клавиши распознаны. Тест не запускает диктовку.")
          return
        }
        if (trigger) {
          if (event.modifiers & Qt.ControlModifier) return
          if (switchName !== "Shift" && (event.modifiers & Qt.ShiftModifier)) return
          hint("Распознана правая " + switchName)
          switching = true
          hold.start()
          return
        }
        if (switching) {
          cancel()
          return
        }
        if (event.key === Qt.Key_Escape) {
          if (held || osd.selection) cancel()
          else Qt.quit()
        } else if (!commandDown && (event.modifiers & Qt.AltModifier) && (event.key === Qt.Key_L || event.nativeScanCode === 46)) {
          held = true
          heldKey = event.key
          hold.start()
        }
      }
      function release(event) {
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Shift) shiftReleases++
        const id = modifierId(event)
        if (learning) {
          if (matchesRelease(event, candidate)) firstReleased = true
          return
        }
        if (doubleShift && event.key === Qt.Key_Shift && shiftPair.running &&
            shiftPair.downCode === event.nativeScanCode) {
          shiftPair.downCode = -1
          shiftEcho.restart()
          if (shiftPair.second) {
            shiftPair.stop()
            shiftPairs++
            action("toggle")
            hint("Двойной Shift распознан")
          }
          return
        }
        if (isOptionKey(event, id) || matchesRelease(event, optionId)) optionDown = false
        if (commandDown && matchesRelease(event, switchId)) {
          commandDown = false
          if (switching && hold.running) {
            hold.stop()
            action("toggle")
          }
          switching = false
          return
        }
        if (!held) return
        if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr || event.key === heldKey) {
          hold.stop()
          held = false
          heldKey = 0
        }
      }
      Connections {
        target: osd
        function onExpandedChanged() {
          if (!osd.expanded) keys.switching = false
        }
      }
      MouseArea {
        anchors.fill: parent
        onPressed: keys.forceActiveFocus()
      }
      Keys.onPressed: event => press(event)
      Keys.onReleased: event => release(event)
      onActiveFocusChanged: {
        if (activeFocus) return
        lastShift = 0
        shiftPair.stop()
        if (learning) {
          candidate = ""
          optionReady = false
        }
        if (held || switching) cancel()
        commandDown = false
        optionDown = false
      }

      Text {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 20 }
        color: keys.activeFocus ? "#c8d6e6" : "#f7c574"
        font.pixelSize: 17
        text: keys.activeFocus ? "Keyboard Layout OSD   ·   Тест активен" : "Щёлкните в окне, чтобы проверить клавиши"
      }
      Row {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 60 }
        spacing: 12
        Repeater {
          model: [keys.doubleShift ? "Shift × 2" : (keys.switchName === "Shift" ? "Правый Shift" : "Правый ⌘ Command"), "Правый ⌥ Option", "Обе клавиши"]
          Rectangle {
            required property int index
            required property string modelData
            readonly property bool down: index === 0 ? (keys.commandDown || shiftPair.running) : index === 1 ? keys.optionDown : keys.chord
            width: 160
            height: 36
            radius: 6
            color: down ? "#92e3c3" : "#283d53"
            Text {
              anchors.centerIn: parent
              text: parent.modelData
              color: parent.down ? "#0c2020" : "#e7f3fc"
              font.pixelSize: 14
            }
          }
        }
      }
      Text {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 111 }
        font.pixelSize: 15
        color: "#92e3c3"
        text: keys.feedback || keys.conflict || "В Omarchy правый Option может запустить системную диктовку"
      }
      Row {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 140 }
        spacing: 8
        Repeater {
          model: ["Shift", "Command", "Option", "Двойной Shift"]
          Rectangle {
            id: button
            required property int index
            required property string modelData
            width: 148
            height: 30
            radius: 5
            color: calibrationMouse.containsMouse || keys.learning === modelData || (!keys.learning && keys.doubleShift && index === 3) ? "#44617b" : "#283d53"
            Text {
              anchors.centerIn: parent
              text: button.index === 3 ? button.modelData : "Настроить " + button.modelData
              color: "#dbe6eb"
              font.pixelSize: 13
            }
            MouseArea {
              id: calibrationMouse
              anchors.fill: parent
              hoverEnabled: true
              onClicked: button.index === 3 ? keys.useDoubleShift() : keys.learn(button.modelData)
            }
          }
        }
      }
      Text {
        anchors.centerIn: parent
        visible: !!keys.learning
        font.pixelSize: 21
        color: "#f7c574"
        text: keys.prompt
      }
      Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 72 }
        visible: keys.doubleShift && !keys.learning
        font.pixelSize: 14
        color: keys.shiftPresses === keys.shiftReleases ? "#92e3c3" : "#f7c574"
        text: "Shift    Нажатий " + keys.shiftPresses + "    Отпусканий " + keys.shiftReleases
              + "    Пар " + keys.shiftPairs + (keys.shiftGap >= 0 ? "    " + keys.shiftGap + " мс" : "")
              + "      ·      Сбросить"
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            keys.shiftPresses = keys.shiftReleases = keys.shiftPairs = 0
            keys.lastShift = 0
            keys.shiftGap = -1
            shiftPair.stop()
            keys.forceActiveFocus()
          }
        }
      }
      Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 131 }
        font.pixelSize: 17
        color: "#92e3c3"
        text: osd.saved.recent.length ? "Тестовый язык    " + Model.labelFor(osd.saved.recent[0]) : "Подключаем тестовую клавиатуру…"
      }
      Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 94 }
        color: "#dbe6eb"
        font.pixelSize: 15
        text: {
          if (keys.learning) return "Нажимайте по одной клавише. Esc пропускает настройку."
          if (!osd.expanded && keys.doubleShift) return "Два нажатия Shift за 0,4 с меняют язык. Для меню удерживайте Option + L."
          if (!osd.expanded) return keys.switchId ? "Правый " + keys.switchName + " — смена языка    ·    Удержание 0,7 с — меню"
                                                  : "Удерживайте Option + L для настроек."
          return "← → или цифры — язык    ·    C — режим    ·    Enter — сохранить    ·    Esc — отменить"
        }
      }
      Row {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
        spacing: 10
        Repeater {
          model: ["Переключить", "Листать", "Выбрать", "Отмена", "Закрыть"]
          Rectangle {
            required property string modelData
            required property int index
            color: click.containsMouse ? "#44617b" : "#283d53"
            width: caption.implicitWidth + 30
            height: 40
            radius: 6
            Text {
              id: caption
              anchors.centerIn: parent
              text: parent.index === 1 && !osd.expanded ? "Удержать" : parent.modelData
              font.pixelSize: 14
              color: "#e7f3fc"
            }
            MouseArea {
              id: click
              anchors.fill: parent
              hoverEnabled: true
              onPressed: {
                keys.forceActiveFocus()
                if (keys.learning) keys.learn("")
                if (parent.index === 1) {
                  if (osd.expanded) osd.menuAction("next")
                  else hold.start()
                }
              }
              onReleased: if (parent.index === 1) hold.stop()
              onCanceled: if (parent.index === 1) keys.cancel()
              onClicked: {
                switch (parent.index) {
                  case 0: keys.cancel(); keys.action("toggle"); break
                  case 2: osd.menuAction("commit"); break
                  case 3: keys.cancel(); break
                  case 4: Qt.quit(); break
                }
              }
            }
          }
        }
      }
      // Keep the visual feedback on the display containing the preview.
      LayoutCard {
        id: previewCard
        pluginVersion: osd.pluginVersion
        anchors.centerIn: parent
        shown: !keys.learning && (osd.showing || osd.expanded)
        label: osd.layout
        selection: osd.expanded ? osd.selection : null
        onAction: (name, index) => osd.menuAction(name, index)
      }
    }
  }
}
