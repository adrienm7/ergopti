--- tests/unit/diagnostics/engine/field_check/test_pac_telemetry_and_breadcrumb_edges.lua

--- ==============================================================================
--- MODULE: PAC Stages, Raw Telemetry And Breadcrumb Edges
--- DESCRIPTION:
--- A stage list exactly as long as a value, a stage line after the totals, the
--- telemetry query and its step, and a breadcrumb that opens no trail it was
--- not told to open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.pac_fallback" }

--- The stages value and the evidence lines for the worked stages `names`.
local function pac(names, extra)
	local value, lines = nil, {}
	helpers.with_stub_scope(MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.evidence = function(tag, format, ...) lines[#lines + 1] = tag .. ": " .. string.format(format, ...) end
		package.loaded[MODULES[1]] = logger
		package.loaded[MODULES[2]] = nil
		local output = {}
		for _, name in ipairs(names) do output[#output + 1] = "worked " .. name .. " 1" end
		output[#output + 1] = "totals 0 " .. #names .. " 0"
		output[#output + 1] = extra or ""
		local report = Report.new_report("pac_fallback")
		require(MODULES[2]).pac_fallback({
			today_log_path = function() return "/l" end,
			is_pac_fallback_stage = function() return true end,
			exec = function(_, _, _, callback) callback(0, table.concat(output, "\n")) end,
		}, report, function() end)
		for _, step in ipairs(report.result().steps) do
			if step.id == "pac_fallback_stages" then value = step.value end
		end
	end)
	return value, lines
end

local function stage(letter, length) return letter .. string.rep("x", length - 1) end

helpers.describe("pac fallback: the length of a value", function()
	helpers.it("keeps a list exactly as long as a value", function()
		local names = { stage("a", 23), stage("b", Report.MAX_VALUE_LENGTH - 24) }
		local value, lines = pac(names)
		helpers.assert_eq(value, names[1] .. "+" .. names[2])
		helpers.assert_eq(lines, {})
	end)

	helpers.it("keeps every name that still fits exactly beside the count", function()
		local names = { stage("a", 19), stage("b", Report.MAX_VALUE_LENGTH - 27), stage("c", 30) }
		local value, lines = pac(names)
		helpers.assert_eq(value, names[1] .. "+" .. names[2] .. "+more_1")
		helpers.assert_eq(lines, { "diagnostics.engine.field_check.pac_fallback: "
			.. "PAC fallback stages beyond one report value: " .. table.concat(names, " ") .. "." })
	end)

	helpers.it("keeps the totals when other lines follow them", function()
		helpers.assert_eq(pac({ "a_stage" }, "something else"), "a_stage")
	end)
end)

helpers.describe("raw telemetry: the question and its receipt", function()
	helpers.it("asks one statement under its bound and says the database was read", function()
		local Telemetry = require("diagnostics.engine.field_check.raw_telemetry")
		helpers.assert_eq(Telemetry.query():sub(-1), ";")
		local timeouts, report = {}, Report.new_report("raw_telemetry")
		Telemetry.raw_telemetry({
			keystats_database = function() return { path = "/db", present = true } end,
			path_exists = function() return true end,
			exec = function(_, _, timeout, callback)
				timeouts[#timeouts + 1] = timeout
				callback(0, "")
			end,
		}, report, function() end)
		local read
		for _, step in ipairs(report.result().steps) do
			if step.id == "telemetry_db" then read = step.value end
		end
		helpers.assert_eq(timeouts[#timeouts], 20)
		helpers.assert_eq(read, "read")
	end)
end)

helpers.describe("reload breadcrumb: no trail before an accepted reload", function()
	local function fresh(body)
		local name = "diagnostics.adapters.reload_breadcrumb"
		helpers.with_stub_scope({ name }, function()
			package.loaded[name] = nil
			local Breadcrumb = require(name)
			local writes = 0
			Breadcrumb.path = function() return "/trail" end
			local open = io.open
			io.open = function()
				writes = writes + 1
				return { write = function() return true end, flush = function() return true end,
					close = function() return true end, seek = function() return 0 end }
			end
			local ok, err = pcall(body, Breadcrumb, function() return writes end)
			io.open = open
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("appends nothing from a fresh module", function()
		fresh(function(Breadcrumb, writes)
			helpers.assert_eq(Breadcrumb.record("exit", "a_stage"), false)
			helpers.assert_eq(writes(), 0)
		end)
	end)

	helpers.it("closes the trail when its seams are reset", function()
		fresh(function(Breadcrumb)
			helpers.assert_eq(Breadcrumb.record("reload", Breadcrumb.ACCEPTED), true)
			Breadcrumb.configure_for_tests(nil)
			helpers.assert_eq(Breadcrumb.record("exit", "a_stage"), false)
		end)
	end)
end)
