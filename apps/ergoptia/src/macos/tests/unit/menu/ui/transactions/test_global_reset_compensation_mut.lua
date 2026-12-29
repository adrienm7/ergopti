--- tests/unit/menu/ui/transactions/test_global_reset_compensation_mut.lua

--- ==============================================================================
--- MODULE: Factory Reset Compensation
--- DESCRIPTION:
--- Refuses the factory reset once its deployment began: the inverse of the file
--- phase, of the reload handoff and of each asynchronous terminal, and the debt
--- each refused inverse retains until the next request settles it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reset = require("tests.support.menu.ui.global_reset_world_mut")
local Steps = require("tests.support.menu.ui.global_reset_sequences_mut")

local ERROR, WARN, START, APPLIED = Steps.ERROR, Steps.WARN, Steps.START, Steps.APPLIED
local ROLLED_BACK, SNAPSHOT, SYNCHRONOUS, FILES = Steps.ROLLED_BACK, Steps.SNAPSHOT, Steps.SYNCHRONOUS, Steps.FILES
local UNDO_FILES, UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE = Steps.UNDO_FILES, Steps.UNDO_SETTINGS, Steps.UNDO_KEYS, Steps.UNDO_STATE
local sequence, failed, assert_restored = Steps.sequence, Steps.failed, Steps.assert_restored

helpers.describe("factory reset file phase refusals", function()
	helpers.it("undoes the deployment when it is refused", function()
		for _, case in ipairs({ { { value = false }, "false." }, { { value = 1 }, "1." },
			{ { raise = "boom" }, "boom <traceback>" }, { { raise = true }, "true." } }) do
			local world = Reset.build({ script = { ["remap-reset"] = case[1] } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", "remap-restore:old",
				UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
			helpers.assert_eq(world.logs, { START, ERROR .. "Global reset Karabiner deployment request did not commit: "
				.. case[2], failed("Karabiner request refused"), ROLLED_BACK })
			assert_restored(world)
		end
	end)

	helpers.it("releases the captured files when a later capture fails", function()
		for _, case in ipairs({ { { raise = "boom" }, "boom <traceback>" }, { { value = 12 }, "12." } }) do
			local world = Reset.build({ script = { ["file-capture:/b"] = case[1] } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", "file-capture:/a",
				"file-capture:/b", "file-restore:/a", "remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
			helpers.assert_eq(world.logs, { START, ERROR .. "Reset file snapshot failed for '/b': " .. case[2],
				failed("recoverable file move refused"), ROLLED_BACK })
			assert_restored(world)
		end
	end)

	helpers.it("names the detail of a refused capture and a refused cleanup", function()
		local world = Reset.build()
		world.deps.reset_paths = { "/a", "/b", "/c" }
		local capture = world.deps.file_mover.capture
		world.deps.file_mover.capture = function(path)
			if path == "/c" then return nil, "locked" end
			return capture(path)
		end
		world.script["file-restore:/b"] = { value = false }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq({ world.logs[2], world.logs[3] }, { ERROR .. "Reset file snapshot failed for '/c': locked.",
			ERROR .. "Reset capture cleanup did not commit: false." })
		local cleanup = {}
		for _, entry in ipairs(world.journal) do
			if entry:find("file-restore", 1, true) then cleanup[#cleanup + 1] = entry end
		end
		helpers.assert_eq(cleanup, { "file-restore:/b", "file-restore:/a" })
	end)

	helpers.it("releases every capture when the recovery journal is refused", function()
		local world = Reset.build({ script = { ["recovery-prepare:true,/a,/b"] = { value = false },
			["file-restore:/b"] = { value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", "file-capture:/a",
			"file-capture:/b", "recovery-prepare:true,/a,/b", "file-restore:/b", "file-restore:/a", "recovery-clear",
			"remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
		helpers.assert_eq(world.logs, { START, ERROR .. "Durable reset recovery journal did not commit: false.",
			ERROR .. "Reset capture cleanup did not commit: false.",
			failed("recoverable file move refused"), ROLLED_BACK })
		assert_restored(world)
	end)

	helpers.it("undoes a refused move and a refused commit marker", function()
		local world = Reset.build({ script = { ["file-move:/b"] = { act = true, value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", "file-capture:/a",
			"file-capture:/b", "recovery-prepare:true,/a,/b", "file-move:/a", "file-move:/b", "file-restore:/b",
			"file-restore:/a", "recovery-clear", "remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
		helpers.assert_eq(world.logs, { START, ERROR .. "Recoverable reset move '/b' did not commit: false.",
			failed("recoverable file move refused"), ROLLED_BACK })
		assert_restored(world)
		world = Reset.build({ script = { ["recovery-commit"] = { act = true, value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[2], ERROR .. "Durable reset commit marker did not commit: false.")
		helpers.assert_eq(world.logs[3], failed("recoverable file move refused"))
		assert_restored(world)
	end)
end)

helpers.describe("factory reset reload refusals", function()
	helpers.it("undoes everything when the reload is refused, raises or aborts", function()
		for _, case in ipairs({ { { value = false }, "reload handoff refused: false." },
			{ { value = 1 }, "reload handoff refused: 1." }, { { raise = true }, "reload handoff refused: true." },
			{ { raise = "boom" }, "reload handoff refused: boom <traceback>" } }) do
			local world = Reset.build({ script = { reload = case[1] } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", FILES, UNDO_FILES,
				"remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
			helpers.assert_eq(world.logs, { START, APPLIED, ERROR
				.. "Global reset transaction failed; exact compensation retained: " .. case[2], ROLLED_BACK })
			assert_restored(world)
		end
	end)

	helpers.it("undoes everything once when an accepted reload aborts", function()
		local world = Reset.build()
		helpers.assert_eq(world.owner.reset_defaults(), true)
		world.clear()
		helpers.assert_eq(world.abort("window kept"), false)
		helpers.assert_eq(world.journal, sequence(UNDO_FILES, "remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
		helpers.assert_eq(world.logs, { failed("reload handoff aborted: window kept"), ROLLED_BACK })
		assert_restored(world)
		world.clear()
		helpers.assert_eq(world.abort("again"), false)
		helpers.assert_eq({ world.journal, world.logs }, { {}, {} }, "a second abort finds nothing to undo")
		local first_abort = world.abort
		helpers.assert_eq(world.owner.reset_defaults(), true)
		world.clear()
		helpers.assert_eq(first_abort("late"), false)
		helpers.assert_eq({ world.journal, world.logs }, { {}, {} }, "an old abort cannot undo the next reset")
	end)

	helpers.it("reports the abort delivered inside an accepted reload", function()
		local world = Reset.build()
		world.script.reload = { value = true, hook = function() world.abort("now") end }
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world)
	end)

	helpers.it("undoes everything when the file phase itself raises", function()
		local world = Reset.build({ script = { ["file-capture:/a"] = { value = {} } } })
		world.deps.reset_paths = { "/a" }
		world.deps.reset_journal.prepare = function() return true end
		world.owner.reset_defaults()
		helpers.assert_contains(world.logs[2], "Global reset transaction failed; exact compensation retained: "
			.. "Global reset Karabiner deployment callback raised: ")
		helpers.assert_contains(world.logs[2], "attempt to concatenate a nil value (field 'path')")
		assert_restored(world)
	end)
end)

helpers.describe("factory reset deployment terminals", function()
	helpers.it("completes from a later deployment terminal, once", function()
		local world = Reset.build({ defer_reset = true })
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset"))
		helpers.assert_eq(world.owner.is_pending(), true)
		world.clear()
		world.terminals.reset(true, "ready")
		helpers.assert_eq(world.journal, FILES)
		helpers.assert_eq(world.logs, { APPLIED })
		world.terminals.reset(true, "ready")
		helpers.assert_eq(world.journal, FILES)
		helpers.assert_eq(world.logs, { APPLIED }, "nothing logs after the reload took over")
	end)

	helpers.it("undoes everything on a later refusal, once", function()
		for _, verdict in ipairs({ false, 1 }) do
			local world = Reset.build({ defer_reset = true })
			world.owner.reset_defaults()
			world.clear()
			world.terminals.reset(verdict, "no profile")
			helpers.assert_eq(world.journal, sequence("remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
			helpers.assert_eq(world.logs, { failed("Karabiner terminal refused: no profile"), ROLLED_BACK })
			assert_restored(world)
			world.clear()
			world.terminals.reset(true)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.logs, { WARN .. "Duplicate Global reset Karabiner deployment terminal ignored." })
		end
	end)

	helpers.it("keeps the first of two terminals delivered inside the request", function()
		local world = Reset.build()
		world.deps.karabiner.reset_to_defaults = function(done)
			done(false, "first")
			done(true, "second")
			return true
		end
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq({ world.logs[2], world.logs[3], world.logs[4] }, {
			WARN .. "Duplicate Global reset Karabiner deployment terminal ignored.",
			failed("Karabiner terminal refused: first"), ROLLED_BACK })
		assert_restored(world)
	end)

	helpers.it("ignores the terminal of a request it refused", function()
		local world = Reset.build({ defer_reset = true, script = { ["remap-reset"] = { act = true, value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		assert_restored(world)
		world.clear()
		world.terminals.reset(true)
		helpers.assert_eq({ world.journal, world.logs }, { {},
			{ WARN .. "Duplicate Global reset Karabiner deployment terminal ignored." } })
	end)
end)

helpers.describe("factory reset remap inverse terminals", function()
	helpers.it("waits for a later remap inverse before undoing the older steps", function()
		local world = Reset.build({ defer_restore = true, script = { reload = { value = false } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.journal[#world.journal], "remap-restore:old")
		helpers.assert_eq(world.owner.is_pending(), true)
		world.clear()
		helpers.assert_eq(world.owner.reset_defaults(), false, "a pending inverse admits no new reset")
		helpers.assert_eq({ world.journal, world.logs }, { {}, {} })
		world.terminals.restore(true, "ready")
		helpers.assert_eq(world.journal, sequence(UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE))
		helpers.assert_eq(world.logs, { ROLLED_BACK })
		assert_restored(world)
	end)

	helpers.it("retries a remap inverse whose terminal refused", function()
		local world = Reset.build({ defer_restore = true, script = { reload = { value = false } } })
		world.owner.reset_defaults()
		world.clear()
		world.terminals.restore(1, "busy")
		helpers.assert_eq(world.logs, { ERROR .. "Global Karabiner inverse remains pending: busy." })
		helpers.assert_eq({ world.journal, world.owner.is_pending() }, { {}, true })
		world.clear()
		world.defer_restore = false
		helpers.assert_eq(world.owner.reset_defaults(), true)
		helpers.assert_eq(world.journal, sequence("remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE,
			SNAPSHOT, SYNCHRONOUS, "remap-reset", FILES))
		helpers.assert_eq(world.logs, { ROLLED_BACK, START, APPLIED })
	end)

	helpers.it("retains the older steps when the remap inverse is refused at once", function()
		for _, case in ipairs({
			{ function() return false end, { "Global Karabiner inverse request did not commit: false." } },
			{ function() error("boom", 0) end, { "Global Karabiner inverse request did not commit: boom <traceback>" } },
			{ function(_, done) done(false, "busy"); return true end, { "Global Karabiner inverse remains pending: busy." } },
		}) do
			local world = Reset.build({ script = { reload = { value = false } } })
			local native = world.deps.karabiner.restore_settings
			world.deps.karabiner.restore_settings = case[1]
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.logs[4], ERROR .. case[2][1])
			helpers.assert_eq(world.logs[5], nil)
			helpers.assert_eq(world.live.settings.llm_api_entry_id, "", "the older steps wait")
			helpers.assert_eq(world.owner.is_pending(), true)
			world.deps.karabiner.restore_settings = native
			world.script["terminal?"] = { value = true }
			world.clear()
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal, sequence("remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE, "terminal?"))
			assert_restored(world)
		end
	end)

	helpers.it("hands each remap inverse its own copy of the snapshot", function()
		local world = Reset.build({ script = { reload = { value = false } } })
		local received = {}
		world.deps.karabiner.restore_settings = function(snapshot, done)
			received[#received + 1] = snapshot.profile
			snapshot.profile = "spoiled"
			done(#received == 2, "busy")
			return true
		end
		world.owner.reset_defaults()
		world.script["terminal?"] = { value = true }
		world.owner.reset_defaults()
		helpers.assert_eq(received, { "old", "old" })
	end)
end)

helpers.describe("factory reset retained inverse debt", function()
	helpers.it("stops at each refused inverse and resumes there on the next request", function()
		local undo = sequence(UNDO_FILES, "remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE)
		local state_inverse = "Global state and runtime candidate"
		for _, case in ipairs({
			{ "recovery-prepared", nil, "Durable reset commit marker", "recovery-prepared" },
			{ "file-restore:/b", nil, "Retained reset capability '/b'", "file-restore:/b" },
			{ "recovery-clear", nil, "Durable reset recovery journal", "recovery-clear" },
			{ "key!cmd_x=cut", "Keyboard shortcut inverse 'cmd_x'", "Keyboard shortcut candidate 'cmd_x'", "key!cmd_x=cut" },
			{ "restore-state:true", "Global state table inverse", state_inverse, "restore-state:true" },
			{ "sync:true", "Global runtime inverse", state_inverse, "restore-state:true" },
			{ "gestures-on", "Gesture master inverse", state_inverse, "restore-state:true" },
			{ "gesture!right=forward", "Gesture inverse 'right'", state_inverse, "restore-state:true" },
			{ "script!escape=quit", "Script-control inverse 'escape'", state_inverse, "restore-state:true" },
		}) do
			local world = Reset.build({ script = { reload = { value = false }, [case[1]] = { value = false } } })
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(world.journal[#world.journal], case[1], "no later inverse runs")
			local expected = { START, APPLIED, failed("reload handoff refused: false") }
			if case[2] then expected[#expected + 1] = ERROR .. case[2] .. " did not commit: false." end
			expected[#expected + 1] = ERROR .. case[3] .. " inverse did not commit: false."
			expected[#expected + 1] = ERROR .. "Global compensation debt retained at '" .. case[3] .. "'."
			helpers.assert_eq(world.logs, expected)
			helpers.assert_eq(world.owner.is_pending(), true)
			world.clear()
			-- The retry settles the debt, then the reset itself is refused.
			world.script["terminal?"] = { value = true }
			helpers.assert_eq(world.owner.reset_defaults(), false)
			local resumed, tail = false, {}
			for _, entry in ipairs(undo) do
				resumed = resumed or entry == case[4]
				if resumed then tail[#tail + 1] = entry end
			end
			helpers.assert_eq(world.journal, sequence(tail, "terminal?"), case[1])
			helpers.assert_eq(world.logs[1], ROLLED_BACK)
			assert_restored(world)
		end
	end)

	helpers.it("names a refused settings inverse", function()
		local world = Reset.build({ script = { reload = { value = false },
			['set:llm_api_entry_id="old"'] = { value = nil } } })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq({ world.logs[4], world.logs[5], world.logs[6] }, {
			ERROR .. "Settings write for 'llm_api_entry_id' did not match exact read-back.",
			ERROR .. "Reset setting candidate 'llm_api_entry_id' inverse did not commit: false.",
			ERROR .. "Global compensation debt retained at 'Reset setting candidate 'llm_api_entry_id''." })
	end)

	helpers.it("refuses a reset requested from inside an inverse", function()
		for _, entry in ipairs({ "file-restore:/a", "key!alt_v=paste" }) do
			local world = Reset.build({ script = { reload = { value = false } } })
			local nested
			world.script[entry] = { act = true, value = true, hook = function() nested = world.owner.reset_defaults() end }
			helpers.assert_eq(world.owner.reset_defaults(), false)
			helpers.assert_eq(nested, false, entry)
			helpers.assert_eq(world.journal, sequence(SNAPSHOT, SYNCHRONOUS, "remap-reset", FILES, UNDO_FILES,
				"remap-restore:old", UNDO_SETTINGS, UNDO_KEYS, UNDO_STATE), "no inverse runs twice")
			assert_restored(world)
		end
	end)
end)


helpers.describe("factory reset overtaken by another", function()
	helpers.it("deploys nothing for the remap answer of a reset that is no longer the active one", function()
		local world = Reset.build({ defer_reset = true, script = {
			["remap-reset"] = { value = false }, ["restore-state:true"] = { value = false },
		} })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		world.clear()
		local overtaken
		-- The debt of the first reset settles inside the second request, and its
		-- closing line is where a third request gets in.
		setmetatable(world.logs, { __newindex = function(logs, index, line)
			rawset(logs, index, line)
			if line == ROLLED_BACK and not overtaken then
				world.owner.reset_defaults()
				overtaken = world.terminals.reset
			end
		end })
		world.owner.reset_defaults()
		setmetatable(world.logs, nil)
		helpers.assert_type(overtaken, "function")
		helpers.assert_true(world.terminals.reset ~= overtaken, "a later reset waits for its own answer")
		world.clear()
		overtaken(true, "ready")
		helpers.assert_eq(world.journal, {}, "no file moves and no reload")
	end)

	helpers.it("refuses nothing again when the restore answer of an overtaken reset cannot be read", function()
		local world = Reset.build({ script = {
			["remap-reset"] = { value = false }, ["remap-restore:old"] = { value = false },
		} })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		world.clear()
		local overtaken
		setmetatable(world.logs, { __newindex = function(logs, index, line)
			rawset(logs, index, line)
			if line == ROLLED_BACK and not overtaken then
				world.defer_restore = true
				world.script["remap-reset"] = { value = false }
				world.owner.reset_defaults()
				overtaken = world.terminals.restore
			end
		end })
		world.owner.reset_defaults()
		setmetatable(world.logs, nil)
		helpers.assert_type(overtaken, "function")
		world.clear()
		overtaken(false, setmetatable({}, { __tostring = function() error("unreadable", 0) end }))
		helpers.assert_eq({ world.logs, world.journal }, { {}, {} })
	end)
end)

return true
