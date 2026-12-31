--- tests/unit/layouts/engine/test_input_source_identity.lua

--- ==============================================================================
--- MODULE: Input-source Identity Tests
--- DESCRIPTION:
--- Pins how the input-source layer reads a keyboard layout's identity: the
--- version and display name an Ergopti identifier carries, which records of the
--- native list are layouts and which one is selected, what counts as a legacy
--- identifier, and which installed bundle answers for a layout.
---
--- FEATURES & RATIONALE:
--- 1. Identifiers are the ones macOS and the shipped bundles really published,
---    so a case reads as a line of a user's input menu.
--- 2. The install folders are answered by a port that counts its reads: a menu
---    build that already read them must not read them again.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The shown name of the « plus » layout, from the products manifest.
local PLUS = require("core.text._generated.repo_paths").products["layout.display_plus"]

local MODULE, INSTALL = "layouts.engine.input_sources", "layouts.engine.registry.install"
local USER, SYSTEM = "/u/Library/Keyboard Layouts/", "/Library/Keyboard Layouts/"

--- Loads the module over stand-in install folders and native keycodes.
--- @param world table { bundles = dir → bundle, variants = bundle path → list, keycodes = table|nil }.
--- @param body function fn(IS, world)
local function with_sources(world, body)
	helpers.with_stub_scope({ MODULE, INSTALL }, function()
		world.reads = 0
		package.loaded[INSTALL] = {
			USER_LAYOUTS_DIR = USER, SYSTEM_LAYOUTS_DIR = SYSTEM,
			highest_installed = function(dir)
				world.reads = world.reads + 1
				return (world.bundles or {})[dir], true
			end,
			version_gt = function(a, b) return a[1] > b[1] end,
			bundle_variants = function(path) return (world.variants or {})[path] or {} end,
		}
		_G.hs = setmetatable({ keycodes = world.keycodes or {} }, { __index = _G.hs })
		body(require(MODULE), world)
	end)
end

--- Registers a case over an empty Mac.
--- @param name string
--- @param body function fn(IS)
local function case(name, body)
	helpers.it(name, function() with_sources({}, body) end)
end

--- The ids of the records marked selected.
--- @param records table
--- @return string ids Comma-separated.
local function selected(records)
	local ids = {}
	for _, record in ipairs(records) do
		if record.selected then ids[#ids + 1] = record.id end
	end
	return table.concat(ids, ",")
end

local function register_ergopti_names()
	case("reads the version an Ergopti identifier carries", function(IS)
		for id, version in pairs({
			["com.apple.keyboardlayout.ergopti.v2_2_0"] = { 2, 2, 0 },
			["com.apple.keylayout.ergopti.v2.3.1.plus"] = { 2, 3, 1 },
			["Ergopti_v10-20-30"] = { 10, 20, 30 },
			["Ergopti_v2_4"] = { 2, 4, 0 },
			["ergopti.v3"] = { 3, 0, 0 },
			["Ergopti_v3_plus"] = { 3, 0, 0 },
			[PLUS] = { 0, 0, 0 },
		}) do
			helpers.assert_eq(IS.extract_ergopti_version(id), version, id)
		end
		helpers.assert_nil(IS.extract_ergopti_version("com.apple.keylayout.French"))
		helpers.assert_nil(IS.extract_ergopti_version(nil))
		helpers.assert_nil(IS.extract_ergopti_version(5))
	end)

	case("names each Ergopti variant the way macOS shows it", function(IS)
		for id, display in pairs({
			["com.apple.keyboardlayout.ergopti"] = "Ergopti",
			["com.apple.keyboardlayout.ergopti.plus"] = PLUS,
			["com.apple.keyboardlayout.ergopti.v2_2_0.plus_plus.ansi"] = PLUS .. "+ ANSI v2.2.0",
			["com.apple.keyboardlayout.ergopti.plus.plus"] = PLUS .. "+",
			["Ergopti_v2_2_1_plus_ansi"] = PLUS .. " ANSI v2.2.1",
			["ERGOPTI_ANSI"] = "Ergopti ANSI",
			[PLUS] = PLUS,
			[PLUS .. "+"] = PLUS .. "+",
			["Ergopti_v0_0_1"] = "Ergopti v0.0.1",
			["Ergopti_v0_1"] = "Ergopti v0.1.0",
			["Ergopti_v3"] = "Ergopti v3.0.0",
		}) do
			helpers.assert_eq(IS.format_ergopti_display(id), display, id)
			helpers.assert_eq(IS.clean_layout_name(id), display, id)
		end
		helpers.assert_nil(IS.format_ergopti_display("French"))
		helpers.assert_nil(IS.format_ergopti_display(nil))
	end)

	case("strips the system prefixes of the other layouts", function(IS)
		for id, display in pairs({
			["com.apple.keylayout.French"] = "French",
			["com.apple.keyboardlayout.bepo"] = "bepo",
			["com.apple.inputmethod.Kotoeri"] = "Kotoeri",
			["com.apple.inputsource.Emoji"] = "Emoji",
			["org.com.apple.keylayout.X"] = "org.com.apple.keylayout.X",
		}) do
			helpers.assert_eq({ IS.clean_layout_name(id) }, { display }, id)
		end
		helpers.assert_eq(IS.clean_layout_name(nil), "nil")
		helpers.assert_eq(IS.clean_layout_name(5), "5")
	end)
end

local function register_native_list()
	--- One entry of `defaults read` output.
	local function layout(name) return '{ InputSourceKind = "Keyboard Layout"; "KeyboardLayout Name" = "' .. name .. '"; }' end

	case("lists each layout by its raw name and a readable one", function(IS)
		local records = IS.parse_active_layouts("(" .. table.concat({
			layout("Ergopti_v2_2_2_plus"), layout("US_Extended_v2_3"), layout("French-PC"),
			'{ InputSourceKind = "Input Mode"; "KeyboardLayout Name" = Kotoeri; }',
			'{ InputSourceKind = "Keyboard Layout"; }', '{ "KeyboardLayout Name" = Bepo; }',
		}, ",") .. ")", "Bepo")
		helpers.assert_eq(records, {
			{ id = "Ergopti_v2_2_2_plus", name = PLUS .. " v2.2.2", selected = false },
			{ id = "US_Extended_v2_3", name = "US Extended", selected = false },
			{ id = "French-PC", name = "French-PC", selected = false },
			{ id = "Bepo", name = "Bepo", selected = true },
		})
	end)

	case("answers no list for output that is not an array of entries", function(IS)
		for _, raw in ipairs({
			5, "", "(", '{ "KeyboardLayout Name" = French; }', "(French)", "((French))",
			"(" .. layout("French") .. ", { InputSourceKind = (a); \"KeyboardLayout Name\" = X; })",
			"(" .. layout("French") .. ", { \"KeyboardLayout Name\" = (a); })",
		}) do
			helpers.assert_nil(IS.parse_active_layouts(raw, "French"), tostring(raw))
		end
		helpers.assert_eq(IS.parse_active_layouts("()", "French"), {}, "an empty list is a list")
	end)

	case("marks the current layout by its raw name, its display, or its display without spaces", function(IS)
		local raw = "(" .. layout("Ergopti_v2_2_2_plus") .. "," .. layout("US_Extended_v2") .. ")"
		for current, expected in pairs({
			["Ergopti_v2_2_2_plus"] = "Ergopti_v2_2_2_plus",
			[PLUS .. " v2.2.2"] = "Ergopti_v2_2_2_plus",
			["ERGOPTI+  V2.2.2"] = "Ergopti_v2_2_2_plus",
			["USExtended"] = "US_Extended_v2",
			["Extended"] = "",
		}) do
			helpers.assert_eq(selected(IS.parse_active_layouts(raw, current)), expected, current)
		end
		helpers.assert_eq(selected(IS.parse_active_layouts(raw, nil)), "")
	end)

	case("marks none when the current name fits several layouts", function(IS)
		local raw = "(" .. layout("French_v1") .. "," .. layout("French") .. "," .. layout("French_v2") .. ")"
		helpers.assert_eq(selected(IS.parse_active_layouts(raw, "French")), "")
	end)
end

local function register_fast_list()
	helpers.it("lists the layouts Hammerspoon knows until the first probe answers", function()
		with_sources({ keycodes = { layouts = function() return { "Ergopti_v2_2_2_plus", "French - PC" } end } }, function(IS)
			helpers.assert_eq(IS.compute_active_layouts_fast("French - PC"), {
				{ id = "Ergopti_v2_2_2_plus", name = PLUS .. " v2.2.2", selected = false },
				{ id = "French - PC", name = "French - PC", selected = true },
			})
		end)
	end)

	helpers.it("lists nothing where Hammerspoon has no layout list", function()
		for _, keycodes in ipairs({ {}, { layouts = true }, { layouts = function() return nil end } }) do
			with_sources({ keycodes = keycodes }, function(IS)
				helpers.assert_eq(IS.compute_active_layouts_fast("French"), {})
			end)
		end
		with_sources({}, function(IS)
			rawset(_G.hs, "keycodes", false)
			helpers.assert_eq(IS.compute_active_layouts_fast("French"), {})
		end)
	end)
end

local function register_legacy()
	case("tells a legacy Ergopti identifier from a current or a foreign one", function(IS)
		for id, legacy in pairs({
			["Ergopti"] = true, ["Ergopti_plus_plus_ansi"] = true, ["Ergopti_v2"] = true,
			["Ergopti_v2_2"] = true, ["Ergopti_v2.2.1.7_plus"] = true, ["ergopti.v2_2_0.plus"] = true,
			["ergopti.v2_2_0_plus"] = true, ["com.apple.keylayout.ergopti"] = true,
			["com.apple.keylayout.ergopti.plus.ansi"] = true, ["com.apple.keyboardlayout.ergopti.v2.plus_plus"] = true,
			["com.apple.keyboardlayout.ergopti"] = false, ["com.apple.keyboardlayout.ergopti.plus"] = false,
			["com.apple.keyboardlayout.ergopti.v2_plus"] = false, ["com.apple.keylayout.Ergopti_plus"] = false,
			["com.apple.keylayout.ergoptix"] = false, ["Ergopti.plus"] = false, ["Ergopti_vX"] = false,
			["Ergopti_v2_custom"] = false, ["Ergopti_v2_2_plusx"] = false, ["My Ergopti"] = false,
			["French"] = false, ["com-apple-keylayout-ergopti"] = false,
		}) do
			helpers.assert_eq(IS.is_legacy_ergopti_id(id), legacy, id)
		end
		helpers.assert_eq(IS.is_legacy_ergopti_id(nil), false)
	end)

	case("moves a legacy identifier to the stable third-party namespace", function(IS)
		for old, stable in pairs({
			["com.apple.keylayout.ergopti.plus"] = "com.apple.keyboardlayout.ergopti.plus",
			["com.apple.keyboardlayout.ergopti.v2_2_0.plus"] = "com.apple.keyboardlayout.ergopti.plus",
			["com.apple.keylayout.ergopti.v12.3.45"] = "com.apple.keyboardlayout.ergopti",
			["com.apple.keyboardlayout.ergopti.v2_4.ansi"] = "com.apple.keyboardlayout.ergopti.ansi",
			["com.apple.keyboardlayout.ergopti.v13.ansi"] = "com.apple.keyboardlayout.ergopti.ansi",
			["com.apple.keyboardlayout.ergopti.ansi"] = "com.apple.keyboardlayout.ergopti.ansi",
		}) do
			helpers.assert_eq({ IS.migrate_legacy_id(old) }, { stable }, old)
		end
		helpers.assert_eq(IS.migrate_legacy_id(5), 5)
	end)
end

local function register_installed()
	local OLD, NEW = { name = "Ergopti_v2.bundle", version = { 2, 0, 0 } }, { name = "Ergopti_v3.bundle", version = { 3, 0, 0 } }

	helpers.it("answers the highest installed version of both folders", function()
		for _, expected in ipairs({
			{ OLD, NEW, NEW.version }, { NEW, OLD, NEW.version }, { OLD, nil, OLD.version }, { nil, OLD, OLD.version },
		}) do
			with_sources({ bundles = { [USER] = expected[1], [SYSTEM] = expected[2] } }, function(IS, world)
				helpers.assert_eq(IS.resolve_installed_ergopti_version(), expected[3])
				helpers.assert_eq(world.reads, 2)
			end)
			with_sources({ bundles = { [USER] = { version = { 9 } }, [SYSTEM] = { version = { 9 } } } }, function(IS, world)
				helpers.assert_eq(IS.resolve_installed_ergopti_version({ user = expected[1], system = expected[2] }), expected[3])
				helpers.assert_eq(world.reads, 0, "folders already read are not read again")
				helpers.assert_nil(IS.resolve_installed_ergopti_version({}))
			end)
		end
		with_sources({}, function(IS) helpers.assert_nil(IS.resolve_installed_ergopti_version()) end)
	end)

	helpers.it("reports the active Ergopti layout with the version the user runs", function()
		with_sources({ bundles = { [USER] = NEW } }, function(IS)
			local stable = { id = "com.apple.keyboardlayout.ergopti.plus", name = PLUS }
			local versioned = { id = "Ergopti_v0_1", name = "Ergopti v0.1.0" }
			local french = { id = "French", name = "French" }
			helpers.assert_eq(IS.ergopti_in_active_layouts({ french, stable, versioned }),
				{ present = true, name = PLUS, id = stable.id, version = { 3, 0, 0 } })
			helpers.assert_eq(IS.ergopti_in_active_layouts({ versioned }).version, { 0, 1, 0 })
			helpers.assert_eq(IS.ergopti_in_active_layouts({ { id = "Ergopti_v0_0_1" } }).version, { 0, 0, 1 })
			helpers.assert_eq(IS.ergopti_in_active_layouts({ { id = "Ergopti_v1" } }).version, { 1, 0, 0 })
			helpers.assert_eq(IS.ergopti_in_active_layouts({ stable }, {}).version, { 0, 0, 0 },
				"no bundle on disk leaves the version unknown")
			helpers.assert_eq(IS.ergopti_in_active_layouts({ french, {}, { id = 5 }, false }), { present = false })
		end)
	end)

	helpers.it("maps the layouts of the system bundle first, then of the user's", function()
		local DECLARED = { { name = "Ergopti_v3_plus", tis_id = "com.apple.keyboardlayout.ergopti.plus" } }
		local variants = { ["/Library/Keyboard Layouts/Ergopti_v2.bundle"] = DECLARED, ["/u/Library/Keyboard Layouts/Ergopti_v3.bundle"] = {
			{ name = "Ergopti_v3", tis_id = "com.apple.keyboardlayout.ergopti" } } }
		local bundles = { [SYSTEM] = OLD, [USER] = NEW }
		with_sources({ bundles = bundles, variants = variants }, function(IS, world)
			local map, listed = IS.build_kl_name_to_tis_id()
			helpers.assert_eq(map, { Ergopti_v3_plus = "com.apple.keyboardlayout.ergopti.plus" })
			helpers.assert_eq(listed, DECLARED)
			world.reads = 0
			helpers.assert_eq(IS.build_kl_name_to_tis_id({ user = NEW }), { Ergopti_v3 = "com.apple.keyboardlayout.ergopti" })
			helpers.assert_eq(IS.build_kl_name_to_tis_id({ system = OLD }), map)
			helpers.assert_nil(IS.build_kl_name_to_tis_id({}))
			helpers.assert_eq(world.reads, 0, "folders already read are not read again")
			bundles[SYSTEM] = nil
			helpers.assert_eq(IS.build_kl_name_to_tis_id(), { Ergopti_v3 = "com.apple.keyboardlayout.ergopti" })
		end)
	end)
end

local function register_live()
	local PROBE = "layouts.adapters.keyboard_source_probe"

	case("matches a layout turned on by its name, its display or the end of its identifier", function(IS)
		local live = { names = { "French", PLUS .. " v2.2.2" }, ids = { "Exact", "org.unknown.keylayout.Loose" } }
		for name, on in pairs({
			French = true, Ergopti_v2_2_2_plus = true, Exact = true, Loose = true,
			oose = false, German = false, Ergopti_v2_2_2 = false, ["Frenc"] = false,
		}) do
			helpers.assert_eq({ IS.is_live_enabled(name, live) }, { on }, name)
		end
		helpers.assert_eq(IS.is_live_enabled("French", {}), false)
		for _, name in ipairs({ "", 5 }) do
			helpers.assert_eq({ IS.is_live_enabled(name, live) }, { nil, "invalid_name" })
		end
	end)

	helpers.it("reads the live list itself when none is given", function()
		helpers.with_stub_scope({ PROBE }, function()
			with_sources({}, function(IS)
				package.loaded[PROBE] = { enabled_layouts = function() return { names = { "French" }, ids = {} }, nil end }
				helpers.assert_eq(IS.is_live_enabled("French"), true)
				package.loaded[PROBE] = { enabled_layouts = function() return nil, "no list" end }
				helpers.assert_eq({ IS.is_live_enabled("French") }, { nil, "live_state_unreadable" })
			end)
		end)
	end)
end

helpers.describe("input-source identity: Ergopti names", register_ergopti_names)
helpers.describe("input-source identity: native list", register_native_list)
helpers.describe("input-source identity: Hammerspoon's own list", register_fast_list)
helpers.describe("input-source identity: legacy identifiers", register_legacy)
helpers.describe("input-source identity: installed bundles", register_installed)
helpers.describe("input-source identity: live state", register_live)
