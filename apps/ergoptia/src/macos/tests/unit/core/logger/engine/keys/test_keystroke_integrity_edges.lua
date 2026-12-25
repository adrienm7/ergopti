--- tests/unit/core/logger/engine/keys/test_keystroke_integrity_edges.lua

--- ==============================================================================
--- MODULE: keystroke_integrity Bounds and Re-arming Tests
--- DESCRIPTION:
--- test_keystroke_integrity.lua proves the report exists. This file pins its
--- windows at their exact bound, its complete text, and that a second burst after
--- a flush, a reset or a refused deferral is reported again: a report that arms
--- once per process would go quiet after the first swallowed key.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"core.logger.engine.keystroke_integrity", "core.logger.engine.logger",
	"core.timing.engine.deferred_work", "core.events.timer_scheduler",
}

--- Loads the real module over an injected clock, deferral queue and logger.
--- @param callback function Receives the module and the fixture.
local function with_integrity(callback)
	helpers.with_fresh_modules(OWNERS, function()
		local f = { now_ms = 100000, warnings = {}, deferred = {}, accepts = true }
		package.loaded["core.logger.engine.logger"] = {
			warn = function(tag, fmt, ...)
				f.warnings[#f.warnings + 1] = tag .. ": " .. string.format(fmt, ...)
			end,
		}
		package.loaded["core.timing.engine.deferred_work"] = {
			after = function(delay, fn, label)
				f.deferred[#f.deferred + 1] = { delay = delay, fn = fn, label = label }
				return f.accepts
			end,
		}
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return f.now_ms * 1000000 end }
		callback(require("core.logger.engine.keystroke_integrity"), f)
	end)
end

local function swallowed(count, cause, decisions)
	return "keystroke_integrity: " .. count .. " typed key(s) swallowed: Ergopti consumed them and " .. cause
		.. " (key decisions of the last 10 s: " .. decisions .. ")."
end

local function crossed(count, cause)
	return "keystroke_integrity: " .. count .. " key-down(s) of the last 2000 ms were typed across " .. cause
		.. ": a key held or in flight then can be lost upstream of every Ergopti event tap."
end

helpers.describe("keystroke_integrity ring", function()
	helpers.it("starts empty", function()
		with_integrity(function(integrity)
			helpers.assert_eq(integrity.summary(), "none")
			helpers.assert_eq(integrity.recent_count(1000), 0)
			helpers.assert_eq(integrity.drop_count(), 0)
		end)
	end)

	helpers.it("accepts exactly the six decisions and summarizes them by name", function()
		with_integrity(function(integrity)
			for _, decision in ipairs({ "stale_claim", "replay_posted", "passed", "error", "consumed", "replay_queued",
				"passed" }) do
				helpers.assert_eq(integrity.note(decision), true, decision)
			end
			helpers.assert_eq(integrity.note("e"), false)
			helpers.assert_eq(integrity.note(nil), false)
			helpers.assert_eq(integrity.summary(),
				"consumed=1, error=1, passed=2, replay_posted=1, replay_queued=1, stale_claim=1")
			helpers.assert_eq(integrity.recent_count(0), 7)
		end)
	end)

	helpers.it("counts a decision made exactly one window ago and not one millisecond older", function()
		with_integrity(function(integrity, f)
			helpers.assert_eq(integrity.SUMMARY_WINDOW_MS, 10000)
			helpers.assert_eq(integrity.EXPOSURE_WINDOW_MS, 2000)
			integrity.record("passed")
			f.now_ms = 110000
			helpers.assert_eq(integrity.summary(), "passed=1")
			helpers.assert_eq(integrity.recent_count(10000), 1)
			helpers.assert_eq(integrity.recent_count(9999), 0)
			f.now_ms = 110001
			helpers.assert_eq(integrity.summary(), "none")
			f.now_ms = 10100000
			helpers.assert_eq(integrity.recent_count(10000000), 1)
			helpers.assert_eq(integrity.recent_count(9999995), 0, "a long window is measured in exact milliseconds")
		end)
	end)

	helpers.it("keeps the 64 newest decisions", function()
		with_integrity(function(integrity)
			for _ = 1, 64 do integrity.record("passed") end
			helpers.assert_eq(integrity.summary(), "passed=64")
			integrity.record("consumed")
			helpers.assert_eq(integrity.summary(), "consumed=1, passed=63")
			helpers.assert_eq(integrity.recent_count(0), 64)
		end)
	end)
end)

helpers.describe("keystroke_integrity reports", function()
	helpers.it("writes one line per cause on the next turn, then reports a later burst again", function()
		with_integrity(function(integrity, f)
			integrity.record("consumed")
			integrity.report_drop("its replay failed")
			integrity.report_drop("its replay failed")
			integrity.report_drop("its claim was stale")
			helpers.assert_eq(#f.deferred, 1)
			helpers.assert_eq({ f.deferred[1].delay, f.deferred[1].label }, { 0, "keystroke integrity report" })
			f.deferred[1].fn()
			table.sort(f.warnings)
			helpers.assert_eq(f.warnings, {
				swallowed(1, "its claim was stale", "consumed=1"), swallowed(2, "its replay failed", "consumed=1"),
			})
			f.warnings = {}
			integrity.report_drop("its replay failed")
			helpers.assert_eq(#f.deferred, 2, "a flushed report must arm again")
			f.deferred[2].fn()
			helpers.assert_eq(f.warnings, { swallowed(1, "its replay failed", "consumed=1") })
			helpers.assert_eq(integrity.drop_count(), 4)
		end)
	end)

	helpers.it("retries the deferral when the first one was refused, and loses no count", function()
		with_integrity(function(integrity, f)
			f.accepts = false
			integrity.report_drop("its replay failed")
			integrity.record("passed")
			helpers.assert_eq(integrity.report_exposure("a fence"), true)
			f.accepts = true
			integrity.report_drop("its replay failed")
			helpers.assert_eq(integrity.report_exposure("a fence"), true)
			helpers.assert_eq(#f.deferred, 4)
			f.deferred[3].fn()
			f.deferred[4].fn()
			helpers.assert_eq(f.warnings, {
				swallowed(2, "its replay failed", "passed=1"), crossed(1, "a fence"),
			})
		end)
	end)

	helpers.it("reports the largest exposure of a cause once, then a later one again", function()
		with_integrity(function(integrity, f)
			for _ = 1, 3 do integrity.record("passed") end
			helpers.assert_eq(integrity.note_exposure("a tap outage"), true)
			f.now_ms = 102000
			integrity.record("passed")
			helpers.assert_eq(integrity.report_exposure("a tap outage"), true)
			f.now_ms = 102001
			helpers.assert_eq(integrity.report_exposure("a tap outage"), true, "one key-down is still recent")
			helpers.assert_eq(#f.deferred, 1)
			helpers.assert_eq({ f.deferred[1].delay, f.deferred[1].label }, { 0, "keystroke exposure report" })
			f.deferred[1].fn()
			helpers.assert_eq(f.warnings, { crossed(4, "a tap outage") })
			f.warnings = {}
			helpers.assert_eq(integrity.report_exposure("a tap outage"), true)
			helpers.assert_eq(#f.deferred, 2)
			f.deferred[2].fn()
			helpers.assert_eq(f.warnings, { crossed(1, "a tap outage") })
			f.now_ms = 104001
			helpers.assert_eq(integrity.note_exposure("a tap outage"), false)
			helpers.assert_eq(#f.deferred, 2)
		end)
	end)
end)

helpers.describe("keystroke_integrity refusals and reset", function()
	helpers.it("refuses a cause that is empty or not text", function()
		with_integrity(function(integrity, f)
			integrity.record("passed")
			for _, name in ipairs({ "report_drop", "report_exposure" }) do
				for _, cause in ipairs({ "", 5, false }) do
					local ok, err = pcall(integrity[name], cause)
					helpers.assert_eq(ok, false, name .. " " .. tostring(cause))
					helpers.assert_contains(err, name .. ": cause must be non-empty")
				end
			end
			helpers.assert_eq(integrity.note_exposure(5), false)
			helpers.assert_eq(integrity.drop_count(), 0)
			helpers.assert_eq(#f.deferred, 0)
		end)
	end)

	helpers.it("forgets decisions, counts, pending causes and armed deferrals on reset", function()
		with_integrity(function(integrity, f)
			integrity.record("consumed")
			integrity.report_drop("an old drop")
			integrity.report_exposure("an old fence")
			integrity.reset()
			helpers.assert_eq(integrity.summary(), "none")
			helpers.assert_eq(integrity.recent_count(10000), 0)
			helpers.assert_eq(integrity.drop_count(), 0)
			integrity.record("passed")
			integrity.report_drop("a new drop")
			integrity.report_exposure("a new fence")
			helpers.assert_eq(#f.deferred, 4, "a reset driver arms its own reports")
			f.deferred[3].fn()
			f.deferred[4].fn()
			helpers.assert_eq(f.warnings, {
				swallowed(1, "a new drop", "passed=1"), crossed(1, "a new fence"),
			})
		end)
	end)
end)

return true
