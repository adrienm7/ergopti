--- _shared/tests/lua/diagnostics/redaction/redact_sent_secrets.lua

--- ==============================================================================
--- MODULE: Sent Secrets Masking Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/diagnostics/sent_secret_vectors.json through
--- mask_sent() of _shared/diagnostics/engine/reports/redact.lua (sent_secrets.lua), on
--- macOS and Linux.
---
--- ROOT CAUSE ENCODED:
--- A token service refused a key by repeating it ("Provided API key ... could
--- not be found"), and the sentence was written to the log and shown as it came.
--- ==============================================================================

local Json = require("core.text.engine.json")

--- Declares the contract's tests on one driver.
--- @param helpers table The driver's test helpers.
--- @param read_shared function read_shared(relative path) -> text
return function(helpers, read_shared)
	local Redact = require("diagnostics.engine.reports.redact")
	local limits = require("diagnostics.engine.reports.sent_secret_limits")
	local corpus = assert(Json.decode(read_shared("tests/corpus/diagnostics/sent_secret_vectors.json")))
	local rules = assert(Json.decode(read_shared("diagnostics/data/redaction.json")))

	helpers.describe("redact: the secrets a request sent", function()
		helpers.it("uses the shared limits and the shared placeholder", function()
			for _, name in ipairs({ "min_piece", "long_piece", "min_whole", "max_text" }) do
				helpers.assert_eq(limits[name], rules.sent_secrets[name], name)
				helpers.assert_eq(limits[name], corpus[name], "the vectors were written for this " .. name)
			end
			helpers.assert_eq(limits.placeholder, rules.secret_placeholder)
			helpers.assert_true(#corpus.vectors >= 25, "the corpus lost its vectors")
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("masks: " .. vector.name, function()
				helpers.assert_eq(Redact.mask_sent(vector.text, vector.secrets), vector.expected)
			end)
		end
		helpers.it("reads the first part of a very long answer only", function()
			local key = "FAKEkeyABCDEFGHIJ1234567890"
			local masked = Redact.mask_sent(string.rep("x", corpus.max_text - 10) .. key, { key })
			helpers.assert_eq(masked, string.rep("x", corpus.max_text - 10) .. rules.secret_placeholder)
		end)
		helpers.it("refuses anything but a text and a list, at the caller", function()
			for _, arguments in ipairs({ { nil, {} }, { "text", nil }, { "text", "key" } }) do
				local ok, err = pcall(function()
					local masked = Redact.mask_sent(arguments[1], arguments[2])
					return masked
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "redact_sent_secrets.lua")
			end
		end)
	end)
end
