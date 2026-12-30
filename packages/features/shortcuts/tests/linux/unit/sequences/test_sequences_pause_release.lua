--- tests/unit/shortcuts/sequences/test_sequences_pause_release.lua

--- ==============================================================================
--- MODULE: A pause between two releases, and the start's log tag (Linux)
--- DESCRIPTION:
--- A pause that begins after the first of two keys released together came up
--- keeps the pair from firing, and a sequences start that cannot run logs under
--- the sequences' tag.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- Starts the adapter over one release binding, runs body, then stops it.
--- @param body function Receives the adapter and the recording world.
local function with_release(body)
	local world = { executed = {}, queue = {}, now = 1000, active = true }
	local path = World.config_file('[shortcuts.sequences]\n"release-left_ctrl-left_shift" = "select_line"\n')
	replace("settings.engine.paths", { config = function() return path end })
	replace("core.logger.engine.monotonic", { now_ms = function() return world.now end })
	replace("tap_hold.engine.manager", {
		is_initialized = function() return true end, is_active = function() return false end,
		lone_tap_max_ms = function() return 500 end, set_release_pairs = function() end,
	})
	local previous = package.loaded["shortcuts.engine.sequences"]
	package.loaded["shortcuts.engine.sequences"] = nil
	local Sequences = require("shortcuts.engine.sequences")
	local ok, err = pcall(function()
		Sequences.start({
			defer = function(fn) world.queue[#world.queue + 1] = { at = world.now, fn = fn } return true end,
			execute = function(action) world.executed[#world.executed + 1] = action end,
			press = function() return true end, notify = function() end, app = function() return "editor" end,
			active = function() return world.active end, enabled = function() return true end,
			action_label = function(action) return action end,
		})
		body(Sequences, world)
	end)
	Sequences.stop()
	package.loaded["shortcuts.engine.sequences"] = previous
	put_back()
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("Linux sequences: a pause between two releases", function()
	helpers.it("(mutation-sequences) a pause before the last release keeps the pair from firing", function()
		for _, paused in ipairs({ false, true }) do
			with_release(function(Sequences, world)
				Sequences.on_physical(Codes.KEY_LEFTCTRL, 1)
				Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
				Sequences.on_physical(Codes.KEY_LEFTCTRL, 0)
				world.active = not paused
				Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
				World.advance(world, world.now + 1)
				helpers.assert_eq(world.executed, paused and {} or { "select_line" })
			end)
		end
	end)

	helpers.it("(sequences-start) a refused start and a missing executor log under the sequences' tag", function()
		local tags = {}
		replace("core.logger.engine.shim", setmetatable({}, { __index = function()
			return function(tag) tags[#tags + 1] = tag end
		end }))
		local deps
		replace("shortcuts.engine.sequences", { start = function(given) deps = given error("unreadable", 0) end })
		local previous = package.loaded["shortcuts.engine.sequences_start"]
		package.loaded["shortcuts.engine.sequences_start"] = nil
		local ok, err = pcall(function()
			require("shortcuts.engine.sequences_start").start({ defer = function() end })
			deps.execute("copy", "sequence__x")
		end)
		package.loaded["shortcuts.engine.sequences_start"] = previous
		put_back()
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(tags, { "shortcut_sequences", "shortcut_sequences" })
	end)
end)
