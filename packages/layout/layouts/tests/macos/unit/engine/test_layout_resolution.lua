--- tests/unit/layouts/engine/test_layout_resolution.lua

--- ==============================================================================
--- MODULE: Layout Resolution Contract Tests
--- DESCRIPTION:
--- Pins the promises of the keyboard layout resolver that a wrong key would
--- break: the fixed Carbon-to-HID position of every key, the virtual keyboard
--- product each choice deploys, the convention a key arrives in, and the refusal
--- of incomplete registry metadata.
---
--- FEATURES & RATIONALE:
--- 1. Positions are written from Apple's Events.h kVK codes and the USB HID names
---    Karabiner uses, as one compact text, never read from the module.
--- 2. Native maps are walked in a fixed order, so a lookup that takes the wrong
---    entry fails on every run and not on one hash order in two.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Carbon virtual keycode → key position on the ANSI virtual keyboard.
local POSITIONS = [[
0=a 1=s 2=d 3=f 4=h 5=g 6=z 7=x 8=c 9=v 10=non_us_backslash 11=b 12=q 13=w 14=e 15=r 16=y 17=t
18=1 19=2 20=3 21=4 22=6 23=5 24=equal_sign 25=9 26=7 27=hyphen 28=8 29=0 30=close_bracket 31=o
32=u 33=open_bracket 34=i 35=p 37=l 38=j 39=quote 40=k 41=semicolon 42=backslash 43=comma 44=slash
45=n 46=m 47=period 48=tab 49=spacebar 50=grave_accent_and_tilde 51=delete_or_backspace 53=escape
55=left_command 56=left_shift 57=caps_lock 58=left_option 59=left_control 60=right_shift
61=right_option 62=right_control 63=fn 64=f17 65=keypad_period 67=keypad_asterisk 69=keypad_plus
71=keypad_num_lock 75=keypad_slash 76=keypad_enter 78=keypad_hyphen 79=f18 80=f19
81=keypad_equal_sign 82=keypad_0 83=keypad_1 84=keypad_2 85=keypad_3 86=keypad_4 87=keypad_5
88=keypad_6 89=keypad_7 91=keypad_8 92=keypad_9 96=f5 97=f6 98=f7 99=f3 100=f8 101=f9 103=f11
105=f13 106=f16 107=f14 109=f10 111=f12 113=f15 118=f4 120=f2 122=f1 123=left_arrow
124=right_arrow 125=down_arrow 126=up_arrow
]]
local POSITION_COUNT = 102

--- Loads the resolver over one native keycode map.
--- @param map any Value of hs.keycodes.map.
--- @return table Layout
local function load(map)
	local Layout = helpers.load_with_stubs("layouts.engine.layout")
	_G.hs.keycodes.map = map
	return Layout
end

--- Builds a native-like map whose entries are walked in the listed order.
--- @param entries table List of { key, value }.
--- @return table map
local function ordered_map(entries)
	local map = {}
	for _, entry in ipairs(entries) do map[entry[1]] = entry[2] end
	return setmetatable(map, { __pairs = function()
		local index = 0
		return function()
			index = index + 1
			if entries[index] then return entries[index][1], entries[index][2] end
		end
	end })
end

--- Expects a call to be refused with a message naming the cause.
--- @param fragment string Part of the message a caller or a report reads.
--- @param call function
local function refuses(fragment, call)
	helpers.assert_contains(tostring(helpers.assert_throws(call)), fragment)
end

local function register_positions()
	helpers.it("names every Carbon position by its physical key, in both directions", function()
		local map, expected = {}, {}
		for code, name in POSITIONS:gmatch("(%d+)=(%S+)") do
			expected[#expected + 1] = { tonumber(code), name }
			map[tonumber(code)] = "typed " .. code
			map["typed " .. code] = tonumber(code)
		end
		helpers.assert_eq(#expected, POSITION_COUNT, "the table of positions was read whole")
		local Layout = load(map)
		for _, pair in ipairs(expected) do
			local typed = "typed " .. pair[1]
			helpers.assert_eq(Layout.key_code_for_char(typed, "ansi"), pair[2], "position of " .. typed)
			helpers.assert_eq(Layout.char_for_key_code(pair[2], "ansi"), typed, "character of " .. pair[2])
		end
	end)

	helpers.it("answers the character itself when its keycode is no known position", function()
		helpers.assert_eq(load({ c = 200 }).key_code_for_char("c"), "c")
	end)
end

local function register_native_map()
	helpers.it("believes the map's own character entry before its numeric entries", function()
		helpers.assert_eq(load({ c = 31, [0] = "c" }).key_code_for_char("c"), "o")
	end)

	helpers.it("finds a character of a numeric-only map at the first key that types it", function()
		local Layout = load(ordered_map({ { 0, "a" }, { "label", "c" }, { 31, "c" }, { 8, "c" } }))
		helpers.assert_eq(Layout.key_code_for_char("c"), "o")
	end)

	helpers.it("compares and answers digits a map holds as numbers as text", function()
		local Layout = load({ [18] = 7 })
		helpers.assert_eq(Layout.key_code_for_char("7"), "1")
		helpers.assert_eq(Layout.char_for_key_code("1"), "7")
	end)

	helpers.it("answers the name itself without asking the native map for no key", function()
		local Layout = load(setmetatable({}, { __index = function(_, key)
			if key == nil then error("the native map was asked for no key") end
		end }))
		helpers.assert_eq(Layout.char_for_key_code("nonexistent_key"), "nonexistent_key")
	end)

	helpers.it("reports once, in a line that can be written, each character it could not place", function()
		helpers.with_stub_scope({ "core.logger.engine.logger" }, function()
			local logger, warnings = helpers.make_logger_stub(), 0
			-- The real logger formats its line: a missing value there is lost.
			logger.warn = function(component, message, ...)
				helpers.assert_eq(component, "layout", "the line names its component")
				helpers.assert_contains(string.format(message, ...), "'c'")
				warnings = warnings + 1
			end
			package.loaded["core.logger.engine.logger"] = logger
			for index, map in ipairs({ 42, {}, { c = 200 } }) do
				helpers.assert_eq(load(map).key_code_for_char("c"), "c")
				helpers.assert_eq(warnings, index)
			end
		end)
	end)

	helpers.it("assumes QWERTY when the native map is no table", function()
		helpers.assert_eq(load(42).key_code_for_char("c"), "c")
	end)

	helpers.it("assumes QWERTY when the native map raises, whatever it raises", function()
		for _, raised in ipairs({ "no keyboard", { c = 31, [31] = "c" } }) do
			local Layout = load(nil)
			setmetatable(_G.hs.keycodes, { __index = function() error(raised, 0) end })
			helpers.assert_eq(Layout.key_code_for_char("c"), "c")
			helpers.assert_eq(Layout.char_for_key_code("o"), "o")
		end
	end)
end

local function register_products()
	helpers.it("deploys the chosen product, and ANSI for the automatic choice", function()
		local Layout = load({})
		for choice, product in pairs({ ansi = "ansi", iso = "iso", auto = "ansi" }) do
			helpers.assert_eq(Layout.virtual_keyboard_product(choice), product, choice)
		end
		refuses("must be auto, iso or ansi, got jis", function() Layout.virtual_keyboard_product("jis") end)
		refuses("got nil", function() Layout.virtual_keyboard_product(nil) end)
		refuses("test_layout_resolution.lua", function() Layout.virtual_keyboard_product("jis") end)
	end)

	helpers.it("resolves the default product from the shipped virtual keyboard choice", function()
		local Layout = load({ c = 10 })
		helpers.assert_eq(Layout.default_virtual_keyboard_product(), "ansi")
		helpers.assert_eq(Layout.key_code_for_char("c"), "non_us_backslash")
		helpers.with_stub_scope({ "menu.engine.manifest_reader", "layouts.engine.layout" }, function()
			package.loaded["menu.engine.manifest_reader"] = {
				default_for = function(key) return key == "layout.virtual_keyboard" and "iso" or "auto" end,
			}
			helpers.assert_eq(require("layouts.engine.layout").default_virtual_keyboard_product(), "iso")
		end)
	end)

	helpers.it("swaps only the ISO pair, and only through the ISO product", function()
		local Layout = load({})
		for _, case in ipairs({
			{ "non_us_backslash", "iso", "grave_accent_and_tilde" },
			{ "grave_accent_and_tilde", "iso", "non_us_backslash" },
			{ "o", "iso", "o" },
			{ "non_us_backslash", "ansi", "non_us_backslash" },
			{ "grave_accent_and_tilde", "ansi", "grave_accent_and_tilde" },
		}) do
			helpers.assert_eq(Layout.product_key_name(case[1], case[2]), case[3], case[1] .. " through " .. case[2])
		end
		helpers.assert_nil(Layout.product_key_name(nil, "iso"), "an unknown position stays unnamed")
		refuses("must be ansi or iso", function() Layout.product_key_name("o", "jis") end)
	end)

	helpers.it("tells the convention a key arrives in from the layout's and the product's", function()
		local Layout = load({})
		for _, case in ipairs({
			{ "ansi", "ansi", "ansi" }, { "iso", "ansi", "iso" },
			{ "ansi", "iso", "iso" }, { "iso", "iso", "ansi" },
		}) do
			helpers.assert_eq(Layout.arrival_form(case[1], case[2]), case[3], case[1] .. " through " .. case[2])
		end
		refuses("convention must be ansi or iso", function() Layout.arrival_form("jis", "ansi") end)
		refuses("product must be ansi or iso", function() Layout.arrival_form("ansi", "jis") end)
	end)
end

local function register_keyboard_form()
	helpers.it("reads the registry itself when no snapshot is given", function()
		helpers.with_stub_scope({ "layouts.engine.registry.registry", "layouts.engine.layout" }, function()
			package.loaded["layouts.engine.registry.registry"] = { snapshot = function()
				return { active = "bepo", installed = { bepo = { id = "bepo", keycode_convention = "iso" } } }
			end }
			helpers.assert_eq(require("layouts.engine.layout").keyboard_form(), "iso")
		end)
	end)

	helpers.it("falls back to the catalogue when the installed list is missing", function()
		helpers.assert_eq(load({}).keyboard_form({ active = "bepo",
			index = { layouts = { { id = "bepo", keycode_convention = "iso" } } } }), "iso")
	end)

	helpers.it("refuses metadata that cannot prove the active layout's convention", function()
		local Layout = load({})
		local iso = { id = "bepo", keycode_convention = "iso" }
		for _, case in ipairs({
			{ "snapshot is unavailable", false },
			{ "snapshot is unavailable", {} },
			{ "ownership is ambiguous", { active = "", active_error = "two layouts" } },
			{ "metadata is unavailable", { active = "bepo", installed = { bepo = true } } },
			{ "metadata is unavailable", { active = "azerty", installed = { azerty = iso } } },
			{ "convention is invalid", { active = "bepo", installed = { bepo = { id = "bepo" } } } },
		}) do
			refuses(case[1], function() Layout.keyboard_form(case[2]) end)
		end
	end)
end

helpers.describe("layout resolution: physical positions", register_positions)
helpers.describe("layout resolution: native keycode map", register_native_map)
helpers.describe("layout resolution: virtual keyboard product", register_products)
helpers.describe("layout resolution: active layout convention", register_keyboard_form)
