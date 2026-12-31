--- tests/unit/ai/engine/agent/test_connectors_stop_points.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors, A Stop At Every Point
--- DESCRIPTION:
--- The daemon can stop while the system answers one step of an action. From that
--- point the action reads nothing more, asks the system nothing more, logs
--- nothing more and tells its caller nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local config = World.config

--- Runs body with a connector whose boundaries, action fields, configuration
--- fields and log lines are all traced, and which stops at one of them.
--- @param case table { at, after, overrides }: stops at the first `at` seen once `after` was.
--- @param body function body(connectors, trace, traced_fields, done)
local function with_stop(case, body)
	local trace = { armed = false, later = nil, passed = false, outcomes = {} }
	local Connectors
	local function note(name)
		if trace.later then
			-- The stop itself deletes the temporary files: that is not the action.
			if name ~= "remove" then trace.later[#trace.later + 1] = name end
			return
		end
		if not trace.armed then return end
		if name == case.at and (trace.passed or not case.after) then
			trace.later = {}
			Connectors.shutdown()
		elseif name == case.after then trace.passed = true end
	end
	local function traced_fields(prefix, source)
		return setmetatable({}, { __index = function(_, key) note(prefix .. key); return source[key] end })
	end
	local deps, world = World.fakes(case.overrides)
	for name, boundary in pairs(deps) do
		deps[name] = function(...) note(name); return boundary(...) end
	end
	trace.world = world
	World.patched({
		{ Logger, "info", function() note("info") end },
		{ Logger, "warn", function() note("warn") end },
	}, function()
		World.with_connectors(deps, function(module, outcomes, done)
			Connectors, trace.outcomes = module, outcomes
			body(module, trace, traced_fields, done)
		end)
	end)
end

--- Boundaries and log lines only: a step may finish reading what it began to read.
local function without_reads(names)
	local kept = {}
	for _, name in ipairs(names) do
		if not name:find("^action%.") and not name:find("^config%.") then kept[#kept + 1] = name end
	end
	return kept
end

--- Stops one action at the case's point and checks nothing followed.
local function assert_stops(case)
	with_stop(case, function(Connectors, trace, traced_fields, done)
		if case.before then case.before(Connectors, trace) end
		trace.armed = true
		local accepted = Connectors.run(traced_fields("config.", config()), traced_fields("action.", case.action), done)
		assert(trace.later, "the action never reached its stop point")
		helpers.assert_eq(case.may_read and without_reads(trace.later) or trace.later, {})
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(trace.outcomes, {})
		helpers.assert_true(Connectors.shutdown())
	end)
end





-- ==============================
-- ==============================
-- ======= 1/ Stop points =======
-- ==============================
-- ==============================

local REMINDER = World.REMINDER
local MAIL = { type = "mail", subject = "Sujet", body = "Bonjour", to = { "a@example.org" } }
local HYPHEN_MAIL = { type = "mail", body = "Bonjour", to = { "-a@example.org" } }
local TOOL = { type = "shortcut", name = "tool", input = "text" }
local NO_XDG_EMAIL = { has_command = function() return false end }
local ODD_NAME = { list_executables = function() return { "tool", "bad\255" } end }

--- Leaves one calendar file waiting for the next action to delete it.
local function hand_over_one_file(Connectors, trace)
	assert(Connectors.run(config(), REMINDER, function() end))
	trace.world.runs[1].operation.answer({ ok = true, code = 0 })
end

helpers.describe("agent connectors: a stop during a calendar action", function()
	for _, case in ipairs({
		{ name = "its type is read", at = "action.type" },
		{ name = "an earlier file is deleted", at = "remove", before = hand_over_one_file },
		{ name = "its identifier is drawn", at = "random_hex" },
		{ name = "its stamp is taken", at = "utc_stamp", may_read = true },
		{ name = "its folder is created", at = "private_dir" },
		{ name = "its file is named", at = "action.type", after = "private_dir" },
		{ name = "its file is written", at = "write_file" },
		{ name = "its opening is logged", at = "info" },
	}) do
		case.action = REMINDER
		helpers.it("ends it while " .. case.name, function() assert_stops(case) end)
	end
end)

helpers.describe("agent connectors: a stop during a mail action", function()
	for _, case in ipairs({
		{ name = "its type is read", at = "action.type", action = MAIL },
		{ name = "xdg-email is looked for", at = "has_command", action = MAIL },
		{ name = "its body is read", at = "action.body", action = MAIL, may_read = true },
		{ name = "its opening is logged", at = "info", action = MAIL },
		{ name = "the link of a hyphen address is built", at = "action.body", action = HYPHEN_MAIL },
		{ name = "its link is built without xdg-email", at = "action.body", action = MAIL, overrides = NO_XDG_EMAIL },
		{ name = "its link is logged without xdg-email", at = "info", action = MAIL, overrides = NO_XDG_EMAIL },
	}) do
		helpers.it("ends it while " .. case.name, function() assert_stops(case) end)
	end
end)

helpers.describe("agent connectors: a stop during a tool action", function()
	for _, case in ipairs({
		{ name = "its name is read", at = "action.name" },
		{ name = "the time is read", at = "clock" },
		{ name = "the tools folder is located", at = "tools_dir" },
		{ name = "the tools are listed", at = "list_executables" },
		{ name = "the tools limit is read", at = "config.max_tools" },
		{ name = "an odd name of the fresh listing is logged", at = "warn", after = "warn", overrides = ODD_NAME },
		{ name = "its folder is located", at = "tools_dir", after = "action.input" },
		{ name = "its start is logged", at = "info" },
	}) do
		case.action = TOOL
		helpers.it("ends it while " .. case.name, function() assert_stops(case) end)
	end
end)

helpers.describe("agent connectors: after a stop", function()
	for _, at in ipairs({ "clock", "tools_dir", "list_executables", "config.max_tools" }) do
		helpers.it("offers no tool when the stop came at " .. at, function()
			with_stop({ at = at }, function(Connectors, trace, traced_fields)
				trace.armed = true
				helpers.assert_eq(Connectors.tools(traced_fields("config.", config())), {})
				helpers.assert_eq(trace.later, {})
			end)
		end)
	end

	helpers.it("offers no tool from a list read before the stop", function()
		with_stop({ at = "clock" }, function(Connectors, trace)
			helpers.assert_eq(Connectors.tools(config()), { "tool" })
			trace.armed = true
			helpers.assert_eq(Connectors.tools(config()), {})
		end)
	end)

	helpers.it("asks the system nothing for a tools list or an action", function()
		with_stop({}, function(Connectors, trace, traced_fields, done)
			Connectors.shutdown()
			trace.later = {}
			helpers.assert_eq(Connectors.tools(traced_fields("config.", config())), {})
			helpers.assert_eq(Connectors.run(traced_fields("config.", config()), traced_fields("action.", MAIL), done), false)
			helpers.assert_eq(trace.later, {})
			helpers.assert_eq(trace.outcomes, {})
		end)
	end)

	helpers.it("refuses even an incomplete request quietly", function()
		World.with_connectors((World.fakes()), function(Connectors)
			Connectors.shutdown()
			helpers.assert_eq(Connectors.run(config(), nil, nil), false)
		end)
	end)
end)
