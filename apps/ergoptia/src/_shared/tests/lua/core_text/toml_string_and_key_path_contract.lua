--- _shared/tests/lua/core_text/toml_string_and_key_path_contract.lua

--- ==============================================================================
--- MODULE: TOML String and Key Path Contract
--- DESCRIPTION:
--- Pins toml_codec/basic_string.lua (which bytes are escaped, decoded or
--- refused) and toml_codec/key_path.lua (which table paths and header lines are
--- identities, and how a path is rendered back), on both Lua runners.
--- ==============================================================================

local M = {}

local BASIC_MODULE = "core.text.engine.toml_codec.basic_string"

--- Loads a private codec while the global utf8 library is value.
--- @param value any Replacement for the global utf8.
--- @return table codec
local function load_with_utf8(value)
	local saved_module, saved_utf8 = package.loaded[BASIC_MODULE], _G.utf8
	package.loaded[BASIC_MODULE], _G.utf8 = nil, value
	local ok, codec = pcall(require, BASIC_MODULE)
	package.loaded[BASIC_MODULE], _G.utf8 = saved_module, saved_utf8
	assert(ok, codec)
	return codec
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	local Basic = require(BASIC_MODULE)
	local KeyPath = require("core.text.engine.toml_codec.key_path")

	helpers.describe("TOML basic string bodies", function()
		helpers.it("(toml-basic-string) escapes quotes, backslashes and controls only", function()
			local short = { [8] = "\\b", [9] = "\\t", [10] = "\\n", [12] = "\\f", [13] = "\\r" }
			for byte = 0, 255 do
				local expected = short[byte]
					or (byte == 34 and '\\"') or (byte == 92 and "\\\\")
					or ((byte <= 31 or byte == 127) and string.format("\\u%04X", byte))
					or string.char(byte)
				helpers.assert_eq(Basic.escape_body("a" .. string.char(byte) .. "z"), "a" .. expected .. "z",
					"byte " .. byte)
			end
			helpers.assert_eq(Basic.escape_body("\31é"), "\\u001Fé")
			helpers.assert_eq(Basic.escape_body(""), "")
			helpers.assert_nil(Basic.escape_body(5))
			helpers.assert_nil(Basic.escape_body(nil))
		end)

		helpers.it("(toml-basic-string) refuses a raw quote and every raw control but tab", function()
			for byte = 0, 255 do
				if byte ~= 92 then
					local char = string.char(byte)
					local control = (byte <= 31 or byte == 127) and byte ~= 9
					local single = not control and byte ~= 34
					local multi = not control or byte == 10
					-- Alone, and after an escape, so both ways through the decoder are held.
					for _, row in ipairs({ { "a", "a" }, { "\\t", "\t" } }) do
						local body, head = row[1] .. char .. "z", row[2] .. char .. "z"
						helpers.assert_eq(Basic.unescape_body(body), single and head or nil, "byte " .. byte)
						helpers.assert_eq(Basic.unescape_body(body, false), single and head or nil, "byte " .. byte)
						helpers.assert_eq(Basic.unescape_body(body, true), multi and head or nil,
							"multiline byte " .. byte)
					end
				end
			end
		end)

		helpers.it("(toml-basic-string) refuses a raw NUL wherever it sits", function()
			for _, body in ipairs({ "\0", "\0ab", "a\0b", "ab\0" }) do
				helpers.assert_nil(Basic.unescape_body(body), string.format("body %q", body))
				helpers.assert_nil(Basic.unescape_body(body, true), string.format("multiline %q", body))
			end
		end)

		helpers.it("(toml-basic-string) only the boolean true opens a multiline body", function()
			helpers.assert_nil(Basic.unescape_body("a\nb", 1))
			helpers.assert_nil(Basic.unescape_body('a"b', "yes"))
			helpers.assert_eq(Basic.unescape_body('a"\nb', true), 'a"\nb')
		end)

		helpers.it("(toml-basic-string) decodes each escape and resumes after it", function()
			local rows = {
				{ "", "" }, { "plain é", "plain é" }, { '\\"', '"' }, { "\\\\", "\\" }, { "\\\\n", "\\n" },
				{ "\\b\\t\\n\\f\\r", "\8\9\10\12\13" }, { "x\\ny", "x\ny" }, { '\\""', nil }, { '\\"x', '"x' },
				{ "\\u0041B", "AB" }, { "\\u00412", "A2" }, { "\\U00000041B", "AB" }, { "\\u00e9\\u00C9", "éÉ" },
				{ "\\u0000", "\0" }, { "\\uD7FF", "\237\159\191" }, { "\\uE000", "\238\128\128" },
				{ "\\U0001F600", "\240\159\152\128" }, { "\\U0010FFFF", "\244\143\191\191" },
				{ "\\uD800", nil }, { "\\uDFFF", nil }, { "\\U00110000", nil }, { "\\UFFFFFFFF", nil },
				{ "\\", nil }, { "a\\", nil }, { "\\q", nil }, { "\\x41", nil }, { "\\/", nil },
				{ "\\u", nil }, { "\\u004", nil }, { "\\u00G1", nil }, { "\\u 041", nil }, { "\\U0000041", nil },
			}
			for _, row in ipairs(rows) do
				helpers.assert_eq(Basic.unescape_body(row[1]), row[2], string.format("body %q", row[1]))
			end
			helpers.assert_nil(Basic.unescape_body(5))
			helpers.assert_nil(Basic.unescape_body(nil))
		end)

		helpers.it("(toml-basic-string) encodes scalars with the host utf8 library or the shim", function()
			for _, library in ipairs({ false, {}, "utf8" }) do
				local codec = load_with_utf8(library or nil)
				helpers.assert_eq(codec.unescape_body("\\u00e9"), "é")
			end
			local hosted = load_with_utf8({ char = function(codepoint) return "<" .. codepoint .. ">" end })
			helpers.assert_eq(hosted.unescape_body("\\u0041"), "<65>")
			local failing = load_with_utf8({ char = function() error("no encoder") end })
			helpers.assert_nil(failing.unescape_body("\\u0041"), "a library failure refuses the body")
			local silent = load_with_utf8({ char = function() return nil end })
			helpers.assert_nil(silent.unescape_body("\\u0041"))
		end)
	end)

	helpers.describe("TOML table paths", function()
		--- Asserts one parsed identity, nil for a refusal.
		--- @param text any
		--- @param expected table|nil
		--- @param canonical boolean|nil
		local function parsed(text, expected, canonical)
			helpers.assert_eq(KeyPath.parse(text, canonical), expected, string.format("path %q", tostring(text)))
		end

		helpers.it("(toml-key-path) splits bare and quoted segments at dots", function()
			local rows = {
				{ "a", { "a" } }, { "ab.cd", { "ab", "cd" } }, { " \ta \t.\t b \t", { "a", "b" } },
				{ '"a.b"', { "a.b" } }, { "'a.b'.c", { "a.b", "c" } }, { '"a" . "b"', { "a", "b" } },
				{ '""', { "" } }, { "''", { "" } }, { '"a\'b"', { "a'b" } }, { "'a\"b'", { 'a"b' } },
				{ '"a\\"b"', { 'a"b' } }, { '"\\\\"', { "\\" } }, { '"\\\\".x', { "\\", "x" } },
				{ '"\\u00e9"', { "é" } }, { "'a\\'", { "a\\" } }, { "'a\\n'", { "a\\n" } }, { "'a\tb'", { "a\tb" } },
			}
			for _, row in ipairs(rows) do parsed(row[1], row[2]) end
		end)

		helpers.it("(toml-key-path) refuses a partial or malformed path whole", function()
			for _, text in ipairs({
				"", " \t", ".", "a.", ".a", "a..b", "a b", "a,b", "a\n", '"a"b', "a'b'", "é",
				'"a', "'a", '"abc ', "'abc ", '"', "'", '"a\\"', '"a\\', '"\\q"', '"a\nb"',
			}) do
				parsed(text, nil)
			end
			parsed(nil, nil)
			parsed(5, nil)
		end)

		helpers.it("(toml-key-path) a literal segment refuses every control but tab", function()
			for byte = 0, 127 do
				local control = (byte <= 31 or byte == 127) and byte ~= 9
				if byte ~= 39 then
					local segment = "a" .. string.char(byte) .. "z"
					parsed("'" .. segment .. "'", not control and { segment } or nil)
				end
			end
		end)

		helpers.it("(toml-key-path) a bare segment is ASCII, with colons only for owners", function()
			for byte = 1, 255 do
				local char = string.char(byte)
				local segment = "a" .. char .. "z"
				local bare = char:match("^[%w_%-]$") ~= nil and byte < 128
				if byte ~= 46 and byte ~= 32 and byte ~= 9 then
					parsed(segment, bare and { segment } or nil)
					parsed(segment, (bare or char == ":") and { segment } or nil, true)
				end
			end
			parsed("a:b.c", { "a:b", "c" }, true)
			parsed("a:b", nil, false)
		end)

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

return M
