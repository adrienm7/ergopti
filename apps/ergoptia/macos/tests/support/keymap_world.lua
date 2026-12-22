--- tests/support/keymap_world.lua

--- ==============================================================================
--- MODULE: Keymap World (macOS tests)
--- DESCRIPTION:
--- Loads the real keymap graph over the Hammerspoon stub, with the prediction
--- engine, the metrics and the tooltip replaced by captures, and returns a
--- driver that presses keys through the real key-down eventtap.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local KEYCODE_LETTER = 0

local function nothing() end
local function never() return false end

--- Adds functions that do nothing to a module double.
local function silence(module, names)
	for _, name in ipairs(names) do module[name] = nothing end
	return module
end

--- Forgets the keymap graph, so that the case loads its own.
local function forget_graph(keep)
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.in_module_family(name, "hotstrings.engine.expander")
			or helpers.is_driver_module(name)) then
			package.loaded[name] = nil
		end
	end
	for name, module in pairs(keep or {}) do package.loaded[name] = module end
end

--- The prediction engine, whose bubble also shows a dictionary suggestion.
local function prediction_double(effects)
	local engine = { predictions = {}, visible = false }
	effects.engine = engine
	local function clear()
		engine.predictions, engine.visible = {}, false
	end
	return silence({
		init = function() return true end,
		get_llm_enabled = never, handle_chain_signal = never, has_pending_work = never,
		reset = function()
			clear()
			local tooltip = package.loaded["core.ui.ui.tooltip"]
			return tooltip and tooltip.hide_forced_silent()
		end,
		is_visible = function() return engine.visible end,
		get_predictions = function() return engine.predictions end,
		get_current_index = function() return 1 end,
		get_navigation_mods = function() return {} end,
		get_validation_mods = function() return {} end,
		local_suggestion_visible = function()
			local first = engine.predictions[1]
			return engine.visible and first ~= nil and first.local_suggestion == true
		end,
		show_local_suggestion = function(text, on_accept)
			engine.predictions = { { to_type = text, on_accept = on_accept, local_suggestion = true } }
			engine.visible, effects.suggested = true, text
			return true
		end,
		consume = function(idx)
			local all = engine.predictions
			clear()
			return all[idx], all
		end,
	}, { "set_runtime_guard" })
end

--- The tooltip, reduced to the rows it shows.
local function tooltip_double(effects)
	local function hide() effects.visible = false; return true end
	local function visible() return effects.visible == true end
	return silence({
		tint = function() return {} end,
		glyph = function() return nil, nil end,
		show_stacked = function(rows) effects.rows, effects.visible = rows, true; return true end,
		hide = hide, hide_forced = hide, hide_forced_silent = hide,
		is_visible = visible, is_hotstring_visible = visible, has_visible_hotstring_lease = never,
	}, { "set_runtime_guard", "set_accept_callback", "set_cancel_callback", "set_on_show_callback", "set_timeout",
		"set_colorization_enabled", "set_accent_color" })
end

--- The metrics engine, reduced to what the expander types.
local function metrics_double(effects)
	return silence({
		notify_synthetic = function(text, source, deletes, variant)
			if source ~= "hotstring" then return end
			effects.emitted[#effects.emitted + 1] = { text = text, deletes = deletes, variant = variant }
		end,
	}, { "log_hotstring_suggested", "log_hotstring_dismissed", "log_llm_accepted", "log_hotstring", "set_buffer" })
end

--- Installs the collaborators of the real keymap graph.
--- @param effects table Mutable capture.
--- @param keep table|nil Module name to loaded module, kept across the reload.
local function install_collaborators(effects, keep)
	forget_graph(keep)
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	local doubles = {
		["hs"] = hs_stub,
		["ai.engine"] = {
			DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true },
			check_modifiers = function(flags) return not (flags.cmd or flags.alt or flags.ctrl or flags.shift) end,
		},
		["ai.engine.prediction.engine"] = prediction_double(effects),
		["metrics.engine"] = metrics_double(effects),
		["core.ui.ui.tooltip"] = tooltip_double(effects),
		["hotstrings.engine.catalogue.config"] = { resolve = nothing },
		["core.ui.adapters.tooltip_renderer"] = { hide = function() effects.visible = false; return true end },
	}
	for name, module in pairs(doubles) do package.loaded[name] = module end
end

--- The real key-down tap the keymap installed.
--- @param hs_stub table The Hammerspoon stub.
--- @return table|nil
function M.keydown_tap(hs_stub)
	for _, tap in ipairs(hs_stub.eventtap.__taps) do
		if #tap.types == 1 and tap.types[1] == hs_stub.eventtap.event.types.keyDown then return tap end
	end
	return nil
end

--- A physical key-down event.
--- @param character string The text it types.
--- @param keycode number|nil Its key, a letter by default.
--- @param flags table|nil Its modifiers, none by default.
--- @return table event
function M.key_event(character, keycode, flags)
	return {
		getProperty = function() return 0 end,
		getFlags = function() return flags or { cmd = false, ctrl = false, alt = false, shift = false } end,
		getKeyCode = function() return keycode or KEYCODE_LETTER end,
		getCharacters = function() return character end,
	}
end

--- Fires the timers armed without a delay, or with the other one given.
--- Returns how many there were.
local function fire_due(timers, other_delay)
	local due = {}
	for _, timer in ipairs(timers) do
		if timer.running and (timer.delay == 0 or timer.delay == other_delay) then table.insert(due, timer) end
	end
	for _, timer in ipairs(due) do
		if timer.running then timer:fire() end
	end
	return #due
end

--- Runs the zero-delay work the keystrokes queued.
--- @param hs_stub table The Hammerspoon stub.
--- @param other_delay number|nil Another delay that counts as immediate.
function M.drain(hs_stub, other_delay)
	local rounds = 0
	while fire_due(hs_stub.timer.__timers, other_delay) > 0 do
		rounds = rounds + 1
		assert(rounds < 32, "immediate timer queue did not settle")
	end
end

--- Holds the focused field in an already classified state.
--- @param secure boolean Whether it is a password field.
--- @return function restore
function M.hold_field(secure)
	local Utils = package.loaded["hotstrings.engine.expander.utils"]
	local ignored, is_secure = Utils.is_ignored_window, Utils.is_secure_field
	Utils.is_ignored_window = function() return false, 0 end
	Utils.is_secure_field = function() return secure, 0 end
	return function() Utils.is_ignored_window, Utils.is_secure_field = ignored, is_secure end
end

--- Builds the keymap and returns a typing driver.
--- @param opts table|nil { secure = the focused field's verdict, keep = modules
---   kept across the reload }
--- @return table world { effects, keymap, press(character, keycode, flags), type(text), advance(seconds), restore() }
function M.new(opts)
	opts = opts or {}
	local effects = { emitted = {}, visible = false }
	install_collaborators(effects, opts.keep)
	local Keymap = helpers.load_with_stubs("hotstrings.engine.expander")
	local hs_stub = _G.hs
	local restore_field = M.hold_field(opts.secure == true)
	local tap = assert(M.keydown_tap(hs_stub), "the real keymap must install one key-down eventtap")
	local now = 100
	hs_stub.timer.secondsSinceEpoch = function() return now end
	local w = { effects = effects, keymap = Keymap }
	function w.advance(seconds) now = now + seconds end
	function w.press(character, keycode, flags)
		now = now + 0.01
		local consumed = tap.fn(M.key_event(character, keycode, flags))
		M.drain(hs_stub)
		return consumed
	end
	function w.type(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w.press(ch) end
	end
	w.restore = restore_field
	-- A fresh word start, as after a terminator.
	w.press(" ")
	effects.emitted = {}
	return w
end

return M
