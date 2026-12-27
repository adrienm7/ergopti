--- tests/unit/keyboard/engine/runtime_owner/test_owner_guardian_notice.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Guardian Notice And Token
--- DESCRIPTION:
--- The exact notices, log lines and click answers of
--- keyboard/adapters/runtime/guardian_notice.lua, the dependencies it refuses to
--- do without, and the answers of keyboard/adapters/runtime/token_reuse.lua.
---
--- ROOT CAUSE ENCODED: the remaps stay inert while the background helper is held
--- by macOS. A notice that is not sent, or a cause not logged, hides why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Notice = require("keyboard.adapters.runtime.guardian_notice")
local TokenReuse = require("keyboard.adapters.runtime.token_reuse")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.test_guardian"
local SETTINGS_FAILED = { "text:karabiner.guardian_settings_open_failed", nil, "error" }

--- Builds the dependencies over a world that records them.
--- @return table deps
--- @return table world
local function fake()
	local world = { sent = {}, clicks = {}, lines = {}, offers = 0, delivers = true, opens = true, accepts = true }
	local function opener(name)
		return function(done)
			world.opened = name
			done(world.opens, world.opens == true and "opened" or "exit 1")
			return world.accepts
		end
	end
	local function log(variant)
		return function(channel, message, ...)
			helpers.assert_eq(channel, LOG)
			world.lines[#world.lines + 1] = { variant, string.format(message, ...) }
		end
	end
	return {
		notify = function(message, body, kind, on_click)
			world.sent[#world.sent + 1] = { message, body, kind }
			world.clicks[#world.clicks + 1] = on_click
			return world.delivers, world.delivers ~= true and "no notification center" or nil
		end,
		text = function(key) return "text:" .. key end,
		open_settings = opener("approval"),
		open_login_items = opener("login items"),
		present_approval = function() world.offers = world.offers + 1; return world.presents end,
		logger = { info = log("info"), warn = log("warn"), error = log("error") },
		log = LOG,
	}, world
end

--- Asserts the log lines written so far, by variant and fact, then forgets them.
--- @param world table World.
--- @param expected table List of { variant, facts... }.
local function assert_lines(world, expected)
	helpers.assert_eq(#world.lines, #expected, "number of log lines")
	for index, line in ipairs(expected) do
		helpers.assert_eq(world.lines[index][1], line[1])
		for fact = 2, #line do helpers.assert_contains(world.lines[index][2], line[fact]) end
	end
	world.lines = {}
end

local CASES = {
	{ status = "requires_approval", sent = { "text:karabiner.guardian_approval_required", nil, "warning" },
		opened = "approval", delivered = { { "warn", "awaits", "user notified" } } },
	{ status = "unavailable", sent = { "text:karabiner.guardian_unavailable", nil, "error" }, opened = "login items",
		delivered = { { "error", "'unavailable'" }, { "info", "unavailable", "user notified" } } },
}

helpers.describe("guardian notice: each blocking status", function()
	for _, case in ipairs(CASES) do
		helpers.it("announces " .. case.status .. " and opens its settings on a click", function()
			local deps, world = fake()
			local notice = Notice.new(deps)
			helpers.assert_eq(notice.observe(case.status), true)
			helpers.assert_eq(world.sent, { case.sent })
			assert_lines(world, case.delivered)
			helpers.assert_eq(world.clicks[1](), true)
			helpers.assert_eq({ world.opened, #world.sent, #world.lines }, { case.opened, 1, 0 })
			world.accepts = "yes"
			helpers.assert_eq(world.clicks[1](), false, "only true is an accepted opening")
		end)

		helpers.it("says so when the settings of " .. case.status .. " do not open", function()
			local deps, world = fake()
			Notice.new(deps).observe(case.status)
			world.lines, world.opens, world.accepts = {}, "yes", false
			helpers.assert_eq(world.clicks[1](), false)
			helpers.assert_eq(world.sent[2], SETTINGS_FAILED)
			assert_lines(world, { { "error", "Could not open Login Items settings", "exit 1" } })
		end)

		helpers.it("tries again after an undelivered " .. case.status .. " notice, and logs why", function()
			local deps, world = fake()
			local notice = Notice.new(deps)
			for _, answer in ipairs({ false, "yes" }) do
				world.delivers = answer
				world.lines = {}
				helpers.assert_eq(notice.observe(case.status), false)
				helpers.assert_eq(world.lines[#world.lines],
					{ "error", "Guardian '" .. case.status .. "' notice was not delivered: no notification center." })
			end
			world.delivers = true
			helpers.assert_eq(notice.observe(case.status), true)
			helpers.assert_eq(#world.sent, 3)
		end)
	end
end)

helpers.describe("guardian notice: one episode", function()
	helpers.it("answers false for a known episode, an unknown status and a helper that runs", function()
		local deps, world = fake()
		local notice = Notice.new(deps)
		helpers.assert_eq({ notice.observe("ready"), notice.observe(nil), notice.observe("unavailable") }, { false, false, true })
		helpers.assert_eq({ notice.observe("unavailable"), notice.observe(nil), notice.observe("unavailable") },
			{ false, false, false })
		helpers.assert_eq({ notice.observe("ready"), notice.observe("unavailable") }, { false, true })
		helpers.assert_eq(#world.sent, 2)
	end)

	helpers.it("logs the unregistered helper once per episode, whatever came between", function()
		local deps, world = fake()
		world.delivers = false
		local notice = Notice.new(deps)
		--- Counts the lines that name the registration.
		local function named()
			local total = 0
			for _, line in ipairs(world.lines) do
				if line[2]:find("is not registered", 1, true) then total = total + 1 end
			end
			return total
		end
		notice.observe("unavailable")
		notice.observe("unavailable")
		helpers.assert_eq(named(), 1)
		notice.observe("requires_approval")
		notice.observe("unavailable")
		helpers.assert_eq(named(), 2, "another cause in between opens a new episode")
		notice.observe("ready")
		notice.observe("unavailable")
		helpers.assert_eq(named(), 3)
	end)

	helpers.it("sends no banner once the steps took the approval, and one when they decline", function()
		local deps, world = fake()
		world.presents = true
		local notice = Notice.new(deps)
		helpers.assert_eq({ notice.observe("requires_approval"), notice.observe("requires_approval") }, { true, false })
		helpers.assert_eq({ world.offers, #world.sent }, { 1, 0 })
		assert_lines(world, { { "warn", "awaits", "steps shown" } })
		notice.observe("ready")
		world.presents = "yes"
		helpers.assert_eq(notice.observe("requires_approval"), true)
		helpers.assert_eq({ world.offers, #world.sent }, { 2, 1 })
	end)

	helpers.it("names every dependency, at the caller's line, when one is missing", function()
		for _, name in ipairs({ "notify", "text", "open_settings", "open_login_items", "present_approval", "logger", "log" }) do
			local deps = fake()
			deps[name] = nil
			local failure = helpers.assert_throws(function() Notice.new(deps) end, name)
			helpers.assert_contains(failure, "notify, text, open_settings, open_login_items, present_approval,"
				.. " logger and log are required")
			helpers.assert_contains(failure, "test_owner_guardian_notice.lua:")
		end
		Scope.raises("logger and log are required", function() Notice.new(nil) end)
	end)
end)

helpers.describe("lease token reuse: its decision", function()
	helpers.it("names the first reason that forbids the reuse", function()
		helpers.assert_eq({ TokenReuse.decide({ unaccounted_writers = 3 }) }, { "fresh", "first-generation" })
		helpers.assert_eq({ TokenReuse.decide({ previous_token = "a", unaccounted_writers = 1 }) },
			{ "fresh", "writers-unaccounted" })
		helpers.assert_eq({ TokenReuse.decide({ previous_token = "a", unaccounted_writers = 0 }) },
			{ "fresh", "tombstone-monotone" })
	end)

	helpers.it("refuses to decide without the writer count, at the caller's line", function()
		for _, facts in ipairs({ "text", {}, { unaccounted_writers = "0" } }) do
			local failure = helpers.assert_throws(function() TokenReuse.decide(facts) end)
			helpers.assert_contains(failure, "needs the unaccounted writer count")
			helpers.assert_contains(failure, "test_owner_guardian_notice.lua:")
		end
	end)
end)
