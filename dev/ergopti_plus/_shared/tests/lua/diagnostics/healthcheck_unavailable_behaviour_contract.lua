--- _shared/tests/lua/diagnostics/healthcheck_unavailable_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics feature availability
--- DESCRIPTION:
--- Every absent feature is listed, explained or not, with platform names and a
--- reason key only when the manifest gives one.
--- ==============================================================================

return function(helpers)
	local Unavailable = require("diagnostics.engine.healthcheck.unavailable")

	--- Asserts fn raises exactly message; located says the error blames this file's
	--- caller rather than the module (error level).
	local function raises_exactly(fn, message, located)
		local err = tostring(helpers.assert_throws(fn, message))
		helpers.assert_eq(err:sub(-#message), message)
		if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
	end

	local function reader(explained, silent)
		return { coverage_gaps = function() return explained, silent end }
	end

	helpers.describe("diagnostics unavailable section", function()
		helpers.it("lists explained and silent gaps together, sorted by feature", function()
			local got = Unavailable.collect(reader(
				{ { path = "z.one", platforms = { "ahk", "hs" }, reason_key = "why.z" },
					{ path = "b.two", platforms = { "linux" }, reason_key = "" } },
				{ { path = "a.three" }, { path = "c.four", platforms = {}, reason_key = 4 } }))
			helpers.assert_eq(got, { items = {
				{ feature = "a.three", platforms = "" },
				{ feature = "b.two", platforms = "Linux" },
				{ feature = "c.four", platforms = "" },
				{ feature = "z.one", platforms = "Windows, macOS", reason = "why.z" },
			} })
		end)

		helpers.it("fails on an unknown platform code, naming it", function()
			local err = helpers.assert_throws(function()
				Unavailable.collect(reader({ { path = "a", platforms = { "bsd" } } }, {}))
			end)
			helpers.assert_contains(tostring(err), "unknown platform: bsd")
		end)

		helpers.it("refuses anything that is not a manifest reader", function()
			for _, bad in ipairs({ false, {}, { coverage_gaps = 1 } }) do
				raises_exactly(function() Unavailable.collect(bad) end, "the availability section needs a manifest reader", true)
			end
		end)
	end)
end
