--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_owned_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Owned Runtime and Key Presses Behaviour
--- DESCRIPTION:
--- Each owned runtime fact on its own with its exact commands, and the key
--- accounting figures over both ends of the window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local APP = Fixture.APP
local run = Fixture.run
local make_ports = Fixture.make_ports





-- =================================
-- =================================
-- ======= 1/ Owned Runtime ========
-- =================================
-- =================================

local function owned_ports(readiness, capture_loaded)
	return make_ports({
		keystats_facts = function() return { credit_source = "legacy", capture_loaded = capture_loaded } end,
		owned_readiness = function(callback) callback(readiness) end,
	})
end

helpers.describe("field checks: owned runtime facts", function()
	local Identifiers = require("core.text._generated.identifiers")
	local core = Identifiers.service_labels.macos_core
	local vhid = Identifiers.service_labels.macos_virtual_hid
	local system = require("core.fs._generated.app_dirs").owned_runtime.macos_system_folder_name

	helpers.it("records a bare Mac in order with its exact commands", function()
		local ports, world = owned_ports({ unpinned = 2, source = true, helper_present = false, active = 0 }, false)
		world.outputs["/usr/bin/pgrep -f org.pqrs/Karabiner"] = { 0, "7\r\n\n  \n8\n9\n" }
		world.outputs["/usr/bin/pgrep -f " .. system .. "/Runtime"] = { nil, "1\n" }
		world.outputs["/bin/launchctl print system/" .. core] = { nil, "" }
		local list = run("owned_runtime", ports)
		helpers.assert_eq(list, {
			"dormant_source=pass:legacy", "capture_unloaded=info:yes", "runtime_installed=info:no", "job_file=info:no",
			"stock_app=info:no", "vhid_job_file=info:no", "job_loaded=info:timeout", "vhid_job_loaded=info:loaded",
			"driver_state=info:unreadable", "stock_running=info:3", "owned_running=info:timeout",
			"artifact_pin=info:unpinned_2", "driver_verdict=info:unpinned", "installed_source=info:reachable",
			"runtime_custody=info:not_installed", "other_karabiner_helper=info:no", "other_karabiner_active=info:0",
			"artifact_receipt=info:unknown", "install_launcher=info:refused:unknown", "launcher_probe=info:no_launcher",
		})
		helpers.assert_eq(world.commands, {
			"/bin/launchctl print system/" .. core .. " @5",
			"/bin/launchctl print system/" .. vhid .. " @5",
			"/usr/bin/systemextensionsctl list @5",
			"/usr/bin/pgrep -f org.pqrs/Karabiner @5",
			"/usr/bin/pgrep -f " .. system .. "/Runtime @5",
		})
	end)

	helpers.it("says yes only for the one item that is installed", function()
		local paths = {
			runtime_installed = require("keyboard.adapters.karabiner.ke_paths").OWNED.RUNTIME_DIR,
			job_file = "/Library/LaunchDaemons/" .. core .. ".plist",
			stock_app = APP,
			vhid_job_file = "/Library/LaunchDaemons/" .. vhid .. ".plist",
		}
		for installed, path in pairs(paths) do
			local ports, world = owned_ports({ unpinned = 0 }, true)
			world.existing[path] = true
			local _, by_id = run("owned_runtime", ports)
			for id in pairs(paths) do
				helpers.assert_eq(by_id[id], id == installed and "info:yes" or "info:no", installed .. " " .. id)
			end
			helpers.assert_eq(by_id.capture_unloaded, "info:no")
		end
	end)

	helpers.it("names a stock process list that timed out", function()
		local ports, world = owned_ports({ unpinned = 0 }, false)
		world.outputs["/usr/bin/pgrep -f org.pqrs/Karabiner"] = { nil, "1\n" }
		local _, by_id = run("owned_runtime", ports)
		helpers.assert_eq(by_id.stock_running, "info:timeout")
		helpers.assert_eq(by_id.owned_running, "info:0")
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Key Presses ========
-- ===============================
-- ===============================

--- Key accounting over the ledger figures at both ends of the window.
local function accounting(before, after, presses, source)
	local reads = 0
	local seconds
	local list = run("key_accounting", {
		keystats_facts = function()
			reads = reads + 1
			if reads == 1 then return { credit_source = "legacy", ledger_drained = before } end
			return { credit_source = source or "legacy", ledger_drained = after }
		end,
		count_keys = function(duration, callback)
			seconds = duration
			callback({ tap_running = true, presses = presses })
		end,
	})
	return list, seconds
end

helpers.describe("field checks: key accounting figures", function()
	helpers.it("watches thirty seconds and credits only what the window added", function()
		local list, seconds = accounting(3, 4, 1)
		helpers.assert_eq(seconds, 30)
		helpers.assert_eq(list, { "tap_running=pass:yes", "presses_seen=pass:1", "ledger_credits=info:1",
			"source=info:legacy", "double_count=info:suspected" })
	end)

	helpers.it("never counts a negative or absent ledger or press", function()
		local list = accounting(9, 2, nil)
		helpers.assert_eq(list[2], "presses_seen=fail:0")
		helpers.assert_eq(list[3], "ledger_credits=info:0")
		helpers.assert_eq(list[5], "double_count=info:none")
		helpers.assert_eq(accounting(nil, 5, 1)[3], "ledger_credits=info:5")
		helpers.assert_eq(accounting(5, nil, 1)[3], "ledger_credits=info:0")
	end)

	helpers.it("names the source at the end of the window", function()
		local list = accounting(0, 0, 1, "stream")
		helpers.assert_eq(list[4], "source=info:stream")
		helpers.assert_eq(list[5], "double_count=info:stream_only")
	end)
end)
