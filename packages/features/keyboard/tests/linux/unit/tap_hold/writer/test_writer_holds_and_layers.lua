--- tests/unit/keyboard/tap_hold/writer/test_writer_holds_and_layers.lua

--- ==============================================================================
--- MODULE: Holds Chosen In The Tray, And The Layer They Bring (Linux)
--- DESCRIPTION:
--- A chosen hold replaces every other hold of the key, the macOS one included.
--- The recommended layer comes only with a hold that enters it, is announced
--- only when it was created, and is taken back through the port that made it.
--- ==============================================================================

local helpers = require("tests.helpers")

local LayerPreset = require("layouts.engine.layers.preset")
local Loader = require("tap_hold.engine.loader")
local Paths = require("core.fs.engine.paths")
local RegularWriter = require("core.fs.engine.regular_file_writer")
local TomlCodec = require("core.text.engine.toml_codec")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local read, write = Fixture.read, Fixture.write
local Session = require("tests.unit.keyboard.tap_hold.writer.session")
local session, logged, replaced = Session.session, Session.logged, Session.replaced

--- The options of a writer bound to its folder's layer file; `more` adds to them.
local function with_layers(more)
	return function(dir)
		local options = { layers = { shared_root = Paths.shared_root(), config_dir = dir } }
		for name, value in pairs(more or {}) do options[name] = value end
		return options
	end
end

local function tab_of(path) return TomlCodec.decode(read(path)).tap_hold.keys.tab end

--- Runs `body` with no staging file able to open.
local function full_disk(body)
	replaced(RegularWriter, "open", function() return nil, "full" end, body)
end

local function hold_cases()
	helpers.it("replaces the macOS hold of the key, and clears it with the rest", function()
		session(function(writer, path)
			for _, case in ipairs({
				{ function() return writer.set_hold("tab", "modifier", "ctrl") end, { hold_modifier = "ctrl" } },
				{ function() return writer.set_hold("tab", "none", "") end, { hold_modifier = "" } },
				{ function() return writer.set_native("tab") end, { tap_action = "", hold_modifier = "" } },
			}) do
				write(path, '[tap_hold.keys.tab]\nhold_action = "mission_control"\nhold_layer = "nav"\n')
				helpers.assert_eq(case[1](), true)
				helpers.assert_eq(tab_of(path), case[2])
			end
		end)
	end)

	helpers.it("writes no hold for the none choice, whatever its id reads as", function()
		session(function(writer, path)
			helpers.assert_eq(writer.set_hold("tab", "none", "x"), true)
			helpers.assert_eq(tab_of(path), { hold_modifier = "" })
		end, function() return { canonical_hold = function() return "ctrl" end } end)
	end)

	helpers.it("takes a blank dance hold for no hold, never for the removal of the slot", function()
		session(function(writer, path, state)
			local before = '[tap_hold.keys.tab]\nhold_after_taps_1 = "ctrl"\n'
			write(path, before)
			helpers.assert_eq(writer.set_dance_slot("tab", "hold_after_taps_1", " + "), false)
			helpers.assert_eq(read(path), before)
			helpers.assert_eq(logged(state), { "error set_dance_slot: ' + ' is not an action here — nothing written." })
		end, function() return { canonical_hold = function() return "" end } end)
	end)

	helpers.it("imports over a key at a recommendation that says it is on", function()
		session(function(writer, path, state)
			write(path, '[tap_hold.keys.tab]\ntap_action = "cut"\n')
			helpers.assert_eq((writer.import_recommended(path, { "tab" }, { tab = { enabled = true, tap_action = "cut" } },
				state.config)), true)
			helpers.assert_eq(tab_of(path), { enabled = true, tap_action = "cut" })
		end)
	end)

	helpers.it("removes the one-shot timeout from the settings when it is the default again", function()
		session(function(writer, _, state)
			helpers.assert_eq(writer.set_one_shot_timeout_ms(1500), true)
			helpers.assert_eq(TomlCodec.decode(read(state.config)).tap_holds, { sticky_timeout_ms = 1500 })
			helpers.assert_eq(writer.set_one_shot_timeout_ms(Loader.ONE_SHOT_TIMEOUT_DEFAULT_MS), true)
			helpers.assert_nil(read(state.config):find("sticky_timeout_ms", 1, true), read(state.config))
		end)
	end)
end

local function layer_cases()
	helpers.it("brings no layer for a hold that enters another one", function()
		session(function(writer, path, state)
			helpers.assert_eq(writer.set_hold("tab", "layer", "symbols"), true)
			helpers.assert_eq(tab_of(path), { hold_layer = "symbols" })
			helpers.assert_nil(read(state.dir .. "/layers.toml"))
			helpers.assert_eq(logged(state), { "info Tap-hold change saved: tab hold = layer:symbols." })
		end, with_layers({ canonical_hold = function(_, id) return id end }))
	end)

	helpers.it("announces only a layer it created", function()
		session(function(writer, _, state)
			write(state.dir .. "/layers.toml", "# mine\n")
			helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), true)
			helpers.assert_eq(logged(state), { "info Tap-hold change saved: tab hold = layer:nav." })
		end, with_layers())
	end)

	helpers.it("takes the layer back without a word more than the refused change", function()
		session(function(writer, path, state)
			local open = RegularWriter.open
			replaced(RegularWriter, "open", function(target, mode)
				if target == path .. ".tmp" then return nil, "full" end
				return open(target, mode)
			end, function() helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), false) end)
			local said = logged(state)
			helpers.assert_eq({ #said, said[2] },
				{ 2, "error Cannot write '" .. path .. ".tmp' (full) — the change was not saved." })
			helpers.assert_nil(read(state.dir .. "/layers.toml"))
		end, with_layers())
	end)

	helpers.it("creates and takes back the layer through the file port it was given", function()
		local port = {}
		session(function(writer)
			local seen = {}
			replaced(LayerPreset, "import_if_absent", function(options)
				seen.import = options.file_adapter
				return { status = LayerPreset.IMPORTED, path = "layers.toml" }
			end, function()
				replaced(LayerPreset, "undo", function(import, files)
					seen.undone, seen.undo = import.path, files
					return true
				end, function()
					full_disk(function() helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), false) end)
				end)
			end)
			helpers.assert_true(rawequal(seen.import, port) and rawequal(seen.undo, port), "the given port both ways")
			helpers.assert_eq(seen.undone, "layers.toml")
		end, function(dir)
			return { layers = { shared_root = Paths.shared_root(), config_dir = dir, file_adapter = port } }
		end)
	end)
end

helpers.describe("tap-hold writer: the hold chosen (writer-holds)", hold_cases)
helpers.describe("tap-hold writer: the layer it brings (writer-holds)", layer_cases)
