--- tests/unit/diagnostics/engine/field_check/test_session_and_check_edges.lua

--- ==============================================================================
--- MODULE: Field Check Session And Definition Edges
--- DESCRIPTION:
--- Counters that are absent from a snapshot, an instant idle window, equal
--- times in a slow summary, a path that is not under home, a login item found
--- by its first word and the exact line a lease check refuses with.
--- ==============================================================================

local helpers = require("tests.helpers")

local Report = require("diagnostics.engine.field_check.report")
local Session = require("diagnostics.engine.field_check.session")
local Engine = require("tests.support.diagnostics.field_checks_fixture")

local function steps_of(report)
	local by_id = {}
	for _, step in ipairs(report.result().steps) do by_id[step.id] = step end
	return by_id
end

--- Runs idle_cost over a clock that moves only as `ports` says.
local function idle(options)
	local clock = { now = 50000 }
	local holds = 0
	local report = Report.new_report("idle_cost")
	Session.idle_cost({
		pid = function() return 42 end,
		cpu_ms = function() return 1000 end,
		now_ms = function() return clock.now end,
		exec = function(_, _, _, callback) callback(0, "1024") end,
		after = function(_, callback)
			clock.now = clock.now + (options.window_ms or 0)
			callback()
		end,
		hold_counts = function()
			holds = holds + 1
			return holds == 1 and (options.holds_start or {}) or (options.holds_end or {})
		end,
		lua_heap_kb = function() return 100 end,
		collect_garbage = function() clock.now = clock.now + (options.collect_ms or 0) end,
		begin_callback_accounting = function() end,
		end_callback_accounting = function() return {} end,
		keystats_recovering = function() return false end,
		window_activity = function() return nil end,
	}, report, function() end)
	return steps_of(report)
end

helpers.describe("field check session: what is absent or instant", function()
	helpers.it("reads an absent counter as zero on either side", function()
		helpers.assert_eq({ Session.window_activity_delta({}, {}) }, { 0, "none" })
		helpers.assert_eq({ Session.window_activity_delta({}, { retitle = 1, probes = 2 }) }, { 2, "retitle:1" })
		helpers.assert_eq(idle({ holds_end = { over_250ms = 2 } }).idle_holds_over_250ms.value, "2")
		helpers.assert_eq(idle({ holds_start = {}, holds_end = {} }).idle_holds_over_250ms.value, "0")
	end)

	helpers.it("times the collection and gives a window of no duration no share", function()
		local steps = idle({ collect_ms = 7 })
		helpers.assert_eq(steps.idle_pre_collect_ms.value, "7")
		helpers.assert_eq(steps.idle_cpu_percent.value, "0.00")
	end)

	helpers.it("sorts a summary whose times are all equal", function()
		local lines = { "ingest 0 0", "prefs 0 0", "probe 0 0", "diagnostics 0 0" }
		for counter in pairs(Session.LOG_COUNTERS) do lines[#lines + 1] = counter .. " 0" end
		for index = 1, 40 do
			lines[#lines + 1] = "segment s" .. index .. " 1 2.0 2.0"
			lines[#lines + 1] = "phase p" .. index .. " 3.0"
		end
		local summary = Session.parse_slow_summary(table.concat(lines, "\n"))
		helpers.assert_eq(#summary.segments, 40)
		helpers.assert_eq(#summary.phases, 40)
	end)
end)

helpers.describe("field check definitions: edges", function()
	helpers.it("leaves a configuration path that is not under home as it is", function()
		local modules = { "keyboard.adapters.karabiner.ke_paths", "diagnostics.engine.field_check.checks" }
		helpers.with_stub_scope(modules, function()
			package.loaded[modules[1]] = { OWNED = "owned", STOCK = "stock", selected_runtime = function() return "stock" end,
				config_file_for = function() return "/etc/karabiner.json" end }
			package.loaded[modules[2]] = nil
			local asked = {}
			local ports = Engine.make_ports({
				path_exists = function(path) asked[#asked + 1] = path; return false end,
				remap_facts = function() return { enabled = false, phase = "idle", guardian = "not_used" } end,
				health_counts = function() return {} end,
			})
			local report = Report.new_report("lease")
			-- The later steps want ports this case has no interest in
			pcall(require(modules[2]).lease, ports, report, function() end)
			helpers.assert_eq(asked[#asked], "/etc/karabiner.json")
		end)
	end)

	helpers.it("lists a login item whose name starts with the product's", function()
		Engine.with_checks(function(Checks)
			local brand = require("core.text._generated.identifiers").app.name:sub(1, -2)
			local entries = Checks.parse_btm("Records for UID 501\n #1:\n  Name: " .. brand .. "\n", "501")
			helpers.assert_eq(#entries, 1)
		end)
	end)

	helpers.it("refuses to wait without the after port, in exactly these words", function()
		local ports = Engine.make_ports({
			remap_facts = function() return { enabled = true, phase = "idle", guardian = "unknown" } end,
		})
		local ok, err = pcall(Engine.run, "lease", ports)
		helpers.assert_eq(ok, false)
		-- No position in front of the words: the refusal is the port's, not a line's
		helpers.assert_eq(tostring(err):match("^[^\n]*"),
			"field check lease: the after port is required to wait for the guardian")
	end)

	helpers.it("counts no ledger credit from a count absent before the window", function()
		local reads = 0
		local _, steps = Engine.run("key_accounting", {
			keystats_facts = function()
				reads = reads + 1
				return { credit_source = "stream", ledger_drained = reads == 2 and 3 or nil }
			end,
			count_keys = function(_, callback) callback({ presses = 1, tap_running = true }) end,
		})
		helpers.assert_eq(steps.ledger_credits, "info:3")
	end)

	helpers.it("logs under the field check's tag", function()
		local modules = { "core.logger.engine.logger", "diagnostics.engine.field_check.checks" }
		helpers.with_stub_scope(modules, function()
			local tags, logger = {}, helpers.make_logger_stub()
			logger.evidence = function(tag) tags[#tags + 1] = tag end
			package.loaded[modules[1]] = logger
			package.loaded[modules[2]] = nil
			local ports = Engine.make_ports({
				path_exists = function() return true end,
				timer_probe = function(_, callback) callback(0) end,
			})
			require(modules[2]).toolchain(ports, Report.new_report("toolchain"), function() end)
			helpers.assert_eq(tags[1], "field_check")
		end)
	end)
end)
