--- tests/unit/diagnostics/engine/test_field_check_survivors.lua

--- ==============================================================================
--- MODULE: Field Check Boundary Behaviour
--- DESCRIPTION:
--- Boundaries of the field checks: the ledger delta of the key accounting, the
--- shortcuts step, the login item names, the engine icon names, the local server
--- values, the idle share, the tap copy window and the threshold assertion.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")
local Report = require("diagnostics.engine.field_check.report")
local EngineIcon = require("diagnostics.engine.field_check.engine_icon")
local LocalServers = require("diagnostics.engine.field_check.local_servers")
local Session = require("diagnostics.engine.field_check.session")
local TapCopyCheck = require("diagnostics.engine.field_check.tap_copy")
local TapCopy = require("hotstrings.engine.expander.tap_copy")
local Thresholds = require("diagnostics.engine.field_check.tap_hold_thresholds")

local function steps_of(report)
	local steps = {}
	for _, step in ipairs(report.result().steps) do steps[step.id] = step end
	return steps
end

--- Runs one check that finishes synchronously and returns its steps.
local function run(check, ports)
	local report, finished = Report.new_report("check"), 0
	check(ports, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	return steps_of(report)
end

helpers.describe("key accounting: the ledger credits are the difference of two readings", function()
	local function credits(before, after)
		local readings = 0
		local ports = Fixture.make_ports({
			keystats_facts = function()
				readings = readings + 1
				local drained = after
				if readings == 1 then drained = before end
				return { credit_source = "legacy", ledger_drained = drained }
			end,
			count_keys = function(_, callback) callback({ tap_running = true, presses = 3 }) end,
		})
		local _, by_id = Fixture.run("key_accounting", ports)
		return by_id.ledger_credits, by_id.double_count
	end

	helpers.it("counts none when the ledger never reported a figure", function()
		helpers.assert_eq({ credits(nil, nil) }, { "info:0", "info:none" })
	end)

	helpers.it("counts from zero when the first reading had no figure", function()
		helpers.assert_eq({ credits(nil, 1) }, { "info:1", "info:suspected" })
	end)
end)

helpers.describe("toolchain: the shortcuts command", function()
	helpers.it("records that the command line tool is there", function()
		local ports, world = Fixture.make_ports({ timer_probe = function(_, callback) callback(0) end })
		world.existing["/usr/bin/shortcuts"] = true
		local _, by_id = Fixture.run("toolchain", ports)
		helpers.assert_eq(by_id.shortcuts_cli, "pass:yes")
	end)
end)

helpers.describe("login items: an entry named by its first word", function()
	helpers.it("keeps an entry whose name alone starts with Ergopti or Hammerspoon", function()
		Fixture.with_checks(function(Checks)
			for _, name in ipairs({ "Ergopti", "Hammerspoon" }) do
				local entries = Checks.parse_btm(" #1:\n  Name: " .. name .. "\n")
				helpers.assert_eq(#entries, 1, name)
				helpers.assert_eq(entries[1].identifier, "unnamed")
			end
		end)
	end)
end)

helpers.describe("engine icon: the names compared", function()
	local function icon(app_icon_file, icon_file)
		return run(EngineIcon.engine_icon, { engine_icon_facts = function()
			return { embedded = true, readable = true, icns_present = true, icon_file = icon_file,
				app_icon_file = app_icon_file }
		end }).engine_icon_file
	end

	helpers.it("drops the extension of the application's icon name too", function()
		helpers.assert_eq(icon("AppName.icns", "AppName").state, Report.STATE_PASS)
	end)

	helpers.it("matches no engine icon when the application names none", function()
		helpers.assert_eq(icon(nil, "mutated").state, Report.STATE_FAIL)
	end)
end)

helpers.describe("local servers: values and count", function()
	helpers.it("says up for a server that answers, whatever reason it carries", function()
		helpers.assert_eq(LocalServers.server_value({ status = "up", reason = "stale", models = {} }), "up:0")
	end)

	helpers.it("counts every server that is up and logs under its own tag", function()
		local logger = require("core.logger.engine.logger")
		local original, tags = logger.evidence, {}
		logger.evidence = function(tag) tags[#tags + 1] = tag end
		local ok, err = pcall(function()
			-- The module holds the logger table, so the replaced method is the one it calls
			local steps = run(LocalServers.local_servers, {
				local_server_catalogue = function()
					return { order = { "a", "b" }, discovery = { a = {}, b = {} }, published = true }
				end,
				local_servers_detect = function(on_done)
					on_done({ { id = "a", status = "up" }, { id = "b", status = "up" } })
				end,
			})
			helpers.assert_eq(steps.servers_found.value, "2")
		end)
		logger.evidence = original
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(tags, { "field_check.local_servers", "field_check.local_servers" })
	end)
end)

helpers.describe("idle cost: the share over a degenerate window", function()
	--- Runs the idle window where the clock and CPU advance by the given amounts.
	local function share(wall_ms, cpu_ms)
		local now, cpu = 1000, 1000
		return run(Session.idle_cost, {
			pid = function() return 42 end,
			cpu_ms = function() return cpu end,
			now_ms = function() return now end,
			exec = function(_, _, _, callback) callback(0, "20480\n") end,
			after = function(_, callback)
				now, cpu = now + wall_ms, cpu + cpu_ms
				callback()
			end,
			hold_counts = function() return { over_250ms = 0 } end,
			lua_heap_kb = function() return 4096 end,
			collect_garbage = function() end,
			begin_callback_accounting = function() end,
			end_callback_accounting = function() return {} end,
			keystats_recovering = function() return false end,
			window_activity = function() return nil end,
		}).idle_cpu_percent
	end

	helpers.it("is zero when no time passed", function()
		helpers.assert_eq(share(0, 0).value, "0.00")
	end)

	helpers.it("is measured over a window of one millisecond", function()
		local step = share(1, 1)
		helpers.assert_eq(step.value, "100.00")
		helpers.assert_eq(step.state, Report.STATE_FAIL)
	end)
end)

helpers.describe("tap copy: the list and the window boundaries", function()
	local function copy(window_ms, deployed_ms, held_ms)
		local stats = TapCopy.empty_stats()
		stats.sent, stats.held_ms = #held_ms, held_ms
		return run(TapCopyCheck.tap_copy, { tap_copy_facts = function()
			return { window_ms = window_ms, change_count = 1, stats = stats,
				keys = { { id = "left_shift", deployed_ms = deployed_ms, eligible = true } } }
		end })
	end

	helpers.it("shows the single duration of one copy", function()
		helpers.assert_eq(copy(0, 200, { 120 }).copies_sent.value, "1:held_120")
	end)

	helpers.it("asks nothing of a key when the window is zero", function()
		helpers.assert_eq(copy(0, nil, {}).copy_window.state, Report.STATE_PASS)
	end)

	helpers.it("applies a window of one millisecond", function()
		helpers.assert_eq(copy(1, 0, {}).copy_window.state, Report.STATE_FAIL)
	end)
end)

helpers.describe("tap-hold thresholds: a tap dance without the key's own delay", function()
	helpers.it("names what is missing", function()
		local config = { profiles = { { complex_modifications = { rules = { {
			description = "[managed:x] dance",
			manipulators = { {
				from = { key_code = "a" }, to_if_alone = {},
				conditions = { { type = "variable_if", name = "ke_held_a_dance_1" } },
			} },
		} } } } } }
		local ok, err = pcall(Thresholds.compare, config, { a = { id = "a", ms = 200 } }, "managed")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the key's own delay is required for a tap dance")
	end)
end)
