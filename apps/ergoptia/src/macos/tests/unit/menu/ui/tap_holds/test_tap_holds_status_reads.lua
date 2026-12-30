--- tests/unit/menu/ui/tap_holds/test_tap_holds_status_reads.lua

--- ==============================================================================
--- MODULE: What The Tap-Holds Status Reads
--- DESCRIPTION:
--- The status of the Tap-Holds title over a remap facade that is missing, raises
--- or answers what this version does not know: an unknown block is shown red and
--- named in the log, never as a runtime on its way.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs `body` over the real status module and its log lines.
local function run(body)
	return helpers.with_stub_scope({ "tap_hold.ui.tap_holds_status", "core.logger.engine.logger" }, function()
		local logs = {}
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(name, message, ...)
				logs[#logs + 1] = level .. " " .. name .. " " .. string.format(message, ...)
			end
		end })
		body(require("tap_hold.ui.tap_holds_status"), logs)
	end)
end

--- A facade whose integration is on and whose own runtime answers `status`.
local function owned(status)
	return { get_enabled = function() return true end, owned_runtime_status = function() return status end }
end

helpers.describe("the status of an unknown answer", function()
	helpers.it("is red for a state this version does not know, whatever its reason", function()
		run(function(Status, logs)
			helpers.assert_eq(Status.read(owned({ state = "dreaming", reason = "other_karabiner_running" }), true, false),
				"unreachable")
			helpers.assert_eq(logs, { "error tap_hold.ui.tap_holds_status Unknown owned runtime state 'dreaming': "
				.. "the Tap-Holds title shows it as failed." })
		end)
	end)

	helpers.it("is red for a reason this version does not know", function()
		run(function(Status, logs)
			helpers.assert_eq(Status.read(owned({ state = "failed", reason = "moonlight" }), true, false), "unreachable")
			helpers.assert_eq(logs, { "error tap_hold.ui.tap_holds_status Unknown owned runtime reason 'moonlight': "
				.. "the Tap-Holds title shows it as failed." })
		end)
	end)

	helpers.it("falls back to the lease, and the log says which reader raised", function()
		run(function(Status, logs)
			local remap = { get_enabled = function() return true end, lease_phase = function() return "active" end,
				owned_runtime_status = function() error("gone", 0) end }
			helpers.assert_eq(Status.read(remap, true, false), "ready")
			helpers.assert_eq(logs,
				{ "error tap_hold.ui.tap_holds_status The remap owned_runtime_status could not be read: gone." })
		end)
	end)
end)

helpers.describe("whether the runtime can remap", function()
	helpers.it("is no without a remap facade, and unknown until its owner reports a state", function()
		run(function(Status)
			helpers.assert_eq(Status.remap_runtime_available(nil), false)
			helpers.assert_nil(Status.remap_runtime_available({}))
			helpers.assert_nil(Status.remap_runtime_available(owned("starting")))
		end)
	end)

	helpers.it("is no only for a block the title shows red", function()
		run(function(Status)
			helpers.assert_eq(Status.remap_runtime_available(owned({ state = "ready" })), true)
			helpers.assert_eq(Status.remap_runtime_available(owned({ state = "unavailable",
				reason = "virtual_hid_not_active" })), true)
			helpers.assert_eq(Status.remap_runtime_available(owned({ state = "failed", reason = "capture_lost" })), false)
		end)
	end)
end)
