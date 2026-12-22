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

--- Installs the collaborators of the real keymap graph.
--- @param effects table Mutable capture.
--- @param keep table|nil Module name to loaded module, kept across the reload.
local function install_collaborators(effects, keep)
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.in_module_family(name, "hotstrings.engine.expander")
			or helpers.is_driver_module(name)) then
			package.loaded[name] = nil
		end
	end
	for name, module in pairs(keep or {}) do package.loaded[name] = module end
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	package.loaded["ai.engine"] = {
		DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true },
		check_modifiers = function(flags)
			return not (flags.cmd or flags.alt or flags.ctrl or flags.shift)
		end,
	}
	local engine = { predictions = {}, visible = false }
	effects.engine = engine
	package.loaded["ai.engine.prediction.engine"] = {
		init = function() return true end,
		set_runtime_guard = function() end,
		get_llm_enabled = function() return false end,
		reset = function()
			engine.predictions, engine.visible = {}, false
			local tooltip = package.loaded["core.ui.ui.tooltip"]
			return tooltip and tooltip.hide_forced_silent()
		end,
		handle_chain_signal = function() return false end,
		has_pending_work = function() return false end,
		is_visible = function() return engine.visible end,
		get_predictions = function() return engine.predictions end,
		get_current_index = function() return 1 end,
		get_navigation_mods = function() return {} end,
		get_validation_mods = function() return {} end,
		local_suggestion_visible = function()
			return engine.visible and engine.predictions[1] ~= nil and engine.predictions[1].local_suggestion == true
		end,
		show_local_suggestion = function(text, on_accept)
			engine.predictions = { { to_type = text, on_accept = on_accept, local_suggestion = true } }
			engine.visible = true
			effects.suggested = text
			return true
		end,
		consume = function(idx)
			local pred, all = engine.predictions[idx], engine.predictions
			engine.predictions, engine.visible = {}, false
			return pred, all
		end,
	}
	package.loaded["metrics.engine"] = {
		log_hotstring_suggested = function() end,
		log_hotstring_dismissed = function() end,
		log_llm_accepted = function() end,
		log_hotstring = function() end,
		notify_synthetic = function(text, source, deletes, variant)
			if source == "hotstring" then
				effects.emitted[#effects.emitted + 1] = { text = text, deletes = deletes, variant = variant }
			end
		end,
		set_buffer = function() end,
	}
	package.loaded["core.ui.ui.tooltip"] = {
		set_runtime_guard = function() end,
		set_accept_callback = function() end,
		set_cancel_callback = function() end,
		set_on_show_callback = function() end,
		set_timeout = function() end,
		set_colorization_enabled = function() end,
		set_accent_color = function() end,
		tint = function() return {} end,
		glyph = function() return nil, nil end,
		show_stacked = function(rows)
			effects.rows = rows
			effects.visible = true
			return true
		end,
		hide = function() effects.visible = false; return true end,
		hide_forced = function() effects.visible = false; return true end,
		hide_forced_silent = function() effects.visible = false; return true end,
		is_visible = function() return effects.visible == true end,
		is_hotstring_visible = function() return effects.visible == true end,
		has_visible_hotstring_lease = function() return false end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = { resolve = function() return nil end }
	package.loaded["core.ui.adapters.tooltip_renderer"] = {
		hide = function() effects.visible = false; return true end,
	}
end

local function find_keydown_tap(hs_stub)
	for _, tap in ipairs(hs_stub.eventtap.__taps) do
		if #tap.types == 1 and tap.types[1] == hs_stub.eventtap.event.types.keyDown then return tap end
	end
	return nil
end

local function key_event(character, keycode, flags)
	return {
		getProperty = function() return 0 end,
		getFlags = function() return flags or { cmd = false, ctrl = false, alt = false, shift = false } end,
		getKeyCode = function() return keycode end,
		getCharacters = function() return character end,
	}
end

--- Runs the zero-delay work the keystrokes queued.
local function drain(hs_stub)
	for _ = 1, 32 do
		local pending = {}
		for _, timer in ipairs(hs_stub.timer.__timers) do
			if timer.running and timer.delay == 0 then pending[#pending + 1] = timer end
		end
		if #pending == 0 then return end
		for _, timer in ipairs(pending) do
			if timer.running then timer:fire() end
		end
	end
	error("immediate timer queue did not settle", 0)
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
	local Utils = package.loaded["hotstrings.engine.expander.utils"]
	local originals = { ignored = Utils.is_ignored_window, secure = Utils.is_secure_field }
	Utils.is_ignored_window = function() return false, 0 end
	Utils.is_secure_field = function() return opts.secure == true, 0 end
	local tap = assert(find_keydown_tap(hs_stub), "the real keymap must install one key-down eventtap")
	local now = 100
	hs_stub.timer.secondsSinceEpoch = function() return now end
	local w = { effects = effects, keymap = Keymap }
	function w.advance(seconds) now = now + seconds end
	function w.press(character, keycode, flags)
		now = now + 0.01
		local consumed = tap.fn(key_event(character, keycode or KEYCODE_LETTER, flags))
		drain(hs_stub)
		return consumed
	end
	function w.type(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w.press(ch) end
	end
	function w.restore()
		Utils.is_ignored_window, Utils.is_secure_field = originals.ignored, originals.secure
	end
	-- A fresh word start, as after a terminator.
	w.press(" ")
	effects.emitted = {}
	return w
end

return M
