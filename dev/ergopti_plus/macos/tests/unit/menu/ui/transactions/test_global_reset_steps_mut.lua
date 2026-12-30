--- tests/unit/menu/ui/transactions/test_global_reset_steps_mut.lua

--- ==============================================================================
--- MODULE: Factory Reset Steps
--- DESCRIPTION:
--- Runs the factory reset over a journaling driver: the complete forward
--- sequence, what refuses it before any change, and the exact compensation of
--- each synchronous step that is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reset = require("tests.support.menu.ui.global_reset_world_mut")
local Steps = require("tests.support.menu.ui.global_reset_sequences_mut")

local ERROR, WARN, START, APPLIED = Steps.ERROR, Steps.WARN, Steps.START, Steps.APPLIED
local ROLLED_BACK, SNAPSHOT, SYNCHRONOUS, FILES = Steps.ROLLED_BACK, Steps.SNAPSHOT, Steps.SYNCHRONOUS, Steps.FILES
local UNDO_KEYS, UNDO_STATE, sequence, failed = Steps.UNDO_KEYS, Steps.UNDO_STATE, Steps.sequence, Steps.failed
local assert_restored = Steps.assert_restored

helpers.describe("factory reset forward sequence", function()
	helpers.it("captures, applies, deploys, moves the files, then hands off to the reload", function()
		local world = Reset.build()
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", FILES))
		helpers.assert_eq(world.logs, { START, APPLIED })
		helpers.assert_eq(world.synced, { { theme = "dark", kept = { 1 }, gesture_actions = { left = "none", right = "tab" } } })
		helpers.assert_eq(world.live, {
			state = { gestures = true, theme = { name = "dark" },
				script_control_shortcuts = { enter = "none", escape = "reload" } },
			gestures = { left = "none", right = "tab" },
			script = { enter = "none", escape = "reload" },
			keyboard = { alt_v = "none", cmd_x = "none" },
			settings = { keyboard_shortcut_cmd_x = "cut", llm_api_entries = {}, llm_api_entry_id = "" },
			files = { ["/a"] = "moved", ["/b"] = "moved" },
			karabiner = "default",
			recovery = "commit",
			gesture_master = "untouched",
		})
		helpers.assert_eq(world.owner.is_pending(), true, "the reload keeps the fence")
		helpers.assert_eq(world.owner.is_exclusive_blocked(), true)
		world.clear()
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.logs, { WARN .. "Global reset action refused while 'reload-handoff' is pending." })
	end)

	helpers.it("resets without optional lists", function()
		local world = Reset.build()
		world.deps.gesture_slots, world.deps.gesture_defaults, world.deps.reset_paths = nil, nil, nil
		world.live.state.script_control_shortcuts = nil
		world.create()
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.synced[1].gesture_actions, {})
		helpers.assert_eq(world.live.gestures, { left = "back", right = "forward" })
		helpers.assert_eq(world.live.state.script_control_shortcuts, { enter = "none", escape = "reload" })
		helpers.assert_eq({ world.journal[#world.journal - 2], world.journal[#world.journal - 1] },
			{ "recovery-prepare:true", "recovery-commit" })
	end)

	helpers.it("ignores settings and assignments that name no slot", function()
		local world = Reset.build({ script = {
			keys = { value = { "keyboard_shortcut_", 12, "xkeyboard_shortcut_no", "keyboard_shortcut_ctrl_q" } },
			assignments = { value = { [""] = "a", [3] = "b", alt_v = "c" } },
		} })
		helpers.assert_eq(world.owner.reset_defaults(), true)
		local touched = {}
		for _, entry in ipairs(world.journal) do
			if entry:find("key!", 1, true) == 1 then touched[#touched + 1] = entry end
		end
		helpers.assert_eq(touched, { "key!=none", "key!alt_v=none", "key!ctrl_q=none" })
	end)
end)

helpers.describe("factory reset snapshot refusals", function()
	helpers.it("mutates nothing when a snapshot raises or is malformed", function()
		local boom = { raise = "boom" }
		for _, case in ipairs({
			{ "capture", boom, "Global reset preference snapshot failed: boom <traceback>" },
			{ "capture", { value = 12 }, "Global reset preference snapshot failed: 12." },
			{ "capture", { raise = {} }, false },
			{ "remap-snapshot", boom, "Global reset Karabiner snapshot failed: boom <traceback>" },
			{ "remap-snapshot", { value = 12 }, "Global reset Karabiner snapshot failed: 12." },
			{ "remap-snapshot", { raise = {} }, false },
			{ "gesture?right", boom, "Gesture snapshot failed for 'right': boom <traceback>" },
			{ "gesture?right", { value = 12 }, "Gesture snapshot failed for 'right': 12." },
			{ "keys", boom, "Keyboard shortcut settings enumeration failed: boom <traceback>" },
			{ "keys", { value = 12 }, "Keyboard shortcut settings enumeration failed: 12." },
			{ "keys", { raise = {} }, false },
			{ "assignments", boom, "Keyboard shortcut runtime enumeration failed: boom <traceback>" },
			{ "assignments", { value = 12 }, "Keyboard shortcut runtime enumeration failed: 12." },
			{ "assignments", { raise = {} }, false },
			{ "get:llm_api_entry_id", boom, "Settings snapshot failed for 'llm_api_entry_id': boom <traceback>" },
		}) do
			local world = Reset.build({ script = { [case[1]] = case[2] } })
			helpers.assert_eq(world.owner.reset_defaults(), false, case[1])
			helpers.assert_eq(world.journal[#world.journal], case[1], "nothing runs after the refusal")
			helpers.assert_eq(world.live, world.initial)
			helpers.assert_eq(world.logs[1], START)
			helpers.assert_eq(#world.logs, 2)
			if case[3] then helpers.assert_eq(world.logs[2], ERROR .. case[3]) end
			helpers.assert_eq({ world.owner.is_pending(), world.owner.is_exclusive_blocked() }, { false, false })
		end
	end)

	helpers.it("refuses an unreadable keyboard action", function()
		for _, case in ipairs({
			{ function() error("boom", 0) end, "boom <traceback>" },
			{ function() return 12 end, "12." },
		}) do
			local world = Reset.build({ keyboard_read = case[1] })
			world.script.assignments = { value = { only = "a" } }
			world.script.keys = { value = {} }
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.logs, { START, ERROR .. "Keyboard shortcut snapshot failed for 'only': " .. case[2] })
			helpers.assert_eq(world.live, world.initial)
		end
	end)
end)

helpers.describe("factory reset admission", function()
	helpers.it("refuses while terminal quiescence is not proved", function()
		for _, case in ipairs({ { { value = true }, "true." }, { { value = 1 }, "1." }, { {}, "nil." },
			{ { raise = "boom" }, "boom <traceback>" }, { { raise = false }, "false." } }) do
			local world = Reset.build({ script = { ["terminal?"] = case[1] } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal, { "terminal?" })
			helpers.assert_eq(world.logs, { WARN
				.. "Global reset action refused because terminal quiescence was not proved: " .. case[2] })
			helpers.assert_eq(world.owner.is_exclusive_blocked(), false)
		end
	end)

	helpers.it("is pending from its first question on", function()
		for _, entry in ipairs({ "terminal?", "capture" }) do
			local world = Reset.build()
			local observed
			world.script[entry] = { default = true, hook = function()
				observed = { world.owner.is_pending(), world.owner.is_exclusive_blocked() }
			end }
			helpers.assert_eq(world.owner.reset_defaults(), true)
			helpers.assert_eq(observed, { true, true }, entry)
		end
	end)

	helpers.it("refuses a reset requested from inside its own snapshot", function()
		for _, case in ipairs({ { "terminal?", "terminal-preflight" }, { "capture", "snapshot" },
			{ "sync:false", "synchronous-candidate" }, { "remap-reset", "karabiner-candidate" } }) do
			local world = Reset.build()
			local nested
			world.script[case[1]] = { act = true, default = case[1] ~= "sync:false", value = true, hook = function()
				nested = world.owner.reset_defaults()
			end }
			if case[1] == "remap-reset" then world.defer_reset, world.script[case[1]].default = true, nil end
			helpers.assert_eq(world.owner.reset_defaults(), true)
			helpers.assert_eq(nested, false)
			local refused = 0
			for _, line in ipairs(world.logs) do
				if line == WARN .. "Global reset action refused while '" .. case[2] .. "' is pending." then
					refused = refused + 1
				end
			end
			helpers.assert_eq(refused, 1, case[2])
		end
	end)
end)

helpers.describe("factory reset state step refusals", function()
	helpers.it("undoes the state step at each of its calls", function()
		for index, case in ipairs({
			{ "sync:false", "Global runtime synchronization" },
			{ "gesture!left=none", "Gesture setter 'left'" },
			{ "gesture!right=tab", "Gesture setter 'right'" },
			{ "script!enter=none", "Script-control setter 'enter'" },
			{ "script!escape=reload", "Script-control setter 'escape'" },
		}) do
			for _, reply in ipairs({ { { value = false }, "false." }, { { value = 1 }, "1." },
				{ { act = true }, "nil." }, { { raise = "boom" }, "boom <traceback>" }, { { raise = true }, "true." } }) do
				local world = Reset.build({ script = { [case[1]] = reply[1] } })
				helpers.assert_eq(world.owner.reset_defaults(), false)
				local forward = {}
				for position = 1, index do forward[position] = SYNCHRONOUS[position] end
				helpers.assert_eq(world.journal, sequence(SNAPSHOT, forward, UNDO_STATE))
				helpers.assert_eq(world.logs, { START, ERROR .. case[2] .. " did not commit: " .. reply[2],
					ERROR .. "Global state and runtime candidate did not commit: false.",
					failed("synchronous candidate refused"), ROLLED_BACK })
				helpers.assert_eq(world.synced[2], { theme = "dark", kept = { 1 } })
				assert_restored(world)
			end
		end
	end)

	helpers.it("refuses a slot without a default before setting it", function()
		for _, case in ipairs({ { "gesture_defaults", "right", 3 }, { "script_defaults", "escape", 4 } }) do
			local world = Reset.build()
			world.deps[case[1]][case[2]] = nil
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal[#SNAPSHOT + case[3]], case[3] == 3 and "restore-state:true" or "script!enter=none")
			helpers.assert_eq(world.logs[2], ERROR .. "Global state and runtime candidate did not commit: false.")
			assert_restored(world)
		end
		local world = Reset.build()
		world.deps.script_defaults = nil
		world.create()
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world)
	end)

	helpers.it("turns the gestures off again when they were off", function()
		local world = Reset.build({ state = { gestures = false, script_control_shortcuts = { enter = "pause", escape = "quit" } },
			script = { ["sync:false"] = { value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world, "off")
	end)
end)

helpers.describe("factory reset key and setting refusals", function()
	helpers.it("undoes the keyboard slots in reverse order", function()
		local world = Reset.build({ script = { ["key!cmd_x=none"] = { act = true, value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.journal, sequence(SNAPSHOT, { "sync:false", "gesture!left=none", "gesture!right=tab",
			"script!enter=none", "script!escape=reload", "key!alt_v=none", "key!cmd_x=none" }, UNDO_KEYS, UNDO_STATE))
		helpers.assert_eq(world.logs, { START, ERROR .. "Keyboard shortcut setter 'cmd_x' did not commit: false.",
			ERROR .. "Keyboard shortcut candidate 'cmd_x' did not commit: false.",
			failed("synchronous candidate refused"), ROLLED_BACK })
		assert_restored(world)
	end)

	helpers.it("proves each reset setting by reading it back", function()
		local mismatch = "Settings write for 'llm_api_entry_id' did not match exact read-back."
		for _, case in ipairs({
			{ { raise = "boom" }, { "Settings write failed for 'llm_api_entry_id': boom <traceback>" } },
			{ { value = true }, { mismatch } },
		}) do
			local world = Reset.build({ script = { ['set:llm_api_entry_id=""'] = case[1] } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.logs, { START, ERROR .. case[2][1],
				ERROR .. "Reset setting candidate 'llm_api_entry_id' did not commit: false.",
				failed("synchronous candidate refused"), ROLLED_BACK })
			assert_restored(world)
		end
		-- The native setter is void, so only an explicit false is its refusal.
		local world = Reset.build()
		local native = world.deps.settings.set
		world.deps.settings.set = function(key, value)
			native(key, value)
			if value == "" then return false end
		end
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[2], ERROR .. "Settings write failed for 'llm_api_entry_id': false.")
		assert_restored(world)
	end)

	helpers.it("refuses a setting it cannot read back", function()
		local world = Reset.build()
		world.script['set:llm_api_entry_id=""'] = { act = true, hook = function()
			world.script["get:llm_api_entry_id"] = { raise = "" }
		end }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[2], ERROR .. "Settings snapshot failed for 'llm_api_entry_id':  <traceback>")
		helpers.assert_eq(world.logs[3], ERROR .. "Settings write for 'llm_api_entry_id' did not match exact read-back.")
		assert_restored(world)
	end)

	helpers.it("hands detached values to the settings store", function()
		local world = Reset.build()
		local captured = world.live.settings.llm_api_entries
		world.script["remap-reset"] = { value = false, hook = function() captured[1].id = "changed" end }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.live.settings.llm_api_entries, { { id = "old" } })
		helpers.assert_true(not rawequal(world.live.settings.llm_api_entries, captured), "the snapshot is a copy")
	end)
end)

return true
