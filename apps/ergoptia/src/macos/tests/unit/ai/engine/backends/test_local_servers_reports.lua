--- tests/unit/ai/engine/backends/test_local_servers_reports.lua

--- ==============================================================================
--- MODULE: Local Server Reports
--- DESCRIPTION:
--- What the local server owner says: the sweep names what really answers an
--- address, a failure is recognised wherever its words stand, a handler that
--- worked is no error, and a pending setting typed then cleared still renews
--- the view.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_servers_fixture")

local ALPHA = "http://127.0.0.1:8001/v1"

helpers.describe("Local server reports", function()
	helpers.it("name the kind of server that answered", function()
		local catalogue = Fixture.catalogue()
		catalogue.servers.beta = Fixture.row(ALPHA, { fingerprint = { model_field = "owned_by", equals = "beta" } })
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			Fixture.sweep(Servers, { alpha = { ALPHA, Fixture.listing("m", { owned_by = "beta" }) } })
			local line = world.logs[#world.logs]
			helpers.assert_eq(line.tag, "llm.local_servers")
			helpers.assert_contains(line.text, "alpha=up at " .. ALPHA .. " (answers as beta).")
		end)
	end)

	helpers.it("log no error for a failure handler that worked", function()
		Fixture.run({}, function(Servers, world)
			Servers.set_failure_handler(function() end)
			helpers.assert_eq(Servers.report_failure("alpha", 404), "model_missing")
			for _, line in ipairs(world.logs) do helpers.assert_true(line.level ~= "error", line.text) end
		end)
	end)

	helpers.it("name the caller of a scanning state that is no boolean", function()
		Fixture.run({}, function(Servers)
			local _, err = pcall(Servers.set_scanning, "yes")
			helpers.assert_contains(tostring(err), "local_servers.set_scanning: a boolean is required")
		end)
	end)

	for _, message in ipairs({ "not found: model x", "not loaded: model x", "does not exist: model x", "no model" }) do
		helpers.it("class '" .. message .. "' as a missing model", function()
			Fixture.run({}, function(Servers)
				helpers.assert_eq(Servers.classify_failure(400, message), "model_missing")
			end)
		end)
	end
end)

helpers.describe("Local server view", function()
	helpers.it("is renewed by a pending setting typed then cleared", function()
		Fixture.run({}, function(Servers)
			Servers.configure_views({}, {}, 1)
			Servers.set_pending("alpha", { token = "t" })
			Servers.clear_pending("alpha")
			helpers.assert_eq(Servers.configure_views({}, {}, 1), true)
		end)
	end)
end)
