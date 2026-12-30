--- common/tests/lua/core_text/toml_reader/damaged_lines_contract.lua

--- ==============================================================================
--- MODULE: TOML Reader Damaged Lines Contract
--- DESCRIPTION:
--- Fixes which lines of a hotstring file are told as damaged, and by which number:
--- the user is shown that number, so a wrong one sends them to a healthy line, and
--- a line told for nothing makes them look for a fault that is not there.
--- ==============================================================================

local M = {}

local Fixtures = require("tests.lua.core_text.toml_reader.fixtures")

-- The two first lines let the section use the short entry forms; its lines start at 4.
local HOTSTRINGS = '[_meta]\nsections_order = ["s"]\n[[s]]\n'

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")
	local accepted, assert_refused = Fixtures.verdicts(helpers)

	helpers.describe("TOML reader damaged lines", function()
		helpers.it("(toml-damaged-line) tells no line whose value TOML knows, though nobody reads it", function()
			-- A dotted key is data this reader leaves to others.
			for _, value in ipairs({
				"true", "false", "inf", "+inf", "-inf", "nan", "-nan", "12", "-1", "+1_000.5e3", "0xFF", "07:32:00",
				"2026-01-02", "2026-01-02T10:11:12Z", "2026-01-02 10:11:12+01:00", "[1]", "{ x = 1 }", '"x"', "'x'", "true # note",
			}) do
				helpers.assert_nil(accepted("[t]\na.b = " .. value .. "\n").refused_lines, value)
			end
			helpers.assert_nil(accepted("[t]\na:b = 1\n\n# note\n").refused_lines, "an extension's key, a blank line and a comment")
		end)

		helpers.it("(toml-damaged-line) tells a line without an assignment, a name or a known value", function()
			for _, line in ipairs({
				"junk", "a b = 1", "= 1", "a.b = junk", "a.b = truex", "a.b = falsey", "a.b = infx", "a.b = xnan", "a.b = x12", "a.b = 1 2",
				"a.b = 2026-01-02 junk", "a.b =", "a.b = # true", "k = junk", "k = junk # true",
			}) do
				helpers.assert_eq(accepted("[t]\n" .. line .. "\n").refused_lines, { 2 }, line)
			end
		end)

		helpers.it("(toml-damaged-line) tells nothing of a line it read, even one written as TOML does not", function()
			local document = accepted("[t]\nk = .5\n")
			helpers.assert_eq({ document.sections.t.k, document.refused_lines or "none" }, { 0.5, "none" })
			document = accepted(HOTSTRINGS .. "'a\7b' = { output = \"x\" }\n")
			helpers.assert_eq({ document.sections.s.entries[1].trigger, document.refused_lines or "none" }, { "a\7b", "none" })
		end)

		helpers.it("(toml-damaged-line) numbers each damaged line, one written over several by its first", function()
			helpers.assert_eq(accepted("junk\n[t]\nk = 1\njunk\n").refused_lines, { 1, 4 })
			helpers.assert_eq(accepted(HOTSTRINGS .. "'a' = { output = 'x'y,\n\n}\n'b'\n").refused_lines, { 4, 7 }, "an open brace")
			helpers.assert_eq(accepted(HOTSTRINGS .. "'a' = '''x\ny''' z\n'b'\n").refused_lines, { 4, 6 }, "an open text")
		end)

		helpers.it("(toml-damaged-line) keeps the entry whose twin before it is damaged", function()
			local document = accepted(HOTSTRINGS .. "'a' = 'x\n'a' = 'y'\n")
			helpers.assert_eq(document.refused_lines, { 4 })
			helpers.assert_eq({ #document.sections.s.entries, document.sections.s.entries[1].output }, { 1, "y" })
		end)

		helpers.it("(toml-damaged-line) lets only a separator, a member or the end follow a text of an entry", function()
			helpers.assert_eq(accepted(HOTSTRINGS .. "'a' = { output = 'x'y }\n").refused_lines, { 4 })
			assert_refused(HOTSTRINGS .. '"a" = { output = "x"y }\n')
			for _, rest in ipairs({ " }", ", is_word = true }", " is_word = true }", "" }) do
				local document = accepted(HOTSTRINGS .. "'a' = { output = 'x'" .. rest .. (rest == "" and "\n}" or "") .. "\n")
				helpers.assert_eq({ document.sections.s.entries[1].output, document.refused_lines or "none" }, { "x", "none" }, rest)
			end
		end)

		helpers.it("(toml-damaged-line) reads a value whose indented first line ends with a comment", function()
			helpers.assert_eq(accepted('[_meta]\n\t\t\t\tsections_order = ["b",# note\n"a"]\n').meta.sections_order, { "b", "a" })
		end)

		helpers.it("(toml-damaged-line) keeps no snapshot of a file with a damaged line, which would forget it", function()
			for _, case in ipairs({ { "[t]\nk = 1\n", 1 }, { "[t]\njunk\n", 0 } }) do
				local stored = 0
				Reader.set_cache_provider({
					capture_source = function() return {} end,
					read_snapshot = function() return case[1] end,
					store = function() stored = stored + 1 end,
				})
				local read, _, committed = pcall(Reader.parse, "/virtual/hotstrings.toml")
				Reader.set_cache_provider(nil)
				helpers.assert_eq({ read, committed, stored }, { true, true, case[2] }, case[1])
			end
		end)
	end)
end

return M
