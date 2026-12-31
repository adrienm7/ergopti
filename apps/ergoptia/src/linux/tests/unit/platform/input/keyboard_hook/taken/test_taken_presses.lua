--- tests/unit/platform/input/keyboard_hook/taken/test_taken_presses.lua

--- ==============================================================================
--- MODULE: Which Taken Presses Are Kept
--- DESCRIPTION:
--- The answers of platform/input/taken_presses.lua when the set of keyboards
--- changes: what stays held, what ended, and which keyboards are asked.
--- ==============================================================================

local helpers = require("tests.helpers")
local TakenPresses = require("platform.input.taken_presses")
local Logger = require("core.logger.engine.shim")

local assert_eq = helpers.assert_eq
local KEPT, LEFT = "/dev/input/kept", "/dev/input/left"
local A, J = 30, 36

--- A state where A and J are held on both keyboards, A taken on each.
local function state()
	local physical, consumed = {}, {}
	for _, source in ipairs({ KEPT, LEFT }) do
		for _, code in ipairs({ A, J }) do
			physical[source .. ":" .. code] = { source = source, code = code }
		end
		consumed[source .. ":" .. A] = true
	end
	return { physical = physical, consumed = consumed, releases = {}, holds = {}, modifiers = {} }
end

local function names(set)
	local list = {}
	for key in pairs(set) do list[#list + 1] = key end
	table.sort(list)
	return list
end

--- Calls kept() for the one keyboard that stays, and collects its warnings.
--- @param pressed_keys function
local function keep(pressed_keys)
	local asked, warnings, warn = {}, {}, Logger.warn
	Logger.warn = function(module, format, ...) warnings[#warnings + 1] = module .. ": " .. format:format(...) end
	local called, kept, lifted = pcall(TakenPresses.kept, { KEPT }, state(), function(source)
		asked[#asked + 1] = source
		return pressed_keys(source)
	end)
	Logger.warn = warn
	assert(called, kept)
	return { kept = names(kept.physical), lifted = names(lifted), asked = asked, warnings = warnings }
end

helpers.describe("taken presses across a new set of keyboards", function()
	helpers.it("keeps the held keys of the keyboards that stay, and asks only those", function()
		local answer = keep(function() return { [A] = true, [J] = true } end)
		assert_eq(answer, { kept = { KEPT .. ":30", KEPT .. ":36" }, lifted = {}, asked = { KEPT }, warnings = {} })
	end)

	helpers.it("ends only the presses whose finger the kernel says has left", function()
		local answer = keep(function() return {} end)
		assert_eq(answer, { kept = { KEPT .. ":36" }, lifted = { KEPT .. ":30" }, asked = { KEPT }, warnings = {} })
	end)

	helpers.it("keeps a press when its keyboard cannot be asked, and says so", function()
		local answer = keep(function() return nil, "EIO" end)
		assert_eq({ answer.kept, answer.lifted, #answer.warnings }, { { KEPT .. ":30", KEPT .. ":36" }, {}, 1 })
		assert(answer.warnings[1]:find("^platform%.input%.taken_presses: .*/dev/input/kept.*%(EIO%)"), answer.warnings[1])
	end)
end)
