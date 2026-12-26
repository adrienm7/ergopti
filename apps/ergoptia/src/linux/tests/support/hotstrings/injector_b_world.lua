--- tests/support/hotstrings/injector_b_world.lua

--- ==============================================================================
--- MODULE: Injector Public API World (Linux suite)
--- DESCRIPTION:
--- Loads the real injector over a recording virtual keyboard, a layout of a few
--- keys, a recording clipboard and a stub keyboard hook. Everything the output
--- does lands in one ordered journal, so a test reads what reached the
--- application, what was borrowed and how long the injector waited.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local Policy = require("hotstrings.engine.matcher.insertion_policy")
local Seams = require("tests.support.hotstrings.seams")

local M = {}

local LAYOUT = {
	["a"] = { keycode = 30, level = 1, mods = {} },
	["b"] = { keycode = 48, level = 1, mods = {} },
	["."] = { keycode = 52, level = 1, mods = {} },
}

local NAMES = {
	[30] = "a", [48] = "b", [52] = ".", [Codes.KEY_BACKSPACE] = "bs", [Codes.KEY_ENTER] = "enter",
	[Codes.KEY_TAB] = "tab", [Codes.KEY_LEFTSHIFT] = "shift", [Codes.KEY_LEFTCTRL] = "ctrl",
	[Codes.KEY_LEFT] = "left", [Codes.KEY_CAPSLOCK] = "caps",
}

--- The paste chord key of the recording clipboard.
M.PASTE_KEY = 47
NAMES[M.PASTE_KEY] = "v"

--- A chat application's rule: paced, pasting line breaks, with waits that no
--- other delay of the injector equals.
M.PACED_RULE = {
	id = "paced-host", paste_above = 4, line_breaks = "soft", typed_break = "shift_enter",
	paced = true, key_delay_ms = 3, pre_paste_ms = 77,
}

local REPLACED = {
	"hotstrings.engine.injector", "hotstrings.engine.output_transaction",
	"layouts.adapters.keyboard_layout", "layouts.adapters.xkb_capture",
}

--- The recording clipboard. `refuse` makes it deliver nothing.
local function clipboard(world)
	local port = { is_available = function() return world.clipboard_available end }
	function port.paste_keycode() return M.PASTE_KEY end
	function port.paste_text(text, channel)
		world.note("paste_text(" .. text .. ")")
		if world.clipboard_refuses then return false end
		for _, chord in ipairs(world.chord) do channel.emit(chord[1], chord[2]) end
		return true
	end
	function port.new_paste_stage(text)
		world.note("stage(" .. text .. ")")
		return {
			prepare = function() return not world.prepare_refuses end,
			paste = function(channel)
				for _, chord in ipairs(world.chord) do channel.emit(chord[1], chord[2]) end
				return not world.clipboard_refuses
			end,
			close = function(delivered)
				world.note("close(" .. tostring(delivered) .. ")")
				return true
			end,
		}
	end
	return port
end

--- The keyboard hook the transaction asks about held keys, and stops on failure.
local function hook(world)
	return {
		held_text_modifier_codes = function() return {} end,
		held_shortcut_modifier_codes = function() return {} end,
		held_forwarded_keys = function()
			if world.before_body then world.before_body() end
			return {}
		end,
		emergency_stop = function(reason) world.stopped[#world.stopped + 1] = reason end,
	}
end

--- The virtual keyboard. `world.reject(code, value)` refuses one write.
local function channel(world)
	return {
		is_open = function() return world.channel_open end,
		sync = function() return true end,
		emit = function(code, value)
			if world.reject and world.reject(code, value) then return false end
			if value == 1 then world.note(NAMES[code] or tostring(code)) end
			if world.after_key and value == 0 then world.after_key(NAMES[code] or tostring(code)) end
			return true
		end,
	}
end

local function new_world()
	local world = {
		journal = {}, stopped = {}, lines = {}, chord = { { Codes.KEY_LEFTCTRL, 1 }, { M.PASTE_KEY, 1 },
			{ M.PASTE_KEY, 0 }, { Codes.KEY_LEFTCTRL, 0 } },
		clipboard_available = true, channel_open = true, settled = 0,
	}
	function world.note(entry) world.journal[#world.journal + 1] = entry end
	--- The journal without its waits and settlements.
	function world.keys()
		local out = {}
		for _, entry in ipairs(world.journal) do
			if not entry:match("^wait") and entry ~= "settle" then out[#out + 1] = entry end
		end
		return table.concat(out, " ")
	end
	function world.count(wanted)
		local found = 0
		for _, entry in ipairs(world.journal) do if entry == wanted then found = found + 1 end end
		return found
	end
	--- A retained destination that `world.stale` retires for the live check only,
	--- so that a missing live check is not covered by the cached one.
	function world.publication()
		return { current = function() return world.stale ~= true end, cached = function() return true end }
	end
	--- Runs `action` and keeps what the logger was told.
	function world.run(action)
		local result
		for _, line in ipairs(Seams.logs(function() result = action() end)) do
			world.lines[#world.lines + 1] = line
		end
		return result
	end
	--- Whether a log line of `level` contains `text`.
	function world.logged(level, text)
		for _, message in ipairs(Seams.level(world.lines, level)) do
			if message:find(text, 1, true) then return true end
		end
		return false
	end
	--- Every log line joined, to prove a text is absent from all of them.
	function world.log_text() return table.concat(world.lines, "\n") end
	return world
end

--- Runs `body(injector, world)` over a freshly loaded injector.
--- @param options table|nil `rule` installs an insertion rule, `pacing` an erase
---   pacing port answer, `stubs` extra modules, `bare` leaves the channel out.
--- @param body function
function M.with(options, body)
	options = options or {}
	local world = new_world()
	local stubs = {
		["clipboard.adapters.clipboard"] = clipboard(world),
		["clipboard.adapters.owed_restore"] = { settle = function() world.note("settle") end },
		["platform.input.keyboard_hook"] = hook(world),
	}
	for name, stub in pairs(options.stubs or {}) do stubs[name] = stub end
	local saved = {}
	for _, name in ipairs(REPLACED) do saved[name], package.loaded[name] = package.loaded[name], nil end
	local ok, failure = pcall(Seams.with_modules, stubs, function()
		require("layouts.adapters.xkb_capture").caps_locked = function() return world.caps == true end
		world.layout = helpers.load_module("layouts.adapters.keyboard_layout")
		world.layout._set_table_for_test(LAYOUT)
		local injector = require("hotstrings.engine.injector")
		world.channel = channel(world)
		if not options.bare then injector._set_uinput(world.channel) end
		injector._set_nanosleep_for_test(function(seconds)
			world.note("wait" .. math.floor(seconds * 1000 + 0.5))
		end)
		if options.pacing ~= nil then injector.set_erase_pacing(function() return options.pacing end) end
		if options.rule then injector.set_insertion_rule(function() return options.rule end) end
		body(injector, world)
	end)
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- The shipped Linux rule of an application.
--- @param app string Application identity.
--- @return table rule
function M.shipped(app) return Policy.shipped("linux").rule(app) end

return M
