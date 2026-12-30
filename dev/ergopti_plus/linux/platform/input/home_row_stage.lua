--- platform/input/home_row_stage.lua

--- ==============================================================================
--- MODULE: Home Row Stage (Linux)
--- DESCRIPTION:
--- Runs the shared home row machine (tap_hold/engine/home_row.lua) in front of
--- everything the keyboard hook does with a key. A letter it holds back reaches
--- the tap-hold engine, the hotstrings and the metrics when it is decided, as the
--- event it was; a modifier it holds is an output of the driver's own, as the hold
--- of a tap-hold key is.
---
--- FEATURES & RATIONALE:
--- 1. No machine, no cost: without the setting the hook asks one nil test.
--- 2. The hook dispatches; this module decides nothing about sources or output
---    ownership, so releases go to the owner of their press.
--- 3. A key the machine swallowed when it was replaced stays swallowed until its
---    release, which would otherwise reach the desktop with no press.
--- ==============================================================================

local EvdevCodes = require("platform.input.evdev_codes")
local HomeRow = require("tap_hold.engine.home_row")
local InputEvent = require("platform.input.event")

local M = {}

-- The key each modifier is, the left one as the tap-hold holds press.
local MODIFIER_CODE = {
	ctrl = EvdevCodes.KEY_LEFTCTRL, shift = EvdevCodes.KEY_LEFTSHIFT,
	alt = EvdevCodes.KEY_LEFTALT, super = EvdevCodes.KEY_LEFTMETA,
}
-- The ones whose lone release opens a menu or the launcher.
local OPENS_A_MENU = { alt = true, super = true }

local ports = nil    -- the hook's, given with the machine
local machine = nil
local orphans = {}   -- keys a replaced machine swallowed, until released
-- The events the machine let go of: the hook does not offer them again.
local settled = setmetatable({}, { __mode = "k" })
-- Where and when each event came, beside it and never in it: the hook proves an
-- event's origin by its fields being the ones the kernel gave.
local arrival_source = setmetatable({}, { __mode = "k" })
local arrival_ms = setmetatable({}, { __mode = "k" })





-- =========================
-- =========================
-- ======= 1/ Output =======
-- =========================
-- =========================

local function send(code, value, mask)
	-- The holder is the producer the hook keeps these modifiers' output ownership under.
	ports.dispatch({ type = InputEvent.EV_KEY, code = code, value = value, remapped = true, holder = "home_row", mask = mask }, nil)
end

--- Sends a key event the machine let go of: the original one, or its release when
--- the machine types a letter whole.
local function emit_key(value, original)
	local event = original
	if original.value ~= value then
		event = {}
		for field, stored in pairs(original) do event[field] = stored end
		event.value = value
		arrival_ms[event] = arrival_ms[original]
	end
	settled[event] = true
	ports.dispatch(event, arrival_source[original])
	ports.retain(event, false)
end

local function emit(kind, name, value, detail)
	if kind == "key" then return emit_key(value, detail) end
	if detail and OPENS_A_MENU[name] then
		-- The masking key of the tap-hold engine's own lone releases.
		send(EvdevCodes.KEY_F24, InputEvent.VALUE_DOWN, true)
		send(EvdevCodes.KEY_F24, InputEvent.VALUE_UP, true)
	end
	send(MODIFIER_CODE[name], value)
end





-- =============================
-- =============================
-- ======= 2/ Life cycle =======
-- =============================
-- =============================

--- Installs a machine, or removes it with nil. What the previous one held is let
--- go first.
--- @param settings table|nil home_row_settings.machine's, its keys in evdev codes.
--- @param hook table { dispatch = function(event, source), layer_active = function(),
---   modifier_held = function(), now_ms = function() -> number, retain =
---   function(event, held), trace = function|nil }: retain keeps an event's origin
---   provable while it waits
function M.set(settings, hook)
	if machine then
		local previous = machine
		machine = nil
		for _, key in ipairs(previous:close(ports.now_ms())) do orphans[key] = true end
	end
	ports = hook
	if settings then
		machine = HomeRow.new(settings, { emit = emit, layer_active = hook.layer_active,
			modifier_held = hook.modifier_held, trace = hook.trace })
	end
end

--- Whether a machine runs or a key it swallowed is still down.
--- @return boolean
function M.active()
	return machine ~= nil or next(orphans) ~= nil
end

--- Lets go of every held modifier and types what waits (a stop, a lost stream).
function M.release_all()
	if machine then machine:release_all(ports.now_ms()) end
end

--- What a lock or a sleep does: the modifiers held go up, or they would act on
--- what is typed next, the password first.
--- @param forget function Called first: what else the session's end forgets.
--- @return function on_session_left
function M.on_session_left(forget)
	return function()
		forget()
		M.release_all()
	end
end





-- =========================
-- =========================
-- ======= 3/ Events =======
-- =========================
-- =========================

--- When an event the machine let go of was struck: its own time, not now.
--- @param event table
--- @return number|nil at_ms Nil for an event of the kernel's own order.
function M.struck_at(event)
	return settled[event] and arrival_ms[event] or nil
end

--- Offers one physical key event.
--- @param event table The decoded event.
--- @param source string The keyboard it comes from.
--- @param at_ms number
--- @param key integer What the tap-hold engine knows the key by, so a key its
---   keyboard sets apart is not a home row key.
--- @return boolean taken False: the hook goes on with it.
function M.take(event, source, at_ms, key)
	if settled[event] then return false end
	if orphans[key] then
		if event.value == InputEvent.VALUE_REPEAT then return true end
		orphans[key] = nil
		if event.value == InputEvent.VALUE_UP then return true end
	end
	if not machine then return false end
	arrival_source[event], arrival_ms[event] = source, at_ms
	-- evdev tells a repeat from a press, so a second press means a release was lost.
	if event.value == InputEvent.VALUE_DOWN and machine:is_down(key) then
		machine:event(key, InputEvent.VALUE_UP, at_ms, event)
	end
	if not machine:is_untouched(key) then ports.retain(event, true) end
	local taken = machine:event(key, event.value, at_ms, event)
	if not taken then ports.retain(event, false) end
	return taken
end

--- Lets the delay decide.
--- @param now_ms number
function M.tick(now_ms)
	if machine then machine:tick(now_ms) end
end

--- A click or the wheel under a held modifier.
function M.pointer()
	if machine then machine:pointer() end
end

return M
