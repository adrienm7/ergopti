--- _shared/tests/lua/layouts/xkb/composer_checks_contract.lua

--- ==============================================================================
--- MODULE: Layout Composer Checks Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.composer` admits before anything is written: its
--- own settings, a composition, a layout source, an emulation table and a converter
--- target. The page is never trusted, so every rule is held from both sides.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.xkb.composer_fixture")

local function composer() return require("layouts.engine.composer.composer") end

local function settings_with(changes)
	return assert(composer().settings({ composer = Fixture.composer_table(changes) }))
end

--- Asserts a refusal: nothing, the page's "invalid" code, and the reason.
local function assert_refused(helpers, returned, reason, label)
	helpers.assert_nil(returned[1], label or reason)
	helpers.assert_eq(returned[2], "invalid", label or reason)
	helpers.assert_contains(tostring(returned[3]), reason, label)
end

local function describe_settings(helpers)
	helpers.it("returns the composer settings and nothing else of the defaults", function()
		local settings, err = composer().settings({ composer = Fixture.composer_table({ source_format = "any" }) })
		helpers.assert_eq(settings, Fixture.composer_table())
		helpers.assert_nil(err)
		helpers.assert_eq(settings_with({ max_target_bytes = 1 }).max_target_bytes, 1)
	end)

	helpers.it("refuses defaults without a composer table", function()
		for _, defaults in ipairs({ "text", {}, { composer = "text" }, 5 }) do
			local settings, err = composer().settings(defaults)
			helpers.assert_nil(settings)
			helpers.assert_contains(err, "no composer table")
		end
		helpers.assert_nil((composer().settings(nil)))
	end)

	helpers.it("refuses a setting that is no plain name, twice the same name, or no bound", function()
		for _, case in ipairs({
			{ "id", "Not an id!", "registry ids" }, { "family", "", "registry ids" },
			{ "folder", "a/b", "folder" }, { "folder", 5, "folder" }, { "folder", "", "folder" },
			{ "declaration_file", "../x", "declaration file" }, { "declaration_file", {}, "declaration file" },
			{ "source_file", "a b", "source file" }, { "source_file", {}, "source file" },
			{ "source_file", "composition.json", "source file" },
			{ "emulation_file", "a/b", "emulation file" }, { "emulation_file", {}, "emulation file" },
			{ "emulation_file", "composition.json", "emulation file" }, { "emulation_file", "source.toml", "emulation file" },
			{ "keylayout_file", "a.xml", "keylayout file" }, { "keylayout_file", {}, "keylayout file" },
			{ "keylayout_file", "a/b.keylayout", "keylayout file" },
			{ "target_file", "a.txt", "target file" }, { "target_file", {}, "target file" }, { "target_file", "a/b.json", "target file" },
			{ "target_file", "composition.json", "target file" }, { "target_file", "emulation.json", "target file" },
		}) do
			local settings, err = composer().settings({ composer = Fixture.composer_table({ [case[1]] = case[2] }) })
			helpers.assert_nil(settings, case[1])
			helpers.assert_contains(err, case[3], case[1])
		end
		for _, field in ipairs({ "max_declaration_bytes", "max_source_bytes", "max_emulation_bytes", "max_target_bytes" }) do
			for _, bound in ipairs({ 0, -4, 1.5, "10" }) do
				local settings, err = composer().settings({ composer = Fixture.composer_table({ [field] = bound }) })
				helpers.assert_nil(settings, field)
				helpers.assert_contains(err, "the composer " .. field .. " bound", field)
			end
		end
	end)

	-- Each of the five files must keep its own name, whichever earlier one it repeats.
	helpers.it("refuses a file sharing the name of any earlier one", function()
		for _, case in ipairs({
			{ { declaration_file = "x.keylayout", keylayout_file = "x.keylayout" }, "keylayout file" },
			{ { source_file = "x.keylayout", keylayout_file = "x.keylayout" }, "keylayout file" },
			{ { emulation_file = "x.keylayout", keylayout_file = "x.keylayout" }, "keylayout file" },
			{ { source_file = "x.json", target_file = "x.json" }, "target file" },
		}) do
			local settings, err = composer().settings({ composer = Fixture.composer_table(case[1]) })
			helpers.assert_nil(settings)
			helpers.assert_contains(err, case[2])
		end
	end)
end

--- The names both forms admit or refuse.
local function names()
	local accented = string.rep("\195\169", 64)
	return {
		good = { "a", accented, string.rep("x", 64), "two words" },
		bad = { "", " \t", accented .. "x", "a\1b", "a\31", "a\127", "a\0b", 5 },
	}
end

local function describe_composition(helpers)
	local function check(changes, keylayout, settings, max_bytes)
		return Fixture.pack(composer().check(settings or settings_with(), max_bytes or 5000, Fixture.declaration(changes),
			keylayout or Fixture.keylayout("Mine", "composed"), Fixture.decode))
	end

	helpers.it("admits a composition and says its name and convention", function()
		helpers.assert_eq(check(), { n = 3, { name = "Mine", convention = "ansi" } })
		helpers.assert_eq(check({ keycode_convention = "iso" })[1].convention, "iso")
		for _, name in ipairs(names().good) do
			helpers.assert_eq(check({ name = name }, Fixture.keylayout(name, "composed"))[1].name, name)
		end
	end)

	helpers.it("refuses a composition field by field", function()
		assert_refused(helpers, check({ schema_version = 2 }), "schema version")
		for _, name in ipairs(names().bad) do assert_refused(helpers, check({ name = name }), "layout name") end
		assert_refused(helpers, check({ keycode_convention = "jis" }), "convention")
		assert_refused(helpers, check({ keycode_convention = false }), "convention")
	end)

	helpers.it("refuses a compiled layout that is not the composition's", function()
		local good = Fixture.keylayout("Mine", "composed")
		assert_refused(helpers, check(nil, " " .. good), "plain .keylayout")
		assert_refused(helpers, check(nil, good .. "<!ENTITY"), "plain .keylayout")
		assert_refused(helpers, check(nil, "<?xml version='1.1'?>"), "readable .keylayout")
		assert_refused(helpers, check(nil, Fixture.keylayout("Other", "composed")), "named after")
		assert_refused(helpers, check(nil, Fixture.keylayout("Mine", "other")), "composer product")
	end)

	helpers.it("holds both texts to their bounds before reading them", function()
		local declaration, keylayout = Fixture.declaration(), Fixture.keylayout("Mine", "composed")
		local exact = settings_with({ max_declaration_bytes = #declaration })
		helpers.assert_not_nil(check(nil, keylayout, exact, #keylayout)[1], "both exactly at their bound")
		assert_refused(helpers, check(nil, keylayout, settings_with({ max_declaration_bytes = #declaration - 1 })),
			"the composition is larger than " .. #declaration - 1 .. " bytes")
		assert_refused(helpers, check(nil, keylayout, exact, #keylayout - 1),
			"the compiled layout is larger than " .. #keylayout - 1 .. " bytes")
		for _, texts in ipairs({ { {}, keylayout }, { declaration, {} } }) do
			assert_refused(helpers, Fixture.pack(composer().check(exact, 5000, texts[1], texts[2], Fixture.decode)), "as text")
		end
		for _, text in ipairs({ "{", "5" }) do
			assert_refused(helpers, Fixture.pack(composer().check(exact, 5000, text, keylayout, Fixture.decode)), "valid JSON")
		end
	end)
end

local function describe_source(helpers)
	local function check(changes, keylayout, settings, max_bytes)
		return Fixture.pack(composer().check_source(settings or settings_with(), max_bytes or 5000, Fixture.source(changes),
			keylayout or Fixture.keylayout("mine", "any"), Fixture.decode))
	end

	helpers.it("admits a source whose layout bears its id or its internal name", function()
		helpers.assert_eq(check(), { n = 3, { name = "My source", keyboard_name = "mine", convention = "iso" } })
		local internal = { exports = { macos = { internal_name = "Inside" } } }
		helpers.assert_eq(check(internal, Fixture.keylayout("Inside", "any"))[1].keyboard_name, "Inside")
		assert_refused(helpers, check(internal), "named after the source")
		for _, exports in ipairs({ "text", { macos = "text" }, { macos = { internal_name = 5 } }, { linux = {} } }) do
			helpers.assert_eq(check({ exports = exports })[1].keyboard_name, "mine")
		end
		for _, name in ipairs(names().good) do
			helpers.assert_eq(check({ layout = { id = "mine", name = name } })[1].name, name)
		end
	end)

	helpers.it("admits a preserved import as it is, under its own name and convention", function()
		local text = Fixture.keylayout("Imported", "any")
		helpers.assert_eq(check({ imported_keylayout = { text = text, convention = "ansi" } }, text)[1],
			{ name = "My source", keyboard_name = "Imported", convention = "ansi" })
		assert_refused(helpers, check({ imported_keylayout = { text = text .. " ", convention = "ansi" } }, text), "imported .keylayout")
		assert_refused(helpers, check({ imported_keylayout = { text = text, convention = "jis" } }, text), "convention")
		helpers.assert_eq(check({ imported_keylayout = "text" })[1].keyboard_name, "mine", "no import, a structured source")
	end)

	helpers.it("refuses a source field by field", function()
		assert_refused(helpers, check({ format = "other" }), "format or version")
		assert_refused(helpers, check({ version = 2 }), "format or version")
		assert_refused(helpers, check({ layout = "text" }), "layout name")
		for _, name in ipairs(names().bad) do assert_refused(helpers, check({ layout = { id = "mine", name = name } }), "layout name") end
		assert_refused(helpers, check({ layout = { id = "Not an id", name = "x" } }), "layout id")
		local good = Fixture.keylayout("mine", "any")
		assert_refused(helpers, check(nil, " " .. good), "plain .keylayout")
		assert_refused(helpers, check(nil, good .. "<!ENTITY"), "plain .keylayout")
		assert_refused(helpers, check(nil, "<?xml version='1.1'?>"), "readable .keylayout")
	end)

	helpers.it("holds both texts to their bounds before reading them", function()
		local source, keylayout = Fixture.source(), Fixture.keylayout("mine", "any")
		local exact = settings_with({ max_source_bytes = #source })
		helpers.assert_not_nil(check(nil, keylayout, exact, #keylayout)[1], "both exactly at their bound")
		assert_refused(helpers, check(nil, keylayout, settings_with({ max_source_bytes = #source - 1 })),
			"the layout source is larger than " .. #source - 1 .. " bytes")
		assert_refused(helpers, check(nil, keylayout, exact, #keylayout - 1),
			"the compiled layout is larger than " .. #keylayout - 1 .. " bytes")
		for _, texts in ipairs({ { {}, keylayout }, { source, {} } }) do
			assert_refused(helpers, Fixture.pack(composer().check_source(exact, 5000, texts[1], texts[2], Fixture.decode)), "as text")
		end
		for _, text in ipairs({ "{", "5" }) do
			assert_refused(helpers, Fixture.pack(composer().check_source(exact, 5000, text, keylayout, Fixture.decode)), "valid TOML")
		end
	end)
end

local function describe_emulation(helpers)
	local function check(text, settings)
		return Fixture.pack(composer().check_emulation(settings or settings_with(), text, Fixture.source(), "linux",
			Fixture.decode, Fixture.decode))
	end

	helpers.it("admits the emulation table of this source for this platform", function()
		local text = Fixture.emulation()
		helpers.assert_eq(check(text, settings_with({ max_emulation_bytes = #text })), { n = 3, true })
		assert_refused(helpers, check(text, settings_with({ max_emulation_bytes = #text - 1 })),
			"the emulation table is larger than " .. #text - 1 .. " bytes")
		for _, case in ipairs({ { {}, "as text" }, { "{", "valid JSON" }, { "5", "valid JSON" },
			{ Fixture.emulation({ version = 9 }), "cannot be performed" }, { Fixture.emulation({ layout = "other" }), "not the source's" },
			{ Fixture.emulation({ platform = "macos" }), "not compiled for linux" } }) do
			assert_refused(helpers, check(case[1]), case[2])
		end
	end)
end

local function describe_target(helpers)
	local function check(text, settings, platform, keyboard_name)
		return Fixture.pack(composer().check_target(settings or settings_with(), text, { keyboard_name = keyboard_name or "mine" },
			Fixture.source(), platform or "linux", Fixture.decode, Fixture.decode))
	end

	helpers.it("admits this source's converter target, with its fifth level", function()
		local text = Fixture.target()
		local admitted = check(text, settings_with({ max_target_bytes = #text }))[1]
		helpers.assert_eq(admitted.canonical, Fixture.canonical())
		helpers.assert_nil(admitted.level5)
		local level5 = { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }
		helpers.assert_eq(check(Fixture.target({ level5 = level5 }))[1].level5, level5)
		assert_refused(helpers, check(text, settings_with({ max_target_bytes = #text - 1 })),
			"the converter target is larger than " .. #text - 1 .. " bytes")
	end)

	-- The page writes these names (target_compiler.js): the target's extends the source's.
	helpers.it("names the target's format after the source's", function()
		helpers.assert_eq(composer().TARGET_FORMAT, composer().SOURCE_FORMAT .. "-target")
	end)

	helpers.it("refuses a target of another driver, source, name or form", function()
		assert_refused(helpers, check(Fixture.target({ platform = "macos" }), nil, "macos"), "installs no converter target")
		assert_refused(helpers, check(Fixture.target(), nil, "linux", "Other"), "not named after the source")
		for _, case in ipairs({ { {}, "as text" }, { "{", "valid JSON" }, { "5", "valid JSON" },
			{ Fixture.target({ format = "other" }), "format or version" }, { Fixture.target({ version = 2 }), "format or version" },
			{ Fixture.target({ platform = "macos" }), "not compiled for linux" }, { Fixture.target({ layout = "other" }), "not the source's" },
			{ Fixture.target({ canonical = Fixture.canonical({ map_set = "ghost" }) }), "canonical form: undefined_keymap_set" },
			{ Fixture.target({ level5 = { keys = {} } }), "cannot be written: the fifth level has no key" } }) do
			assert_refused(helpers, check(case[1]), case[2])
		end
	end)

	-- A crash of the planner is refused too, and its text shown.
	helpers.it("refuses a fifth level that is not even a table", function()
		assert_refused(helpers, check(Fixture.target({ level5 = 5 })), "cannot be written: ")
		helpers.assert_nil(check(Fixture.target({ level5 = 5 }))[3]:find("cannot be written: nil", 1, true))
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("layout composer checks (shared contract)", function()
		describe_settings(helpers)
		describe_composition(helpers)
		describe_source(helpers)
		describe_emulation(helpers)
		describe_target(helpers)
	end)
end

return M
