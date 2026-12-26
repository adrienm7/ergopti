--- _shared/tests/lua/ai/request_plan/ports_behaviour_contract.lua

--- ==============================================================================
--- MODULE: LLM Request Plan — Ports Contract
--- DESCRIPTION:
--- The promises of the port check: an owner offering every method of a port is
--- returned as is, anything else is refused at wiring time with the port and the
--- missing methods named.
--- ==============================================================================

local M = {}

local Ports = require("ai.engine.request_plan.ports")





-- ========================
-- ========================
-- ======= 1/ Cases =======
-- ========================
-- ========================

--- Asserts that a call raises, names the culprit and blames this file.
--- @param helpers table Driver assertions.
--- @param call function The offending call; it must not tail-call the module.
--- @param needle string Text the message must carry.
--- @param label string Case label.
local function assert_raises(helpers, call, needle, label)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, label .. " raises")
	helpers.assert_contains(message, needle, label .. " names the culprit")
	helpers.assert_eq(message:match("^[^\n]-ports_behaviour_contract%.lua:%d+: ") ~= nil, true,
		label .. " blames the caller, got " .. message)
end

local REQUIRED = {
	{ port = "HttpClient", methods = { "cancel", "post" } },
	{ port = "TimerScheduler", methods = { "after", "cancel" } },
	{ port = "TooltipRenderer", methods = { "hide", "show" } },
}

--- An owner offering the named methods.
--- @param methods table Method names.
--- @return table owner
local function owner_of(methods)
	local owner = {}
	for _, name in ipairs(methods) do owner[name] = function() end end
	return owner
end

--- Registers what one port accepts and refuses.
--- @param helpers table Driver assertions and case registration.
--- @param port string Port name.
--- @param methods table Its two required methods, sorted.
local function port_cases(helpers, port, methods)
	helpers.it(port .. " accepts a complete owner and hands it back", function()
		local owner = owner_of(methods)
		helpers.assert_eq(rawequal(Ports.check(port, owner), owner), true)
	end)

	helpers.it(port .. " accepts methods inherited from a class", function()
		local owner = setmetatable({}, { __index = owner_of(methods) })
		helpers.assert_eq(rawequal(Ports.check(port, owner), owner), true)
	end)

	helpers.it(port .. " names each method that is missing or not a function", function()
		for index, name in ipairs(methods) do
			local owner = owner_of(methods)
			owner[name] = nil
			assert_raises(helpers, function() local _ = Ports.check(port, owner) end,
				port .. " lacks: " .. name, name .. " missing")
			owner[name] = "not callable"
			assert_raises(helpers, function() local _ = Ports.check(port, owner) end,
				port .. " lacks: " .. name, name .. " as text (" .. index .. ")")
		end
		assert_raises(helpers, function() local _ = Ports.check(port, {}) end,
			port .. " lacks: " .. methods[1] .. ", " .. methods[2], "both missing")
	end)

	helpers.it(port .. " refuses an owner that is not a table", function()
		assert_raises(helpers, function() local _ = Ports.check(port, nil) end,
			port .. " must be a table", "no owner")
		assert_raises(helpers, function() local _ = Ports.check(port, print) end,
			port .. " must be a table", "a function")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan ports", function()
		for _, row in ipairs(REQUIRED) do port_cases(helpers, row.port, row.methods) end

		helpers.it("refuses an unknown port by name", function()
			assert_raises(helpers, function() local _ = Ports.check("Clipboard", {}) end,
				"unknown port: Clipboard", "unknown")
			assert_raises(helpers, function() local _ = Ports.check(nil, {}) end, "unknown port: nil", "no name")
		end)
	end)
end

return M
