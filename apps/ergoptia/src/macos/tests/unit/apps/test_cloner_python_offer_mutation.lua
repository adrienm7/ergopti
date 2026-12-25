--- tests/unit/apps/test_cloner_python_offer_mutation.lua

--- ==============================================================================
--- MODULE: App Cloner Python Offer Mutation Guards
--- DESCRIPTION:
--- Exact environment, argument guards, dialog texts, install outcomes and log
--- lines of apps/ui/cloner_python_offer.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "apps.ui.cloner_python_offer", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"core.ui.engine.dialog_util", "core.timing.engine.deferred_work", "core.ui.engine.notifications" }

local LINK = "/opt/managed/app-cloner/python3"
local ENVIRONMENT = { "ERGOPTI_CLONER_PYTHON=" .. LINK,
	"PATH=/opt/managed/app-cloner:/usr/bin:/bin:/usr/sbin:/sbin" }
local SCOPE = "app_cloner_python_offer"

--- Runs a scenario against a fresh offer over recording ports.
--- @param options table answer, deferred_result, notify_error, dialog_error.
--- @param scenario function fn(offer, world)
local function with_offer(options, scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { lines = {}, alerts = {}, notices = {}, deferred = {}, order = {} }
		local logger = {}
		for _, level in ipairs({ "info", "error" }) do
			logger[level] = function(scope, text, ...)
				world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "t:" .. key end }
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.alerts[#world.alerts + 1] = table.pack(...)
			world.order[#world.order + 1] = "alert"
			if options.dialog_error then error("dialog broke", 0) end
			return options.answer
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
			world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
			if options.deferred_result ~= nil then return options.deferred_result end
			return true
		end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(...)
			world.notices[#world.notices + 1] = table.pack(...)
			if options.notify_error then error("notify broke", 0) end
		end }
		scenario(require("apps.ui.cloner_python_offer"), world)
	end)
end

--- Builds an install owner whose outcome is delivered on demand.
--- @param ready boolean
--- @return table owner
--- @return table calls
local function make_owner(ready)
	local calls = { installs = 0 }
	return {
		ready = function() return ready end,
		link = function() return LINK end,
		install = function(done)
			calls.installs = calls.installs + 1
			calls.done = done
		end,
	}, calls
end





-- ==============================
-- ==============================
-- ======= 1/ Environment =======
-- ==============================
-- ==============================

helpers.describe("cloner offer environment", function()
	helpers.it("builds the interpreter and PATH entries", function()
		with_offer({}, function(offer)
			helpers.assert_eq(offer.ENV, "ERGOPTI_CLONER_PYTHON")
			helpers.assert_eq(offer.environment(LINK), ENVIRONMENT)
		end)
	end)

	helpers.it("refuses anything but an absolute python3 path", function()
		with_offer({}, function(offer)
			for _, link in ipairs({ "python3", "/python3", "opt/x/python3", "/opt/x/python", "/opt/x/python3.11",
				"/opt/x/python3/", "" }) do
				local ok, err = pcall(offer.environment, link)
				helpers.assert_eq(ok, false, link)
				helpers.assert_true(err:find("the managed Python link must be an absolute python3$") ~= nil, err)
			end
			local ok, err = pcall(offer.environment, 3)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:find("the managed Python link must be an absolute python3$") ~= nil, err)
		end)
	end)

	helpers.it("refuses a missing owner or launch", function()
		with_offer({}, function(offer)
			for _, case in ipairs({ { nil, function() end }, { (make_owner(true)), nil }, { "owner", function() end } }) do
				local ok, err = pcall(offer.open, case[1], case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(err:find("app_cloner_python_offer%.open needs an owner and a launch$") ~= nil,
					tostring(err))
			end
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Offer =======
-- ========================
-- ========================

--- Registers the cases of "cloner offer flow" (part 1 of 2).
local function cases_cloner_offer_flow_1()
	helpers.it("launches with the link at once when installed, returning the launch result", function()
		with_offer({}, function(offer, world)
			local owner, calls = make_owner(true)
			local seen = {}
			local result = offer.open(owner, function(environment) seen[#seen + 1] = environment; return "opened" end)
			helpers.assert_eq(result, "opened")
			helpers.assert_eq(seen, { ENVIRONMENT })
			helpers.assert_eq(calls.installs, 0)
			helpers.assert_eq(world.alerts, {})
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("asks with exact texts and opens without the link on a decline", function()
		with_offer({ answer = "t:common.later" }, function(offer, world)
			local owner, calls = make_owner(false)
			local seen = {}
			local result = offer.open(owner, function(environment) seen[#seen + 1] = environment; return "opened" end)
			helpers.assert_eq(result, "opened")
			helpers.assert_eq(seen, { {} })
			helpers.assert_eq(calls.installs, 0)
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(world.alerts[1], table.pack("t:apps.cloner.python_offer.title",
				"t:apps.cloner.python_offer.body", "t:apps.cloner.python_offer.install", "t:common.later",
				"informational"))
			helpers.assert_eq(world.notices, {})
			helpers.assert_eq(world.lines,
				{ { "info", SCOPE, "Managed PyObjC install declined; App Cloner opens without it." } })
		end)
	end)

	helpers.it("announces then installs, and launches only on the result", function()
		with_offer({ answer = "t:apps.cloner.python_offer.install" }, function(offer, world)
			local owner, calls = make_owner(false)
			local seen = {}
			helpers.assert_eq(offer.open(owner, function(environment) seen[#seen + 1] = environment end), nil)
			helpers.assert_eq(calls.installs, 1)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(world.notices, { table.pack("t:apps.cloner.python_offer.installing", nil, "info") })
			helpers.assert_eq(world.lines, { { "info", SCOPE, "Managed PyObjC install accepted for App Cloner." } })
			calls.done(true, LINK)
			helpers.assert_eq(seen, { ENVIRONMENT })
			helpers.assert_eq(world.deferred, {})
		end)
	end)

	helpers.it("logs a failed notice and still installs", function()
		with_offer({ answer = "t:apps.cloner.python_offer.install", notify_error = true }, function(offer, world)
			local owner, calls = make_owner(false)
			offer.open(owner, function() end)
			helpers.assert_eq(calls.installs, 1)
			helpers.assert_eq(world.lines[2], { "error", SCOPE, "The App Cloner Python install notice failed." })
		end)
	end)
end

--- Registers the cases of "cloner offer flow" (part 2 of 2).
local function cases_cloner_offer_flow_2()
	helpers.it("defers the failure dialog, then opens without the link", function()
		with_offer({ answer = "t:apps.cloner.python_offer.install" }, function(offer, world)
			local owner, calls = make_owner(false)
			local seen = {}
			offer.open(owner, function(environment)
				seen[#seen + 1] = environment
				world.order[#world.order + 1] = "launch"
			end)
			calls.done(false, "disk_full")
			helpers.assert_eq(seen, {})
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "app_cloner_python_offer.failure")
			helpers.assert_eq(world.lines[2],
				{ "error", SCOPE, "App Cloner's Python components were not installed: disk_full." })
			world.deferred[1].fn()
			helpers.assert_eq(world.alerts[2], table.pack("t:apps.cloner.python_offer.title",
				"t:apps.cloner.python_offer.failed", "t:common.ok"))
			helpers.assert_eq(seen, { {} })
			helpers.assert_eq(world.order, { "alert", "alert", "launch" })
			helpers.assert_eq(#world.lines, 2)
		end)
	end)

	helpers.it("logs a raising failure dialog and still opens", function()
		local options = { answer = "t:apps.cloner.python_offer.install" }
		with_offer(options, function(offer, world)
			local owner, calls = make_owner(false)
			local seen = {}
			offer.open(owner, function(environment) seen[#seen + 1] = environment end)
			calls.done(false, "x")
			options.dialog_error = true
			world.deferred[1].fn()
			helpers.assert_eq(seen, { {} })
			helpers.assert_eq(world.lines[3],
				{ "error", SCOPE, "The App Cloner Python failure dialog failed: dialog broke." })
		end)
	end)

	helpers.it("opens at once when the dialog cannot be scheduled", function()
		for _, refusal in ipairs({ false, "queued" }) do
			with_offer({ answer = "t:apps.cloner.python_offer.install", deferred_result = refusal },
				function(offer, world)
					local owner, calls = make_owner(false)
					local seen = {}
					offer.open(owner, function(environment) seen[#seen + 1] = environment end)
					calls.done(false, "offline")
					helpers.assert_eq(seen, { {} })
					helpers.assert_eq(world.lines[3],
						{ "error", SCOPE, "The App Cloner Python failure could not be shown (offline)." })
				end)
		end
	end)
end

helpers.describe("cloner offer flow", function()
	cases_cloner_offer_flow_1()
	cases_cloner_offer_flow_2()
end)
