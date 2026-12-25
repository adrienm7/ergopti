--- tests/unit/platform/input/devices/test_keysym_library.lua

--- ==============================================================================
--- MODULE: Keysym Names From libxkbcommon
--- DESCRIPTION:
--- libxkbcommon answers for every name the built-in alphabet lacks. The library
--- here keeps the documented contract of the three functions used: counts with or
--- without the terminator, -1 for a refusal, a buffer that must hold the answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")

local SONAME, DEVELOPER_NAME = "xkbcommon.so.0", "xkbcommon"
local LONGEST = string.rep("n", 63)

-- Keysym, name and text: a name without text is a key that types nothing.
local KEYSYMS = {
	{ 0x00, "NoSymbol", nil },
	{ 0x01, "FirstSym", "\1" },
	{ 0x61, "a", "a" },
	{ 0x1002605, "U2605", "★" },
	{ 0x6d0, "Cyrillic_yu", "ю" },
	{ 0x101f600, "Smiley", "\240\159\152\128" },
	{ 0xffe1, "Shift_L", nil },
	{ 0xff00, "Blank", "" },
	{ 0x5001, LONGEST, nil },
	{ 0x5002, LONGEST .. "n", nil },
	{ 0x5003, "", nil },
}

--- Copies text into a buffer as C does, refusing to run past its end. What was
--- there before stays behind the terminator.
local function store(buffer, size, text)
	assert(size <= buffer.capacity, "the library would write past the buffer")
	buffer.bytes = text:sub(1, size - 1) .. "\0left over"
end

--- libxkbcommon over the keysyms above.
local function library()
	local function row(field, value)
		for _, entry in ipairs(KEYSYMS) do
			if entry[field] == value then return entry end
		end
	end
	local lib = { asked = 0 }
	function lib.xkb_keysym_from_name(name, flags)
		lib.asked = lib.asked + 1
		-- The library reads a number too.
		if name:match("^0x%x+$") then return tonumber(name) end
		for _, entry in ipairs(KEYSYMS) do
			-- Flag 1 is XKB_KEYSYM_CASE_INSENSITIVE.
			if entry[2] == name or (flags == 1 and entry[2]:lower() == name:lower()) then return entry[1] end
		end
		return 0
	end
	function lib.xkb_keysym_to_utf8(sym, buffer, size)
		assert(type(sym) == "number" and sym ~= 0, "a keysym")
		local text = (row(1, sym) or {})[3]
		if not text then return 0 end
		if #text + 1 > size then return -1 end
		store(buffer, size, text)
		return #text + 1
	end
	function lib.xkb_keysym_get_name(sym, buffer, size)
		assert(type(sym) == "number", "a keysym")
		-- C receives an integer: a fraction is cut before the library sees it.
		local entry = row(1, math.floor(sym))
		if not entry then return -1 end
		store(buffer, size, entry[2])
		return #entry[2]
	end
	return lib
end

--- Runs body(Keysym, ffi, lib) over a foreign function interface.
local function with_ffi(options, body)
	local lib = library()
	options.libraries = options.libraries and options.libraries(lib) or { [SONAME] = lib }
	local ffi = Fixture.ffi(options)
	Fixture.with_modules({ ffi = ffi }, function()
		body(helpers.fresh_module("platform.input.keysym"), ffi, lib)
	end)
end

helpers.describe("keysym library: names", function()
	helpers.it("gives the character of a name the built-in alphabet lacks", function()
		with_ffi({}, function(Keysym)
			helpers.assert_eq(Keysym.to_char("Cyrillic_yu"), "ю")
			helpers.assert_eq(Keysym.to_char("Smiley"), "\240\159\152\128", "four bytes and a terminator fit")
			helpers.assert_eq(Keysym.to_char("FirstSym"), "\1", "the lowest keysym is one")
			helpers.assert_eq(Keysym.to_char("Shift_L"), nil, "a modifier types nothing")
			helpers.assert_eq(Keysym.to_char("Blank"), nil, "a lone terminator is no character")
			helpers.assert_eq(Keysym.to_char("Unheard_of"), nil, "nor is a name nobody knows")
			helpers.assert_eq(Keysym.to_char("cyrillic_YU"), nil, "the case of a name matters")
		end)
	end)

	helpers.it("is not asked for a name that is known, dead or empty", function()
		with_ffi({}, function(Keysym, _, lib)
			Keysym.to_char("eacute")
			Keysym.to_char("U2605")
			Keysym.to_char("dead_acute")
			Keysym.to_char("")
			helpers.assert_eq(lib.asked, 0)
		end)
	end)

	helpers.it("is asked for a number that is no Unicode one", function()
		with_ffi({}, function(Keysym, _, lib)
			helpers.assert_eq(Keysym.to_char("0x6d0"), "ю", "a legacy number has the text of its keysym")
			helpers.assert_eq(Keysym.to_char("0x1008ff11"), nil, "a media key types nothing")
			helpers.assert_eq(lib.asked, 2)
		end)
	end)

	helpers.it("names a numeric keysym as a keymap would", function()
		with_ffi({}, function(Keysym)
			helpers.assert_eq(Keysym.name_of(0x61), "a", "one letter")
			helpers.assert_eq(Keysym.name_of(1), "FirstSym")
			helpers.assert_eq(Keysym.name_of(0x5001), LONGEST, "the longest name the buffer holds")
			helpers.assert_eq(Keysym.name_of(0x5002), nil, "a name cut by the buffer is no name")
			helpers.assert_eq(Keysym.name_of(0x5003), nil, "an empty name is none")
			helpers.assert_eq(Keysym.name_of(0x9999), nil, "an invalid keysym has no name")
			for _, value in ipairs({ 0, -1, 97.5, "97", true }) do
				helpers.assert_eq(Keysym.name_of(value), nil, tostring(value) .. " is no keysym")
			end
			helpers.assert_eq(Keysym.name_of(nil), nil)
		end)
	end)

	helpers.it("gives the text of a numeric keysym", function()
		with_ffi({}, function(Keysym)
			helpers.assert_eq(Keysym.from_id(0x61), "a")
			helpers.assert_eq(Keysym.from_id(1), "\1")
			helpers.assert_eq(Keysym.from_id(0x1002605), "★")
			helpers.assert_eq(Keysym.from_id(0xffe1), nil, "a modifier has no text")
			for _, value in ipairs({ 0, "97", true }) do
				helpers.assert_eq(Keysym.from_id(value), nil, tostring(value) .. " is no keysym")
			end
			helpers.assert_eq(Keysym.from_id(nil), nil)
		end)
	end)
end)

helpers.describe("keysym library: finding it", function()
	--- What a machine offers: the loads tried, whether the library answers, the log.
	local function outcome(options)
		local result = {}
		with_ffi(options, function(Keysym, ffi)
			result.log = Fixture.log_lines(function()
				result.bound = Keysym.to_char("Cyrillic_yu") == "ю"
				Keysym.to_char("Cyrillic_yu")
				result.named = Keysym.name_of(0x61) == "a"
				result.text = Keysym.from_id(0x61) == "a"
			end)
			result.loads, result.cdefs = ffi.loads, ffi.cdefs
		end)
		return result
	end

	--- Checks that the three questions were answered, or none was.
	local function assert_bound(result, expected, why)
		helpers.assert_eq({ result.bound, result.named, result.text }, { expected, expected, expected }, why)
	end

	helpers.it("loads the name every machine has, once", function()
		local result = outcome({})
		assert_bound(result, true)
		helpers.assert_eq(result.loads, { SONAME })
		helpers.assert_eq(#result.log, 1, "one line says it is bound")
		helpers.assert_eq(result.log[1].level, "debug")
	end)

	helpers.it("falls back to the developer's name", function()
		local result = outcome({ libraries = function(lib) return { [DEVELOPER_NAME] = lib } end })
		assert_bound(result, true)
		helpers.assert_eq(result.loads, { SONAME, DEVELOPER_NAME })
	end)

	helpers.it("does without it, and looks for it once", function()
		local result = outcome({ libraries = function() return {} end })
		assert_bound(result, false)
		helpers.assert_eq(result.loads, { SONAME, DEVELOPER_NAME }, "a missing library is not looked for at each key")
		helpers.assert_eq(#result.log, 1, "one line says so")
		helpers.assert_eq(result.log[1].level, "debug")
	end)

	helpers.it("shares its declarations with a module that made them first", function()
		for _, refusals in ipairs({ { [1] = "redefinition of xkb_keysym_from_name" },
			{ [2] = "attempt to redefine xkb_keysym_get_name" }, { [2] = "redefinition of xkb_keysym_get_name" } }) do
			assert_bound(outcome({ refusals = refusals, redefined = true }), true)
		end
	end)

	helpers.it("does without it when a declaration is refused", function()
		for cdef = 1, 2 do
			local result = outcome({ refusals = { [cdef] = "declaration specifier expected near 'int'" } })
			assert_bound(result, false, "declaration " .. cdef)
			helpers.assert_eq(result.loads, {}, "nothing is loaded for a refused declaration")
			helpers.assert_eq(result.cdefs, cdef, "and it is refused once")
		end
	end)

	helpers.it("does without it on a runtime with no foreign functions", function()
		for _, ffi in ipairs({ false, true }) do
			Fixture.with_modules({ ffi = ffi }, function()
				local Keysym = helpers.fresh_module("platform.input.keysym")
				helpers.assert_eq(Keysym.to_char("Cyrillic_yu"), nil)
				helpers.assert_eq(Keysym.name_of(0x61), nil)
				helpers.assert_eq(Keysym.from_id(0x61), nil)
				helpers.assert_eq(Keysym.to_char("eacute"), "é", "the built-in alphabet still types")
			end)
		end
	end)

	helpers.it("names nothing with a stand-in that cannot name", function()
		local Keysym = helpers.fresh_module("platform.input.keysym")
		Keysym._set_xkb_for_test({ from_name = function() return nil end, to_utf8 = function() return nil end })
		helpers.assert_eq(Keysym.name_of(0x61), nil)
		helpers.assert_eq(Keysym.to_char("Cyrillic_yu"), nil)
	end)
end)
