--- _shared/tests/lua/core_text/toml_reader/record_names_contract.lua

--- ==============================================================================
--- MODULE: TOML Record Names And Comments Contract
--- DESCRIPTION:
--- The path each line of a configuration names, and the comment a rewrite of the
--- line must keep: a migration moves settings by the first, the writer puts the
--- second back.
--- ==============================================================================

local M = {}

function M.register(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")

	helpers.describe("toml record_scanner record_paths", function()
		helpers.it("names every record by its header and its key, quotes decoded", function()
			helpers.assert_eq(Scanner.record_paths(table.concat({
				"root = 1", '"my key".sub = 2', "[one]", "a = 1", 'b."c d" = 2', '["x y".two]', "k = 1", "[[many]]", "k = 2",
				"[[many]]", "k = 3", "",
			}, "\n")), {
				{ "root" }, { "my key", "sub" }, { "one", "a" }, { "one", "b", "c d" }, { "x y", "two", "k" },
				{ "many", "k" }, { "many", "k" },
			})
		end)

		helpers.it("keeps the place of a record it cannot name", function()
			helpers.assert_eq(Scanner.record_paths("a..b = 1\nc = 2\n[bad header!]\nd = 3\n[ok]\ne = 4\n"),
				{ {}, { "c" }, {}, { "ok", "e" } })
			helpers.assert_eq(Scanner.record_paths("# only a comment\n"), {})
		end)
	end)

	helpers.describe("toml record_scanner comments", function()
		helpers.it("gives the value of a record without its comment", function()
			for text, value in pairs({
				["1 # one"] = "1", ['"a # b"  # c'] = '"a # b"', ["[1, 2]\t#"] = "[1, 2]", ["1"] = "1", ["'#'"] = "'#'",
				["# all"] = "",
			}) do
				helpers.assert_eq(Scanner.without_comment(text), value, text)
			end
		end)

		helpers.it("gives the comment after a record with the spaces before it", function()
			local function comment(...)
				local lines = {}
				for index, text in ipairs({ ... }) do lines[index] = { text = text } end
				return Scanner.trailing_comment(lines, 1, #lines)
			end
			helpers.assert_eq(comment("k = 1  # one"), "  # one")
			helpers.assert_eq(comment("k = 1#one"), "#one")
			helpers.assert_eq(comment("k = 1 #one"), " #one")
			helpers.assert_eq(comment("k = 1"), "")
			helpers.assert_eq(comment('k = "#"'), "")
			helpers.assert_eq(comment("k = [ # first", "1 ] \t# last"), " \t# last")
			helpers.assert_eq(comment("k = [ # first", "1 ]"), "")
			helpers.assert_eq(comment('k = """', '# text""" # last'), " # last")
			helpers.assert_eq(comment(" # alone"), " # alone")
		end)
	end)
end

return M
