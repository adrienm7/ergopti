--- _shared/tests/lua/core_text/toml_source/basic_string_contract.lua

--- ==============================================================================
--- MODULE: TOML Basic String Contract
--- DESCRIPTION:
--- Pins toml_codec/basic_string.lua on both Lua runners: which bytes of a basic
--- string body are escaped, decoded or refused.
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

--- Registers what each byte becomes, escaped or raw.
--- @param helpers table Driver test API.
local function register_bytes(helpers)
	local Basic = require(BASIC_MODULE)

	helpers.describe("TOML basic string bodies: bytes", function()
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
	end)
end

--- Registers the escapes and the library encoding them.
--- @param helpers table Driver test API.
local function register_escapes(helpers)
	local Basic = require(BASIC_MODULE)

	helpers.describe("TOML basic string bodies: escapes", function()
		helpers.it("(toml-basic-string) decodes each escape and resumes after it", function()
			local rows = {
				{ "", "" }, { "plain é", "plain é" }, { '\\"', '"' }, { "\\\\", "\\" }, { "\\\\n", "\\n" },
				{ "\\b\\t\\n\\f\\r", "\8\9\10\12\13" }, { "x\\ny", "x\ny" }, { '\\""', nil }, { '\\"x', '"x' },
				{ "\\u0041B", "AB" }, { "\\u00412", "A2" }, { "\\U00000041B", "AB" }, { "\\u00e9\\u00C9", "éÉ" },
				{ "\\u0000", "\0" }, { "\\uD7FF", "\237\159\191" }, { "\\uE000", "\238\128\128" },
				{ "\\U0001F600", "\240\159\152\128" }, { "\\U0010FFFF", "\244\143\191\191" },
				{ "\\uD800", nil }, { "\\uDFFF", nil }, { "\\U00110000", nil }, { "\\UFFFFFFFF", nil },
				{ "\\", nil }, { "a\\", nil }, { "\\q", nil }, { "\\x41", nil }, { "\\q00000041", nil }, { "\\/", nil },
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
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_bytes(helpers)
	register_escapes(helpers)
end

return M
