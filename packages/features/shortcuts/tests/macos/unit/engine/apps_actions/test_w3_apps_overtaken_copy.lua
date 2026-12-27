--- tests/unit/shortcuts/engine/apps_actions/test_w3_apps_overtaken_copy.lua

--- ==============================================================================
--- MODULE: Copy Transactions and Timers Overtaken by Another Event
--- DESCRIPTION:
--- Duplicate or early transaction events, a pause in the middle of a delivery
--- and a second parent's copy: which timer is left running and what is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local function synthetic()
	return package.loaded["platform.input.synthetic_input"]
end

--- Starts a copy whose transaction events the test sends itself.
local function manual_copy(w, parent)
	w.manual = true
	w.apps.copy_or_open_path(parent)
	return w.txs[#w.txs]
end

--- Runs `during` inside the next refused clipboard write.
local function refuse_write_during(during)
	local write = hs.pasteboard.writeAllData
	hs.pasteboard.writeAllData = function(snapshot)
		hs.pasteboard.writeAllData = write
		during()
		return false
	end
end

helpers.describe("transaction events at unusual moments", function()
	helpers.it("arms one timer for a dispatch confirmed as it is registered", function()
		World.run(function(w)
			local register = synthetic().on_dispatched
			synthetic().on_dispatched = function(tx, callback)
				register(tx, callback)
				callback(tx, {}, "dispatched")
			end
			manual_copy(w)
			helpers.assert_eq(#w.timers, 1)
		end)
	end)

	helpers.it("ignores a second end once the selection has been read", function()
		World.run(function(w)
			w.write_modes = { "false" }
			local tx = manual_copy(w)
			tx.dispatch("dispatched")
			tx.complete("complete")
			w.timers[1]:fire()
			local errors = w.all_errors()
			tx.completed[1](tx, "failed")
			helpers.assert_eq(w.all_errors(), errors)
		end)
	end)

	helpers.it("reads and re-arms nothing for a copy that ends during a pause", function()
		World.run(function(w)
			w.apps.open_finder()
			local tx = manual_copy(w)
			w.timers[1]:fire()
			w.shells[1].terminate = function()
				tx.dispatch("dispatched")
				tx.complete("complete")
				w.shells[1].settle()
				return true, "settled"
			end
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.logged("error", "timer refused"), 0)
			helpers.assert_eq(w.reads, 0)
		end)
	end)

	helpers.it("reports a retry timer refused after a pause already restored", function()
		World.run(function(w)
			w.write_modes = { "false" }
			local tx = manual_copy(w)
			tx.dispatch("dispatched")
			tx.complete("complete")
			w.scheduler.after = function()
				w.apps.pause_apps_actions()
				return nil, false
			end
			w.timers[1]:fire()
			helpers.assert_eq(w.logged("error", "restore retry could not be armed"), 1)
		end)
	end)
end)

helpers.describe("a failure reported after its capture ended", function()
	helpers.it("arms no restore retry for the next capture", function()
		World.run(function(w)
			w.selection = "/tmp/missing"
			local tx = manual_copy(w)
			package.loaded["core.fs.adapters.file_system"].exists = function()
				manual_copy(w, "other")
				error("exists exploded")
			end
			tx.dispatch("dispatched")
			tx.complete("complete")
			w.timers[1]:fire()
			helpers.assert_eq(#w.timers, 2, "one capture timer for each copy")
		end)
	end)

	helpers.it("arms no retry when canceling the transaction let another copy start", function()
		World.run(function(w)
			w.queue_timer({ start = "false" })
			local cancel = synthetic().cancel
			synthetic().cancel = function(tx)
				synthetic().cancel = cancel
				local answer = cancel(tx)
				manual_copy(w, "other")
				return answer
			end
			manual_copy(w)
			helpers.assert_eq(w.running_timers(), 1, "only the second copy waits")
		end)
	end)

	helpers.it("arms no retry after a canceled copy whose restore was overtaken", function()
		World.run(function(w)
			w.cancel_async = true
			local tx = manual_copy(w)
			w.apps.pause_apps_actions()
			refuse_write_during(function()
				w.apps.pause_apps_actions()
				manual_copy(w, "other")
			end)
			tx.complete("cancelled")
			helpers.assert_eq(w.running_timers(), 1, "only the second copy waits")
		end)
	end)
end)

helpers.describe("the timer slots while an older timer is still owned", function()
	helpers.it("keeps the newer capture timer when an older one settles", function()
		World.run(function(w)
			w.queue_timer({ stop = "false" })
			manual_copy(w, "first")
			w.apps.pause_apps_actions("first")
			w.txs[1].complete("cancelled")
			local tx = manual_copy(w, "second")
			w.timers[1].stop_mode = "success"
			w.apps.pause_apps_actions("first")
			tx.complete("failed")
			helpers.assert_eq(w.running_timers(), 0)
			helpers.assert_eq(w.apps.has_pending_apps_action("second"), false)
		end)
	end)

	helpers.it("keeps the newer restore retry when a refused older one settles", function()
		World.run(function(w)
			w.write_modes = { "false" }
			local tx = manual_copy(w, "first")
			tx.dispatch("dispatched")
			tx.complete("complete")
			w.queue_timer({ start = "false", stop = "false" })
			w.timers[1]:fire()
			w.selection = "/tmp/missing"
			w.write_modes = { "false", "false" }
			local second = manual_copy(w, "second")
			package.loaded["core.fs.adapters.file_system"].exists = function()
				w.timers[2].stop_mode = "success"
				w.apps.pause_apps_actions("first")
				error("exists exploded")
			end
			second.dispatch("dispatched")
			second.complete("complete")
			w.timers[3]:fire()
			helpers.assert_eq(w.running_timers(), 1, "one retry restores the snapshot")
		end)
	end)
end)

helpers.describe("the app actions' own clipboard lease", function()
	helpers.it("is never taken for another family's", function()
		World.run(function(w)
			require("clipboard.borrowers").register("apps", function() return true end)
			helpers.assert_eq(w.apps.copy_or_open_path(), true)
		end)
	end)
end)
