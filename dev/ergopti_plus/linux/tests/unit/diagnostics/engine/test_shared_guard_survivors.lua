--- tests/unit/diagnostics/engine/test_shared_guard_survivors.lua

--- ==============================================================================
--- MODULE: Shared Diagnostics Guard Behavior (Linux)
--- DESCRIPTION:
--- Behavior of the shared guards no other contract reaches: a released
--- watchdog that was replaced meanwhile, a field run file that is absent, a
--- user name ending a path, a negative zero and the points of an unrun step.
--- ==============================================================================

local helpers = require("tests.helpers")

local Cleanup = require("diagnostics.engine.healthcheck.cleanup")
local FieldReport = require("diagnostics.engine.field_check.field_report")
local InApp = require("diagnostics.engine.field_run.in_app")
local Json = require("core.text.engine.json")





-- =============================
-- =============================
-- ======= 1/ Watchdogs ========
-- =============================
-- =============================

helpers.describe("diagnostics probe retry", function()
	helpers.it("returns the released watchdog and forgets it", function()
		local handle = {}
		local run = { watchdogs = { probe = handle } }
		local released = Cleanup.retry(run, "probe", nil, function() return true end, error)
		helpers.assert_true(rawequal(released, handle))
		helpers.assert_eq(run.watchdogs.probe, nil)
	end)

	helpers.it("keeps the watchdog armed while the old one was being canceled", function()
		local old, new = {}, {}
		local run = { watchdogs = { probe = old } }
		local released = Cleanup.retry(run, "probe", nil, function()
			run.watchdogs.probe = new
			return true
		end, error)
		helpers.assert_true(rawequal(released, old))
		helpers.assert_true(rawequal(run.watchdogs.probe, new))
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Field Runs ========
-- ==============================
-- ==============================

helpers.describe("field run take-over", function()
	helpers.it("never hands an absent file to the codec", function()
		local foreign = 0
		local json = { decode = function(text)
			if type(text) ~= "string" then foreign = foreign + 1 end
			return nil
		end }
		local session = { spec = { files = { results = "results", done = "done.json", accepted = "accepted.json",
			request = "request.json" } }, folder = "/s",
			ports = { list = function() return { "app-1" } end, read = function() return nil end } }
		InApp.take_interrupted(session, json, {}, "tag")
		helpers.assert_eq(foreign, 0)
	end)
end)

helpers.describe("field report aggregate", function()
	helpers.it("keeps the field points of a step that has a result and is listed as not run", function()
		local files = { ["/d/accepted.json"] = '{"steps":["b"]}', ["/d/done.json"] = "{}",
			["/d/01_b.json"] = "{}" }
		local report = FieldReport.aggregate({ dir = "/d", driver = "linux",
			files = { accepted = "accepted.json", done = "done.json" },
			read = function(path) return files[path] end,
			title_of = function() return nil end, details = {},
			summary = { entries = {}, separate = {}, not_run = { { step = "b", reason = "r", points = { "p" } } } } })
		helpers.assert_eq(report.steps[1].points, Json.array({ "p" }))
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Reports ========
-- ===========================
-- ===========================

helpers.describe("shared report redaction", function()
	local Redact = require("diagnostics.engine.reports.redact")
	local rules = Json.decode(assert(io.open(helpers.driver_root() .. "/../_shared/diagnostics/data/redaction.json")):read("*a"))
	local function apply(text) return Redact.apply(text, rules, {}) end

	-- A name followed by further words that no separator ends is one word only
	helpers.it("takes one word of a name when a space ends the text", function()
		local out = apply("/Users/John Smith ")
		helpers.assert_contains(out, "Smith ")
		helpers.assert_true(not out:find("John", 1, true))
	end)

	helpers.it("takes one word of a name before a detached path", function()
		helpers.assert_contains(apply("/Users/John Smith /x"), "Smith /x")
	end)

	helpers.it("takes a one-letter first word and the next as one folder", function()
		local out = apply("/Users/J Smith/x")
		helpers.assert_true(not out:find("Smith", 1, true), out)
	end)
end)

helpers.describe("diagnostic sharing numbers", function()
	local Share = require("diagnostics.engine.healthcheck.share")
	local Fixture = require("tests.lua.diagnostics.healthcheck_share.fixture")

	helpers.it("prints a negative zero as zero", function()
		local schema = Fixture.make_schema()
		local text = Share.document({ driver = "linux", sections = { system = { lag = -0.0 } } },
			schema).fields.diagnostics
		helpers.assert_contains(text, "<healthcheck.field.lag>: 0 ms")
	end)
end)
