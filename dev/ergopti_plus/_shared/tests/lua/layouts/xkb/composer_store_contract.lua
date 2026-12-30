--- _shared/tests/lua/layouts/xkb/composer_store_contract.lua

--- ==============================================================================
--- MODULE: Layout Composer Store Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.composer` reads back from its folder (the converter
--- target, the emulation table, the copy kept for the emulation alone), the record
--- entry it writes for the composed layout, and the layouts it offers to compose from.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.xkb.composer_fixture")

local function composer() return require("layouts.engine.composer.composer") end

local function settings_with(changes)
	return assert(composer().settings({ composer = Fixture.composer_table(changes) }))
end

--- Read ports over in-memory files; `false` is a file that exists and cannot be read.
local function ports(files)
	return {
		exists = function(path) return files[path] ~= nil end,
		read = function(path) return files[path] or nil end,
		decode_json = Fixture.decode, decode_toml = Fixture.decode,
	}
end

--- The refusals the two stored JSON files share: `read(settings, files)` reads one.
local function check_stored_json(helpers, read, path, field, text, what)
	helpers.assert_eq(read(settings_with(), {}), { n = 2 }, "none stored is no error")
	helpers.assert_not_nil(read(settings_with({ [field] = #text }), { [path] = text })[1], "exactly at its bound")
	for _, case in ipairs({
		{ settings_with({ [field] = #text - 1 }), text, "larger than its bound" }, { settings_with(), false, "unreadable" },
		{ settings_with(), "{", "is not JSON" }, { settings_with(), "5", "is not JSON" },
	}) do
		local returned = read(case[1], { [path] = case[2] })
		helpers.assert_nil(returned[1])
		helpers.assert_contains(tostring(returned[2]), "the stored " .. what .. " " .. path)
		helpers.assert_contains(returned[2], case[3])
	end
end

local function describe_reads(helpers)
	helpers.it("reads the stored converter target, checked again", function()
		local function read(settings, files) return Fixture.pack(composer().read_target(settings, "/config/", ports(files))) end
		local path, level5 = Fixture.PATHS.target, { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }
		helpers.assert_eq(read(settings_with(), { [path] = Fixture.target({ level5 = level5 }) }),
			{ n = 2, { canonical = Fixture.canonical(), level5 = level5 } })
		check_stored_json(helpers, read, path, "max_target_bytes", Fixture.target(), "converter target")
		local returned = read(settings_with(), { [path] = Fixture.target({ canonical = Fixture.canonical({ map_set = "ghost" }) }) })
		helpers.assert_nil(returned[1])
		helpers.assert_contains(returned[2], "the stored converter target " .. path .. " is refused: undefined_keymap_set")
	end)

	helpers.it("reads the stored emulation table", function()
		local function read(settings, files) return Fixture.pack(composer().read_emulation(settings, "/config/", ports(files))) end
		helpers.assert_eq(read(settings_with(), { [Fixture.PATHS.emulation] = '{"any":1}' }), { n = 2, { any = 1 } })
		check_stored_json(helpers, read, Fixture.PATHS.emulation, "max_emulation_bytes", Fixture.emulation(), "emulation table")
	end)

	helpers.it("reads the copy kept for the emulation alone, checked as a save", function()
		local keylayout = Fixture.keylayout("mine", "any")
		local function read(files, bound)
			return Fixture.pack(composer().read_composed(settings_with(), "/config/", bound or 5000, ports(files)))
		end
		local both = { [Fixture.PATHS.keylayout] = keylayout, [Fixture.PATHS.source] = Fixture.source() }
		helpers.assert_eq(read(both), { n = 2, { text = keylayout, convention = "iso" } })
		helpers.assert_eq(read({ [Fixture.PATHS.source] = Fixture.source() }), { n = 2 }, "no copy is no error")
		for _, files in ipairs({
			{ [Fixture.PATHS.keylayout] = keylayout }, { [Fixture.PATHS.keylayout] = false, [Fixture.PATHS.source] = Fixture.source() },
			{ [Fixture.PATHS.keylayout] = keylayout, [Fixture.PATHS.source] = false },
		}) do
			local returned = read(files)
			helpers.assert_nil(returned[1])
			helpers.assert_contains(returned[2], "the stored composed layout " .. Fixture.PATHS.keylayout .. " or its source is unreadable")
		end
		local returned = read(both, #keylayout - 1)
		helpers.assert_nil(returned[1])
		helpers.assert_contains(returned[2], "is refused: the compiled layout is larger")
	end)

	helpers.it("gives a registry the same copy through its own readers and bound", function()
		local keylayout = Fixture.keylayout("mine", "any")
		local files = ports({ [Fixture.PATHS.keylayout] = keylayout, [Fixture.PATHS.source] = Fixture.source() })
		local resolved = { exists = files.exists, read = files.read, settings = { max_file_bytes = #keylayout } }
		helpers.assert_eq(composer().registry_copy(settings_with(), "/config/", resolved, Fixture.decode), { text = keylayout, convention = "iso" })
		resolved.settings.max_file_bytes = #keylayout - 1
		helpers.assert_nil((composer().registry_copy(settings_with(), "/config/", resolved, Fixture.decode)))
		local copy, err = composer().registry_copy(nil, "/config/", resolved, Fixture.decode)
		helpers.assert_nil(copy)
		helpers.assert_contains(err, "settings are unreadable")
	end)
end

local function describe_entry(helpers)
	helpers.it("records the composition as an ordinary installed layout", function()
		local expected = {
			id = "composed", name = "Mine", family = "own", keyboard_name = "Mine", version = "1.0.0", file = "composed/composed.keylayout",
			sha256 = "digest", size = 4, keycode_convention = "ansi", licence = "", author = "", homepage = "", languages = {},
			platforms = { "macos" },
		}
		helpers.assert_eq(composer().entry(settings_with(), { name = "Mine", convention = "ansi" }, "text", "digest", "macos"), expected)
		expected.keyboard_name = "inside"
		helpers.assert_eq(composer().entry(settings_with(), { name = "Mine", keyboard_name = "inside", convention = "ansi" },
			"text", "digest", "macos"), expected)
	end)
end

--- The sources offered for an environment, the paths it read, and its warnings.
local function sources(changes, files)
	local read, warnings, answers = {}, 0, {}
	local env = {
		platform = "linux", composer_id = "composed", bundled_dir = "/bundled/", local_dir = "/local/",
		read = function(path)
			read[#read + 1] = path
			return files[path]
		end,
		sha256 = function(text, callback)
			if text == "undigested" then callback(nil, "no tool") else callback("sum of " .. text, nil) end
		end,
		log = function(level) if level == "warn" then warnings = warnings + 1 end end,
	}
	for name, value in pairs(changes) do env[name] = value end
	composer().sources(env, function(found) answers[#answers + 1] = found end)
	assert(#answers == 1, "the sources are given once")
	return answers[1], read, warnings
end

--- A registry entry whose file holds `text`.
local function entry(id, text, changes)
	local out = { id = id, name = "Name of " .. id, file = id .. ".keylayout", size = #text, sha256 = "sum of " .. text,
		keycode_convention = "iso", platforms = { "macos", "linux" } }
	for name, value in pairs(changes or {}) do out[name] = value end
	return out
end

local function describe_sources(helpers)
	helpers.it("offers the shipped layouts of this platform, then the installed ones by id", function()
		local offered, read, warnings = sources({
			bundled_index = { layouts = { entry("b", "text b"), entry("composed", "x"), entry("far", "x", { distribution = "download" }),
				entry("mac", "x", { platforms = { "macos" } }), entry("odd", "x", { platforms = "linux" }), entry("a", "text a") } },
			installed = { z = entry("z", "text z", { name = "", keycode_convention = "ansi" }), far = entry("far", "text far", { name = 5 }),
				b = entry("b", "installed b"), composed = entry("composed", "x") },
		}, { ["/bundled/b.keylayout"] = "text b", ["/bundled/a.keylayout"] = "text a", ["/local/z.keylayout"] = "text z",
			["/local/far.keylayout"] = "text far" })
		helpers.assert_eq(offered, {
			{ id = "b", name = "Name of b", convention = "iso", text = "text b" }, { id = "a", name = "Name of a", convention = "iso", text = "text a" },
			{ id = "far", name = "far", convention = "iso", text = "text far" }, { id = "z", name = "z", convention = "ansi", text = "text z" },
		})
		helpers.assert_eq(read, { "/bundled/b.keylayout", "/bundled/a.keylayout", "/local/far.keylayout", "/local/z.keylayout" })
		helpers.assert_eq(warnings, 0)
	end)

	helpers.it("leaves out, with a warning, a layout it cannot read or verify", function()
		local offered, _, warnings = sources({ installed = { a = entry("a", "text"), b = entry("b", "text"), c = entry("c", "undigested"),
			d = entry("d", "text") } }, { ["/local/b.keylayout"] = "next", ["/local/c.keylayout"] = "undigested", ["/local/d.keylayout"] = "text" })
		helpers.assert_eq(offered, { { id = "d", name = "Name of d", convention = "iso", text = "text" } })
		helpers.assert_eq(warnings, 3)
	end)

	helpers.it("offers nothing without a readable index, its folder or an installed layout", function()
		for _, changes in ipairs({
			{}, { bundled_index = "text" }, { bundled_index = { layouts = "text" } },
			{ bundled_index = { layouts = { entry("a", "text") } }, bundled_dir = false },
		}) do
			local offered, read = sources(changes, {})
			helpers.assert_eq(offered, {})
			helpers.assert_eq(read, {})
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("layout composer store (shared contract)", function()
		describe_reads(helpers)
		describe_entry(helpers)
		describe_sources(helpers)
	end)
end

return M
