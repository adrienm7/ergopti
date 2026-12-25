--- tests/unit/metrics/engine/physical/test_media_ports.lua

--- ==============================================================================
--- MODULE: Physical Media Metric Ports
--- DESCRIPTION:
--- The prepared media ports store a press and a release under their own action
--- and accept the delivery only on the journal's exact acknowledgement.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"metrics.engine.capture.physical_media_metrics", "metrics.engine.aggregator.core",
	"metrics.engine.journal.log_manager",
}

local function with_ports(answer, run)
	helpers.with_fresh_modules(OWNERS, function()
		local stored = {}
		local policy = { resolve_hid = function() return "media.next_track" end,
			is_known = function() return true end }
		package.loaded["metrics.engine.aggregator.core"] = { media_policy = function() return policy end }
		package.loaded["metrics.engine.journal.log_manager"] = {
			log_physical_media = function(action, entry)
				stored[#stored + 1] = { action, entry }
				return answer
			end,
		}
		run(require("metrics.engine.capture.physical_media_metrics").new(), stored, policy)
	end)
end

helpers.describe("physical media metric ports", function()
	helpers.it("stores each edge under its own action", function()
		with_ports(true, function(ports, stored, policy)
			local press, release = { media_id = "a" }, { media_id = "b" }
			helpers.assert_eq(ports.emit(press), true)
			helpers.assert_eq(ports.emit_release(release), true)
			helpers.assert_eq(stored, { { "physical_media_press", press }, { "physical_media_release", release } })
			helpers.assert_eq(ports.resolve, policy.resolve_hid)
			helpers.assert_eq(ports.is_known, policy.is_known)
		end)
	end)

	helpers.it("refuses anything but an exact acknowledgement", function()
		for _, answer in ipairs({ false, "yes", 1 }) do
			with_ports(answer, function(ports)
				helpers.assert_eq(ports.emit({}), false)
				helpers.assert_eq(ports.emit_release({}), false)
			end)
		end
	end)

	helpers.it("refuses a journal without the media sink", function()
		helpers.with_fresh_modules(OWNERS, function()
			package.loaded["metrics.engine.aggregator.core"] = { media_policy = function()
				return { resolve_hid = print, is_known = print }
			end }
			package.loaded["metrics.engine.journal.log_manager"] = {}
			helpers.assert_eq(pcall(require("metrics.engine.capture.physical_media_metrics").new), false)
		end)
	end)
end)
