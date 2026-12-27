--- tests/unit/ai/engine/agent/test_connectors_admission_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors, Which Action Runs And What The Log Says
--- DESCRIPTION:
--- A tool runs only when both listings name it, a log line says what was opened
--- without the user's text, and a wrong call is reported where it was made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local REMINDER, MAIL, TOOL = World.REMINDER, World.MAIL, World.TOOL
local config, fakes, with_connectors = World.config, World.fakes, World.with_connectors
local THIS_FILE = debug.getinfo(1, "S").short_src

--- Runs body while collecting "tag message" of every info and warn line.
local function logged(body)
	local lines = {}
	local function keep(tag, format, ...) lines[#lines + 1] = tag .. " " .. string.format(format, ...) end
	World.patched({ { Logger, "info", keep }, { Logger, "warn", keep } }, body)
	return lines
end





-- ================================
-- ================================
-- ======= 1/ Offered tools =======
-- ================================
-- ================================

helpers.describe("agent connectors: a tool named by only one listing", function()
	for _, case in ipairs({
		{ name = "appeared after the offered list", offered = {}, fresh = { "tool" }, listings = 1 },
		{ name = "replaced another offered tool", offered = { "other" }, fresh = { "tool" }, listings = 1 },
		{ name = "was replaced by another tool", offered = { "tool" }, fresh = { "other" }, listings = 2 },
	}) do
		helpers.it("does not run when it " .. case.name, function()
			local listings = 0
			local deps, world = fakes({ list_executables = function()
				listings = listings + 1
				return listings == 1 and case.offered or case.fresh
			end })
			with_connectors(deps, function(Connectors, outcomes, done)
				Connectors.tools(config())
				helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
				helpers.assert_eq(#world.tools, 0)
				helpers.assert_eq(outcomes, { { ok = false, reason = "the tool is no longer in the tools folder" } })
				helpers.assert_eq(listings, case.listings)
			end)
		end)
	end

	helpers.it("is not offered from a listing cut inside its last name", function()
		World.patched({
			{ Shell, "run", function() return true end },
			{ Shell, "exec_checked", function() return true, "a\0b" end },
		}, function()
			local deps = fakes()
			deps.list_executables = nil
			local lines = logged(function()
				with_connectors(deps, function(Connectors) helpers.assert_eq(Connectors.tools(config()), {}) end)
			end)
			helpers.assert_eq(lines, { "ai.engine.agent.connectors The agent's tools could not be listed: "
				.. "the tools listing is incomplete." })
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Log lines =======
-- ============================
-- ============================

helpers.describe("agent connectors: the line of an accepted action", function()
	local LINK = "Opening a mail draft through a mailto: link (xdg-email is not installed)."
	for _, case in ipairs({
		{ name = "a draft with two recipients", email = true,
			action = { type = "mail", body = "secret", to = { "a@example.org", "b@example.org" } },
			line = "Opening a mail draft through xdg-email (2 recipient(s))." },
		{ name = "a draft with no recipient", email = true, action = MAIL,
			line = "Opening a mail draft through xdg-email (0 recipient(s))." },
		{ name = "a mailto: link", email = false, action = MAIL, line = LINK },
		{ name = "a tool with an input", action = { type = "shortcut", name = "tool", input = "secret" },
			line = "Running an agent tool (with an input)." },
		{ name = "a tool without an input", action = TOOL, line = "Running an agent tool (without an input)." },
	}) do
		helpers.it("names " .. case.name .. " and none of the user's text", function()
			local lines = logged(function()
				with_connectors((fakes({ has_command = function() return case.email end })), function(Connectors, _, done)
					helpers.assert_true(Connectors.run(config(), case.action, done))
				end)
			end)
			helpers.assert_eq(lines, { "ai.engine.agent.connectors " .. case.line })
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 3/ Shipped boundaries =======
-- =====================================
-- =====================================

helpers.describe("agent connectors: the shipped mail choice", function()
	for _, case in ipairs({
		{ name = "with xdg-email", available = { "xdg-email" }, program = "xdg-email" },
		{ name = "without xdg-email", available = {}, program = "xdg-open" },
	}) do
		helpers.it("opens a draft with " .. case.program .. " " .. case.name, function()
			local asked = {}
			local deps, world = fakes()
			deps.has_command = nil
			World.patched({ { Shell, "has_command", function(name)
				asked[#asked + 1] = name
				return case.available[1] == name
			end } }, function()
				with_connectors(deps, function(Connectors, _, done) Connectors.run(config(), MAIL, done) end)
			end)
			helpers.assert_eq(asked, { "xdg-email" })
			helpers.assert_eq(world.runs[1].executable, case.program)
		end)
	end

	helpers.it("comes back once the test boundaries are taken away", function()
		local asked = 0
		World.patched({ { Shell, "has_command", function() asked = asked + 1; return false end },
			{ Shell, "run_async", function() return nil, "no launcher" end } }, function()
			local deps, world = fakes()
			with_connectors(deps, function(Connectors, outcomes, done)
				Connectors._set_deps_for_test(nil)
				Connectors.run(config(), MAIL, done)
				helpers.assert_eq(asked, 1)
				helpers.assert_eq(#world.runs, 0)
				helpers.assert_eq(outcomes, { { ok = false, reason = "xdg-open could not start: no launcher" } })
			end)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Wrong calls =======
-- ==============================
-- ==============================

--- Calls a function from a Lua line of this file, and says which one.
--- @return string location "file:line: " of the call
--- @return string message What the call raised.
local function raised_by(call, ...)
	local arguments = { n = select("#", ...), ... }
	local line
	local ok, message = pcall(function()
		line = debug.getinfo(1, "l").currentline + 1
		call(unpack(arguments, 1, arguments.n))
		return nil
	end)
	helpers.assert_eq(ok, false)
	return THIS_FILE .. ":" .. line .. ": ", message
end

helpers.describe("agent connectors: a wrong call", function()
	helpers.it("without a callback or an action is reported at the caller's line", function()
		with_connectors((fakes()), function(Connectors, _, done)
			local where, message = raised_by(Connectors.run, config(), MAIL, nil)
			helpers.assert_eq(message, where .. "agent_connectors.run: on_done must be a function")
			where, message = raised_by(Connectors.run, config(), nil, done)
			helpers.assert_eq(message, where .. "agent_connectors.run: an action is required")
		end)
	end)

	helpers.it("with an unknown type is reported without a line of this module", function()
		with_connectors((fakes()), function(Connectors, _, done)
			local _, message = raised_by(Connectors.run, config(), { type = "fax" }, done)
			helpers.assert_eq(message, "agent_connectors.run: unknown action type fax")
		end)
	end)

	helpers.it("which swaps the boundaries under an action is refused at the caller's line", function()
		local Connectors, where, message
		local deps, world = fakes({ random_hex = function()
			where, message = raised_by(Connectors._set_deps_for_test, {})
			return "00ff"
		end })
		with_connectors(deps, function(module, _, done)
			Connectors = module
			helpers.assert_true(module.run(config(), REMINDER, done))
			helpers.assert_eq(message, where .. "agent connectors still own cleanup debt")
			helpers.assert_eq(#world.runs, 1, "the action keeps its own boundaries")
		end)
	end)
end)
