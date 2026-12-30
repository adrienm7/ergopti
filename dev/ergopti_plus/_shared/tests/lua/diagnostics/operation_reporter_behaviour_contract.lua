--- _shared/tests/lua/diagnostics/operation_reporter_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Operation Reporter Behaviour
--- DESCRIPTION:
--- Who hears a refused operation: an owner receives only the fixed category,
--- an ordinary operation logs its template and arguments at its severity.
--- ==============================================================================

return function(helpers)
	local Reporter = require("diagnostics.engine.operation_reporter")

	--- A logger recording every call of every severity.
	local function recorder()
		local calls = {}
		local logger = {}
		for _, severity in ipairs({ "error", "warn", "info", "debug" }) do
			logger[severity] = function(...) calls[#calls + 1] = { severity, ... } end
		end
		return logger, calls
	end

	helpers.describe("operation reporter: behaviour", function()
		helpers.it("hands an owner the category alone and logs nothing", function()
			local logger, calls = recorder()
			local heard = {}
			local report = Reporter.new(function(...) heard[#heard + 1] = { ... } end, logger, "scope")
			report("fetch_refused", "warn", "Private %s.", "secret")
			helpers.assert_eq(heard, { { "fetch_refused" } })
			helpers.assert_eq(calls, {})
		end)

		helpers.it("logs a fixed line when the owner raises, without its arguments", function()
			local logger, calls = recorder()
			local report = Reporter.new(function() error("secret") end, logger, "scope")
			report("fetch_refused", "warn", "Private %s.", "secret")
			helpers.assert_eq(calls, { { "error", "scope", "Operation diagnostic callback failed." } })
		end)

		helpers.it("logs an ordinary operation at its severity with its template and arguments", function()
			local logger, calls = recorder()
			local report = Reporter.new(nil, logger, "scope")
			report("fetch_refused", "warn", "Refused %s (%d).", "url", 7)
			report("fetch_refused", "debug", "Plain.")
			helpers.assert_eq(calls, { { "warn", "scope", "Refused %s (%d).", "url", 7 }, { "debug", "scope", "Plain." } })
		end)

		helpers.it("refuses an owner that is not a function", function()
			local err = helpers.assert_throws(function() Reporter.new("owner", recorder(), "scope") end)
			helpers.assert_contains(tostring(err), "operation diagnostic owner must be a function")
		end)
	end)
end
