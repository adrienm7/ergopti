--- tests/unit/metrics/engine/storage/test_keystats_request_order.lua

--- ==============================================================================
--- MODULE: Keystats Request Order (Linux)
--- DESCRIPTION:
--- When an Export or a Purge meets a stop, another request or a write still
--- under way, the page that asked gets one answer, and the right one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")

local APP = "editor"
local LEDGER = "metrics.engine.journal.device_ledger"

--- Runs a body with members of a module replaced.
local function with(module, replacements, body)
	local owner, previous = require(module), {}
	for name, replacement in pairs(replacements) do previous[name], owner[name] = owner[name], replacement end
	local ok, failure = pcall(body)
	for name in pairs(replacements) do owner[name] = previous[name] end
	if not ok then error(failure, 0) end
end

--- Asks for an operation; returns whether it was taken and the answers received.
local function request(w, kind)
	local answers = {}
	local accepted = w.kl.request_metrics_maintenance(kind, function(success, path, recorded)
		answers[#answers + 1] = { success = success, path = path, recorded = recorded }
	end)
	return accepted, answers
end

--- Runs a body with a purge whose erasure of the older files is in the case's hands.
local function erasing(w, body)
	local erasure = { steps = 0 }
	with(LEDGER, {
		erase = function(complete) erasure.complete = complete end,
		erase_step = function() erasure.steps = erasure.steps + 1 end,
	}, function()
		local accepted, answers = request(w, "purge")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(type(erasure.complete), "function", "the committed purge erases the older files")
		body(erasure, answers)
	end)
end

helpers.describe("keystats answers a purge once its older files are erased", function()
	World.it("moving the erasure forward at each look", function(w)
		erasing(w, function(erasure, answers)
			local steps = erasure.steps
			w.kl.pump_flush()
			w.kl.pump_flush()
			helpers.assert_eq(erasure.steps, steps + 2)
			helpers.assert_eq(#answers, 0, "no answer while files remain")
			erasure.complete(true)
			erasure.complete(true)
			helpers.assert_eq(answers, { { success = true, recorded = false } })
			w.kl.pump_flush()
			helpers.assert_eq(erasure.steps, steps + 2, "nothing is left to erase")
		end)
	end)

	World.it("saying that a file remains when the erasure fails", function(w)
		erasing(w, function(erasure, answers)
			erasure.complete(false)
			helpers.assert_eq(answers, { { success = false, recorded = true } })
		end)
	end)

	World.it("saying that the purge is recorded when the erasure raises", function(w)
		with(LEDGER, { erase = function() error("the folder vanished") end }, function()
			local accepted, answers = request(w, "purge")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(answers, { { success = false, recorded = true } }, "the statistics are gone from the store")
		end)
	end)

	World.it("saying that the purge is recorded when a stop interrupts it", function(w)
		erasing(w, function(_, answers)
			w.kl.stop()
			helpers.assert_eq(answers, { { success = false, recorded = true } })
		end)
	end)

	World.it("leaving a write under way alone", function(w)
		erasing(w, function(erasure)
			local steps = erasure.steps
			w.mode = "hold"
			w.type(APP, "a")
			w.kl.flush()
			w.kl.pump_flush()
			helpers.assert_eq(erasure.steps, steps)
		end)
	end)
end)

helpers.describe("keystats answers each request in its turn", function()
	local function with_downloads(body)
		local getenv = os.getenv
		os.getenv = function(name)
			if name == "XDG_DOWNLOAD_DIR" then return Home.path() end
			return getenv(name)
		end
		local ok, failure = pcall(body)
		os.getenv = getenv
		if not ok then error(failure, 0) end
	end

	World.it("keeping a request made in an answer for the next look", function(w)
		with_downloads(function()
			local second
			w.kl.request_metrics_maintenance("export", function()
				local accepted, answers = request(w, "export")
				helpers.assert_eq(accepted, true)
				helpers.assert_eq(#answers, 0, "not answered inside another answer")
				second = answers
			end)
			helpers.assert_eq(#second, 0)
			w.kl.pump_flush()
			helpers.assert_eq(#second, 1)
			helpers.assert_eq(second[1].success, true)
		end)
	end)

	World.it("refusing a second one while the first waits", function(w)
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(request(w, "export"), true)
		local accepted, answers = request(w, "purge")
		helpers.assert_eq({ accepted, #answers }, { false, 0 })
	end)

	World.it("answering no to an export that a stop overtakes", function(w)
		w.mode = "raise"
		w.type(APP, "a")
		w.kl.flush()
		local _, answers = request(w, "export")
		w.kl.pump_flush()
		helpers.assert_eq(#answers, 0, "a write of unknown fate holds the export back")
		helpers.assert_eq(w.kl.stop(), false, "nor may the daemon leave it")
		helpers.assert_eq(answers, { { success = false, recorded = false } })
		helpers.assert_eq(#w.statements, 0)
		helpers.assert_eq(request(w, "export"), false, "a stopping collector takes no request")
	end)

	World.it("answering no when the store closed before its turn", function(w)
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		local _, answers = request(w, "export")
		require("metrics.engine.journal.sqlite_writer").is_available = function() return false end
		w.operations[1].mode = "commit"
		w.kl.pump_flush()
		helpers.assert_eq(answers, { { success = false, recorded = false } })
	end)
end)

helpers.describe("keystats stops with a true account of its last write", function()
	World.it("not calling saved what the closed store never took", function(w)
		w.type(APP, "a")
		helpers.assert_eq(w.kl.flush(), true)
		helpers.assert_eq(w.kl.get_flush_status().committed, true)
		require("metrics.engine.journal.sqlite_writer").is_available = function() return false end
		w.type(APP, "b")
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
	end)

	World.it("not calling saved what an unavailable writer never took", function(w)
		w.type(APP, "a")
		w.kl.flush()
		w.transport = false
		w.type(APP, "b")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
	end)

	World.it("waiting for the files a write left open", function(w)
		w.type(APP, "a")
		w.private_debt = true
		helpers.assert_eq(w.kl.stop(), false)
		w.private_debt = false
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.texts(), { "a" }, "the last write is made once")
	end)

	World.it("giving up a write that failed, without trying it again", function(w)
		w.mode = "fail"
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.operations[1].canceled, true)
		helpers.assert_eq(w.operations[1].retries, 0)
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
	end)

	World.it("waiting for a write still running", function(w)
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.stop(), false)
		helpers.assert_eq(w.operations[1].canceled, false)
		w.mode, w.operations[1].mode = "commit", "commit"
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.texts(), { "a" })
	end)
end)

helpers.describe("keystats shows what it holds while its store is closed", function()
	World.it("even beside a category file it cannot read", function(w)
		w.type(APP, "ab")
		with("metrics.engine.apps.category_file", { load = function() return nil, "damaged" end }, function()
			local payload, reason = w.kl.get_dashboard_payload({ include_prefetch = false })
			helpers.assert_eq({ payload, reason }, { nil, "app category file unavailable" })
			require("metrics.engine.journal.sqlite_writer").is_available = function() return false end
			payload = assert(w.kl.get_dashboard_payload({ include_prefetch = false }))
			helpers.assert_eq(payload.metrics_manifest["2026-03-10"][APP].chars, 2)
			helpers.assert_eq(payload.metrics_manifest_incomplete, true)
			helpers.assert_eq(payload.user_categories, {})
		end)
	end)
end)
