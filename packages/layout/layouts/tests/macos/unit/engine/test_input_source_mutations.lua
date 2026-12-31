--- tests/unit/layouts/engine/test_input_source_mutations.lua

--- ==============================================================================
--- MODULE: Input-source Mutation Contract Tests
--- DESCRIPTION:
--- Pins what a caller of a layout change is told: the exact answer of every
--- operation for each way its child can end, that a failed change frees the
--- slot for the next one, and which strategy selects a layout.
---
--- FEATURES & RATIONALE:
--- 1. One table names every operation, so a new one is held to the same answers.
--- 2. Each failure is followed by another change: a slot kept by mistake blocks
---    every later layout action of the session.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.input_source_world")

-- The shown name of the « plus » layout, from the products manifest.
local PLUS = require("core.text._generated.repo_paths").products["layout.display_plus"]

local LEGACY = "com.apple.keylayout.ergopti.plus"

-- call: runs the operation; label and process: the names a raising callback is
-- reported under, for the operation and for the child it runs.
local OPERATIONS = {
	enable = { success = "OK", out = true, process = "Edit enabled keyboard input sources",
		label = "enable_source.done", told = "success", verb = " enabled ",
		call = function(IS, done) return IS.enable_keylayout_source_async("/u/Bepo.keylayout", "Bépo", done) end },
	disable = { success = "ABSENT", out = true, process = "Edit enabled keyboard input sources",
		label = "disable_source.done", told = "success", verb = " disabled ",
		call = function(IS, done) return IS.disable_keylayout_source_async("Bepo", "Bépo", done) end },
	disable_prefix = { success = "OK", out = true, process = "Edit enabled keyboard input sources",
		label = "disable_source.done", told = "success", verb = " disabled ",
		call = function(IS, done) return IS.disable_keylayout_prefix_async("Bepo", "Bépo*", done) end },
	select = { success = "0", out = true, process = "Native input-source selection",
		label = "set_input_source.tis", told = "info", native = true, before = "debug,debug",
		call = function(IS, done) return IS.set_input_source_async("Bépo", "Bepo", done) end },
	upgrade = { success = "1/1", out = true, process = "Native input-source upgrade",
		label = "upgrade_active_list.done", told = "success", native = true,
		before = "start", failed = "error", call = function(IS, done) return IS.upgrade_active_list_async({ LEGACY }, done) end },
	confirm = { success = '{"listed":true}', process = "Confirm keyboard input source",
		label = "confirm_source.done", told = "info",
		call = function(IS, done) return IS.confirm_source_async("Bepo", nil, done) end },
	state = { success = '{"selected":"x"}', process = "Read keyboard input sources",
		label = "sources_state.done", told = "info",
		call = function(IS, done) return IS.read_sources_state_async(done) end },
}

--- Runs a case for each operation on its own fresh Mac.
--- @param options table|nil
--- @param body function fn(IS, world, operation, name)
local function each(options, body)
	for name, operation in pairs(OPERATIONS) do
		local own = { set_layout = function() return false end }
		for key, value in pairs(options or {}) do own[key] = value end
		World.run(own, function(IS, world) body(IS, world, operation, name) end)
	end
end

--- Expects the next change to be admitted, and ends it.
local function slot_is_free(IS, world, name)
	helpers.assert_eq(OPERATIONS.enable.call(IS, nil), true, "the slot is free after " .. name)
	world.tasks[#world.tasks].exit(0, "OK\n")
end

local function register_answers()
	helpers.it("answers success with the child's output, once", function()
		each(nil, function(IS, world, operation, name)
			local done, answers = World.answers()
			helpers.assert_eq(operation.call(IS, done), true, name)
			helpers.assert_eq(world.told(), operation.before or "", name)
			world.tasks[1].exit(0, operation.success .. "\r\n")
			helpers.assert_eq(#answers, 1, name)
			helpers.assert_eq({ answers[1][1], answers[1][3] }, { true }, name)
			if operation.out then helpers.assert_eq(answers[1][2], operation.success, name) end
			helpers.assert_eq(world.labels, { [operation.label] = true, [operation.process .. ".done"] = true })
			if operation.verb then helpers.assert_contains(world.lines[1].text, operation.verb) end
			helpers.assert_eq(world.told(), operation.told, name)
			slot_is_free(IS, world, name)
		end)
	end)

	helpers.it("answers each failure with its reason, and frees the slot", function()
		for _, ending in ipairs({ { 0, "garbage\n", "invalid_output" }, { 1, nil, "process_failed" } }) do
			each(nil, function(IS, world, operation, name)
				local done, answers = World.answers()
				operation.call(IS, done)
				world.told()
				-- A child that failed after printing its success is still a failure.
				local printed = ending[2] or operation.success .. "\n"
				world.tasks[1].exit(ending[1], printed)
				helpers.assert_eq(answers, { { false, operation.out and printed:gsub("\n", "") or nil, ending[3] } }, name)
				helpers.assert_eq(world.label, operation.label)
				helpers.assert_eq(world.told(), operation.failed or "warn", name)
				slot_is_free(IS, world, name)
			end)
		end
	end)

	helpers.it("runs each operation's own program with its identity", function()
		each(nil, function(IS, world, operation, name)
			operation.call(IS, nil)
			helpers.assert_eq(world.tasks[1].executable, operation.native and World.LAUNCHER or World.PYTHON, name)
			helpers.assert_eq(world.tasks[1].child.IDENTITY, operation.native and "launcher" or nil, name)
			if not operation.native then helpers.assert_eq(world.tasks[1].args[1], "-c", name) end
			world.tasks[1].exit(0, "")
		end)
	end)
end

local function register_refusals()
	local REFUSALS = {
		{ field = "no_task", reason = "construction_failed" },
		{ field = "no_timer", reason = "deadline_unavailable" },
		{ field = "no_start", reason = "start_failed" },
	}

	helpers.it("answers at once when the child cannot be built, timed or started", function()
		for _, refusal in ipairs(REFUSALS) do
			each({ [refusal.field] = true }, function(IS, world, operation, name)
				local done, answers = World.answers()
				helpers.assert_eq(operation.call(IS, done), false, name)
				helpers.assert_eq(answers, { { false, operation.out and "" or nil, refusal.reason } }, name)
				helpers.assert_eq(#world.timers, refusal.field == "no_task" and 0 or 1, "no deadline for a child that does not exist")
				world[refusal.field] = false
				slot_is_free(IS, world, name .. " with " .. refusal.field)
			end)
		end
	end)

	helpers.it("reports the deadline or the start it was refused", function()
		for _, field in ipairs({ "no_timer", "no_start" }) do
			World.run({ [field] = true }, function(IS, world)
				OPERATIONS.enable.call(IS, nil)
				helpers.assert_eq(world.told(), "error,warn", field)
			end)
		end
	end)

	helpers.it("reports a child or a deadline whose end it cannot observe", function()
		for _, side in ipairs({ "task", "deadline" }) do
			World.run({ unseen = side }, function(IS, world)
				OPERATIONS.enable.call(IS, nil)
				helpers.assert_eq(world.told(), "error", side)
				world.tasks[1].exit(1, "")
			end)
		end
	end)

	helpers.it("refuses a change while another one is settling, without starting anything", function()
		World.run(nil, function(IS, world)
			OPERATIONS.enable.call(IS, nil)
			for name, operation in pairs(OPERATIONS) do
				local done, answers = World.answers()
				world.told()
				helpers.assert_eq(operation.call(IS, done), false, name)
				helpers.assert_eq(answers[1][3], "busy", name)
				helpers.assert_eq(answers[1][1], false, name)
				helpers.assert_eq(#world.tasks, 1, name)
				helpers.assert_contains(world.told(), "warn")
			end
			world.tasks[1].exit(0, "OK")
		end)
	end)
end

local function register_unavailable()
	helpers.it("names a busy refusal by its operation", function()
		World.run(nil, function(IS, world)
			OPERATIONS.enable.call(IS, nil)
			IS.set_input_source_async("Bépo", "Bepo", function() end)
			helpers.assert_eq(world.label, "Input-source selection.busy")
			world.tasks[1].exit(0, "OK")
		end)
	end)

	helpers.it("starts no Python where none runs natively, and offers one", function()
		each({ no_python = true }, function(IS, world, operation, name)
			local done, answers = World.answers()
			if operation.native then return end
			helpers.assert_eq(operation.call(IS, done), false, name)
			helpers.assert_eq(answers, { { false, nil, "python_unavailable" } }, name)
			helpers.assert_eq(world.offers, { "python_missing" }, name)
			helpers.assert_eq(world.label, operation.label)
			helpers.assert_eq(#world.tasks, 0, name)
		end)
	end)

	helpers.it("answers the reason the launcher could not be found", function()
		each({ no_launcher = true }, function(IS, world, operation, name)
			if not operation.native then return end
			local done, answers = World.answers()
			helpers.assert_eq(operation.call(IS, done), false, name)
			helpers.assert_eq(answers, { { false, nil, "helper_unavailable" } }, name)
			helpers.assert_eq(world.label, operation.label)
			helpers.assert_contains(world.told(), name == "upgrade" and "error" or "warn")
			helpers.assert_eq(#world.tasks, 0, name)
		end)
	end)

	helpers.it("rejects a layout it cannot name before any child", function()
		World.run(nil, function(IS, world)
			for _, case in ipairs({
				{ "enable_keylayout_source_async", "invalid_path", "enable_source.reject", { "", "/u/Bepo.keylayout.bak", "/u/Bepokeylayout", 5 } },
				{ "disable_keylayout_source_async", "invalid_name", "disable_source.reject", { "", 5 } },
				{ "disable_keylayout_prefix_async", "invalid_prefix", "disable_source.reject", { "", 5 } },
				{ "confirm_source_async", "invalid_name", "confirm_source.reject", { "", 5 } },
				{ "upgrade_active_list_async", "invalid_entries", "upgrade_active_list.reject",
					{ {}, 5, { "French" }, { [1] = LEGACY, [1.5] = LEGACY }, { [0] = LEGACY, LEGACY }, { LEGACY, [9] = LEGACY },
						{ LEGACY, id = LEGACY }, { LEGACY, "French", LEGACY } } },
			}) do
				for _, target in ipairs(case[4]) do
					local done, answers = World.answers()
					-- The upgrade takes no label or options before its callback.
					local accepted = nil
					if case[1] == "upgrade_active_list_async" then accepted = IS[case[1]](target, done)
					else accepted = IS[case[1]](target, nil, done) end
					helpers.assert_eq(accepted, false)
					helpers.assert_eq(answers, { { false, nil, case[2] } }, case[1])
					helpers.assert_eq(world.label, case[3])
					helpers.assert_eq(world.told(), case[2] == "invalid_path" and "error" or "", case[1])
				end
			end
			helpers.assert_eq(#world.tasks, 0)
		end)
	end)
end

local function register_timeout()
	helpers.it("answers a timeout once, and keeps the slot until the child is gone", function()
		each(nil, function(IS, world, operation, name)
			local done, answers = World.answers()
			operation.call(IS, done)
			world.told()
			world.timers[1].fire()
			helpers.assert_eq(answers, { { false, operation.out and "" or nil, "timeout" } }, name)
			helpers.assert_eq(world.told(), "error," .. (operation.failed or "warn"), name)
			helpers.assert_eq(world.tasks[1].kills, 1, name)
			helpers.assert_eq(OPERATIONS.enable.call(IS, nil), false, "the killed child still owns the slot")
			world.tasks[1].exit(0, operation.success)
			helpers.assert_eq(#answers, 1, name)
			slot_is_free(IS, world, name)
		end)
	end)

	helpers.it("reports a child that refused to die, and waits for its own exit", function()
		World.run({ no_kill = true }, function(IS, world)
			OPERATIONS.enable.call(IS, nil)
			world.timers[1].fire()
			helpers.assert_eq(world.told(), "error,warn,error")
			helpers.assert_eq(OPERATIONS.enable.call(IS, nil), false)
			world.tasks[1].exit(0, "OK")
			slot_is_free(IS, world, "the refused kill")
		end)
	end)

	helpers.it("answers with the child's output when only its deadline was slow to stop", function()
		World.run({ no_stop = true }, function(IS, world)
			local done, answers = World.answers()
			OPERATIONS.enable.call(IS, done)
			world.tasks[1].exit(0, "OK")
			helpers.assert_eq(answers, {}, "the deadline still runs")
			world.no_stop = false
			world.told()
			world.timers[1].fire()
			helpers.assert_eq(answers, { { true, "OK" } })
			helpers.assert_eq({ world.told(), world.tasks[1].kills }, { "success", 0 }, "nothing timed out")
			slot_is_free(IS, world, "the slow deadline")
		end)
	end)

	helpers.it("frees the slot at once when the child dies inside the kill", function()
		World.run({ dies_at_once = true }, function(IS, world)
			local done, answers = World.answers()
			OPERATIONS.enable.call(IS, done)
			world.timers[1].fire()
			helpers.assert_eq(answers, { { false, "", "timeout" } })
			slot_is_free(IS, world, "the synchronous exit")
		end)
	end)

	helpers.it("keeps the slot of a change its predecessor's answer started", function()
		World.run(nil, function(IS, world)
			OPERATIONS.enable.call(IS, function() OPERATIONS.disable.call(IS, nil) end)
			world.tasks[1].exit(0, "OK")
			helpers.assert_eq(#world.tasks, 2)
			helpers.assert_eq(OPERATIONS.enable.call(IS, nil), false, "the second change still runs")
			world.tasks[2].exit(0, "OK")
			slot_is_free(IS, world, "the second change")
		end)
	end)

	helpers.it("frees the slot after a callback that raised", function()
		World.run(nil, function(IS, world)
			OPERATIONS.enable.call(IS, function() error("caller failure") end)
			world.tasks[1].exit(0, "OK")
			slot_is_free(IS, world, "a raising callback")
		end)
	end)
end

helpers.describe("input-source changes: answers", register_answers)
helpers.describe("input-source changes: refusals", register_refusals)
helpers.describe("input-source changes: missing helpers and names", register_unavailable)
helpers.describe("input-source changes: timeout", register_timeout)

local function register_edit()
	helpers.it("accepts only the outputs that mean the layout is in the asked state", function()
		for name, outputs in pairs({
			enable = { OK = true, ALREADY_PRESENT = true, ABSENT = false },
			disable = { OK = true, ABSENT = true, ALREADY_PRESENT = false },
			disable_prefix = { OK = true, ABSENT = true, ALREADY_PRESENT = false },
		}) do
			for output, accepted in pairs(outputs) do
				World.run(nil, function(IS, world)
					local done, answers = World.answers()
					OPERATIONS[name].call(IS, done)
					world.tasks[1].exit(0, output)
					helpers.assert_eq(answers[1][1], accepted, name .. " answering " .. output)
				end)
			end
		end
	end)

	helpers.it("names a layout without a label by its own path or name", function()
		for _, label in ipairs({ "", 5 }) do
			World.run(nil, function(IS, world)
				IS.enable_keylayout_source_async("/u/Bepo.keylayout", label, nil)
				world.tasks[1].exit(0, "OK")
				helpers.assert_contains(world.lines[1].text, "/u/Bepo.keylayout")
				world.told()
				IS.disable_keylayout_source_async("Bepo", label, nil)
				world.tasks[2].exit(0, "OK")
				helpers.assert_contains(world.lines[1].text, "Bepo")
			end)
		end
		World.run(nil, function(IS, world)
			OPERATIONS.disable.call(IS, nil)
			world.tasks[1].exit(1, "")
			helpers.assert_contains(world.lines[1].text, "Bépo")
			helpers.assert_contains(world.lines[1].text, " disabled ")
			world.told()
			OPERATIONS.enable.call(IS, nil)
			world.tasks[2].exit(0, "OK")
			helpers.assert_contains(world.lines[1].text, "Bépo")
		end)
	end)

	helpers.it("ends the child's own work a second before the deadline that kills it", function()
		for seconds, nested in pairs({ [10] = 9, [1.5] = 1 }) do
			for _, name in ipairs({ "enable", "state" }) do
				World.run({ seconds = { input_source_operation_timeout_ms = seconds } }, function(IS, world)
					OPERATIONS[name].call(IS, nil)
					helpers.assert_eq(tonumber(world.tasks[1].args[#world.tasks[1].args]), nested)
					helpers.assert_eq(world.timers[1].delay, seconds)
					world.tasks[1].exit(1, "")
				end)
			end
		end
	end)
end

local function register_list_effects()
	helpers.it("forgets the list it knew only after a change that succeeded", function()
		for _, name in ipairs({ "enable", "disable", "upgrade" }) do
			for code, kept in pairs({ [0] = "", [1] = "Old" }) do
				World.run({ layouts = {} }, function(IS, world)
					IS.set_active_layouts_cache({ { id = "Old", name = "Old" } })
					OPERATIONS[name].call(IS, nil)
					world.tasks[1].exit(code, OPERATIONS[name].success)
					local records = IS.list_active_keyboard_layouts()
					helpers.assert_eq(records[1] and records[1].id or "", kept, name)
					world.tasks[2].exit(1, "")
				end)
			end
		end
	end)

	helpers.it("hands every stable replacement over, and requires each one enabled", function()
		for output, ok in pairs({ ["0/2"] = true, ["2 / 2"] = true, ["2/1"] = false, ["2/2x"] = false, ["x2/2"] = false }) do
			World.run(nil, function(IS, world)
				local done, answers = World.answers()
				IS.upgrade_active_list_async({ LEGACY, "com.apple.keylayout.ergopti" }, done)
				helpers.assert_eq(world.replacements, {
					{ old_id = LEGACY, new_id = "com.apple.keyboardlayout.ergopti.plus" },
					{ old_id = "com.apple.keylayout.ergopti", new_id = "com.apple.keyboardlayout.ergopti" },
				})
				world.tasks[1].exit(0, output)
				helpers.assert_eq(answers[1][1], ok, output)
			end)
		end
	end)
end

local function register_selection()
	--- Selects a layout; accepts lists the names hs.keycodes switches to.
	local function select(accepts, localised, raw, body, options)
		local world_options, tried = options or {}, {}
		world_options.set_layout = function(name)
			tried[#tried + 1] = tostring(name)
			if accepts == "raise" then error(true, 0) end
			return name == accepts
		end
		World.run(world_options, function(IS, world)
			local done, answers = World.answers()
			local accepted = IS.set_input_source_async(localised, raw, done)
			body(accepted, answers, world, tried)
			if world.tasks[1] then world.tasks[1].exit(1, "") end
		end)
	end

	helpers.it("switches in this process by the shown name, then by the raw one", function()
		for index, name in ipairs({ "Bépo", "Bepo" }) do
			select(name, "Bépo", "Bepo", function(accepted, answers, world, tried)
				helpers.assert_eq(accepted, true)
				helpers.assert_eq(answers, { { true } })
				helpers.assert_eq(#tried, index)
				helpers.assert_eq(#world.tasks, 0)
				helpers.assert_eq(world.label, ({ "set_input_source.localised", "set_input_source.kl_name" })[index])
				helpers.assert_eq(world.told(), ({ "info", "debug,info" })[index])
			end)
		end
	end)

	helpers.it("tries each usable name once before the launcher", function()
		for _, case in ipairs({
			{ "Bépo", "Bepo", { "Bépo", "Bepo" }, { "name", "Bépo", "Bepo" } },
			{ "Bepo", "Bepo", { "Bepo" }, { "name", "Bepo", "Bepo" } },
			{ "", "Bepo", { "Bepo" }, { "id", "Bepo" } },
			{ nil, "Bepo", { "Bepo" }, { "id", "Bepo" } },
			{ "Bépo", nil, { "Bépo" }, { "name", "Bépo", "Bépo" } },
			{ "Bépo", "", { "Bépo" }, { "name", "Bépo", "" } },
			{ nil, nil, {}, { "id", "" } },
		}) do
			for _, accepts in ipairs({ "none", "raise" }) do
				select(accepts, case[1], case[2], function(accepted, _, world, tried)
					helpers.assert_eq(accepted, true)
					helpers.assert_eq(tried, case[3])
					helpers.assert_eq(world.tasks[1].args, case[4])
				end)
			end
		end
	end)

	helpers.it("asks the launcher for the identifier an installed bundle declares", function()
		select("none", PLUS, "Ergopti_v3_plus", function(_, _, world)
			helpers.assert_eq(world.tasks[1].args, { "id", "com.apple.keyboardlayout.ergopti.plus" })
		end, { bundle = { name = "Ergopti_v3.bundle" },
			variants = { { name = "Ergopti_v3_plus", tis_id = "com.apple.keyboardlayout.ergopti.plus" } } })
	end)

	helpers.it("goes straight to the launcher where this process cannot switch", function()
		World.run({ set_layout = nil }, function(IS, world)
			for index, keycodes in ipairs({ _G.hs.keycodes, false }) do
				_G.hs.keycodes = keycodes
				local done, answers = World.answers()
				helpers.assert_eq(IS.set_input_source_async("Bépo", "Bepo", done), true)
				helpers.assert_eq(world.told(), "", "nothing was tried here")
				helpers.assert_eq(#world.tasks, index)
				world.tasks[index].exit(0, "0\n")
				helpers.assert_eq(answers, { { true, "0" } })
				world.told()
			end
		end)
	end)
end

helpers.describe("input-source changes: enabled list", register_edit)
helpers.describe("input-source changes: effects on the known list", register_list_effects)
helpers.describe("input-source changes: selection", register_selection)

helpers.describe("input-source changes: the live list", function()
	helpers.it("reports a live list that cannot be read, once", function()
		local PROBE = "layouts.adapters.keyboard_source_probe"
		helpers.with_stub_scope({ PROBE }, function()
			World.run(nil, function(IS, world)
				package.loaded[PROBE] = { enabled_layouts = function() return nil, "no list" end }
				IS.is_live_enabled("French")
				helpers.assert_eq(world.told(), "error")
				IS.is_live_enabled("French", { names = {} })
				helpers.assert_eq(world.told(), "")
			end)
		end)
	end)
end)
