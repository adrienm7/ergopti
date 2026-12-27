--- tests/unit/keyboard/tap_hold/writer/test_writer_migration_inline_keys.lua

--- ==============================================================================
--- MODULE: Migrating A Tap-Hold File With Keys Spelled Inline (Linux)
--- DESCRIPTION:
--- The boot stamped such a file as migrated while a delay an earlier build had
--- shipped was still in it, so that delay became the user's own for good. The
--- file is now left as it was, and read as the migration would leave it until a
--- tray change writes it whole.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local TomlCodec = require("core.text.engine.toml_codec")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local Session = require("tests.unit.keyboard.tap_hold.writer.session")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

--- The delay Caps Lock runs with, read from the file as it is.
local function caps_delay(path)
	return Loader.load(DEFAULTS, path).keys.caps_lock.time_activation_seconds
end

helpers.describe("tap-hold migration: a key spelled inline (migration-inline-keys)", function()
	for name, text in pairs({
		["an inline key"] = '[tap_hold.keys]\ncaps_lock = { tap_action = "copy", time_activation_seconds = 0.35 }\n',
		["an inline file"] = 'tap_hold = { keys = { caps_lock = { tap_action = "copy", time_activation_seconds = 0.35 } } }\n',
		["dotted keys"] = 'tap_hold.keys.caps_lock.tap_action = "copy"\ntap_hold.keys.caps_lock.time_activation_seconds = 0.35\n',
	}) do
		helpers.it("never makes an earlier build's delay the user's: " .. name, function()
			Session.session(function(writer, path, state)
				Fixture.write(path, text)
				helpers.assert_eq({ writer.migrate_file(path) }, { "failed",
					"'tap_hold.keys.caps_lock.time_activation_seconds' is not under a table of its own" })
				helpers.assert_eq(Session.logged(state)[2], "error '" .. path .. "' cannot be edited in place "
					.. "('tap_hold.keys.caps_lock.time_activation_seconds' is not under a table of its own)"
					.. " — left untouched and never written.")
				helpers.assert_eq({ Fixture.read(path), caps_delay(path) }, { text, Loader.GLOBAL_DEFAULT_SECONDS })
				helpers.assert_eq(writer.set_tap("tab", "copy"), true, "a tray change still writes the file, migrated")
				local document = TomlCodec.decode(Fixture.read(path))
				helpers.assert_eq({ document._meta.schema_version, document.tap_hold.keys.caps_lock },
					{ 1, { tap_action = "copy" } })
			end)
		end)
	end

	helpers.it("still migrates a file whose inline key keeps a delay of the user's own", function()
		Session.session(function(writer, path)
			Fixture.write(path, '[tap_hold.keys]\ncaps_lock = { time_activation_seconds = 0.5 }\n'
				.. '[tap_hold.keys.tab]\ntap_action = "copy"\n')
			helpers.assert_eq((writer.migrate_file(path)), "migrated")
			helpers.assert_eq(caps_delay(path), 0.5)
		end)
	end)
end)
