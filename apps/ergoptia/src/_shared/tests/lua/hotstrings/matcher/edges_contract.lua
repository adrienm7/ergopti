--- _shared/tests/lua/hotstrings/matcher/edges_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Matcher Edges Contract
--- DESCRIPTION:
--- Behaviours of the shared matcher that no other suite noticed when they were
--- broken on purpose (npm run test:mutation:lua): the shifted punctuation of
--- the French layer, a text of several characters in one event, and calls with
--- nothing to match. Both Lua drivers replay it.
--- ==============================================================================

local NNBSP = "\226\128\175"

local M = {}

--- Feeds a text one event at a time and returns the last match.
local function type_events(engine, events)
	local result
	for _, event in ipairs(events) do result = engine:on_char(event) end
	return result
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Matcher = require("hotstrings.engine.matcher")

	local function engine_with(trigger, replacement)
		local engine = Matcher.new()
		engine:load_mappings({ { trigger = trigger, replacement = replacement, auto_expand = true } })
		return engine
	end

	helpers.describe("hotstring matcher edges (shared contract)", function()
		-- Shift turns the comma into a narrow no-break space and « ; ».
		for _, case in ipairs({
			{ name = "lowercase", events = { ",", "d" }, expected = "ada", erased = 2 },
			{ name = "a shifted comma, a title", events = { NNBSP, ";", "d" }, expected = "Ada", erased = 3 },
			{ name = "a shifted comma and letter, capitals", events = { NNBSP, ";", "D" }, expected = "ADA", erased = 3 },
		}) do
			helpers.it("a comma trigger follows Shift: " .. case.name, function()
				local result = type_events(engine_with(",d", "ada"), case.events)
				helpers.assert_true(result ~= nil, "it fires")
				helpers.assert_eq(result.replacement, case.expected)
				helpers.assert_eq(result.backspace_count, case.erased)
			end)
		end

		helpers.it("a trigger whose title is its capitals is offered once", function()
			local engine = engine_with(",", "ada")
			type_events(engine, { NNBSP, ";" })
			local offered = {}
			for _, candidate in ipairs(engine:candidates()) do
				helpers.assert_eq(offered[candidate.trigger], nil, "the same trigger twice")
				offered[candidate.trigger] = true
			end
			helpers.assert_true(offered[NNBSP .. ";"], "the typed trigger is offered")
		end)

		helpers.it("an event of several characters counts each of them", function()
			-- A composed or pasted text arrives as one event.
			for _, text in ipairs({ "€a", "éa", "😀a", "ab" }) do
				local engine = engine_with("zz", "y")
				engine:on_char(text)
				helpers.assert_eq(engine:buffer_length(), 2, text)
			end
			for _, character in ipairs({ "a", "é", "€", "😀" }) do
				local engine = engine_with("zz", "y")
				engine:on_char(character)
				helpers.assert_eq(engine:buffer_length(), 1, character)
			end
		end)

		helpers.it("the end character after a restored text still fires", function()
			-- Backspace undoes an expansion by restoring the typed text.
			local engine = Matcher.new()
			engine:load_mappings({ { trigger = "ab", replacement = "cd" } })
			engine:restore("ab", true, false)
			local result = engine:on_char(" ", { is_terminator = true })
			helpers.assert_eq(result and result.replacement, "cd")
		end)

		helpers.it("an empty buffer offers no candidate", function()
			helpers.assert_eq(#Matcher.candidates_at({}, {}, 0, true), 0)
			helpers.assert_eq(#Matcher.candidates_at({ "a" }, {}, nil, true), 0)
		end)

		helpers.it("an action's plan without an output is refused", function()
			local _, reason = pcall(require("hotstrings.engine.matcher.action_entry").plan, { path = "auto" })
			helpers.assert_true(tostring(reason):find("needs a spec with an output", 1, true) ~= nil, tostring(reason))
		end)

		helpers.it("a delay multiplier refuses a negative or missing carry", function()
			for _, carry in ipairs({ -1, "5" }) do
				local ok, reason = pcall(Matcher.complex_delay_multiplier, true, false, 0, 2, carry)
				helpers.assert_eq(ok, false)
				helpers.assert_true(reason:find("the carry must be a non-negative number", 1, true) ~= nil, reason)
			end
		end)
	end)
end

return M
