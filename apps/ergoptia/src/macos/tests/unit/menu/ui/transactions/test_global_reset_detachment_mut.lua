--- tests/unit/menu/ui/transactions/test_global_reset_detachment_mut.lua

--- ==============================================================================
--- MODULE: Factory Reset Detachment and Repeated Refusals
--- DESCRIPTION:
--- Pins what the factory reset owes when its ports change under it: snapshots
--- detached from the values they copy, malformed optional lists, a port lost
--- after creation, and an inverse refused again on its retry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reset = require("tests.support.menu.ui.global_reset_world_mut")
local Steps = require("tests.support.menu.ui.global_reset_sequences_mut")

local ERROR, START, ROLLED_BACK, failed = Steps.ERROR, Steps.START, Steps.ROLLED_BACK, Steps.failed
local assert_restored = Steps.assert_restored

--- Counts one exact entry of a list.
local function count(list, wanted)
	local total = 0
	for _, entry in ipairs(list) do if entry == wanted then total = total + 1 end end
	return total
end

--- Lists the entries that start with one prefix, in order.
local function starting(list, prefix)
	local kept = {}
	for _, entry in ipairs(list) do
		if entry:sub(1, #prefix) == prefix then kept[#kept + 1] = entry end
	end
	return kept
end

helpers.describe("factory reset optional lists", function()
	helpers.it("treats a malformed gesture list or default table as absent", function()
		local world = Reset.build()
		world.deps.gesture_slots, world.deps.gesture_defaults = 12, 12
		world.create()
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.synced[1].gesture_actions, {})
		helpers.assert_eq(starting(world.journal, "gesture"), {})
	end)

	helpers.it("refuses, without raising, script chords that have no default", function()
		for _, defaults in ipairs({ false, 12 }) do
			local world = Reset.build()
			world.deps.script_defaults = defaults
			world.create()
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.logs[2], ERROR .. "Global state and runtime candidate did not commit: false.")
			assert_restored(world)
		end
	end)

	helpers.it("undoes a reset of chords the state never held", function()
		local world = Reset.build({ state = { gestures = true }, script = { ["key!alt_v=none"] = { value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(starting(world.journal, "script!"),
			{ "script!enter=none", "script!escape=reload", "script!enter=nil", "script!escape=nil" })
		helpers.assert_eq(world.logs[#world.logs], ROLLED_BACK)
		helpers.assert_eq(world.live.state, { gestures = true })
	end)

	helpers.it("keeps the script chords that are not slots", function()
		local world = Reset.build({ state = { gestures = true, script_control_shortcuts = { enter = "pause", kept = "own" } } })
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.live.state.script_control_shortcuts, { enter = "none", escape = "reload", kept = "own" })
	end)
end)

helpers.describe("factory reset keyboard slots", function()
	helpers.it("ignores an assignment without a slot name", function()
		local world = Reset.build({ script = { keys = { value = {} }, assignments = { value = { [""] = "a", alt_v = "b" } } } })
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(starting(world.journal, "key!"), { "key!alt_v=none" })
	end)

	helpers.it("resets many slots in one stable order", function()
		local assignments, expected = {}, {}
		for index = 1, 200 do
			local slot = string.format("slot_%03d", index)
			assignments[slot], expected[index] = "a", "key!" .. slot .. "=none"
		end
		local world = Reset.build({ script = { keys = { value = {} }, assignments = { value = assignments } } })
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(starting(world.journal, "key!"), expected)
	end)
end)

helpers.describe("factory reset detached values", function()
	helpers.it("restores the preferences and remap settings as they were captured", function()
		local preferences, settings = { theme = "dark" }, { profile = "old" }
		local world = Reset.build({ script = { capture = { value = preferences }, ["remap-snapshot"] = { value = settings },
			reload = { value = false }, ["sync:false"] = { value = true, hook = function()
				preferences.theme, settings.profile = "light", "changed"
			end } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.synced[2], { theme = "dark" })
		helpers.assert_eq(starting(world.journal, "remap-restore"), { "remap-restore:old" })
	end)

	helpers.it("moves the files listed when the reset started", function()
		local world = Reset.build()
		local paths = world.deps.reset_paths
		world.script["sync:false"] = { value = true, hook = function() paths[2] = nil end }
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.live.files, { ["/a"] = "moved", ["/b"] = "moved" })
	end)

	helpers.it("keeps its gesture defaults from the runtime it hands them to", function()
		local world = Reset.build()
		local sync = world.deps.sync_runtime
		world.deps.sync_runtime = function(preferences, restoring)
			preferences.gesture_actions.left = "spoiled"
			return sync(preferences, restoring)
		end
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.live.gestures, { left = "none", right = "tab" })
	end)

	helpers.it("refuses a settings store that changes the value it was handed", function()
		local world = Reset.build()
		local set = world.deps.settings.set
		world.deps.settings.set = function(key, value)
			if key == "llm_api_entries" and #value == 0 then value[1] = "added" end
			set(key, value)
		end
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[2], ERROR .. "Settings write for 'llm_api_entries' did not match exact read-back.")
		assert_restored(world)
	end)
end)

helpers.describe("factory reset raised tables", function()
	helpers.it("never takes a raised value for the setting it read back", function()
		local world = Reset.build()
		world.script["set:llm_api_entries=" .. helpers.inspect({})] = { act = true, hook = function()
			world.script["get:llm_api_entries"] = { raise = {} }
		end }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[3], ERROR .. "Settings write for 'llm_api_entries' did not match exact read-back.")
		assert_restored(world)
	end)

	helpers.it("never takes a raised value for a captured file", function()
		local world = Reset.build({ script = { ["file-capture:/b"] = { raise = { path = "/b" } } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(starting(world.journal, "recovery"), {})
		helpers.assert_eq(starting(world.journal, "file"), { "file-capture:/a", "file-capture:/b", "file-restore:/a" })
		assert_restored(world)
	end)
end)

helpers.describe("factory reset repeated refusals", function()
	helpers.it("names a port lost after the owner was created", function()
		local world = Reset.build()
		local port = world.deps.shortcuts.set_keyboard_action
		world.deps.shortcuts.set_keyboard_action = nil
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq({ world.logs[1], world.logs[2], world.logs[3] }, { START,
			ERROR .. "Keyboard shortcut setter 'alt_v' is unavailable.",
			ERROR .. "Keyboard shortcut candidate 'alt_v' did not commit: false." })
		helpers.assert_eq(world.owner.is_pending(), true, "the lost inverse is owed")
		world.deps.shortcuts.set_keyboard_action = port
		world.script["terminal?"] = { value = true }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world)
	end)

	helpers.it("undoes once a reload that aborts and is then refused", function()
		local world = Reset.build()
		world.script.reload = { value = false, hook = function() world.abort("now") end }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(#world.logs, 4)
		helpers.assert_eq(world.logs[3],
			ERROR .. "Global reset transaction failed; exact compensation retained: reload handoff aborted: now.")
		helpers.assert_eq(world.logs[4], ROLLED_BACK)
		assert_restored(world)
	end)

	helpers.it("admits no new reset while the retried inverse is refused again", function()
		for _, entry in ipairs({ "file-restore:/a", "remap-restore:old", "key!alt_v=paste" }) do
			local world = Reset.build({ script = { reload = { value = false }, [entry] = { value = false, always = true } } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.owner.is_pending(), true)
			helpers.assert_eq({ count(world.journal, entry), count(world.journal, "terminal?"), count(world.logs, START) },
				{ 2, 1, 1 }, entry)
			world.script[entry], world.script["terminal?"] = nil, { value = true }
			helpers.assert_eq(world.owner.reset_defaults(), false)
			assert_restored(world)
		end
	end)

	helpers.it("admits no new reset while the retried remap inverse is unsettled", function()
		for _, later in ipairs({ false, true }) do
			local world = Reset.build({ script = { reload = { value = false } } })
			local pending
			world.deps.karabiner.restore_settings = function(_, done)
				if pending == nil then pending = false; done(false, "busy")
				elseif later then pending = done
				else done(false, "busy") end
				return true
			end
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq({ count(world.journal, "terminal?"), world.owner.is_pending() }, { 1, true })
			if later then
				pending(true, "ready")
				helpers.assert_eq(world.owner.is_pending(), false)
			end
		end
	end)

	helpers.it("can still settle after an abort that lands inside a refused inverse", function()
		local world = Reset.build()
		helpers.assert_eq(world.owner.reset_defaults(), true)
		world.script["key!alt_v=paste"] = { value = false, hook = function() world.abort("again") end }
		helpers.assert_eq(world.abort("first"), false)
		helpers.assert_eq(world.owner.is_pending(), true)
		world.script["terminal?"] = { value = true }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world)
	end)
end)

return true
