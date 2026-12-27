--- tests/unit/keyboard/tap_hold/writer/test_writer_scope_text.lua

--- ==============================================================================
--- MODULE: What A Tap-Hold Restore And Clear Leave Of The File (Linux)
--- DESCRIPTION:
--- The file after a restore or a clear, from the user's own text: the settings
--- of the tray go, everything else stays, and an entry that is no table is
--- named instead of being replaced.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local TomlCodec = require("core.text.engine.toml_codec")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local Session = require("tests.unit.keyboard.tap_hold.writer.session")

local PRESET = Loader.preset_keys(require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"))

local STAMP = { schema_version = 1 }

--- The document a scope request leaves of `text`, or false and why it refused.
local function rendered(mode, text, preset, rows)
	local writer = helpers.load_module("tap_hold.engine.writer")
	local document, shapes = TomlCodec.decode_with_shapes(text)
	local ok, candidate = pcall(writer.render_scope, mode, document, rows or {}, preset or PRESET, shapes)
	if not ok then return false, candidate end
	return TomlCodec.decode(candidate)
end

helpers.describe("tap-hold scope: what stays of the file (writer-scope-text)", function()
	helpers.it("clears every setting of a key, whichever it is, and no table is left empty", function()
		for _, field in ipairs({ 'tap_action = "copy"', 'hold_modifier = "ctrl"', 'hold_layer = "nav"', "enabled = false",
			"time_activation_seconds = 0.5", 'hold_action = "x"' }) do
			helpers.assert_eq(rendered("clear", "[tap_hold.keys.tab]\n" .. field .. "\n"), { _meta = STAMP }, field)
		end
		helpers.assert_eq(rendered("clear", ""), { _meta = STAMP })
		helpers.assert_eq(rendered("clear", '[tap_hold]\ntime_activation_seconds = 0.5\nenabled = true\n'
			.. "inherit_defaults = true\nlone_modifier_tap_max_ms = 3\nsticky_timeout_ms = 4\n"), { _meta = STAMP })
	end)

	helpers.it("clears a key the recommendation names, though this keyboard engine has none such", function()
		local text = '[tap_hold.keys.dial]\ntap_action = "copy"\n[tap_hold.keys.knob]\ntap_action = "copy"\n'
		helpers.assert_eq(rendered("clear", text, { dial = { tap_action = "cut" } }),
			{ _meta = STAMP, tap_hold = { keys = { knob = { tap_action = "copy" } } } })
	end)

	helpers.it("restores the recommendation alone over the user's settings", function()
		helpers.assert_eq(rendered("recommended", '[tap_hold.keys.tab]\nenabled = false\nnote = "mine"\n[tap_hold.keys.enter]\n'
			.. 'tap_action = "copy"\n', { tab = { tap_action = "cut" }, caps_lock = { hold_layer = "nav" } }),
			{ _meta = STAMP, tap_hold = { keys = { tab = { tap_action = "cut", note = "mine" }, caps_lock = { hold_layer = "nav" } } } })
	end)

	helpers.it("names an entry that is no table, and leaves one it would not write", function()
		local function named(mode, text, path)
			local kept, err = rendered(mode, text)
			helpers.assert_eq(kept, false, text)
			helpers.assert_true(err:find(path .. " is not a table; repair the stored entry before changing it", 1, true) ~= nil, err)
		end
		for _, mode in ipairs({ "clear", "recommended" }) do
			named(mode, "tap_hold = 3\n", "tap_hold")
			named(mode, "[tap_hold]\nkeys = [1]\n", "tap_hold.keys")
			named(mode, "[tap_hold]\nkeys = 3\n", "tap_hold.keys")
		end
		named("recommended", "[tap_hold.keys]\ntab = 3\n", "tap_hold.keys.tab")
		helpers.assert_eq(rendered("clear", "[tap_hold.keys]\ntab = 3\n"), { _meta = STAMP, tap_hold = { keys = { tab = 3 } } })
	end)

	helpers.it("refuses a restore over an entry that is no table before it removes any setting", function()
		local writer = helpers.load_module("tap_hold.engine.writer")
		local text = '[_meta]\nschema_version = 1\n[tap_hold]\ntime_activation_seconds = 0.5\ninherit_defaults = true\n'
			.. '[tap_hold.keys]\ntab = 3\n[tap_hold.keys.enter]\ntap_action = "copy"\n'
		local document, shapes = TomlCodec.decode_with_shapes(text)
		local ok, err = pcall(writer.render_scope, "recommended", document, {}, PRESET, shapes)
		helpers.assert_true(not ok and err:find("tap_hold.keys.tab is not a table", 1, true) ~= nil, tostring(err))
		helpers.assert_eq(document, TomlCodec.decode(text))
	end)

	helpers.it("says exactly what it refuses", function()
		for _, case in ipairs({
			{ "unknown tap-hold scope mode: all", "all", "" },
			{ "tap-hold scope row has no tap_hold.toml owner: a.b", "clear", "", {}, { { section = "a", key = "b" } } },
			{ "tap-hold scope rendering requires a document, rows and the preset", "clear", "", 3 },
			{ "the file was saved by a newer build (schema v9999); update before changing it", "clear",
				"[_meta]\nschema_version = 9999\n" },
			{ "[_meta] is not a table", "recommended", "_meta = 3\n" },
		}) do
			helpers.assert_eq({ rendered(case[2], case[3], case[4], case[5]) }, { false, case[1] })
		end
	end)

	helpers.it("drops a delay an earlier build shipped, before anything else", function()
		helpers.assert_eq(rendered("clear", '[tap_hold.keys.caps_lock]\ntime_activation_seconds = 0.35\nnote = "mine"\n'),
			{ _meta = STAMP, tap_hold = { keys = { caps_lock = { note = "mine" } } } })
	end)
end)

helpers.describe("tap-hold import: a key with one setting (writer-scope-text)", function()
	helpers.it("is the user's own, whichever setting it is", function()
		Session.session(function(writer, path, state)
			for _, field in ipairs({ 'tap_action = "copy"', 'hold_modifier = "alt"', 'hold_layer = "nav"', "enabled = false",
				"time_activation_seconds = 0.5" }) do
				Fixture.write(path, "[tap_hold.keys.tab]\n" .. field .. "\n")
				helpers.assert_eq({ writer.import_recommended(path, { "tab" }, PRESET, state.config) },
					{ false, "'tab' holds the user's own setting" }, field)
			end
		end)
	end)
end)
