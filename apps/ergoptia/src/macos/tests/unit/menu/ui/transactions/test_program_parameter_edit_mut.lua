--- tests/unit/menu/ui/transactions/test_program_parameter_edit_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Edit
--- DESCRIPTION:
--- The forward half of the program parameter transaction: what it refuses before
--- mutating, the order it publishes in, each stage it reports, and the proof it
--- demands from the published file. Private scalars never reach a log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")

local ERROR = "error|menu.program_parameter_transaction|"
local ENTER = "admit:Private program parameter edit"
local PARAMETER = "parameter!tap__slot|run_program|/private/tool"
local NOT_COMMITTED = ERROR .. "Private program edit did not commit (%s)."

--- Asserts that nothing changed and nothing is owed.
local function assert_untouched(world, message)
	helpers.assert_eq(world.live, world.initial, message)
	helpers.assert_eq(world.owner.pending(), false, message)
end

local assert_compensated = Program.assert_compensated

helpers.describe("private program edit admission", function()
	helpers.it("requires each port by name", function()
		for _, name in ipairs({ "admission", "paused", "save_prefs", "current_path", "capture_checkpoint_candidate" }) do
			local world = Program.build()
			world.options[name] = nil
			World.assert_raises("program transaction port missing: " .. name, world.module.new, world.options)
		end
	end)

	helpers.it("refuses malformed arguments before admission", function()
		local world = Program.build()
		local good = world.mutation
		for _, arguments in ipairs({
			{ 12, "run_program", "v", good }, { "b", 12, "v", good }, { "b", "run_program", 12, good },
			{ "b", "run_program", "v", 12 },
			{ "b", "run_program", "v", { apply = print, restore = print } },
			{ "b", "run_program", "v", { read = print, restore = print } },
			{ "b", "run_program", "v", { read = print, apply = print } },
		}) do
			helpers.assert_eq(world.owner.apply(arguments[1], arguments[2], arguments[3], arguments[4]), false)
		end
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("leaves a physical slot to its joint scope owner", function()
		local world = Program.build()
		helpers.assert_eq(world.owner.apply("keyboard__physical_KeyA", "run_program", "v", world.mutation), false)
		world.mutation.section, world.mutation.key = "shortcuts.keyboard", "physical_KeyA"
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.journal, {})
		world = Program.build()
		world.owner.apply("keyboard__primary_1", "run_program", Program.VALUE, world.mutation)
		helpers.assert_eq(world.journal[1], ENTER, "an ordinary keyboard slot is admitted")
		world = Program.build()
		-- The namespace belongs to the keyboard section alone.
		world.mutation.section, world.mutation.key = "shortcuts.tap_keys", "physical_KeyA"
		world.apply()
		helpers.assert_eq(world.journal[1], ENTER)
		world = Program.build()
		world.owner.apply("tap__physical_KeyA", "run_program", Program.VALUE, world.mutation)
		helpers.assert_eq(world.journal[1], ENTER)
	end)

	helpers.it("admits a paused session and refuses an unreadable pause or another file", function()
		local world = Program.build({ paused = true })
		helpers.assert_eq(world.apply(), true)
		for _, spoil in ipairs({ function(live) live.paused = 1 end, function(live) live.current_path = "/other" end }) do
			world = Program.build()
			spoil(world)
			helpers.assert_eq(world.apply(), false)
			helpers.assert_eq({ world.journal, world.logs }, { { ENTER }, {} })
		end
	end)
end)

helpers.describe("private program edit capture", function()
	--- Asserts one refusal before any mutation.
	local function assert_refused(spoil, action)
		local world = Program.build()
		spoil(world)
		world.initial = Program.copy(world.live)
		helpers.assert_eq(world.apply(action), false)
		helpers.assert_eq(world.journal, { ENTER })
		helpers.assert_eq(world.logs, { NOT_COMMITTED:format("capture") })
		assert_untouched(world)
		return world
	end

	helpers.it("validates every action except the program picker's own", function()
		local world = Program.build({ spec = false, valid = false })
		world.gestures.get_action_parameter_spec, world.gestures.validate_action_parameter = nil, nil
		helpers.assert_eq(world.apply("run_program"), true, "the picker already validated its program")
		world = Program.build({ saved = Program.document("open_url", { { "tap__slot__open_url", Program.VALUE } }) })
		helpers.assert_eq(world.apply("open_url"), true)
		assert_refused(function(live) live.gestures.get_action_parameter_spec = nil end, "open_url")
		assert_refused(function(live) live.gestures.validate_action_parameter = nil end, "open_url")
		assert_refused(function(live) live.spec = 12 end, "open_url")
		assert_refused(function(live) live.valid = 1 end, "open_url")
	end)

	helpers.it("refuses a disk, menu or value it cannot trust", function()
		assert_refused(function(live) live.live.disk.content = "changed" end)
		assert_refused(function(live) live.mutation.read_menu = function() return "other" end end)
		assert_refused(function(live) live.live.action = 12 end)
		local unreadable = assert_refused(function(live) live.live.parameters = 12 end)
		helpers.assert_eq(unreadable.prepared, {}, "no assignment is prepared from parameters that cannot be read")
		assert_refused(function(live) live.live.checkpoint = 12 end)
		assert_refused(function(live) live.live.checkpoint.revision = "7" end)
		assert_refused(function(live) live.refuse_prepare = true end)
		assert_refused(function(live)
			live.writer.prepare_batch = function() return 1, nil, "text" end
		end)
	end)

	helpers.it("refuses a file replaced while the candidate was prepared", function()
		assert_refused(function(live)
			local prepare = live.writer.prepare_batch
			live.writer.prepare_batch = function(...)
				live.current_path = "/other"
				return prepare(...)
			end
		end)
	end)

	helpers.it("prepares the assignment row of its own section", function()
		local world = Program.build()
		helpers.assert_eq(world.apply(), true)
		helpers.assert_eq(world.prepared, { { row = { path = "shortcuts.tap_keys.slot", value = "run_program" },
			source = { status = "ok", content = Program.INITIAL }, sections = { "tap_keys" } } })
		world = Program.build()
		world.mutation.section = "shortcuts.keyboard"
		world.apply()
		helpers.assert_eq(world.prepared[1].row, { section = "shortcuts.keyboard", key = "slot",
			value = "run_program", intent = "keyboard_assignment" })
		helpers.assert_eq(world.prepared[1].sections, { "keyboard" })
		world = Program.build()
		world.mutation.publishes_assignment = 1
		world.apply()
		helpers.assert_eq(world.prepared, {}, "only an exact true publishes the row on its own")
	end)
end)

helpers.describe("private program edit publication", function()
	helpers.it("sets the parameter, the assignment, then saves both", function()
		for _, menu in ipairs({ false, true }) do
			local world = Program.build({ menu = menu })
			helpers.assert_eq(world.apply(), true)
			helpers.assert_eq(world.journal, { ENTER, PARAMETER, "assign", "save" })
			helpers.assert_eq(world.live.parameters, { retained = "kept", tap__slot__run_program = Program.VALUE })
			helpers.assert_eq({ world.live.action, world.live.disk.content }, { "run_program", Program.SAVED })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(world.claims[1].pending(), false)
			helpers.assert_eq(world.logs, {})
			helpers.assert_true(rawequal(world.save_ports[1], world.reporter), "one reporter serves both publications")
			helpers.assert_true(rawequal(world.save_ports[2], world.accept), "one observer serves both publications")
			world.reporter("private detail")
			helpers.assert_eq(world.logs, { ERROR .. "Private program publication was refused." })
		end
	end)

	helpers.it("saves an assignment that is not published on its own", function()
		local world = Program.build()
		world.mutation.publishes_assignment = nil
		helpers.assert_eq(world.apply(), true)
		helpers.assert_eq(world.live.disk.content, Program.SAVED)
	end)

	helpers.it("names the stage and the refused step, never the program", function()
		for _, case in ipairs({ { PARAMETER, "parameter mutation", "parameter" }, { "assign", "assignment mutation", "assignment" },
			{ "save", "preference publication", "receipt" } }) do
			for _, reply in ipairs({ { value = false }, { value = 1 }, { raise = Program.VALUE }, { raise = true } }) do
				for _, act in ipairs({ false, true }) do
					local world = Program.build({ menu = true })
					world.script[case[1]] = { value = reply.value, raise = reply.raise, act = act }
					helpers.assert_eq(world.apply(), false)
					helpers.assert_eq(world.logs, { ERROR .. "Private program " .. case[2] .. " was not acknowledged.",
						NOT_COMMITTED:format(case[3]) })
					assert_compensated(world, case[1])
				end
			end
		end
	end)

	helpers.it("undoes a step that acknowledged without acting", function()
		for _, case in ipairs({ { PARAMETER, "parameter" }, { "assign", "assignment" }, { "save", "receipt" } }) do
			local world = Program.build({ script = { [case[1]] = { value = true } } })
			helpers.assert_eq(world.apply(), false)
			helpers.assert_eq(world.logs, { NOT_COMMITTED:format(case[2]) })
			assert_compensated(world)
		end
		local world = Program.build({ menu = true })
		world.script.assign = { act = true, value = true, hook = function() world.live.menu = "none" end }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.logs, { NOT_COMMITTED:format("assignment") })
		assert_compensated(world)
	end)
end)

helpers.describe("private program edit foreign changes", function()
	helpers.it("stops at a foreign change made during each step", function()
		for _, case in ipairs({ { PARAMETER, "assignment", 2 }, { "assign", "source-guard", 3 } }) do
			local world = Program.build()
			world.script[case[1]] = { act = true, value = true, hook = function() world.live.receipt.id = 90 end }
			helpers.assert_eq(world.apply(), false)
			helpers.assert_eq(#world.journal, case[3], "nothing runs after the foreign change")
			helpers.assert_eq(world.logs, { NOT_COMMITTED:format(case[2]),
				ERROR .. "Private program compensation remains fenced because its preimage changed.",
				ERROR .. "Private program compensation remains pending." })
			helpers.assert_eq(world.owner.pending(), true)
			world.live.receipt.id = 4
			helpers.assert_eq(world.owner.retry_restore(), true)
			assert_compensated(world)
		end
	end)

	helpers.it("refuses a malformed checkpoint candidate before saving", function()
		for _, candidate in ipairs({ 12, { state = {} }, { preferences = {} } }) do
			local world = Program.build({ on_candidate = function() return candidate end })
			helpers.assert_eq(world.apply(), false)
			helpers.assert_eq(world.logs, { NOT_COMMITTED:format("publication") })
			assert_compensated(world)
		end
		local world = Program.build()
		world.on_candidate = function()
			world.live.receipt.id = 90
			return { state = { a = 10 }, preferences = { b = 20 } }
		end
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.journal[4], nil, "a foreign publication during the capture stops the save")
	end)

	helpers.it("demands the one publication and checkpoint it predicted", function()
		local foreign = {
			function(live) live.receipt.id = 6 end,
			function(live) live.receipt.source = { status = "ok", content = "x" } end,
			function(live) live.receipt = 12 end,
			function(live) live.disk = { status = "ok", content = "x" } end,
			function(live) live.checkpoint.revision = 9 end,
			function(live) live.checkpoint.state = { a = 11 } end,
			function(live) live.checkpoint.preferences = { b = 21 } end,
		}
		for index, change in ipairs(foreign) do
			local world = Program.build()
			world.script.save = { act = true, value = true, hook = function() change(world.live) end }
			helpers.assert_eq(world.apply(), false, "case " .. index)
			helpers.assert_eq(world.logs, { NOT_COMMITTED:format("receipt"),
				ERROR .. "Private program compensation remains fenced because its preimage changed.",
				ERROR .. "Private program compensation remains pending." }, "case " .. index)
			helpers.assert_eq(world.owner.pending(), true)
			helpers.assert_eq(#world.journal, 4, "no inverse runs over a foreign change")
		end
	end)
end)

helpers.describe("private program edit durable proof", function()
	helpers.it("undoes a publication whose checkpoint never advanced", function()
		local world = Program.build()
		world.script.save = { value = true, hook = function()
			world.publish(Program.SAVED)
			world.live.receipt = { id = 5, source = Program.copy(world.live.disk) }
		end }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.logs, { NOT_COMMITTED:format("receipt") })
		helpers.assert_eq(world.live.checkpoint, { revision = 7, state = { a = 1 }, preferences = { b = 2 } })
		assert_compensated(world)
	end)

	helpers.it("proves the action and the scalar in the published file", function()
		local entry = { "tap__slot__run_program", Program.VALUE }
		for index, saved in ipairs({
			Program.document("none", { entry }),
			Program.document("run_program"),
			Program.document("run_program", { { "tap__slot__run_program", "/other" } }),
			'[shortcuts]\ntap_keys = "run_program"\n[gestures.action_parameters]\ntap__slot__run_program = "/private/tool"\n',
			'shortcuts = 1\n[gestures.action_parameters]\ntap__slot__run_program = "/private/tool"\n',
			'[shortcuts.tap_keys]\nslot = "run_program"\n',
			'[shortcuts.tap_keys]\nslot = "run_program"\n[gestures]\naction_parameters = 1\n',
			'gestures = 1\n[shortcuts.tap_keys]\nslot = "run_program"\n',
		}) do
			local world = Program.build({ saved = saved })
			helpers.assert_eq(world.apply(), false, "document " .. index)
			helpers.assert_eq(world.logs, { NOT_COMMITTED:format("durable-value") })
			assert_compensated(world, "document " .. index)
		end
	end)

	helpers.it("keeps its first parameters apart from a table the owner mutates", function()
		local world = Program.build({ shares_parameters = true, script = { save = { value = false } } })
		helpers.assert_eq(world.apply(), false)
		assert_compensated(world)
	end)

	helpers.it("commits nothing over a value that changed during its last proofs", function()
		local reference = Program.build({ menu = true })
		helpers.assert_eq(reference.apply(), true)
		for _, kind in ipairs({ "action", "menu", "parameters", "disk", "receipt", "checkpoint" }) do
			local change = Program.FOREIGN[kind]
			local count = reference.readings[kind]
			for _, rank in ipairs({ count, count - 1 }) do
				local world = Program.build({ menu = true, interrupt = { kind, rank, change } })
				helpers.assert_eq(world.apply(), false, kind .. " " .. rank)
				helpers.assert_eq(world.owner.pending(), true, kind .. " " .. rank)
				local stage = rank == count and "durable-value" or nil
				if kind == "receipt" or kind == "checkpoint" or kind == "disk" then
					stage = rank == count and "durable-value" or "receipt"
				end
				if stage then helpers.assert_eq(world.logs[1], NOT_COMMITTED:format(stage), kind .. " " .. rank) end
			end
		end
	end)

	helpers.it("proves the native values again after its last guard", function()
		for _, kind in ipairs({ "action", "menu", "parameters" }) do
			local change = Program.FOREIGN[kind]
			local reference = Program.build({ menu = true })
			helpers.assert_eq(reference.apply(), true)
			-- The last snapshot belongs to that guard, after it read the native values.
			local world = Program.build({ menu = true, interrupt = { "loaded", reference.readings.loaded, change } })
			helpers.assert_eq(world.apply(), false, kind)
			helpers.assert_eq(world.logs[1], NOT_COMMITTED:format("durable-value"), kind)
		end
	end)

	helpers.it("guards its adopted publication before reading the durable value", function()
		local world = Program.build()
		world.script.save = { act = true, value = true, hook = function()
			-- The adoption reads the file once, last.
			world.after_disk = function(live) live.receipt.id = 90 end
		end }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.logs[1], NOT_COMMITTED:format("receipt"))
	end)
end)

helpers.describe("private program edit recovery", function()
	helpers.it("reports a raise by its stage and undoes it", function()
		local world = Program.build({ on_candidate = function() error(true) end })
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.logs, { NOT_COMMITTED:format("publication") })
		assert_compensated(world)
	end)

	helpers.it("settles retained debt before a new edit", function()
		local world = Program.build({ script = { save = { value = false }, ["parameters-restore"] = { value = false, always = true } } })
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.owner.pending(), true)
		world.clear()
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.journal, { ENTER, "parameters-restore" })
		world.script = {}
		world.clear()
		helpers.assert_eq(world.apply(), true)
		helpers.assert_eq(world.journal, { ENTER, "parameters-restore", "unassign:none", PARAMETER, "assign", "save" })
	end)
end)

return true
