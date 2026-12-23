const test = require("node:test")
const assert = require("node:assert/strict")
const model = require("../LayoutModel.js")

function devices(keyboards, name = "") {
  return model.snapshot(JSON.stringify({ keyboards }), name, {})
}

function seat(active = 0, layout = "us,ru,es,de") {
  return devices([{ name: "kbd", active_layout_index: active, layout }])
}

const initial = model.restore("")
const chosen = s => s.order[s.cursor].key

test("quick taps alternate the last two, including after a restart", () => {
  let saved = initial
  for (const [index, expected] of [[0, "ru"], [1, "us"], [0, "ru"], [2, "us"], [0, "es"]]) {
    saved = model.observe(seat(index), saved)
    const restored = model.restore(JSON.stringify(saved))
    assert.equal(chosen(model.start(seat(index), restored, 1)), expected)
  }
})

test("preview is reversible and does not modify the saved pair", () => {
  const saved = { mode: "mru", recent: ["es", "us", "ru"] }
  const menu = model.start(seat(2), saved, 1)
  assert.deepEqual(menu.order.map(m => m.key), ["es", "us", "ru", "de"])
  assert.equal(chosen(model.step(menu, 1)), "ru")
  assert.equal(chosen(model.step(menu, -1)), "es")
  const back = model.start(seat(2), saved, -1)
  assert.equal(chosen(back), "de")
  assert.equal(chosen(model.step(back, 1)), "es")
  assert.deepEqual(saved.recent, ["es", "us", "ru"])
  assert.equal(chosen(menu), "us")
})

test("cycle follows XKB order, including wrapping, independently of history", () => {
  const saved = { mode: "cycle", recent: ["de", "ru"] }
  assert.equal(chosen(model.start(seat(3), saved, 1)), "us")
  assert.equal(chosen(model.start(seat(3), saved, -1)), "es")
})

test("switching the chooser mode alone keeps the active language and the saved pair", () => {
  const saved = { mode: "mru", recent: ["ru", "us", "es"] }
  const menu = model.start(seat(1, "us,ru,es"), saved, 0)
  const cycle = model.changeMode(menu, saved, "cycle")
  assert.equal(chosen(cycle), "ru")
  assert.equal(chosen(model.step(cycle, 1)), "es")
  assert.equal(model.step(cycle, 1).mode, "cycle")
  const pair = model.changeMode(cycle, saved, "mru")
  assert.equal(chosen(pair), "ru")
  assert.equal(chosen(model.step(pair, 1)), "us")
  assert.deepEqual(saved, { mode: "mru", recent: ["ru", "us", "es"] })
  assert.equal(chosen(menu), "ru")
  assert.equal(chosen(model.changeMode(model.step(menu, 1), saved, "cycle")), "us")
})

test("filter stale keys and preserve the pair across reordering", () => {
  const saved = model.restore('{"recent":["de","us","us","es"]}')
  const updated = seat(1, "ru,es,us")
  assert.deepEqual(model.observe(updated, saved).recent, ["es", "us"])
  assert.equal(model.start(updated, saved, 1).order[1].index, 2)
  assert.equal(model.start(seat(0, "us"), saved, 1), null)
  assert.equal(chosen(model.start(seat(1, "us,ru"), saved, 1)), "us")
})

test("select physical keyboards sharing the event device's layout and variants", () => {
  const base = { layout: "us,us,ru", variant: ",intl,", active_layout_index: 1 }
  const group = devices([
    { ...base, name: "power-button", main: true },
    { ...base, name: "hl-virtual-keyboard-1" },
    { ...base, name: "video-bus" },
    { ...base, name: "other", main: true, layout: "fr" },
    { ...base, name: "other-map", variant: "" },
    { ...base, name: "usb" }, { ...base, name: "kbd" }
  ], "kbd")
  assert.deepEqual(group.keyboards, ["usb", "kbd"])
  assert.deepEqual(group.maps.map(m => m.key), ["us", "us:intl", "ru"])
  assert.equal(chosen(model.start(group, initial, 1)), "ru")
})

test("ignore bad readings and broken state", () => {
  assert.equal(model.snapshot("!", "", {}), null)
  assert.equal(seat(-1), null)
  assert.equal(seat(3, "us,ru"), null)
  assert.equal(seat(0, "us,<img>"), null)
  assert.equal(devices([null, {}]), null)
  assert.deepEqual(model.restore("null"), initial)
  assert.deepEqual(model.restore('{"recent":[false,{}],"mode":"bad"}'), initial)
})

test("XKB variant descriptions and text-only labels", () => {
  const names = model.layoutNames("! layout\n  us    English (US)\n! variant\n intl   us: English (US, intl.)")
  assert.equal(names["us:intl"], "English (US, intl.)")
  assert.equal(model.labelFor("English (US, intl.)"), "EN")
  assert.equal(model.labelFor("Russian"), "RU")
  assert.equal(model.labelFor("Spanish"), "ES")
  assert.equal(model.labelFor('<img src="file:///example">'), "<IM")
})
