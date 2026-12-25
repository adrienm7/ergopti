--- tests/unit/diagnostics/engine/field_check/behaviour/test_pac_fallback_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, PAC Direct Fallback Behaviour
--- DESCRIPTION:
--- The summary reader and the verdict at their edges: a missing totals line,
--- each nonzero count alone, several unlisted stages, a failed awk exit and the
--- shared stage policy used when no port overrides it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Pac = require("diagnostics.engine.field_check.pac_fallback")

local function verdict(warnings, worked, failed, stages)
	local state, value = Pac.verdict({ warnings = warnings, worked = worked, failed = failed,
		stages = stages or {} }, function(stage) return stage:sub(1, 2) == "ok" end)
	return state .. " " .. value
end

local function run(path, code, output)
	local report, finished, seen = Report.new_report("pac_fallback"), 0, {}
	Pac.pac_fallback({
		today_log_path = function() return path end,
		is_pac_fallback_stage = function() return true end,
		exec = function(_, args, seconds, callback)
			seen = { program = args[1], seconds = seconds }
			callback(code, output)
		end,
	}, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	return report.result().steps, seen
end

local function step(id, state, value) return { id = id, state = state, value = value } end

helpers.describe("pac fallback: the summary", function()
	helpers.it("reads totals and names only stages of the three kinds", function()
		helpers.assert_eq(Pac.parse_summary("warning a 1\nworked b 2\nfailed c 3\nother d 4\ntotals 1 2 3\n"),
			{ warnings = 1, worked = 2, failed = 3, stages = { a = true, b = true, c = true } })
	end)

	helpers.it("answers nothing without its totals line", function()
		helpers.assert_nil(Pac.parse_summary(nil))
		helpers.assert_nil(Pac.parse_summary("warning a 1\ntotals 1 2\n"))
	end)
end)

helpers.describe("pac fallback: the verdict", function()
	helpers.it("needs all three counts at zero to be information", function()
		helpers.assert_eq(verdict(0, 0, 0), "info no_pac_failure")
		helpers.assert_eq(verdict(1, 0, 0), "fail no_outcome")
		helpers.assert_eq(verdict(0, 1, 0), "pass direct_worked")
		helpers.assert_eq(verdict(0, 0, 1), "fail direct_failed")
		helpers.assert_eq(verdict(2, 1, 5), "pass direct_worked")
	end)

	helpers.it("names every unlisted stage, sorted, before anything else", function()
		local named = verdict(0, 1, 0, { zz = true, ok1 = true, aa = true })
		helpers.assert_true(named:match("^fail unlisted_stage:aa.zz$") ~= nil, named)
	end)
end)

helpers.describe("pac fallback: the check", function()
	helpers.it("runs the awk program over the log and reports the four steps", function()
		local steps, seen = run("/l", 0, "worked a 1\nwarning a 1\ntotals 1 1 0\n")
		helpers.assert_eq(seen, { program = Pac.PAC_FALLBACK_AWK, seconds = 10 })
		helpers.assert_eq(steps, {
			step("pac_fallback_log", "pass"),
			step("pac_fallback_stages", "info", "a"),
			step("pac_fallback_counts", "info", "1:1:0"),
			step("pac_fallback_outcome", "pass", "direct_worked"),
		})
	end)

	helpers.it("names a single stage and « none » without any", function()
		helpers.assert_eq(run("/l", 0, "worked b 1\ntotals 0 1 0\n")[2].value, "b")
		helpers.assert_eq(run("/l", 0, "totals 0 0 0\n")[2].value, "none")
	end)

	helpers.it("fails a nonzero exit even with a parsable answer", function()
		helpers.assert_eq(run("/l", 1, "totals 0 0 0\n"), { step("pac_fallback_log", "fail", "unreadable") })
	end)

	helpers.it("fails an empty log path", function()
		helpers.assert_eq(run("", 0, "totals 0 0 0\n"), { step("pac_fallback_log", "fail", "no_log") })
	end)

	helpers.it("uses the shared policy when the ports name none", function()
		local is_listed = require("ai.engine.api.opaque_network_admission").is_pac_fallback_stage
		helpers.assert_eq(is_listed("no_such_stage"), false)
		local report = Report.new_report("pac_fallback")
		Pac.pac_fallback({
			today_log_path = function() return "/l" end,
			exec = function(_, _, _, callback) callback(0, "worked no_such_stage 1\ntotals 1 1 0\n") end,
		}, report, function() end)
		helpers.assert_eq(report.result().steps[4],
			step("pac_fallback_outcome", "fail", "unlisted_stage:no_such_stage"))
	end)
end)
