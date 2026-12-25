--- tests/unit/onboarding/test_bridge_page_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Page Ownership Tests
--- DESCRIPTION:
--- Pins which messages and pushes reach a wizard page that was replaced,
--- closed or handed to another window while its ownership is being read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Picker = require("settings.ui.dir_picker")
local with_field = Fixture.with_field
local with_locales, FR = Fixture.with_locales, Fixture.FR

--- A manager whose epoch reads and liveness answers run a hook by call number.
local function paged()
	local state, seen = Fixture.state()
	local page = { reads = 0, checks = 0, epoch = 3, live = true }
	local manager = state.webview_manager
	manager.current_epoch = function(app)
		assert(app == "onboarding")
		page.reads = page.reads + 1
		if page.on_read then
			local answer = page.on_read(page.reads)
			if answer ~= nil then return answer end
		end
		return page.epoch
	end
	manager.page_current = function(app, epoch)
		assert(app == "onboarding" and epoch == 3)
		page.checks = page.checks + 1
		if page.on_check then page.on_check(page.checks) end
		return page.live
	end
	return state, seen, page, manager
end

local CONTEXT = { app_name = "onboarding", epoch = 3 }
local METRICS = { action = "resolveMetricsPath", request = 1 }

local function copy(source)
	local target = {}
	for key, value in pairs(source) do target[key] = value end
	return target
end

local function served_cases()
	helpers.it("serves the live page, and any caller that carries no epoch", function()
		local bridge = Fixture.bridge()
		local state = paged()
		helpers.assert_eq(bridge.on_message(METRICS, state, CONTEXT).pushed, true)
		helpers.assert_eq(bridge.on_message(METRICS, state, {}).pushed, true)
		helpers.assert_eq(bridge.on_message({ action = "registerGesturesAuto" }, {}, {}), { supported = false })
	end)

	helpers.it("serves a ready page without a liveness method", function()
		local bridge = Fixture.bridge()
		local state, seen, _, manager = paged()
		manager.page_current = nil
		state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
		state.tap_hold_loader = { key_report = function() return { keys = {} } end }
		local result = bridge.on_message({ action = "ready" }, state, CONTEXT)
		-- The push itself needs no liveness method for the ready page either.
		helpers.assert_eq(result.pushed, true)
		helpers.assert_eq(#seen.pushes, 1)
	end)

	helpers.it("never asks a swapped liveness method about its page", function()
		local bridge = Fixture.bridge()
		local state, seen, page, manager = paged()
		local original = manager.page_current
		page.on_read = function(n) if n == 1 then manager.page_current = function() return true end end end
		page.on_check = function() manager.page_current = original end
		helpers.assert_nil(bridge.on_message(METRICS, state, CONTEXT))
		helpers.assert_eq(page.checks, 0)
		helpers.assert_eq(seen.pushes, {})
	end)

	helpers.it("drops a message of another window, epoch or manager", function()
		local bridge = Fixture.bridge()
		local function dropped(arrange, context)
			local state, seen, page, manager = paged()
			arrange(state, page, manager)
			helpers.assert_nil(bridge.on_message(METRICS, state, context or CONTEXT))
			helpers.assert_eq(seen.pushes, {})
		end
		dropped(function() end, { app_name = "other", epoch = 3 })
		dropped(function(_, _, manager) manager.current_epoch = nil end)
		dropped(function(_, page) page.epoch = 4 end)
		dropped(function(_, page) page.on_read = function() error("gone") end end)
		dropped(function(_, _, manager) manager.page_current = nil end)
		dropped(function(_, page) page.live = false end)
		dropped(function(_, page) page.live = "yes" end)
		dropped(function(_, page) page.on_check = function() error("gone") end end)
		dropped(function(state, page)
			state.webview_manager = nil
			page.epoch = 3
		end)
	end)
end

helpers.describe("onboarding bridge served pages", served_cases)

local function replaced_cases()
	helpers.it("drops a page replaced while its ownership is being read", function()
		local bridge = Fixture.bridge()
		local function dropped(action, arrange)
			local state, seen, page, manager = paged()
			arrange(state, page, manager)
			helpers.assert_nil(bridge.on_message({ action = action, request = 1 }, state, CONTEXT))
			helpers.assert_eq(seen.pushes, {})
		end
		-- The ready action has no later liveness check to catch these.
		dropped("ready", function(state, page, manager)
			page.on_read = function(n) if n == 1 then state.webview_manager = copy(manager) end end
		end)
		dropped("ready", function(_, page, manager)
			page.on_read = function(n) if n == 1 then manager.current_epoch = function() return 3 end end end
		end)
		dropped("ready", function(_, page) page.on_read = function() return 4 end end)
		-- A swap the reread alone would not see: it is undone before the reread ends.
		dropped("resolveMetricsPath", function(_, page, manager)
			local original = manager.page_current
			page.on_check = function(n) if n == 1 then manager.page_current = function() return true end end end
			page.on_read = function(n) if n == 2 then manager.page_current = original end end
		end)
		dropped("resolveMetricsPath", function(_, page, manager)
			local original = manager.current_epoch
			page.on_check = function(n) if n == 1 then manager.current_epoch = function() return 3 end end end
			page.on_read = function(n) if n == 2 then manager.current_epoch = original end end
		end)
		dropped("resolveMetricsPath", function(_, page)
			page.on_read = function(n) if n == 2 then return 4 end end
		end)
		dropped("resolveMetricsPath", function(_, page)
			page.on_read = function(n) if n == 2 then error("gone") end end
		end)
		dropped("resolveMetricsPath", function(state, page, manager)
			page.on_read = function(n) if n == 2 then state.webview_manager = copy(manager) end end
		end)
		dropped("resolveMetricsPath", function(_, page, manager)
			page.on_read = function(n) if n == 2 then manager.current_epoch = function() return 3 end end end
		end)
		dropped("resolveMetricsPath", function(_, page, manager)
			page.on_read = function(n) if n == 2 then manager.page_current = function() return true end end end
		end)
	end)

	helpers.it("rechecks the page before and after encoding a push", function()
		local bridge = Fixture.bridge()
		-- Reads 3-4 guard the push before encoding, 5-6 after it.
		for _, stale in ipairs({ 3, 5 }) do
			local state, seen, page = paged()
			page.on_read = function(n) if n == stale then return 4 end end
			helpers.assert_eq(bridge.on_message(METRICS, state, CONTEXT).pushed, false)
			helpers.assert_eq(seen.pushes, {})
		end
	end)

	helpers.it("stops reading epochs once the manager itself was replaced", function()
		local bridge = Fixture.bridge()
		local state, _, page, manager = paged()
		state.config_paths.metrics_path = function()
			state.webview_manager = copy(manager)
			return "/virtual/m"
		end
		helpers.assert_eq(bridge.on_message(METRICS, state, CONTEXT).pushed, false)
		helpers.assert_eq(page.reads, 2)
	end)
end

helpers.describe("onboarding bridge replaced pages", replaced_cases)

local function recheck_cases()
	helpers.it("does not retitle a replaced page", function()
		local bridge = Fixture.bridge()
		local state, seen, page, manager = paged()
		local titles = 0
		manager.set_title = function() titles = titles + 1; return true end
		manager.eval_js = function(app, code)
			seen.pushes[#seen.pushes + 1] = { app = app, code = code }
			page.epoch = 4
			return true
		end
		with_locales({ fr = FR }, function()
			helpers.assert_eq(bridge.on_message({ action = "previewLocale", locale = "fr" }, state, CONTEXT),
				{ pushed = true, titled = false })
		end)
		helpers.assert_eq(titles, 0)
	end)

	helpers.it("publishes no folder choice to a replaced page", function()
		local bridge = Fixture.bridge()
		local state, seen, page = paged()
		state.shell = {}
		with_field(Picker, "pick", function() page.epoch = 4; return "/virtual/p" end, function()
			helpers.assert_eq(bridge.on_message({ action = "pickConfigDir" }, state, CONTEXT), { picked = false })
		end)
		helpers.assert_eq(seen.pushes, {})
	end)
end

helpers.describe("onboarding bridge push rechecks", recheck_cases)
