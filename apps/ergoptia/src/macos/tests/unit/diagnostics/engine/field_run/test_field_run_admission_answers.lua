--- tests/unit/diagnostics/engine/field_run/test_field_run_admission_answers.lua

--- ==============================================================================
--- MODULE: Field Run Admission Answers (macOS)
--- DESCRIPTION:
--- What the session answers to who asks for a run: a reload or a quit under way
--- refuses the menu's run as it refuses a request file, and a request that was
--- admitted is answered as started even when its configuration cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

--- Puts one admitted request in the folder, without ringing the watcher.
--- @param world table
local function put_request(world)
	world.put("request.json", { schema = 1, request_id = "r1", steps = { "alpha" }, deadline_seconds = 1000 })
end

helpers.describe("field run admission answers", function()
	helpers.it("refuses the menu's run while a reload or quit is under way (field-run-busy-in-app)", function()
		helpers.with_stub_scope({ "core.lifecycle.engine.shutdown.termination_coordinator" }, function()
			local ending = true
			package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
				terminal_in_progress = function() return ending end }
			local session, world = Fixture.started()
			local run, reason = session:submit_in_app({})
			helpers.assert_nil(run)
			helpers.assert_eq(reason, "busy")
			helpers.assert_eq(world.events, {}, "nothing is written or run")
			ending = false
			helpers.assert_true(session:submit_in_app({}) ~= nil, "the same menu row works once nothing ends")
		end)
	end)

	helpers.it("answers that an admitted request started, whatever its configuration", function()
		for label, unreadable in pairs({ readable = false, unreadable = true }) do
			local session, world = Fixture.started()
			world.snapshot_raises = unreadable
			put_request(world)
			helpers.assert_eq(session:handle(), true, label)
			helpers.assert_eq(session:handle(), false, label .. ": the request was consumed")
		end
	end)
end)
