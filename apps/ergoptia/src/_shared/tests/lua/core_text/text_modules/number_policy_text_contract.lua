--- _shared/tests/lua/core_text/text_modules/number_policy_text_contract.lua

--- ==============================================================================
--- MODULE: Number Policy Text Contract
--- DESCRIPTION:
--- Pins what timer_delay_ceiling_contract.lua leaves open in
--- _shared/core/text/engine/number_policy.lua: which values are finite numbers,
--- the exact milliseconds of a delay and the text written at each precision.
--- ==============================================================================

local M = {}

local POLICY = "core.text.engine.number_policy"
local CEILING_MS = 9007199254740992

--- Registers which numbers and delays are admitted.
--- @param helpers table Driver test API.
local function register_admission(helpers)
	local Policy = require(POLICY)

	helpers.describe("number policy: admission", function()
		helpers.it("(number-policy-text) only finite numbers are finite", function()
			for _, value in ipairs({ 0, 1, -1, 0.5, 1e308, -1e308 }) do
				helpers.assert_eq(Policy.is_finite(value), true, tostring(value))
			end
			for _, value in ipairs({ math.huge, -math.huge, 0 / 0, "5", true, {} }) do
				helpers.assert_eq(Policy.is_finite(value), false, tostring(value))
			end
			helpers.assert_eq(Policy.is_finite(nil), false)
		end)

		helpers.it("(number-policy-text) the ceiling admits its own value and no text", function()
			helpers.assert_eq(Policy.within_timer_ceiling(CEILING_MS - 1), true)
			helpers.assert_eq(Policy.within_timer_ceiling(CEILING_MS), true)
			helpers.assert_eq(Policy.within_timer_ceiling(CEILING_MS + 2), false)
			helpers.assert_eq(Policy.within_timer_ceiling("5"), false)
			helpers.assert_eq(Policy.within_timer_ceiling(-math.huge), false)
		end)

		helpers.it("(number-policy-text) seconds become exact, unrounded milliseconds", function()
			for _, row in ipairs({ { 0, 0 }, { 1, 1000 }, { 2, 2000 }, { 0.5, 500 }, { -3, -3000 }, { 0.0015, 1.5 } }) do
				helpers.assert_eq(Policy.timer_delay_ms(row[1]), row[2], tostring(row[1]) .. " s")
			end
			helpers.assert_eq(Policy.timer_delay_ms(CEILING_MS / 1000), CEILING_MS)
		end)

		helpers.it("(number-policy-text) a refused delay is nil", function()
			helpers.assert_nil(Policy.timer_delay_ms("5"), "text is not coerced")
			helpers.assert_nil(Policy.timer_delay_ms(nil))
			helpers.assert_nil(Policy.timer_delay_ms(math.huge))
			helpers.assert_nil(Policy.timer_delay_ms(-math.huge))
			helpers.assert_nil(Policy.timer_delay_ms(0 / 0))
			helpers.assert_nil(Policy.timer_delay_ms(CEILING_MS))
			-- Lua 5.4 integers wrap on multiplication; LuaJIT has doubles only.
			if math.type then
				helpers.assert_nil(Policy.timer_delay_ms(18446744073709552), "an integer product must not wrap")
				helpers.assert_nil(Policy.timer_delay_ms(math.maxinteger))
			end
		end)
	end)
end

--- Registers the text written for a number.
--- @param helpers table Driver test API.
local function register_text(helpers)
	local Policy = require(POLICY)

	helpers.describe("number policy: written text", function()
		helpers.it("(number-policy-text) the shortest text uses 15, 16 then 17 digits", function()
			local rows = {
				{ 0, "0" }, { 3, "3" }, { -2.5, "-2.5" },
				-- 15 digits write 1e14 in full and 1e15 with an exponent: another
				-- starting precision would change one of these two notations.
				{ 1e14, "100000000000000" }, { 1e15, "1e+15" }, { 123456789012345, "123456789012345" },
				{ 0.1 + 0.7, "0.7999999999999999" },
				{ 0.1 + 0.2, "0.30000000000000004" },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(Policy.shortest(row[1]), row[2])
			end
		end)

		helpers.it("(number-policy-text) a value with no text is refused by name", function()
			for _, value in ipairs({ math.huge, -math.huge, 0 / 0, "1" }) do
				local ok, failure = pcall(Policy.shortest, value)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(failure), "number_policy.shortest(): a finite number is required")
			end
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_admission(helpers)
	register_text(helpers)
end

return M
