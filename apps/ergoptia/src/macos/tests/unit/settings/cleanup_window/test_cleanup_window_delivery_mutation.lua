--- tests/unit/settings/cleanup_window/test_cleanup_window_delivery_mutation.lua

--- ==============================================================================
--- MODULE: Configuration Cleanup Window Delivery
--- DESCRIPTION:
--- Response delivery and its failure reporting in settings/ui/cleanup.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.cleanup_window.fixture")
local with_host = Fixture.with_host
local messages = Fixture.messages
local request = Fixture.request

local function register_state_cases()
	helpers.it("delivers the encoded state to the page", function()
		with_host(function(host, world)
			host.open({})
			local state = { session = "s1", keys = { "a" } }
			world.encoded = '{"keys":{}}'
			request(world, { action = "scan" }, state)
			helpers.assert_true(world.encodes[1] == state)
			helpers.assert_eq(world.scripts[1].code,
				'if(window.receiveConfigCleanup)window.receiveConfigCleanup({"keys":{}})')
			helpers.assert_true(world.scripts[1].view == world.views[1])
			world.scripts[1].done("value", nil)
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)

	helpers.it("encodes an empty key list as a JSON array, once", function()
		with_host(function(host, world)
			host.open({})
			world.encoded = '{"keys" : {},"other":{"keys":{}}}'
			request(world, { action = "scan" }, { keys = {} })
			helpers.assert_eq(world.scripts[1].code,
				'if(window.receiveConfigCleanup)window.receiveConfigCleanup({"keys":[],"other":{"keys":{}}})')
			world.encoded = '{"keys":{}}'
			request(world, { action = "scan" }, { keys = "none" })
			helpers.assert_true(world.scripts[2].code:find('({"keys":{}})', 1, true) ~= nil)
		end)
	end)

	helpers.it("sends nothing for a non-table state", function()
		with_host(function(host, world)
			host.open({})
			request(world, { action = "scan" }, "text")
			request(world, { action = "scan" }, nil)
			helpers.assert_eq(world.scripts, {})
			helpers.assert_eq(world.encodes, {})
		end)
	end)

	helpers.it("sends nothing before the native window exists or after it closed", function()
		with_host(function(host, world)
			world.show = function(options)
				request(world, { action = "scan" }, { session = "early" })
				local view = world.new_view()
				options.on_webview_created(view)
				return view
			end
			host.open({})
			helpers.assert_eq(world.encodes, {})
			world.encode = function()
				world.shown[1].on_close()
				return "{}"
			end
			request(world, { action = "scan" }, { session = "s" })
			helpers.assert_eq(world.scripts, {})
		end)
	end)
end

local function register_failure_cases()
	helpers.it("reports each delivery failure category once per window", function()
		with_host(function(host, world)
			host.open({})
			world.encode = function() error("cannot encode") end
			request(world, { action = "scan" }, {})
			request(world, { action = "scan" }, {})
			world.encode = function() return nil end
			request(world, { action = "scan" }, {})
			helpers.assert_eq(messages(world, "error"),
				{ "Configuration cleanup response encoding failed; repeats suppressed for this window." })
			helpers.assert_eq(world.scripts, {})
			world.encode = nil
			world.evaluate = function() return nil end
			request(world, { action = "scan" }, {})
			world.evaluate = function() error("native refused") end
			request(world, { action = "scan" }, {})
			helpers.assert_eq(messages(world, "error"), {
				"Configuration cleanup response encoding failed; repeats suppressed for this window.",
				"Configuration cleanup response submission refused; repeats suppressed for this window.",
				"Configuration cleanup response submission raised; repeats suppressed for this window.",
			})
		end)
	end)

	helpers.it("reports an asynchronous execution failure from the accepted page only", function()
		with_host(function(host, world)
			host.open({})
			request(world, { action = "scan" }, {})
			local done = world.scripts[1].done
			done(nil, "script-failed")
			done(nil, "script-failed")
			helpers.assert_eq(messages(world, "error"),
				{ "Configuration cleanup response execution failed; repeats suppressed for this window." })
		end)
	end)

	helpers.it("ignores a second completion of one delivery", function()
		with_host(function(host, world)
			host.open({})
			request(world, { action = "scan" }, {})
			local done = world.scripts[1].done
			done(nil, nil)
			done(nil, "script-failed")
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)

	helpers.it("ignores the completion of a refused submission or a closed window", function()
		with_host(function(host, world)
			host.open({})
			world.evaluate = function() return false end
			request(world, { action = "scan" }, {})
			world.scripts[1].done(nil, "script-failed")
			helpers.assert_eq(#messages(world, "error"), 1)
			world.evaluate = nil
			request(world, { action = "scan" }, {})
			world.shown[1].on_close()
			world.scripts[2].done(nil, "script-failed")
			helpers.assert_eq(#messages(world, "error"), 1)
		end)
	end)
end

local function register_closed_page_cases()
	helpers.it("delivers nothing and reports nothing once the page closed itself", function()
		with_host(function(host, world)
			host.open({})
			request(world, { action = "scan" }, {})
			local done = world.scripts[1].done
			world.encode = function()
				world.handle = function() return nil end
				world.bridge({ body = { action = "close", session = "" } })
				return "{}"
			end
			request(world, { action = "scan" }, {})
			helpers.assert_eq(#world.scripts, 1, "a state encoded across a close is dropped")
			done(nil, "script-failed")
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)

	helpers.it("closes once when the page close arrives after the native close", function()
		with_host(function(host, world)
			host.open({})
			world.handle = function() world.shown[1].on_close() end
			world.bridge({ body = { action = "close", session = "" } })
			helpers.assert_eq(world.sessions[1].closed, 1)
			helpers.assert_eq(#world.releases, 1)
		end)
	end)

	helpers.it("logs a response that raises outside the guarded native calls", function()
		with_host(function(host, world)
			host.open({})
			world.encoded = '{"keys":{}}'
			local state = setmetatable({}, { __index = function(_, key)
				if key == "keys" then error("state broke") end
			end })
			request(world, { action = "scan" }, state)
			local errors = messages(world, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("^Configuration cleanup response failed: ") ~= nil, errors[1])
			helpers.assert_true(errors[1]:find("state broke", 1, true) ~= nil, errors[1])
			helpers.assert_eq(errors[1]:sub(-1), ".")
		end)
	end)
end

helpers.describe("cleanup window delivery", function()
	register_state_cases()
	register_failure_cases()
	register_closed_page_cases()
end)
