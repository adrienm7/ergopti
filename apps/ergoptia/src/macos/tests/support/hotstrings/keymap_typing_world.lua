--- tests/support/hotstrings/keymap_typing_world.lua

--- ==============================================================================
--- MODULE: Keymap Typing World (macOS test support)
--- DESCRIPTION:
--- The real keymap eventtap over stubbed AI, metrics and tooltip collaborators,
--- typed key by key. It records what the keymap sends in `effects.emitted`, for
--- the typography the keymap asks after its hotstrings.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local KEYCODE_LETTER = 0
local MAX_DRAIN_ROUNDS = 32

--- A module whose named functions all answer `value`.
local function answering(value, names)
	local module = {}
	for name in names:gmatch("%S+") do module[name] = function() return value end end
	return module
end

--- Adds functions to a module.
local function with(module, functions)
	for name, fn in pairs(functions) do module[name] = fn end
	return module
end

--- The AI engine, off.
local function prediction_engine()
	local module = answering(false, "get_llm_enabled handle_chain_signal has_pending_work is_visible local_suggestion_visible")
	with(module, answering(true, "init reset"))
	return with(module, answering(nil, "set_runtime_guard"))
end

--- The tooltip: only whether it is shown, and its rows.
local function tooltip(effects)
	local function hide() effects.visible = false; return true end
	local function visible() return effects.visible == true end
	return with(answering(nil, "set_runtime_guard set_accept_callback set_cancel_callback set_on_show_callback"
		.. " set_timeout set_colorization_enabled set_accent_color glyph"), {
		tint = function() return {} end,
		has_visible_hotstring_lease = function() return false end,
		is_visible = visible, is_hotstring_visible = visible,
		hide = hide, hide_forced = hide, hide_forced_silent = hide,
		show_stacked = function(rows)
			effects.rows, effects.visible = rows, true
			return true
		end,
	})
end

--- The ledger: what the keymap says it typed as a hotstring.
local function metrics(effects)
	local module = answering(nil, "log_hotstring_suggested log_hotstring_dismissed log_llm_accepted log_hotstring set_buffer")
	function module.notify_synthetic(text, source, deletes, variant)
		if source ~= "hotstring" then return end
		table.insert(effects.emitted, { text = text, deletes = deletes, variant = variant })
	end
	return module
end

--- Forgets the loaded driver modules, so the keymap graph loads afresh.
local function forget_driver_modules()
	for name in pairs(package.loaded) do
		local is_driver = type(name) == "string"
			and (helpers.is_driver_module(name) or helpers.in_module_family(name, "hotstrings.engine.expander"))
		if is_driver then package.loaded[name] = nil end
	end
end

--- Installs the collaborators of the real keymap graph and keeps the given modules.
--- @param effects table Mutable capture.
--- @param kept table Module name -> the loaded module the case shares with the keymap.
local function install_collaborators(effects, kept)
	forget_driver_modules()
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	local shown = tooltip(effects)
	for _, modules in ipairs({ kept, {
		["hs"] = hs_stub,
		["ai.engine"] = {
			DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true },
			check_modifiers = function(flags) return not (flags.cmd or flags.alt or flags.ctrl or flags.shift) end,
		},
		["ai.engine.prediction.engine"] = prediction_engine(),
		["metrics.engine"] = metrics(effects),
		["core.ui.ui.tooltip"] = shown,
		["core.ui.adapters.tooltip_renderer"] = { hide = shown.hide },
		["hotstrings.engine.catalogue.config"] = answering(nil, "resolve"),
	} }) do
		for name, module in pairs(modules) do package.loaded[name] = module end
	end
end

--- The callback of the keymap's eventtap, the one that listens to key-downs alone.
local function keydown_callback(eventtap)
	for _, tap in ipairs(eventtap.__taps) do
		local first, second = table.unpack(tap.types)
		if second == nil and first == eventtap.event.types.keyDown then return tap.fn end
	end
	error("the real keymap must install one key-down eventtap", 0)
end

--- A key-down event.
--- @param held table|nil The modifiers held, by their Hammerspoon name.
local function key_event(character, keycode, held)
	held = held or {}
	return with(answering(0, "getProperty"), {
		getCharacters = function() return character end,
		getKeyCode = function() return keycode end,
		getFlags = function()
			return { cmd = held.cmd == true, ctrl = held.ctrl == true, alt = held.alt == true, shift = held.shift == true }
		end,
	})
end

--- The immediate timers one round of draining fires; a longer one stays armed.
local function due_timers(timers)
	local due = {}
	for _, timer in ipairs(timers) do
		if timer.running and timer.delay == 0 then table.insert(due, timer) end
	end
	return due
end

--- Runs the work the keystrokes queued, until none is left.
--- @param timers table The stub's timers.
local function drain(timers)
	local rounds = 0
	local due = due_timers(timers)
	while #due > 0 do
		rounds = rounds + 1
		assert(rounds <= MAX_DRAIN_ROUNDS, "the queued work did not settle")
		for _, timer in ipairs(due) do
			if timer.running then timer:fire() end
		end
		due = due_timers(timers)
	end
end

--- Builds the keymap and returns a typing driver.
--- @param options table { secure = the focused field's verdict, keep = module name -> module,
---   on_restore = function() run once the case ends }
--- @return table world { effects, keymap, press(character, keycode, held), type(text), wait(seconds), change_window(), restore() }
function M.new(options)
	local effects = { emitted = {}, visible = false }
	install_collaborators(effects, options.keep or {})
	local Keymap = helpers.load_with_stubs("hotstrings.engine.expander")
	local hs_stub = _G.hs
	local Utils = package.loaded["hotstrings.engine.expander.utils"]
	local originals = { ignored = Utils.is_ignored_window, secure = Utils.is_secure_field, moved = Utils.focus_moved_since }
	local window_generation = 0
	Utils.is_ignored_window = function() return false, window_generation end
	Utils.focus_moved_since = function(since) return window_generation > since end
	Utils.is_secure_field = function() return options.secure == true, 0 end
	local on_key_down = keydown_callback(hs_stub.eventtap)
	local now = 100
	hs_stub.timer.secondsSinceEpoch = function() return now end
	local w = { effects = effects, keymap = Keymap }
	function w.press(character, keycode, held)
		now = now + 0.01
		local consumed = on_key_down(key_event(character, keycode or KEYCODE_LETTER, held))
		drain(hs_stub.timer.__timers)
		return consumed
	end
	function w.type(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w.press(ch) end
	end
	function w.wait(seconds) now = now + seconds end
	--- Another window takes the focus; the keymap learns it with the next key.
	function w.change_window() window_generation = window_generation + 1 end
	function w.restore()
		Utils.is_ignored_window, Utils.is_secure_field = originals.ignored, originals.secure
		Utils.focus_moved_since = originals.moved
		if options.on_restore then options.on_restore() end
	end
	-- A fresh word start, as after a terminator.
	w.press(" ")
	effects.emitted = {}
	return w
end

--- One code point at the end of a text, as one Backspace deletes it in the cases.
local LAST_CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*$"

--- The Backspace key code.
M.KEYCODE_BACKSPACE = 51

--- The text without its last `count` code points.
--- @param text string
--- @param count number
--- @return string
function M.drop_last(text, count)
	for _ = 1, count do text = text:gsub(LAST_CODEPOINT, "") end
	return text
end

--- A small screen over a world: it applies every key the tap lets through and every
--- edit the keymap sends, so a case reads what the application shows.
--- @param w table A world from M.new.
--- @return table screen { apply(consumed, typed), type(text), backspace(), text(), set(text) }
function M.screen(w)
	local shown, seen = "", 0
	local screen = {}
	--- Applies a key: `typed(shown)` when the tap let it through, then the new edits.
	function screen.apply(consumed, typed)
		if consumed ~= true then shown = typed(shown) end
		for index = seen + 1, #w.effects.emitted do
			local edit = w.effects.emitted[index]
			-- The keymap writes a line break as the Return it types.
			shown = M.drop_last(shown, edit.deletes) .. edit.text:gsub("\r", "\n")
		end
		seen = #w.effects.emitted
		return shown
	end
	function screen.type(text)
		for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			screen.apply(w.press(char), function(before) return before .. char end)
		end
		return shown
	end
	function screen.backspace()
		return screen.apply(w.press("\b", M.KEYCODE_BACKSPACE), function(before) return M.drop_last(before, 1) end)
	end
	function screen.text() return shown end
	function screen.set(text) shown = text end
	return screen
end

--- Runs a case body in a fresh world and always restores the patched collaborators.
--- @param options table M.new's options.
--- @param body function(world)
function M.with(options, body)
	local w = M.new(options)
	local ok, err = xpcall(body, debug.traceback, w)
	w.restore()
	if not ok then error(err, 0) end
end

return M
