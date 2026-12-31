--- tests/unit/keyboard/tap_hold/writer/test_writer_file_text.lua

--- ==============================================================================
--- MODULE: The Text Of A Tap-Hold File The Tray Writes (Linux)
--- DESCRIPTION:
--- The whole file, byte for byte: a note to whoever opens it, then the tables
--- and their keys in alphabetical order, so two changes never shuffle it. What
--- the user spelled their own way keeps its spelling, and a text that would not
--- read back is never written.
--- ==============================================================================

local helpers = require("tests.helpers")

local TomlCodec = require("core.text.engine.toml_codec")
local RegularWriter = require("core.fs.engine.regular_file_writer")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local read, write = Fixture.read, Fixture.write
local Session = require("tests.unit.keyboard.tap_hold.writer.session")
local session, logged, replaced = Session.session, Session.logged, Session.replaced

local APP = require("core.text.engine.identifiers").product_names.app
local NOTE = "# tap_hold.toml — written by the " .. APP .. " tray menu.\n#\n"
	.. "# Only the keys you changed are listed. Every other key keeps its value from\n"
	.. "# the shared defaults, which the driver lays under this file key by key.\n"

local STAMP = "\n[_meta]\nschema_version = 1\n"

helpers.describe("tap-hold file: its text (writer-file-text)", function()
	helpers.it("opens with a note, then one table per key changed", function()
		session(function(writer, path)
			writer.set_tap("tab", "copy")
			writer.set_hold("caps_lock", "modifier", "ctrl")
			helpers.assert_eq(read(path), NOTE .. STAMP .. '\n[tap_hold.keys.caps_lock]\nhold_modifier = "ctrl"\n'
				.. '\n[tap_hold.keys.tab]\ntap_action = "copy"\n')
		end)
	end)

	helpers.it("lists its keys, then its tables, in alphabetical order", function()
		session(function(writer, path)
			local names, keys, tables = { "m", "c", "x", "a", "q", "f", "z", "b", "t", "k", "d", "w" }, {}, {}
			for _, name in ipairs(names) do
				keys[#keys + 1] = name .. " = 1"
				tables[#tables + 1] = "[t" .. name .. "]\nx = 1\n"
			end
			write(path, table.concat(keys, "\n") .. "\n" .. table.concat(tables) .. "[_meta]\nschema_version = 1\n")
			writer.set_tap("tab", "copy")
			table.sort(keys)
			table.sort(tables)
			local text = NOTE .. table.concat(keys, "\n") .. "\n" .. STAMP
			-- tap_hold.keys.tab falls between the user's own ta and tb.
			text = text .. "\n" .. tables[1] .. '\n[tap_hold.keys.tab]\ntap_action = "copy"\n'
			for index = 2, #tables do text = text .. "\n" .. tables[index] end
			helpers.assert_eq(read(path), text)
		end)
	end)

	helpers.it("keeps the spelling of a number and of an empty list it did not change", function()
		session(function(writer, path)
			write(path, "[other]\nhalf = 1.50\nnone = []\nwhole = 1.0\n")
			writer.set_tap("tab", "copy")
			helpers.assert_true(read(path):find("\n[other]\nhalf = 1.50\nnone = []\nwhole = 1.0\n", 1, true) ~= nil, read(path))
		end)
	end)
end)

helpers.describe("tap-hold file: what is refused (writer-file-text)", function()
	helpers.it("writes no text that would not read back", function()
		session(function(writer, path, state)
			writer.set_tap("tab", "copy")
			local before, reloads = read(path), state.reloads
			logged(state)
			replaced(TomlCodec, "decode", function() return nil end, function()
				helpers.assert_eq(writer.set_tap("tab", "cut"), false)
			end)
			helpers.assert_eq(logged(state),
				{ "error '" .. path .. "' rendered an invalid tap-hold candidate — nothing written." })
			helpers.assert_eq({ read(path), read(path .. ".tmp"), state.reloads }, { before, nil, reloads })
		end)
	end)

	helpers.it("writes no text that reads back as other settings", function()
		session(function(writer, path, state)
			local decode = TomlCodec.decode
			for _, change in ipairs({
				function(document) document.tap_hold.keys.tab.tap_action = "paste" end,
				function(document) document.tap_hold.keys.tab.tap_action = nil end,
				function(document) document.tap_hold.keys.caps_lock = {} end,
			}) do
				replaced(TomlCodec, "decode", function(text)
					local document = decode(text)
					change(document)
					return document
				end, function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
				helpers.assert_eq(logged(state),
					{ "error '" .. path .. "' rendered an invalid tap-hold candidate — nothing written." })
				helpers.assert_eq({ read(path), read(path .. ".tmp"), state.reloads }, { nil, nil, 0 })
			end
		end)
	end)

	helpers.it("says why its staging file did not open, whatever else came with the refusal", function()
		session(function(writer, path, state)
			local touched = 0
			local function touch() touched = touched + 1 return true end
			replaced(RegularWriter, "open", function() return nil, "denied", 13, touch, touch end, function()
				helpers.assert_eq(writer.set_tap("tab", "copy"), false)
			end)
			helpers.assert_eq(logged(state), { "error Cannot write '" .. path .. ".tmp' (denied) — the change was not saved." })
			helpers.assert_eq({ touched, read(path) }, { 0, nil })
		end)
	end)
end)
