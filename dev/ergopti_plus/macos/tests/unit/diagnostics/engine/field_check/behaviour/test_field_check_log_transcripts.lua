--- tests/unit/diagnostics/engine/field_check/behaviour/test_field_check_log_transcripts.lua

--- ==============================================================================
--- MODULE: Field Check Log Transcripts (macOS)
--- DESCRIPTION:
--- The lines the runner, the layout rows, local servers and engine icon checks
--- leave in the log, which is what the maintainer pastes back, and the values
--- an engine without an icon name or file reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")

local RUNNER = "diagnostics.engine.field_check.field_check"
local CHECKS = "diagnostics.engine.field_check.checks"
local ROWS = "diagnostics.engine.field_check.layout_rows"
local SERVERS = "diagnostics.engine.field_check.local_servers"
local ICON = "diagnostics.engine.field_check.engine_icon"
local FIXTURE = "tests.support.diagnostics.field_layout_rows_fixture"
local LOGGER = "core.logger.engine.logger"

--- Runs body(lines) with a logger that records « level message ».
local function recorded(body)
	helpers.with_stub_scope({ LOGGER, RUNNER, CHECKS, ROWS, SERVERS, ICON, FIXTURE }, function()
		local lines, logger = {}, {}
		for _, level in ipairs({ "start", "success", "warn", "error", "evidence", "info", "debug" }) do
			logger[level] = function(_, format, ...) lines[#lines + 1] = level .. " " .. string.format(format, ...) end
		end
		package.loaded[LOGGER] = logger
		for _, name in ipairs({ RUNNER, ROWS, SERVERS, ICON, FIXTURE }) do package.loaded[name] = nil end
		body(lines)
	end)
end

helpers.describe("field check runner: what it logs", function()
	helpers.it("logs the start, the result line and the verdict", function()
		recorded(function(lines)
			package.loaded[CHECKS] = { checks = {
				good = function(_, report, finish) report.step("a", Report.STATE_PASS); finish() end,
				bad = function(_, report, finish) report.step("a", Report.STATE_FAIL, "x"); finish() end,
				slow = function() end,
				broken = function() error("boom", 0) end,
			} }
			local Runner = require(RUNNER)
			local results = {}
			local function done(result) results[#results + 1] = result end
			Runner.run("good", {}, done)
			helpers.assert_eq(lines, { "start Field check 'good' started.",
				"evidence Field check result: " .. Runner.format_log_line(results[1]),
				"success Field check 'good' finished: pass." })
			for index = #lines, 1, -1 do lines[index] = nil end
			Runner.run("bad", {}, done)
			helpers.assert_eq(lines[3], "success Field check 'bad' finished: fail.")
			Runner.run("broken", {}, done)
			helpers.assert_eq(lines[5], "error Field check 'broken' raised: boom")
			helpers.assert_eq(results[3].steps[1], { id = "internal_error", state = "fail", value = "raised" })
			for index = #lines, 1, -1 do lines[index] = nil end
			helpers.assert_eq(Runner.run("ghost", {}, done), false)
			Runner.run("slow", {}, done)
			helpers.assert_eq(Runner.run("good", {}, done), false)
			helpers.assert_eq(lines, { "error Unknown check 'ghost'.", "start Field check 'slow' started.",
				"warn Check 'good' refused: 'slow' is still running." })
			helpers.assert_eq({ Runner.STATE_PASS, Runner.STATE_INFO, Runner.STATE_SKIP },
				{ Report.STATE_PASS, Report.STATE_INFO, Report.STATE_SKIP })
			local ok, message = pcall(Runner.run, "good", {}, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:match("field check: on_done must be a function$") ~= nil, message)
		end)
	end)
end)

helpers.describe("field layout rows: what it logs", function()
	helpers.it("logs the sources before and after and each build", function()
		recorded(function(lines)
			require(FIXTURE).run({})
			helpers.assert_eq(lines, {
				"evidence Input sources before the check: selected id.user.",
				"evidence Build 'one' selected and read back from x (d).",
				"evidence Build 'two' replaced 'one' live (d); 2 earlier build(s) still listed.",
				"evidence Input sources after the check: selected id.user, enabled list identical." })
		end)
	end)

	helpers.it("logs both enabled lists when they differ and a source that stays unselected", function()
		recorded(function(lines)
			require(FIXTURE).run({ selects = false, after = { true, { selected = "id.other", enabled_json = "[2]" } } })
			helpers.assert_eq({ table.unpack(lines, 4) }, {
				"error The user's input source id.user was not selected again: why.",
				"evidence Input sources after the check: selected id.other, enabled list different.",
				"evidence Enabled input sources before: [1]", "evidence Enabled input sources after: [2]" })
		end)
	end)

	helpers.it("logs a missing environment and a refused build or replace", function()
		recorded(function(lines)
			local Fixture = require(FIXTURE)
			Fixture.run({ no_env = true })
			helpers.assert_eq(lines, { "error The layout rows check has no environment: boom." })
			Fixture.run({ first = { false, "readback", "no keys" } })
			helpers.assert_eq(lines[3], "evidence The first build failed (readback): no keys.")
			for index = #lines, 1, -1 do lines[index] = nil end
			Fixture.run({ second = { false, "busy", "held" } })
			helpers.assert_eq(lines[3], "evidence The live replace failed (busy): held.")
		end)
	end)

	helpers.it("counts no earlier build when the replace names none", function()
		recorded(function(lines)
			local Fixture = require(FIXTURE)
			local second = Fixture.build("two")
			second.ghosts = nil
			Fixture.run({ second = { true, second } })
			helpers.assert_eq(lines[3], "evidence Build 'two' replaced 'one' live (d); 0 earlier build(s) still listed.")
		end)
	end)
end)

--- Runs one check of `module` and returns its steps as « state value » by id.
local function steps_of(module, entry, ports)
	local report, finished = Report.new_report(entry), 0
	require(module)[entry](ports, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	local steps = {}
	for _, step in ipairs(report.result().steps) do steps[step.id] = step.state .. " " .. tostring(step.value) end
	return steps
end

helpers.describe("field local servers: what it reports and logs", function()
	local function ports(catalogue, views)
		return { local_server_catalogue = function() return catalogue end,
			local_servers_detect = function(done) done(views) end }
	end
	local catalogue = { published = true, order = { "a", "b" }, discovery = { a = {} } }

	helpers.it("logs an undescribed server and each server's evidence", function()
		recorded(function(lines)
			local steps = steps_of(SERVERS, "local_servers", ports(catalogue,
				{ { id = "a", status = "up", port = 8080, port_source = "config", models = { 1, 2 } }, { id = "b" } }))
			helpers.assert_eq(lines, { "evidence Local server 'b' has no usable discovery descriptor.",
				"evidence Local server 'a': up:config:2 (port 8080 from config).",
				"evidence Local server 'b': unknown (port nil from nil)." })
			helpers.assert_eq({ steps.servers_catalogue, steps.servers_sweep, steps.servers_found },
				{ "fail undescribed_1", "pass nil", "info 1" })
		end)
	end)

	helpers.it("fails an unpublished catalogue and a refused sweep", function()
		recorded(function()
			local steps = steps_of(SERVERS, "local_servers",
				ports({ published = false, order = {}, discovery = {} }, nil))
			helpers.assert_eq({ steps.servers_catalogue, steps.servers_sweep },
				{ "fail unpublished", "fail refused" })
		end)
	end)

	helpers.it("counts no model for an answer without a list", function()
		recorded(function()
			local Servers = require(SERVERS)
			helpers.assert_eq(Servers.server_value({ status = "up" }), "up:0")
			helpers.assert_eq(Servers.server_value({ reason = "refused" }), "refused")
			helpers.assert_eq(Servers.server_value({ status = "down" }), "down")
		end)
	end)
end)

helpers.describe("field engine icon: what it reports", function()
	local function icon(facts)
		return steps_of(ICON, "engine_icon", { engine_icon_facts = function() return facts end })
	end

	helpers.it("passes matching icon files with or without their suffix", function()
		recorded(function()
			local steps = icon({ embedded = true, readable = true, icon_file = "app.icns", app_icon_file = "app",
				icns_present = true })
			helpers.assert_eq({ steps.engine_embedded, steps.engine_icon_file, steps.engine_icon_name, steps.engine_icns },
				{ "info yes", "pass app", "pass absent", "pass present" })
		end)
	end)

	helpers.it("fails an absent icon file, a named icon and a missing icns", function()
		recorded(function()
			local steps = icon({ embedded = true, readable = true, icon_name = "Other", icns_present = false })
			helpers.assert_eq({ steps.engine_icon_file, steps.engine_icon_name, steps.engine_icns },
				{ "fail absent", "fail Other", "fail missing" })
		end)
	end)
end)
