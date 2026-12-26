--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_cleanup.lua

--- ==============================================================================
--- MODULE: Ollama Manager Pending Download Cleanup Tests
--- DESCRIPTION:
--- Pins the explicit cleanup of a managed download that ended with its daemon
--- operation still pending: the one helper it runs, and what releases the slot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local CLEANUP = "Ollama pending pull cleanup"
local PENDING = 78

local pending = Runs.pending





-- ===================================
-- ===================================
-- ======= 1/ Finished Cleanup =======
-- ===================================
-- ===================================

local function cleans_up_a_pending_download()
	pending(nil, function(w)
		w.returned(w.clean())
		w.slots()
		w.idle()
		w.expect({
			"receipt.prepare_cleanup(<Ollama model pull>)",
			"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
			"cleanup.bind_input(<Ollama pending pull cleanup>)",
			"cleanup.mark_start_attempted()",
			"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
			"=> true",
			"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
			"idle: false",
		})
		w.returned(w.tasks[CLEANUP].done(0))
		w.slots()
		w.idle()
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
			"slots: {}",
			"idle: true",
		})
		w.returned(w.tasks[CLEANUP].done(0))
		w.returned(w.clean())
		w.expect({
			"=> false",
			"=> false",
		})
	end)
end

local function runs_one_cleanup_at_a_time()
	pending(nil, function(w)
		w.clean()
		w.skip()
		w.returned(w.clean())
		w.returned(w.tasks[CLEANUP].done(0))
		w.expect({
			"=> false",
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
		})
	end)
end

local function keeps_the_slot_while_the_daemon_still_works()
	pending({ ["receipt.finish_retired"] = false }, function(w)
		w.clean()
		w.skip()
		w.returned(w.tasks[CLEANUP].done(1))
		w.slots()
		w.idle()
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 1)",
			"=> false",
			"slots: {ollama_pull=<Ollama model pull>}",
			"idle: false",
		})
		w.returned(w.clean())
		w.expect({
			"receipt.prepare_cleanup(<Ollama model pull>)",
			"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
			"cleanup.bind_input(<Ollama pending pull cleanup>)",
			"cleanup.mark_start_attempted()",
			"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
			"=> true",
		})
	end)
end

local function repeats_a_verdict_that_was_not_closed()
	for _, refusal in ipairs({ false, World.RAISE }) do
		pending({ ["receipt.finish_closed"] = refusal }, function(w)
			w.clean()
			w.skip()
			w.returned(w.tasks[CLEANUP].done(0))
			w.returned(w.tasks[CLEANUP].done(1))
			w.slots()
			w.expect({
				"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
				"=> false",
				"=> false",
				"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
			})
			w.modes["receipt.finish_closed"] = nil
			w.returned(w.clean())
			w.slots()
			w.expect({
				"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
				"receipt.retire(<Ollama model pull>, 78)",
				"settle pull owner: true",
				"=> true",
				"slots: {}",
			})
		end)
	end
end

local function waits_for_a_cleanup_that_still_runs()
	pending(nil, function(w)
		w.clean()
		w.skip()
		w.modes[CLEANUP .. ".isRunning"] = World.RAISE
		w.returned(w.tasks[CLEANUP].done(0))
		w.expect({
			"error: Explicit Ollama cleanup running-state probe raised: scripted failure [traceback].",
			"=> false",
		})
		w.modes[CLEANUP .. ".isRunning"] = nil
		w.returned(w.clean())
		w.slots()
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
			"slots: {}",
		})
	end)
end

local function keeps_the_slot_when_the_receipt_is_refused_after_all()
	pending(nil, function(w)
		w.clean()
		w.skip()
		w.modes["receipt.retire"] = false
		w.returned(w.tasks[CLEANUP].done(0))
		w.slots()
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"receipt.retire(<Ollama model pull>, 78)",
			"error: Managed model pull retirement is pending (no reason given); exact task slot retained.",
			"=> false",
			"slots: {ollama_pull=<Ollama model pull>}",
		})
	end)
end

helpers.describe("Ollama manager: pending download cleanup", function()
	helpers.it("releases the slot once the cleanup retired the daemon operation", cleans_up_a_pending_download)
	helpers.it("runs one cleanup at a time", runs_one_cleanup_at_a_time)
	helpers.it("keeps the slot while the daemon still works, and may clean up again", keeps_the_slot_while_the_daemon_still_works)
	helpers.it("repeats a verdict whose receipt could not be closed", repeats_a_verdict_that_was_not_closed)
	helpers.it("waits for a cleanup whose process may still run", waits_for_a_cleanup_that_still_runs)
	helpers.it("keeps the slot when the download's own receipt is refused", keeps_the_slot_when_the_receipt_is_refused_after_all)
end)





-- ==================================
-- ==================================
-- ======= 2/ Refused Cleanup =======
-- ==================================
-- ==================================

--- Asks for a cleanup of a download that ended with one code.
--- @param code number
--- @param modes table|nil Boundary answers.
--- @param expected table Ordered lines.
local function asked(code, modes, expected)
	pending(modes, function(w)
		w.returned(w.clean())
		w.slots()
		w.idle()
		w.expect(expected)
	end, code)
end

local function cleans_up_only_a_pending_end()
	asked(1, nil, {
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked(PENDING, { ["Ollama model pull.isRunning"] = World.RAISE }, {
		"error: Original pending Ollama pull running-state probe raised: scripted failure [traceback].",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function refuses_a_cleanup_while_the_download_runs()
	pending(nil, function(w)
		w.returned(w.clean())
		w.expect({
			"=> false",
		})
	end, false)
end

local function gives_up_a_cleanup_that_is_not_ready()
	asked(PENDING, { ["receipt.cleanup_ready"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked(PENDING, { ["receipt.cleanup_handle"] = World.NIL }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked(PENDING, { ["receipt.cleanup_handle"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked(PENDING, { ["receipt.cleanup_handle"] = {}, ["receipt.cleanup_ready"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

--- Asks twice for a cleanup whose first preparation could not be rolled back.
local function rolled_back_later(modes, expected)
	pending(modes, function(w)
		w.returned(w.clean())
		w.slots()
		w.returned(w.clean())
		w.modes["cleanup.rollback"] = nil
		w.returned(w.clean())
		w.slots()
		w.modes["receipt.cleanup_ready"], w.modes[CLEANUP .. ".create"], w.modes["cleanup.bind_input"] = nil, nil, nil
		w.returned(w.clean())
		w.expect(expected)
	end)
end

local function rolls_back_an_unready_preparation_later()
	rolled_back_later({ ["receipt.cleanup_ready"] = false, ["cleanup.rollback"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"cleanup.rollback()",
		"=> false",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
	})
	rolled_back_later({ ["receipt.cleanup_ready"] = false, ["cleanup.rollback"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"cleanup.rollback()",
		"=> false",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
	})
end

--- Cleans up after a first attempt that was given up cleanly.
--- @param modes table Boundary answers of the first attempt.
--- @param expected table Ordered lines.
local function tried_again(modes, expected)
	pending(modes, function(w)
		w.clean()
		for key in pairs(modes) do w.modes[key] = nil end
		w.skip()
		w.returned(w.clean())
		w.tasks[CLEANUP].done(0)
		w.idle()
		w.expect(expected)
	end)
end

local function prepares_anew_after_a_clean_refusal()
	tried_again({ ["receipt.cleanup_ready"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
		"receipt.retire(<Ollama model pull>, 78)",
		"settle pull owner: true",
		"idle: true",
	})
	tried_again({ ["receipt.cleanup_handle"] = {}, ["receipt.cleanup_ready"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
		"receipt.retire(<Ollama model pull>, 78)",
		"settle pull owner: true",
		"idle: true",
	})
	tried_again({ [CLEANUP .. ".create"] = World.NIL }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
		"receipt.retire(<Ollama model pull>, 78)",
		"settle pull owner: true",
		"idle: true",
	})
	tried_again({ ["cleanup.bind_input"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
		"receipt.retire(<Ollama model pull>, 78)",
		"settle pull owner: true",
		"idle: true",
	})
end

local function rolls_back_an_unbuilt_cleanup()
	asked(PENDING, { [CLEANUP .. ".create"] = World.NIL }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked(PENDING, { [CLEANUP .. ".create"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	rolled_back_later({ [CLEANUP .. ".create"] = World.NIL, ["cleanup.rollback"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"cleanup.rollback()",
		"=> false",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
	})
	rolled_back_later({ [CLEANUP .. ".create"] = World.NIL, ["cleanup.rollback"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"cleanup.rollback()",
		"=> false",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> true",
	})
end

helpers.describe("Ollama manager: refused download cleanup", function()
	helpers.it("cleans up only a download that ended pending", cleans_up_only_a_pending_end)
	helpers.it("refuses a cleanup while the download runs", refuses_a_cleanup_while_the_download_runs)
	helpers.it("gives up a cleanup whose preparation is not ready", gives_up_a_cleanup_that_is_not_ready)
	helpers.it("rolls back an unready preparation on a later request", rolls_back_an_unready_preparation_later)
	helpers.it("prepares a new helper after one that was given up cleanly", prepares_anew_after_a_clean_refusal)
	helpers.it("rolls back a cleanup whose task could not be built", rolls_back_an_unbuilt_cleanup)
end)
