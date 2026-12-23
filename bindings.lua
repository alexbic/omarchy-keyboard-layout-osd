-- Optional Hyprland Lua bindings. Pass one keyboard name to loadfile's
-- returned function to limit all shortcuts to that device.
local keyboard = ...
local function bind(keys, callback, options)
  options = options or {}
  if keyboard then
    options.device = { inclusive = true, list = { keyboard } }
  end
  return hl.bind(keys, callback, options)
end

-- Alt + L only opens settings. Once open, the panel owns navigation.
local modifier, key = "ALT", "L"
local release_keys = { "Alt_L", "Alt_R" }
local hold

local function send(action)
  hl.dispatch(hl.dsp.event("alexbic.keyboard-osd:" .. action))
end

-- Count complete taps, never repeated key-down notifications. Use compositor
-- timers because forwarded keyboard timestamps may be missing or inconsistent.
local pending, settling, probe
local held = {}
local blockers = { [37]=true, [105]=true, [64]=true, [108]=true, [133]=true, [134]=true }

local function report(status)
  if probe then send("probe-" .. status) end
end

-- Only the local test command arms diagnostics. Emit fixed status words,
-- never a keycode, device, typed character or window title.
function alexbic_keyboard_osd_probe(action)
  probe = nil
  if action ~= "start" then return end
  local session = {}
  probe = session
  pending, settling = nil, nil
  hl.timer(function()
    if probe == session then probe = nil end
  end, {type="oneshot", timeout=15000})
  report("ready")
end

local function shift_down(code)
  if hold or next(held) then
    pending = nil
    report("blocked")
    return
  end
  if settling or (pending and pending.code == code) then
    report("duplicate")
    return
  end
  if pending and pending.code then
    -- Both Shifts held together are a chord, not two successive taps.
    pending = nil
    report("overlap")
    return
  end

  local tap = {code = code, second = pending ~= nil}
  pending = tap
  report(tap.second and "second" or "first")
  hl.timer(function()
    if pending == tap then
      pending = nil
      report(tap.code and "held" or "expired")
    end
  end, {type="oneshot", timeout=400})
end

local function shift_up(code)
  if not pending or pending.code ~= code then return end
  -- Ignore an immediate replay of the same tap by the input bridge.
  local tap = pending
  settling = tap
  hl.timer(function()
    if settling == tap then settling = nil end
  end, {type="oneshot", timeout=25})
  if tap.second then
    -- Wait for release so Shift + a letter on the second tap can cancel.
    pending = nil
    report("pair")
    send("toggle")
  else
    tap.code = nil
    report("released")
  end
end

local function stop_hold()
  hold = nil
end

local function start_hold()
  if hold then return end
  local ticket = {}
  hold = ticket
  hl.timer(function()
    if hold ~= ticket then return end
    hold = nil
    send("settings")
  end, {type="oneshot", timeout=700})
end

hl.on("input.keyboard.key", function(code, _, state)
  if code == 50 or code == 62 then
    if not keyboard then
      if state == 1 then shift_down(code)
      elseif state == 0 then shift_up(code) end
    end
    return
  end
  if state == 0 then
    held[code] = nil
    if not keyboard and ((modifier == "ALT" and (code == 64 or code == 108))
        or (key == "L" and code == 46)) then stop_hold() end
    return
  end
  if state ~= 1 then return end
  if blockers[code] then held[code] = true end
  if pending then report("cancel") end
  pending = nil
end)

-- Only a manually scoped configuration needs the native device filter.
if keyboard then
  for _, code in ipairs({ 50, 62 }) do
    for _, release in ipairs({false, true}) do
      local handler = release and shift_up or shift_down
      bind("code:" .. code, function() handler(code) end, {
        release = release, non_consuming = true, transparent = true, ignore_mods = true,
      })
    end
  end
end

bind(modifier .. " + " .. key, start_hold, { description = "Keyboard Layout OSD: settings" })
local on_release = {
  release = true, transparent = true, ignore_mods = true, non_consuming = true,
}
bind(key, stop_hold, on_release)
for _, name in ipairs(release_keys) do bind(name, stop_hold, on_release) end
