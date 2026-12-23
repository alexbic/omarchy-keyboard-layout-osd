-- Exercise the real binding callbacks without a running compositor.
local binds, events = {}, {}
local input
local clock, timers = 0, {}
local function advance(ms)
  clock = clock + ms
  for i = #timers, 1, -1 do
    if timers[i].due <= clock then table.remove(timers, i).callback() end
  end
end
hl = {
  timer = function(callback, opts)
    assert(opts.type == "oneshot")
    table.insert(timers, {due=clock + opts.timeout, callback=callback})
  end,
  on = function(name, listener)
    assert(name == "input.keyboard.key")
    input = listener
  end,
  bind = function(keys, callback, opts)
    local bind = { callback = callback, opts = opts, enabled = true }
    function bind:set_enabled(value) self.enabled = value end
    if keys:match("^code:") and opts.release then keys = keys .. ":up" end
    binds[keys] = bind
    return bind
  end,
  dsp = { event = function(data) return data end },
  dispatch = function(event) table.insert(events, event) end,
}
assert(loadfile("bindings.lua"))("laptop")
for _, bind in pairs(binds) do
  assert(bind.opts.device.inclusive and bind.opts.device.list[1] == "laptop")
end
assert(binds["code:50"].opts.non_consuming and binds["code:62"].opts.non_consuming)
input(50, 0, 1)
input(62, 0, 1)
assert(#events == 0)
binds["code:50"].callback()
binds["code:50:up"].callback()
advance(100)
binds["code:62"].callback()
assert(#events == 0)
binds["code:62:up"].callback()
assert(#events == 1)
events, binds = {}, {}
dofile("bindings.lua")
local function press(key)
  local bind = assert(binds[key])
  if bind.enabled then bind.callback() end
end

local open = "ALT + L"
local opts = binds.Alt_L.opts
assert(opts.release and opts.transparent and opts.non_consuming and opts.ignore_mods)
assert(not binds["ALT + Escape"] and not binds["ALT + Return"] and not binds["ALT + C"])
local function expect(...)
  local actions = { ... }
  assert(#events == #actions)
  for i, action in ipairs(actions) do
    assert(events[i] == "alexbic.keyboard-osd:" .. action)
  end
  events = {}
end

-- Neither a short tap nor a late release from an older chord can switch.
for _, release in ipairs({"L", "Alt_L", "Alt_R"}) do
  press(open)
  advance(699)
  press(release)
  advance(1)
  expect()
end
for _, code in ipairs({46,64,108}) do
  press(open)
  input(code, 0, 0)
  advance(710)
  expect()
end
press(open)
advance(200)
press(open)
advance(500)
expect("settings")
press("L")
press("Alt_L")
advance(11000)
expect()
press(open)
advance(300)
press("L")
press(open)
advance(410)
expect()
advance(290)
expect("settings")
press("Alt_R")
press("L")
expect()

-- Test the raw event path without keyboard timestamps or native Shift binds.
assert(not binds["code:50"] and not binds["code:62"])
local function down(code) input(code, 0, 1) end
local function up(code) input(code, 0, 0) end
local function tap(code)
  down(code)
  advance(45)
  up(code)
end
local function reset()
  advance(450)
  expect()
end

tap(50)
reset()
down(62)
advance(100)
down(62) -- duplicate down without a release
input(62, 0, 2) -- repeat
up(62)
up(62)
reset()
tap(50)
tap(50) -- replay within 25 ms of release
reset()
down(50)
down(62)
up(50)
up(62)
reset()
down(50)
advance(401)
up(50)
tap(62)
reset()
tap(62)
advance(80)
down(62)
advance(401)
up(62)
reset()
tap(50)
advance(80)
down(50)
tap(38) -- second Shift used to type an uppercase letter
up(50)
reset()
tap(50)
tap(38)
tap(62)
reset()

for _, pair in ipairs({{50,50}, {62,62}, {50,62}, {62,50}}) do
  tap(pair[1])
  advance(354) -- second press at 399 ms, first timer fires before release
  down(pair[2])
  advance(60)
  expect()
  up(pair[2])
  up(pair[2])
  expect("toggle")
  reset()
end
for _, code in ipairs({37,105,64,108,133,134}) do
  down(code)
  tap(50)
  advance(100)
  tap(50)
  up(code)
  reset()
end
press(open)
tap(62)
advance(100)
tap(62)
press("Alt_L")
expect()

alexbic_keyboard_osd_probe("start")
down(50)
down(50)
up(50)
tap(38)
down(37)
tap(50)
up(37)
tap(50)
advance(401)
expect("probe-ready", "probe-first", "probe-duplicate", "probe-released", "probe-cancel",
       "probe-blocked", "probe-first", "probe-released", "probe-expired")
tap(50)
advance(80)
tap(62)
expect("probe-first", "probe-released", "probe-second", "probe-pair", "toggle")
advance(15000)
tap(62)
advance(100)
tap(62)
expect("toggle")
print("Binding checks passed")
