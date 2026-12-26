--- tests/support/hotstrings/worlds/reminder_world.lua

--- ==============================================================================
--- MODULE: Reminder World
--- DESCRIPTION:
--- A hotstring reminder over recorded ports, typed into one key at a time.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAME = "hotstrings.engine.expander.reminder"
local KEY_OF = { ["hotstring_reminder.notice"] = "remind {1} with {2}",
	["hotstring_reminder.notice_erased"] = "erased {1}, type {2}" }

local function mapping(extra)
	local out = { trigger = "hl*", plain_repl = "hello", repl = "hello", match_mode = "fold", priority = 1, seq = 1 }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- The recording ports of one reminder.
local function recorded_ports(world)
	return {
		erase = function(typed, tail, chars, char_len, display_ms, undone)
			world.erased[#world.erased + 1] = { typed = typed, tail = tail, chars = chars, len = char_len,
				ms = display_ms }
			world.undone = undone
			return world.erase_ok
		end,
		generation = function() return 1 end,
		is_terminal = function() return world.terminal end,
		is_off = function() return world.off end,
		is_blocked = function() return false end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		now_ms = function() return world.clock end,
		timings = {
			ms = function(_, key) return key == "reminder_display_ms" and 2000 or 500 end,
			count = function(_, key) return key == "reminder_notice_max_chars" and 40 or 1 end,
		},
		translate = function(key) return KEY_OF[key] end,
		show = function(text, seconds) world.shown[#world.shown + 1] = { text = text, seconds = seconds } end,
	}
end

--- A reminder over recorded ports. `setup` overrides the world.
function M.with(setup, body)
	local world = { mappings = { mapping() }, buffer = "", boundary = true, terminal = false, off = false,
		erase_ok = true, erased = {}, shown = {}, errors = {}, deferred = {}, clock = 1000 }
	for key, value in pairs(setup or {}) do world[key] = value end
	helpers.with_fresh_modules({ NAME, "core.logger.engine.shim", "hotstrings.engine.matcher.reminder" }, function()
		package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				if level == "error" then world.errors[#world.errors + 1] = string.format(message, ...) end
			end
		end })
		local core = { mappings = world.mappings, start_is_word_boundary = world.boundary, buffer = world.buffer }
		world.core = core
		world.owner = require(NAME).new(core, recorded_ports(world))
		body(world.owner, world)
	end)
end

--- Runs what the module put on a later turn.
local function turn(world)
	while #world.deferred > 0 do table.remove(world.deferred, 1)() end
end

--- One hand-typed character, as the keymap notes it.
local function key(world, char)
	local before = world.core.buffer
	world.core.buffer = before .. char
	world.owner.typed(before, char)
end

local function typing(world, text)
	for char in text:gmatch(".[\128-\191]*") do key(world, char) end
end

--- Types a word and its space, and answers what the space did.
local function word(world, text)
	typing(world, text)
	key(world, " ")
	local consumed = world.owner.on_char(" ", 1)
	turn(world)
	return consumed
end

local function started(world, mode)
	helpers.assert_eq(world.owner.set_mode(mode), true)
	turn(world)
end

M.mapping, M.turn, M.key, M.typing, M.word, M.started = mapping, turn, key, typing, word, started

return M
