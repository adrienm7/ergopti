--- _shared/tests/lua/core_text/toml_save_safety_contract.lua

--- ==============================================================================
--- MODULE: TOML Save Safety Contract
--- DESCRIPTION:
--- Pins the two ways a save must never lose what a user's file holds: replacing
--- a file nobody could read, and dropping a requested key without a word.
--- ==============================================================================

local M = {}

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	local Writer = require("core.text.engine.toml_codec.writer")

	helpers.describe("TOML save safety", function()
		helpers.it("(toml-save-safety) never replaces a file that could not be read", function()
			for _, content in ipairs({ false, "old" }) do
				local written = 0
				local published, detail = Writer.publish_if_unchanged("/controlled/store.toml", "new", {
					read_with_status = function() return nil, "error", "locked" end,
					write = function() written = written + 1; return true end,
				}, { status = "error", content = content or nil })
				helpers.assert_eq(published, false, "two failed reads do not prove an unchanged file")
				helpers.assert_eq(detail, "source changed before publication: locked")
				helpers.assert_eq(written, 0, "the unread file keeps its bytes")
			end
		end)

		helpers.it("(toml-save-safety) keeps every key of a table named in two spellings", function()
			local source = "[a]\nk = 1\n"
			local prepared, detail, document = Writer.prepare_batch("/controlled/config.toml", {
				{ section = "a", key = "x", value = "one" }, { section = "A", key = "y", value = "two" },
			}, { read_with_status = function() return source, "ok" end })
			helpers.assert_eq(prepared, true, tostring(detail))
			helpers.assert_eq(document, '[a]\nx = "one"\ny = "two"\nk = 1\n', "both settings are saved, in the order asked")
		end)
	end)
end

return M
