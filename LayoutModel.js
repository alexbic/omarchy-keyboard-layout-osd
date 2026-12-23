// No Qt dependencies. The key identifies the XKB map even if the list is reordered.
function isKeyboard(name) {
  return typeof name === "string" && name.length > 0 && name.length <= 256 &&
    !/^(hl-virtual-keyboard|power-button|sleep-button|lid-switch|video-bus)|(-wmi-hotkeys|-wireless-radio-control)(-\d+)?$/.test(name)
}

function labelFor(description) {
  const text = String(description || "").trim()
  if (/^(english\b|us$|gb$)/i.test(text)) return "EN"
  if (/^russian\b/i.test(text)) return "RU"
  if (/^(spanish\b|latam$)/i.test(text)) return "ES"
  if (/^german\b/i.test(text)) return "DE"
  if (/^french\b/i.test(text)) return "FR"
  return text.slice(0, 3).toUpperCase()
}

function layoutNames(rules) {
  const names = Object.create(null)
  let section = ""
  for (const line of rules.split("\n")) {
    if (line.startsWith("! ")) {
      section = line.trim()
    } else if (section === "! layout") {
      const m = line.match(/^\s+(\S+)\s+(.+)$/)
      if (m) names[m[1]] = m[2]
    } else if (section === "! variant") {
      const m = line.match(/^\s+(\S+)\s+([^: ]+): (.+)$/)
      if (m) names[m[2] + ":" + m[1]] = m[3]
    }
  }
  return names
}

function snapshot(text, lastKeyboard, names) {
  let devices
  try { devices = JSON.parse(text).keyboards } catch (_) { return null }
  if (!Array.isArray(devices)) return null
  const typed = devices.filter(k => k && isKeyboard(k.name) && typeof k.layout === "string" && k.layout)
  const kb = typed.find(k => k.name === lastKeyboard) || typed.find(k => k.main) || typed[0]
  if (!kb) return null

  const layouts = kb.layout.split(",")
  const variants = String(kb.variant || "").split(",")
  const active = kb.active_layout_index
  if (!Number.isInteger(active) || active < 0 || active >= layouts.length || layouts.length > 4) return null
  const valid = /^[\w.+-]{1,64}$/
  if (layouts.some(l => !valid.test(l)) || variants.some(v => v && !valid.test(v))) return null

  const keys = []
  const maps = layouts.map((code, index) => {
    const variant = variants[index]
    const id = variant ? code + ":" + variant : code
    const key = keys.includes(id) ? id + "#" + index : id
    keys.push(key)
    const title = names[id] || (names[code] || code.toUpperCase()) + (variant ? " (" + variant + ")" : "")
    return { key, index, title, label: labelFor(code) }
  })
  // Only synchronize devices for which an absolute index means the same thing.
  const keyboards = typed.filter(k => k.layout === kb.layout && (k.variant || "") === (kb.variant || ""))
                         .map(k => k.name)
  return { maps, active, keyboards }
}

function restore(text) {
  let data
  try { data = JSON.parse(text) } catch (_) {}
  const recent = data && Array.isArray(data.recent) ? data.recent.slice(0, 4) : []
  return { mode: data && data.mode === "cycle" ? "cycle" : "mru",
           recent: recent.filter(key => typeof key === "string" && key.length <= 135) }
}

// Only a compositor reading can update MRU. Browsing never enters the history.
function observe(seat, saved) {
  const current = seat.maps[seat.active].key
  const recent = [current]
  for (const key of saved.recent) {
    if (!recent.includes(key) && seat.maps.some(m => m.key === key)) recent.push(key)
  }
  return { mode: saved.mode, recent }
}

function start(seat, saved, direction) {
  if (!seat || seat.maps.length < 2) return null
  const ring = seat.maps.slice(seat.active).concat(seat.maps.slice(0, seat.active))
  const order = []
  if (saved.mode === "mru") {
    for (const key of observe(seat, saved).recent) order.push(ring.find(m => m.key === key))
  }
  for (const map of ring) {
    if (!order.includes(map)) order.push(map)
  }
  return { order, cursor: direction === 0 ? 0 : direction > 0 ? 1 : order.length - 1, keyboards: seat.keyboards, mode: saved.mode }
}

function step(selection, direction) {
  const n = selection.order.length
  return Object.assign({}, selection, { cursor: (selection.cursor + direction + n) % n })
}

// A mode change alone must leave the current language active. Rebuild the
// preview from the same snapshot, without observing any highlighted layout.
function changeMode(selection, saved, mode) {
  if (!selection || selection.mode === mode || !["mru", "cycle"].includes(mode)) return selection
  const maps = selection.order.slice().sort((a, b) => a.index - b.index)
  const seat = { maps, active: selection.order[0].index, keyboards: selection.keyboards }
  const preview = start(seat, {mode, recent: saved.recent}, 1)
  const selected = selection.order[selection.cursor].key
  preview.cursor = preview.order.findIndex(map => map.key === selected)
  return preview
}

if (typeof module !== "undefined") {
  module.exports = { isKeyboard, labelFor, layoutNames, snapshot, restore, observe, start, step, changeMode }
}
