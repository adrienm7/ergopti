--- tests/unit/core/logger/adapters/transport/test_start_sessions.lua

--- ==============================================================================
--- MODULE: Log Transport Session Transition Tests
--- DESCRIPTION:
--- A refused start aborts the boot and its text is what the user and the support
--- report read. The persisted session transition is proved here.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")

local each = Driver.each

local COMMITTED = "ergopti.logger.transport_session"

local PENDING = "ergopti.logger.transport_pending_session"

--- Starts over a settings store; returns the answer and the store.
local function start_with(context, store, session)
	context.hs.settings = {
		get = function(key) return store[key] end,
		set = function(key, value) store[key] = value end,
		clear = function(key) store[key] = nil return true end,
	}
	context.options.session = session
	return context:start()
end

helpers.describe("log transport sessions", function()
	helpers.it("commits the new session, names the previous one and clears the transition", function()
		each({ {}, { previous = "old-session_1" } }, function(context, case)
			local store = { [COMMITTED] = case.previous }
			helpers.assert_eq({ start_with(context, store, Fixture.SESSION) }, { true })
			helpers.assert_eq(store, { [COMMITTED] = Fixture.SESSION })
			helpers.assert_eq(context.state.preflight_request.previous_session, case.previous)
		end)
	end)

	helpers.it("resumes a pending transition, or clears one already committed", function()
		each({
			{ store = { [PENDING] = { current = "next", previous = "" } }, session = "next" },
			{ store = { [COMMITTED] = "old", [PENDING] = { current = "next", previous = "old" } }, session = "next",
				previous = "old" },
			{ store = { [COMMITTED] = "old", [PENDING] = { current = "old", previous = "older" } },
				session = Fixture.SESSION, previous = "old" },
		}, function(context, case)
			-- The fixture answers with the requested session, so only the store decides it.
			helpers.assert_eq({ start_with(context, case.store, Fixture.SESSION) }, { true })
			helpers.assert_eq({ context.state.preflight_request.session, context.state.preflight_request.previous_session },
				{ case.session, case.previous })
			helpers.assert_eq(case.store, { [COMMITTED] = case.session })
		end)
	end)

	helpers.it("refuses a persisted session it cannot trust", function()
		local malformed = "logger pending session is malformed"
		each({
			{ { [COMMITTED] = "" }, "logger committed session is malformed" },
			{ { [COMMITTED] = 5 }, "logger committed session is malformed" },
			{ { [COMMITTED] = "a b" }, "logger committed session is malformed" },
			{ { [COMMITTED] = string.rep("s", 129) }, "logger committed session is malformed" },
			{ { [PENDING] = "next" }, malformed }, { { [PENDING] = { current = "a b", previous = "" } }, malformed },
			{ { [PENDING] = { current = "next" } }, malformed },
			{ { [COMMITTED] = "old", [PENDING] = { current = "next", previous = "other" } },
				"logger pending session transition has an invalid predecessor" },
			{ { [COMMITTED] = "old", [PENDING] = { current = "next", previous = "" } },
				"logger pending session transition has an invalid predecessor" },
			{ { [COMMITTED] = Fixture.SESSION }, "cannot allocate a unique logger transport session" },
		}, function(context, case)
			helpers.assert_eq({ start_with(context, case[1], Fixture.SESSION) }, { false, case[2] })
			helpers.assert_eq(context.state.bootstrap_new_calls, 0)
		end)
	end)
end)

helpers.describe("log transport session allocation", function()
	helpers.it("allocates a session from the native identifier when none is given", function()
		each({
			{ uuid = function() return "AB-12_{x}" end, session = "AB-12_x" },
			{ uuid = function() return string.rep("u", 128) end, session = string.rep("u", 128) },
			{ uuid = function() return string.rep("u", 129) end }, { uuid = function() return "{}" end },
			{ uuid = function() return 5 end }, { uuid = function() error("no uuid") end }, {},
		}, function(context, case)
			context.hs.host = { uuid = case.uuid }
			local started, detail = start_with(context, {}, case.uuid == nil and "not valid!" or nil)
			if case.session then
				helpers.assert_eq({ started, detail, context.state.preflight_request.session }, { true, nil, case.session })
			else
				helpers.assert_eq({ started, detail }, { false, "cannot allocate a unique logger transport session" })
			end
		end)
		each({ {} }, function(context)
			context.hs.host = nil
			helpers.assert_eq({ start_with(context, {}, nil) },
				{ false, "cannot allocate a unique logger transport session" })
		end)
	end)
end)

--- Settings double whose operation on one key misbehaves.
local function faulty(context, store, fault)
	local settings = {}
	for name, native in pairs({
		get = function(key) return store[key] end,
		set = function(key, value) store[key] = value end,
		clear = function(key) store[key] = nil return true end,
	}) do
		settings[name] = function(key, value)
			if fault.on == name and fault.key == key and (fault.after or 0) <= (fault.seen or 0) then
				return fault.act(key, value, store)
			end
			if fault.on == name and fault.key == key then fault.seen = (fault.seen or 0) + 1 end
			return native(key, value)
		end
	end
	context.hs.settings = settings
end

local function raise() error("settings") end

local function refuse() return false end

local function lose() end

helpers.describe("log transport session persistence", function()
	helpers.it("proves every persisted transition by reading it back", function()
		local pending = "logger pending session could not be persisted exactly"
		local committed = "logger committed session could not be persisted exactly"
		local cleared = "logger pending session could not be cleared after native ACK"
		each({
			{ { on = "get", key = COMMITTED, act = raise }, "logger committed session is unreadable" },
			{ { on = "get", key = PENDING, act = raise }, "logger pending session is unreadable" },
			{ { on = "get", key = PENDING, act = raise, after = 1 }, pending },
			{ { on = "set", key = PENDING, act = raise }, pending }, { { on = "set", key = PENDING, act = refuse }, pending },
			{ { on = "set", key = PENDING, act = lose }, pending },
			{ { on = "set", key = PENDING, act = function(key, value, store)
				store[key] = { current = value.current, previous = "other" }
			end }, pending },
			{ { on = "set", key = PENDING, act = function(key, value, store)
				store[key] = { current = "other", previous = value.previous }
			end }, pending },
			{ { on = "set", key = PENDING, act = function(key, value, store)
				store[key] = value
				return false
			end }, pending },
			{ { on = "set", key = COMMITTED, act = lose }, committed }, { { on = "set", key = COMMITTED, act = raise }, committed },
			{ { on = "get", key = COMMITTED, act = raise, after = 1 }, committed },
			{ { on = "clear", key = PENDING, act = lose }, cleared },
			{ { on = "clear", key = PENDING, act = function(key, _, store) store[key] = nil return false end }, cleared },
			{ { on = "clear", key = PENDING, act = function(key, _, store) store[key] = nil error("late") end }, cleared },
		}, function(context, case)
			faulty(context, {}, case[1])
			helpers.assert_eq({ context:start() }, { false, case[2] })
			helpers.assert_eq({ context.state.new_calls, context.state.every_calls }, { 0, 0 })
		end)
		each({ {} }, function(context)
			faulty(context, { [COMMITTED] = "old", [PENDING] = { current = "old", previous = "" } },
				{ on = "clear", key = PENDING, act = lose })
			helpers.assert_eq({ context:start() }, { false, "committed logger session residue could not be cleared" })
		end)
	end)
end)

return true
