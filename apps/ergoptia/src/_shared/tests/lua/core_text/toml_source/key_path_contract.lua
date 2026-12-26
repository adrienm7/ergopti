--- _shared/tests/lua/core_text/toml_source/key_path_contract.lua

--- ==============================================================================
--- MODULE: TOML Key Path Contract
--- DESCRIPTION:
--- Pins toml_codec/key_path.lua on both Lua runners: which table paths and
--- header lines are identities, and how a path is rendered back.
--- ==============================================================================

local M = {}

local BASIC_MODULE = "core.text.engine.toml_codec.basic_string"
local KEY_PATH_MODULE = "core.text.engine.toml_codec.key_path"

--- Asserts one parsed identity, nil for a refusal.
--- @param helpers table Driver test API.
--- @param text any
--- @param expected table|nil
--- @param canonical boolean|nil
local function parsed(helpers, text, expected, canonical)
	helpers.assert_eq(require(KEY_PATH_MODULE).parse(text, canonical), expected, string.format("path %q", tostring(text)))
end

--- Registers which texts are table paths.
--- @param helpers table Driver test API.
local function register_parse(helpers)
	helpers.describe("TOML table paths: parsing", function()
		helpers.it("(toml-key-path) splits bare and quoted segments at dots", function()
			local rows = {
				{ "a", { "a" } }, { "ab.cd", { "ab", "cd" } }, { " \ta \t.\t b \t", { "a", "b" } },
				{ '"a.b"', { "a.b" } }, { "'a.b'.c", { "a.b", "c" } }, { '"a" . "b"', { "a", "b" } },
				{ '""', { "" } }, { "''", { "" } }, { '"a\'b"', { "a'b" } }, { "'a\"b'", { 'a"b' } },
				{ '"a\\"b"', { 'a"b' } }, { '"\\\\"', { "\\" } }, { '"\\\\".x', { "\\", "x" } },
				{ '"\\u00e9"', { "é" } }, { "'a\\'", { "a\\" } }, { "'a\\n'", { "a\\n" } }, { "'a\tb'", { "a\tb" } },
			}
			for _, row in ipairs(rows) do parsed(helpers, row[1], row[2]) end
		end)

		helpers.it("(toml-key-path) refuses a partial or malformed path whole", function()
			for _, text in ipairs({
				"", " \t", ".", "a.", ".a", "a..b", "a b", "a,b", "a\n", '"a"b', "a'b'", "é",
				'"a', "'a", '"abc ', "'abc ", '"', "'", '"a\\"', '"a\\', '"\\q"', '"a\nb"',
			}) do
				parsed(helpers, text, nil)
			end
			parsed(helpers, nil, nil)
			parsed(helpers, 5, nil)
		end)

		helpers.it("(toml-key-path) a literal segment refuses every control but tab", function()
			for byte = 0, 127 do
				local control = (byte <= 31 or byte == 127) and byte ~= 9
				if byte ~= 39 then
					local segment = "a" .. string.char(byte) .. "z"
					parsed(helpers, "'" .. segment .. "'", not control and { segment } or nil)
				end
			end
		end)

		helpers.it("(toml-key-path) a bare segment is ASCII, with colons only for owners", function()
			for byte = 1, 255 do
				local char = string.char(byte)
				local segment = "a" .. char .. "z"
				local bare = char:match("^[%w_%-]$") ~= nil and byte < 128
				if byte ~= 46 and byte ~= 32 and byte ~= 9 then
					parsed(helpers, segment, bare and { segment } or nil)
					parsed(helpers, segment, (bare or char == ":") and { segment } or nil, true)
				end
			end
			parsed(helpers, "a:b.c", { "a:b", "c" }, true)
			parsed(helpers, "a:b", nil, false)
		end)
	end)
end

--- Registers how a path is rendered and a header line read.
--- @param helpers table Driver test API.
local function register_render(helpers)
	local KeyPath = require(KEY_PATH_MODULE)
	local Basic = require(BASIC_MODULE)

	helpers.describe("TOML table paths: rendering and headers", function()
		helpers.it("(toml-key-path) renders a segment bare only when TOML allows it", function()
			local rows = {
				{ { "a", "B-9_" }, "a.B-9_" }, { { "a.b", "c" }, '"a.b".c' }, { { "" }, '""' },
				{ { "a:b" }, '"a:b"' }, { { "a b" }, '"a b"' }, { { 'a"\\\nb' }, '"a\\"\\\\\\nb"' },
				{ { "é" }, '"é"' }, { {}, "" },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(KeyPath.render(row[1]), row[2])
				if #row[1] > 0 then helpers.assert_eq(KeyPath.parse(row[2]), row[1], row[2]) end
			end
		end)

		helpers.it("(toml-key-path) rendering quotes every byte outside the bare alphabet", function()
			for byte = 0, 255 do
				local segment = "a" .. string.char(byte) .. "z"
				local bare = byte < 128 and string.char(byte):match("^[%w_%-]$") ~= nil
				helpers.assert_eq(KeyPath.render({ segment }),
					bare and segment or '"' .. Basic.escape_body(segment) .. '"', "byte " .. byte)
			end
		end)

		helpers.it("(toml-key-path) a header ends at the bracket outside its quotes", function()
			local rows = {
				{ "[a]", false, { "a" } }, { "[ a . b ]", false, { "a", "b" } }, { "[[a.b]]", true, { "a", "b" } },
				{ "[a] # c", false, { "a" } }, { "[a]#c", false, { "a" } }, { "[a] \t ", false, { "a" } },
				{ "[[a]] # ]", true, { "a" } }, { '["a]b"]', false, { "a]b" } }, { "['a]b']", false, { "a]b" } },
				{ '["a\\"]b"]', false, { 'a"]b' } }, { '["\\\\"]', false, { "\\" } }, { "['a\\']", false, { "a\\" } },
				{ '["a\'b]"]', false, { "a'b]" } }, { "['a\"]b']", false, { 'a"]b' } }, { '["a"."b"]', false, { "a", "b" } },
				{ '[["x]]y"]]', true, { "x]]y" } },
				-- Refused: the line keeps its array flag and has no identity.
				{ "[a] x", false }, { "[a]]", false }, { "[[a]]x", true }, { "[[a] ]", true }, { "[[a]x", true },
				{ "[a", false }, { "[[a", true }, { "[", false }, { '["a]', false }, { "['a]", false },
				{ "[]", false }, { "[a b]", false }, { "[a.]", false }, { "[[]]", true },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(KeyPath.header(row[1]), { array = row[2], segments = row[3] }, row[1])
			end
		end)

		helpers.it("(toml-key-path) a literal array header keeps its name byte for byte", function()
			local rows = {
				{ "[[a.b]]", { "a.b" } }, { '[[My "x" é]]', { 'My "x" é' } }, { "[[]]", { "" } },
				{ "[[a]b]]", { "a]b" } }, { "[[ a ]]", { " a " } },
				{ "[[a]] # c" }, { "[[a]" }, { "[[a" }, { "[[a]]x" },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(KeyPath.header(row[1], true), { array = true, segments = row[2] }, row[1])
			end
			helpers.assert_eq(KeyPath.header("[a.b]", true), { array = false, segments = { "a", "b" } },
				"a plain table keeps the path grammar")
			helpers.assert_eq(KeyPath.header("[[a.b]]", false), { array = true, segments = { "a", "b" } })
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_parse(helpers)
	register_render(helpers)
end

return M
