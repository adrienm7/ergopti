--- tests/unit/keyboard/test_pair_editor_failing_owners.lua

--- ==============================================================================
--- MODULE: Pair Editor Under Failing Owners
--- DESCRIPTION:
--- An edit of the key pairs asks the pair owner and the parameter owner for
--- some thirty answers. Whichever of them fails, the user keeps the file and the
--- keyboard they had, and a debt is announced until it is really settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.pair_scope_world")

local ACQUISITION = "Combination configuration acquisition refused."
local PUBLICATION = "Combination configuration publication refused."

-- What is still owed after the refusal, while the owner keeps failing:
-- nothing; leases a retry gives back at once; leases kept until the owner answers.
local NONE, SETTLED, RETAINED = "none", "settled", "retained"

local EARLY = { { raises = true }, { answer = false }, { answer = "yes" } }
local LATE = { { raises = true, late = true }, { answer = false, late = true } }

local edit, copy_chords, COPIED = World.edit, World.copy_chords, World.COPIED

local function label_of(name, call, fault)
	return string.format("%s call %d %s%s", name, call, fault.late and "after its effect " or "",
		fault.raises and "raises" or "answers " .. tostring(fault.answer))
end

--- Runs one command whose owner fails from a given call on, then recovers.
local function check_refusal(case, source, run, call, fault, debt)
	local label = label_of(case.name, call, fault)
	local world = World.new({ source = source })
	local editor = world.editor()
	local repair = World.break_answer(world[case.owner], case.name, fault, call)
	local committed, detail = run(editor)
	helpers.assert_eq(committed, false, label .. ": the command is refused")
	helpers.assert_eq(detail, case.detail, label .. ": the refusal says at which step")
	helpers.assert_eq(world.bytes[World.PATH], world.source, label .. ": the file is as it was")
	helpers.assert_eq(editor.pending(), debt ~= NONE, label .. ": the debt is announced")
	if debt == RETAINED then
		helpers.assert_eq(editor.retry_restore(), false, label .. ": nothing is settled while the owner fails")
		helpers.assert_true(editor.pending(), label .. ": the debt stays")
		helpers.assert_eq(editor.release(), false, label .. ": an editor in debt is not dropped")
		helpers.assert_eq(editor.revert(), false, label .. ": an editor in debt undoes nothing else")
		helpers.assert_true(world.pair_lease == editor or world.fence == editor, label .. ": the pairs stay fenced")
	end
	if debt ~= SETTLED then repair() end
	if debt ~= NONE then
		helpers.assert_eq(editor.retry_restore(), true, label .. ": the debt is settled")
	end
	repair()
	helpers.assert_eq(editor.pending(), false, label .. ": nothing is owed any more")
	World.assert_untouched(world, label)
	World.assert_free(world, label)
	helpers.assert_eq(editor.release(), true, label .. ": the editor can be dropped")
	helpers.assert_eq(edit(world.editor({ backup_path = "/controlled/next.bak" })), true, label .. ": the next edit works")
end

local function check_cases(cases, source, run)
	for _, case in ipairs(cases) do
		for call, debt in ipairs(case.debts) do
			for _, fault in ipairs(EARLY) do check_refusal(case, source, run, call, fault, debt) end
			for _, fault in ipairs(case.late and LATE or {}) do check_refusal(case, source, run, call, fault, case.late) end
		end
	end
end

local function pair_owner(name, detail, debts, late)
	return { owner = "combinations", name = name, detail = detail, debts = debts, late = late }
end

local function parameter_owner(name, detail, debts, late)
	return { owner = "gestures", name = name, detail = detail, debts = debts, late = late }
end

local TAKING = {
	pair_owner("acquire_configuration", ACQUISITION, { NONE }, SETTLED),
	pair_owner("acquire_delivery_fence", ACQUISITION, { SETTLED }, SETTLED),
	parameter_owner("acquire_parameter_configuration", ACQUISITION, { SETTLED }, SETTLED),
	parameter_owner("stop_programs", ACQUISITION, { RETAINED }, RETAINED),
}

local EDITING = {
	pair_owner("configuration_snapshot", PUBLICATION, { NONE }),
	pair_owner("configuration_source", PUBLICATION, { NONE }),
	pair_owner("configuration_candidate", PUBLICATION, { NONE }),
	pair_owner("configuration_source_matches", PUBLICATION, { NONE, NONE, NONE, RETAINED }),
	pair_owner("apply_configuration", PUBLICATION, { RETAINED }, RETAINED),
	pair_owner("capture_edit_source", PUBLICATION, { RETAINED, RETAINED }),
	pair_owner("release_configuration", PUBLICATION, { RETAINED }),
	pair_owner("release_delivery_fence", PUBLICATION, { RETAINED }),
	parameter_owner("parameter_configuration_matches", PUBLICATION, { NONE, RETAINED, RETAINED, RETAINED }),
	parameter_owner("apply_parameter_configuration", PUBLICATION, { RETAINED }, RETAINED),
	parameter_owner("release_parameter_configuration", PUBLICATION, { RETAINED }),
	parameter_owner("capture_parameter_source_guard", PUBLICATION, { RETAINED }),
}

local COPYING_NOTHING = {
	pair_owner("configuration_source", PUBLICATION, { NONE }),
	pair_owner("chord_settings", PUBLICATION, { NONE }),
	pair_owner("configuration_source_matches", PUBLICATION, { NONE, NONE, SETTLED }),
	pair_owner("capture_edit_source", PUBLICATION, { SETTLED, SETTLED }),
	pair_owner("release_configuration", PUBLICATION, { RETAINED }),
	pair_owner("release_delivery_fence", PUBLICATION, { RETAINED }),
	parameter_owner("parameter_configuration_matches", PUBLICATION, { NONE, SETTLED, SETTLED, SETTLED }),
	parameter_owner("release_parameter_configuration", PUBLICATION, { RETAINED }),
	parameter_owner("capture_parameter_source_guard", PUBLICATION, { SETTLED }),
}

helpers.describe("pair editor whose owners fail", function()
	helpers.it("refuses the edit and gives every lease back when a lease cannot be taken", function()
		check_cases(TAKING, World.SOURCE, edit)
	end)
	helpers.it("undoes the edit whichever answer fails while it publishes", function()
		check_cases(EDITING, World.SOURCE, edit)
	end)
	helpers.it("refuses a copy with nothing to write whose leases or proofs fail", function()
		check_cases(TAKING, COPIED, copy_chords)
		check_cases(COPYING_NOTHING, COPIED, copy_chords)
	end)
	helpers.it("owes nothing after a single failure while publishing", function()
		for _, case in ipairs(EDITING) do
			for call in ipairs(case.debts) do
				for _, fault in ipairs(EARLY) do
					local label = "once: " .. label_of(case.name, call, fault)
					local world = World.new()
					local editor = world.editor()
					World.break_answer(world[case.owner], case.name, fault, call, call)
					helpers.assert_eq(edit(editor), false, label .. ": the edit is refused")
					helpers.assert_eq(editor.pending(), false, label .. ": the rollback succeeded")
					World.assert_untouched(world, label)
					World.assert_free(world, label)
				end
			end
		end
	end)
end)




helpers.describe("pair editor whose lease identity is unknown", function()
	-- An owner that cannot say who holds a lease may well have granted it.
	local UNKNOWN = { { raises = true }, { answer = "yes" } }
	for _, case in ipairs({ { "combinations", "owns_configuration" }, { "gestures", "parameter_configuration_snapshot" } }) do
		helpers.it("keeps the debt until " .. case[2] .. " answers again", function()
			for _, fault in ipairs(UNKNOWN) do
				local world = World.new()
				local editor = world.editor()
				local repair = World.break_answer(world[case[1]], case[2], fault)
				local committed, detail = edit(editor)
				helpers.assert_eq(committed, false)
				helpers.assert_eq(detail, ACQUISITION)
				helpers.assert_eq(editor.pending(), true, "a lease of unknown state is a debt")
				helpers.assert_eq(editor.retry_restore(), false)
				helpers.assert_eq(editor.retry_restore(), false, "each retry asks again")
				repair()
				helpers.assert_eq(editor.retry_restore(), true)
				helpers.assert_eq(editor.pending(), false)
				World.assert_untouched(world, case[2])
				World.assert_free(world, case[2])
			end
		end)
	end
	helpers.it("announces a delivery fence of unknown state", function()
		for _, fault in ipairs(UNKNOWN) do
			local world = World.new()
			local editor = world.editor()
			World.break_answer(world.combinations, "owns_delivery_fence", fault)
			helpers.assert_eq(edit(editor), false)
			helpers.assert_eq(editor.pending(), true)
			World.assert_untouched(world, "owns_delivery_fence")
		end
	end)
	helpers.it("keeps the debt when the pairs cannot say whether they were fenced again", function()
		for _, fault in ipairs(UNKNOWN) do
			local world = World.new()
			local editor = world.editor()
			World.break_answer(world.gestures, "release_parameter_configuration", { answer = false }, 1, 1)
			World.break_answer(world.combinations, "owns_configuration", fault, 2, 2)
			helpers.assert_eq(edit(editor), false)
			World.assert_untouched(world, "an unknown fence")
			helpers.assert_eq(editor.pending(), true, "one unknown answer is asked again before the next edit")
			helpers.assert_eq(editor.retry_restore(), true)
			helpers.assert_eq(editor.pending(), false)
			World.assert_free(world, "an unknown fence")
		end
	end)
	helpers.it("refuses a grant that no owner confirms", function()
		for _, case in ipairs({ { "combinations", "acquire_configuration", false }, { "combinations", "acquire_delivery_fence", true },
			{ "gestures", "acquire_parameter_configuration", true } }) do
			local world = World.new()
			local editor = world.editor()
			local repair = World.break_answer(world[case[1]], case[2], { answer = true })
			helpers.assert_eq(edit(editor), false, case[2] .. " says yes but grants nothing")
			helpers.assert_eq(editor.pending(), case[3], case[2])
			repair()
			helpers.assert_eq(editor.retry_restore(), true, case[2])
			World.assert_untouched(world, case[2])
			World.assert_free(world, case[2])
		end
	end)
end)
