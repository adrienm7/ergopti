--- tests/unit/keyboard/test_pair_editor_rollback.lua

--- ==============================================================================
--- MODULE: Pair Editor Rollback And Last Proofs
--- DESCRIPTION:
--- What the pair editor undoes, in which order and with which leases, and the
--- proofs it asks for before it calls an edit committed: the same file, the same
--- content and the same parameters as the ones it wrote.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.pair_scope_world")

local edit, copy_chords, COPIED = World.edit, World.copy_chords, World.COPIED

helpers.describe("pair editor rollback", function()
	helpers.it("does not ask again for a lease it still holds", function()
		local world = World.new()
		local editor = world.editor()
		World.break_answer(world.gestures, "acquire_parameter_configuration", { answer = false }, 2)
		World.break_answer(world.gestures, "apply_parameter_configuration", { answer = false }, 1, 1)
		helpers.assert_eq(edit(editor), false)
		helpers.assert_eq(editor.pending(), false, "the rollback needed nothing more")
		World.assert_untouched(world, "a lease still held")
	end)
	helpers.it("fences the pairs again when the parameters are not given back", function()
		local world = World.new({ source = COPIED })
		local editor = world.editor()
		local repair = World.break_answer(world.gestures, "release_parameter_configuration", { answer = false })
		helpers.assert_eq(copy_chords(editor), false)
		helpers.assert_true(world.pair_lease == editor, "no pair fires while its parameters are held")
		repair()
		helpers.assert_eq(editor.retry_restore(), true)
		World.assert_free(world, "parameters given back late")
	end)
	helpers.it("keeps a lease it could not give back as a debt", function()
		local world = World.new()
		local editor = world.editor()
		World.break_answer(world.combinations, "acquire_delivery_fence", { answer = false })
		local repair = World.break_answer(world.combinations, "release_configuration", { answer = false })
		helpers.assert_eq(edit(editor), false)
		for _ = 1, 2 do
			helpers.assert_eq(editor.retry_restore(), false)
			helpers.assert_eq(editor.pending(), true, "the pair lease is still held")
		end
		repair()
		helpers.assert_eq(editor.retry_restore(), true)
		World.assert_free(world, "a lease given back late")
	end)
	helpers.it("asks only for what is owed when it settles a debt", function()
		local idle = World.new()
		World.break_answer(idle.combinations, "owns_configuration", { raises = true })
		helpers.assert_eq(idle.editor().retry_restore(), true, "nothing is owed, nobody is asked")

		local world = World.new({ source = COPIED })
		local editor = world.editor()
		local repair = World.break_answer(world.combinations, "release_configuration", { answer = false })
		helpers.assert_eq(copy_chords(editor), false)
		repair()
		World.break_answer(world.gestures, "stop_programs", { answer = false })
		helpers.assert_eq(editor.retry_restore(), true, "the programs were already stopped")

		world = World.new()
		editor = world.editor()
		repair = World.break_answer(world.combinations, "apply_configuration", { answer = false })
		helpers.assert_eq(edit(editor), false)
		repair()
		World.break_answer(world.combinations, "owns_configuration", { raises = true })
		helpers.assert_eq(editor.retry_restore(), true, "the leases were already proven")
		World.assert_untouched(world, "a rollback resumed")
	end)
	helpers.it("announces an undo that could not start", function()
		local world = World.new()
		local editor = world.editor()
		helpers.assert_eq(edit(editor), true)
		local repair = World.break_answer(world.combinations, "acquire_configuration", { answer = false })
		helpers.assert_eq(editor.revert(), false)
		helpers.assert_eq(editor.pending(), true)
		repair()
		helpers.assert_eq(editor.retry_restore(), true)
		World.assert_untouched(world, "an undo resumed")
	end)
end)




helpers.describe("pair editor whose proofs disagree with the file", function()
	--- Edits while one owner answers with a receipt that differs in one field.
	local function edit_with(name, changes, options)
		local world = World.new()
		local original = world.combinations[name]
		world.combinations[name] = function(...)
			local receipt = original(...)
			for key, value in pairs(changes) do receipt[key] = value end
			return receipt
		end
		local editor = world.editor(options)
		return world, editor, edit(editor)
	end
	helpers.it("does not commit on a receipt of another file, state or content", function()
		for label, changes in pairs({ path = { path = "/controlled/other.toml" }, state = { status = "absent" },
			content = { content = "" }, proof = { guard = function() return false end }, vague = { guard = function() return "yes" end } }) do
			local world, editor, committed = edit_with("capture_edit_source", changes)
			helpers.assert_eq(committed, false, label)
			helpers.assert_eq(world.bytes[World.PATH], World.SOURCE, label)
			helpers.assert_eq(editor.pending(), true, label .. ": the rollback has no better proof yet")
		end
	end)
	helpers.it("writes nothing when the pairs in force come from another file or content", function()
		for label, changes in pairs({ state = { status = "absent" }, content = { content = World.SOURCE .. "# other\n" } }) do
			local world = World.new({ source = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n' })
			local original = world.combinations.configuration_source
			world.combinations.configuration_source_matches = function() return true end
			world.gestures.parameter_configuration_matches = function() return true end
			world.combinations.configuration_source = function(token)
				local frame = original(token)
				for key, value in pairs(changes) do frame[key] = value end
				return frame
			end
			local editor = world.editor()
			helpers.assert_eq(editor.edit({ World.row("tap", "open_url") }), false, label)
			helpers.assert_eq({ world.publications, world.bytes[World.BACKUP] }, { 0, nil }, label)
			World.assert_untouched(world, label)
		end
		local world = World.new()
		world.bytes["/controlled/copy.toml"] = World.SOURCE
		local editor = world.editor({ path = "/controlled/copy.toml" })
		helpers.assert_eq(edit(editor), false, "the pairs run another file")
		helpers.assert_eq(world.bytes[World.BACKUP], nil, "the other file is not even backed up")
		World.assert_free(world, "another file")
	end)
end)




helpers.describe("pair editor whose parameters change meanwhile", function()
	helpers.it("stops at the first parameter that is no longer the one written", function()
		--- Edits while a callback changes a parameter in force.
		local function edit_during(owner, name)
			local world = World.new()
			local original, changed = world[owner][name], false
			world[owner][name] = function(...)
				local answer = original(...)
				if not changed then
					changed = true
					world.parameters[World.PARAMETER] = "https://meanwhile.example"
				end
				return answer
			end
			local _, released = World.break_answer(world.gestures, "release_parameter_configuration", { answer = false }, math.huge)
			local committed = edit(world.editor())
			World.assert_untouched(world, name)
			return committed, released()
		end
		local committed, released = edit_during("combinations", "release_configuration")
		helpers.assert_eq({ committed, released }, { false, 1 }, "the parameters stay held until the rollback")
		committed, released = edit_during("gestures", "release_parameter_configuration")
		helpers.assert_eq({ committed, released }, { false, 2 }, "the last proof refuses them")
	end)
	helpers.it("installs no pair without the parameters in force", function()
		for call = 3, 4 do
			for _, answer in ipairs({ false, "yes" }) do
				local world = World.new()
				World.break_answer(world.gestures, "parameter_configuration_snapshot", { answer = answer }, call, call)
				local _, installed = World.break_answer(world.combinations, "apply_configuration", { answer = false }, math.huge)
				helpers.assert_eq(world.editor().edit({ World.row("tap", "copy") }), false)
				helpers.assert_eq(installed(), call - 3, "only the rollback installs the old pairs again")
				World.assert_untouched(world, "parameters without a snapshot")
				World.assert_free(world, "parameters without a snapshot")
			end
		end
	end)
	helpers.it("owes nothing for a copy refused before it gave anything back", function()
		local world = World.new({ source = COPIED })
		world.parameters[World.PARAMETER] = "https://meanwhile.example"
		local editor = world.editor()
		helpers.assert_eq(copy_chords(editor), false)
		helpers.assert_eq(editor.pending(), false)
	end)
	helpers.it("writes no file whose other pairs this keyboard cannot run", function()
		local world = World.new({ source = World.SOURCE:gsub("future_then_tab", "tab_then_caps_lock") })
		helpers.assert_eq(edit(world.editor()), false)
		World.assert_untouched(world, "a file with an unknown action")
	end)
end)
