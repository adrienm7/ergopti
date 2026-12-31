--- tests/unit/diagnostics/ui/test_webview_binding_probe_release.lua

--- ==============================================================================
--- MODULE: WebView Binding Probe Release And Ordering Controls
--- DESCRIPTION:
--- A native registry may drop its callback reference from a finalizer, which one
--- collection does not settle: the probe must still tell a retained callback from
--- a released one. A message claiming to follow a post that was never sent must
--- be refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.webview_binding_world")

--- Runs a world with the collector paused, so only the probe's own collections
--- run the registry finalizer.
local function outcome(faults)
	collectgarbage("stop")
	local ok, world = pcall(function()
		local started = World.start(faults)
		World.run(started)
		return started
	end)
	collectgarbage("restart")
	assert(ok, world)
	return World.receipt(world)
end

--- Leaves one unreachable object whose finalizer empties the registry slot.
local function release_on_finalize(registry)
	setmetatable({}, { __gc = function() registry.callback = nil end })
end

helpers.describe("webview binding probe callback release", function()
	helpers.it("refuses a registry that only holds the callback until a finalizer runs", function()
		local registry = {}
		local receipt = outcome({ set_callback = function(_, controller, callback, state)
			if state.binds ~= 1 then return nil end
			registry.callback = callback
			release_on_finalize(registry)
			return controller
		end })
		helpers.assert_eq(receipt.status, "error")
		helpers.assert_true(receipt.error:find("did not retain the callback control", 1, true) ~= nil, receipt.error)
	end)

	helpers.it("accepts a detach that releases the callback from a finalizer", function()
		local registry = {}
		local receipt = outcome({ set_callback = function(_, controller, callback, state)
			if state.binds == 1 then registry.callback = callback; return controller end
			if state.binds ~= 2 then return nil end
			release_on_finalize(registry)
			return controller
		end })
		helpers.assert_eq(receipt.status, "ok", tostring(receipt.error))
		helpers.assert_eq(receipt.features.callback_release.collected_after_detach, true)
	end)
end)

helpers.describe("webview binding probe message ordering", function()
	helpers.it("refuses a successor message that arrives before its post was requested", function()
		local receipt = outcome({ deleted = function(world, record)
			if record.title ~= "Binding a" then return end
			local message = { name = "ergopti_binding", webView = world.by_title["Binding b"].view,
				body = { nonce = "nonce-1", kind = "current-b-after-a-gc" } }
			for _, entry in ipairs(world.controllers) do
				if entry.state.callback then entry.state.callback(message) end
			end
		end })
		helpers.assert_eq(receipt.status, "error", "an unrequested message was accepted")
		helpers.assert_true(receipt.error:find("B post arrived before exact A consumption", 1, true) ~= nil,
			receipt.error)
	end)
end)

helpers.describe("webview binding probe console reading", function()
	helpers.it("fails the run itself on an error the console no longer shows when the receipt is written", function()
		local readings = 0
		local receipt = outcome({ console = function()
			readings = readings + 1
			return readings == 1 and "NOREF/REFNIL\n" or nil
		end })
		helpers.assert_eq(receipt.status, "error", "a console error seen once was forgotten")
		helpers.assert_eq(receipt.console_error, nil, "the second reading was not the clean one")
		helpers.assert_true(tostring(receipt.error):find("native console reported NOREF/REFNIL", 1, true) ~= nil,
			tostring(receipt.error))
	end)
end)
