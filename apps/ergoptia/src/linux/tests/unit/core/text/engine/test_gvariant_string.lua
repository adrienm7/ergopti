--- tests/unit/core/text/engine/test_gvariant_string.lua

--- ==============================================================================
--- MODULE: GVariant String Admission Tests
--- DESCRIPTION:
--- gsettings prints values in GLib's own grammar. The first group decodes real
--- text with the real GLib; the second replaces the library to give the answers
--- GLib only gives when it fails, and counts what is released.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")

local MODULE = "core.text.engine.gvariant_string"
local REFUSAL = "invalid GVariant string"
local Decoder = require(MODULE)

helpers.describe("GVariant string: GLib's grammar", function()
	helpers.it("decodes one complete string whatever quotes and escapes GLib chose", function()
		for _, case in ipairs({
			{ "'abc'", "abc" },
			{ "''", "" },
			{ '"it\'s"', "it's" },
			{ "'tab\\tnew\\nline'", "tab\tnew\nline" },
			{ "'back\\\\slash \\'quote\\''", "back\\slash 'quote'" },
			{ "'\\u00e9'", "é" },
			{ "'fr+ergopti'", "fr+ergopti" },
			{ "  'padded'  ", "padded" },
		}) do
			local value, reason = Decoder.decode(case[1])
			helpers.assert_eq(value, case[2], case[1])
			helpers.assert_eq(reason, nil, case[1])
		end
	end)

	helpers.it("refuses anything but one complete string, without repeating it", function()
		for _, text in ipairs({
			"", "abc", "'open", "'a' 'b'", "'a'x", "1", "true", "['a']", "@as ['a']", "b'a'", "<'a'>",
			-- GLib reads these as strings of the named type; a string setting prints none.
			"objectpath '/a'", "@o '/a'", "signature 's'", "@g 's'", "@s 'x'",
			"('a', 'b')", "'a\0b'", "'a'\0", "\0",
		}) do
			local value, reason = Decoder.decode(text)
			helpers.assert_eq(value, nil, text)
			helpers.assert_eq(reason, REFUSAL, text)
		end
		for _, value in ipairs({ false, 12, {} }) do
			helpers.assert_eq((Decoder.decode(value)), nil)
			helpers.assert_eq(select(2, Decoder.decode(value)), REFUSAL)
		end
		helpers.assert_eq(select(2, Decoder.decode(nil)), REFUSAL)
	end)
end)

helpers.describe("GVariant string: native ownership", function()
	--- Decodes "'x'" over a GLib double and reports what it was asked to release.
	--- @param native table { variant?, error?, bytes?, length?, raises? }
	--- @return any value, any reason, string released, table asked
	local function decode_with(native)
		local released, asked = {}, {}
		local variant_cell, error_cell = ffi.new("char[1]"), ffi.new("char[1]")
		local variant = native.variant and ffi.cast("void *", variant_cell) or nil
		local library = {
			g_variant_parse = function(kind, text, limit, endptr, error_slot)
				asked = { kind = ffi.string(ffi.cast("const char *", kind)), text = text, limit = limit, endptr = endptr }
				if native.error then error_slot[0] = ffi.cast("void *", error_cell) end
				return variant
			end,
			g_variant_get_string = function(value, length)
				assert(value == variant, "the string must come from the parsed variant")
				if native.raises then error("native failure", 0) end
				length[0] = native.length or 0
				return native.bytes
			end,
			g_variant_unref = function(value)
				assert(value == variant, "only the parsed variant may be released")
				released[#released + 1] = "variant"
			end,
			g_error_free = function(value)
				assert(value == ffi.cast("void *", error_cell), "only the returned error may be freed")
				released[#released + 1] = "error"
			end,
		}
		local restore, native_load = helpers.keep_loaded({ MODULE }), ffi.load
		ffi.load = function() return library end
		local ok, value, reason = pcall(function()
			package.loaded[MODULE] = nil
			return require(MODULE).decode("'x'")
		end)
		ffi.load = native_load
		restore()
		if not ok then error(value, 0) end
		return value, reason, table.concat(released, ","), asked
	end

	helpers.it("copies the counted bytes, then releases the variant", function()
		local value, reason, released, asked = decode_with({ variant = true, bytes = "ab\0cd-beyond", length = 5 })
		helpers.assert_eq(value, "ab\0cd")
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(released, "variant")
		helpers.assert_eq({ asked.kind, asked.text, asked.limit == nil, asked.endptr == nil }, { "s", "'x'", true, true },
			"GLib must require a string that spans the whole input")
	end)

	for _, case in ipairs({
		{ name = "a refused parse", native = { error = true }, released = "error" },
		{ name = "a refusal without an error object", native = {}, released = "" },
		{ name = "an error beside a variant", native = { variant = true, error = true, bytes = "x", length = 1 }, released = "variant,error" },
		{ name = "a variant without bytes", native = { variant = true }, released = "variant" },
		{ name = "a raising accessor", native = { variant = true, raises = true }, released = "variant" },
	}) do
		helpers.it("refuses " .. case.name .. " and releases every allocation once", function()
			local value, reason, released = decode_with(case.native)
			helpers.assert_eq(value, nil)
			helpers.assert_eq(reason, REFUSAL)
			helpers.assert_eq(released, case.released)
		end)
	end
end)
