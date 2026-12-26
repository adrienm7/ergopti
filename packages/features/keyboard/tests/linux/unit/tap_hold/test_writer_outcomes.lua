--- tests/unit/keyboard/tap_hold/test_writer_outcomes.lua

--- ==============================================================================
--- MODULE: What Each Tap-Hold Change Writes And Says (Linux)
--- DESCRIPTION:
--- Every setter names its change in the log, word for word, and leaves exactly
--- the file it says. A change that fails halfway removes what it created: its
--- staging file, and the navigation layer a layer hold brought.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local Logger = require("core.logger.engine.shim")
local RegularWriter = require("core.fs.engine.regular_file_writer")
local LayerPreset = require("layouts.engine.layers.preset")
local TomlCodec = require("core.text.engine.toml_codec")
local Shapes = require("tap_hold.engine.shapes")

local Paths = require("core.fs.engine.paths")
local DEFAULTS = Paths.shared("tap_hold/data/defaults.toml")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local read = Fixture.read
local write = Fixture.write

local LOG = "tap_hold.engine.writer"

local function canonical_hold(kind, id)
	return require("tap_hold.engine.hold_options").canonical(kind, id, Loader.load(DEFAULTS, nil).hold_picker)
end

--- A writer on a private folder, with everything it logs kept as "level message".
local function session(body, over)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute('mkdir "' .. dir .. '"'))
	local state = { log = {}, reloads = 0, reload = true, dir = dir, config = dir .. "/config.toml" }
	local writer = helpers.load_module("tap_hold.engine.writer")
	local options = { path = dir .. "/tap_hold.toml", config_path = state.config,
		reload = function() state.reloads = state.reloads + 1 return state.reload end,
		is_tap_action = function(id) return id == "copy" or id == "cut" end, canonical_hold = canonical_hold }
	for name, value in pairs(over and over(dir) or {}) do options[name] = value end
	writer.init(options)
	local kept = {}
	for _, level in ipairs({ "error", "info", "start", "success" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == LOG then state.log[#state.log + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	local ok, err = pcall(body, writer, options.path, state)
	for level, method in pairs(kept) do Logger[level] = method end
	os.execute('rm -rf "' .. dir .. '"')
	if not ok then error(err, 0) end
end

--- What was logged since the last call.
local function logged(state)
	local seen = state.log
	state.log = {}
	return seen
end

--- Runs `body` with `field` of `target` replaced.
local function replaced(target, field, value, body)
	local kept = target[field]
	target[field] = value
	local ok, err = pcall(body)
	target[field] = kept
	if not ok then error(err, 0) end
end

--- Runs `body` with no staging file of the tap-hold file able to open.
local function full_disk(body)
	local open = RegularWriter.open
	replaced(RegularWriter, "open", function(path, mode)
		if path:find("tap_hold.toml", 1, true) then return nil, "full" end
		return open(path, mode)
	end, body)
end

local function layers_in(dir)
	return { layers = { shared_root = Paths.shared_root(), config_dir = dir } }
end

local function keys_of(path)
	local document = TomlCodec.decode(read(path))
	return document.tap_hold and document.tap_hold.keys
end

local function naming_cases()
	helpers.it("names each tray change it saved", function()
		session(function(writer, path, state)
			local function saved(call, what)
				helpers.assert_eq(call(), true, what)
				helpers.assert_eq(logged(state), { "info Tap-hold change saved: " .. what .. "." })
			end
			saved(function() return writer.set_tap("tab", "copy") end, "tab tap = copy")
			saved(function() return writer.set_tap("tab", "") end, "tab tap = <native>")
			saved(function() return writer.set_tap("tab", "none") end, "tab tap = none")
			saved(function() return writer.set_hold("tab", "modifier", "ctrl") end, "tab hold = modifier:ctrl")
			saved(function() return writer.set_native("tab") end, "tab native")
			saved(function() return writer.set_threshold("tab", 0.5) end, "tab threshold = 0.5")
			saved(function() return writer.set_threshold("tab", nil) end, "tab threshold = <global>")
			saved(function() return writer.set_global_threshold(10) end, "global threshold = 10")
			saved(function() return writer.set_global_threshold(nil) end, "global threshold = <default>")
			saved(function() return writer.set_dance_slot("tab", "tap_action_2", "cut") end, "tab tap_action_2 = cut")
			saved(function() return writer.set_dance_slot("tab", "tap_action_2", "") end, "tab tap_action_2 = <none>")
			saved(function() return writer.set_lone_tap_max_ms(0) end, "lone modifier tap window = 0 ms")
			saved(function() return writer.set_one_shot_timeout_ms(0) end, "one-shot timeout = 0 ms")
			saved(function() return writer.set_enabled(true) end, "feature on")
			saved(function() return writer.set_enabled(false) end, "feature off")
			helpers.assert_eq(writer.set_enabled("yes"), false)
			helpers.assert_eq(logged(state), { "error set_enabled: a boolean is required — nothing written." })
			helpers.assert_eq(writer.FILE_NAME, "tap_hold.toml")
		end)
	end)

	helpers.it("enables a key again when its tap or hold is chosen", function()
		session(function(writer, path)
			for _, call in ipairs({ function() return writer.set_tap("tab", "copy") end,
				function() return writer.set_hold("tab", "modifier", "ctrl") end,
				function() return writer.set_native("tab") end,
				function() return writer.set_dance_slot("tab", "tap_action_2", "cut") end }) do
				write(path, '[tap_hold.keys.tab]\nenabled = false\nhold_action = "x"\n')
				helpers.assert_eq(call(), true)
				helpers.assert_nil(keys_of(path).tab.enabled)
			end
		end)
	end)

end

local function entry_cases()
	helpers.it("keeps a dance slot as the hold, the action or the absence asked for", function()
		session(function(writer, path, state)
			local function slot(field, value)
				write(path, "")
				local ok = writer.set_dance_slot("tab", field, value)
				return ok, ok and (keys_of(path) or {}).tab and keys_of(path).tab[field] or nil
			end
			helpers.assert_eq({ slot("hold_after_taps_1", "ctrl") }, { true, "ctrl" })
			helpers.assert_eq({ slot("hold_after_taps_1", "nav") }, { true, "nav" })
			helpers.assert_eq({ slot("hold_after_taps_1", "copy") }, { true, "copy" })
			helpers.assert_eq({ slot("hold_after_taps_1", "none") }, { true, "none" })
			helpers.assert_eq({ slot("tap_action_2", "none") }, { true, "none" })
			helpers.assert_eq({ slot("tap_action_2", "") }, { true })
			logged(state)
			helpers.assert_eq({ slot("tap_action_2", "ctrl") }, { false })
			helpers.assert_eq(logged(state), { "error set_dance_slot: 'ctrl' is not an action here — nothing written." })
			write(path, "[tap_hold]\ninherit_defaults = true\n")
			helpers.assert_eq(writer.set_dance_slot("tab", "tap_action_2", ""), true)
			helpers.assert_eq(keys_of(path).tab.tap_action_2, "")
		end)
	end)

	helpers.it("lists no key that only followed the global delay", function()
		session(function(writer, path)
			writer.set_threshold("tab", 0.5)
			writer.set_threshold("tab", nil)
			helpers.assert_nil(read(path):find("[tap_hold.keys", 1, true), read(path))
			writer.set_tap("caps_lock", "copy")
			writer.set_threshold("tab", nil)
			helpers.assert_nil(keys_of(path).tab)
			helpers.assert_eq(keys_of(path).caps_lock.tap_action, "copy")
		end)
	end)
end

local function document_cases()
	helpers.it("spells every value and key so that it reads back", function()
		session(function(writer)
			local document = { top = 1, box = { ["a b"] = "q\"uote", ["a.b"] = false, list = { 1, 2 }, whole = 3,
				part = 1.5, big = 2 ^ 53, small = -(2 ^ 53), edge = 2 ^ 53 - 1, deeper = { leaf = { x = 1 } }, empty = {} } }
			local text = writer.render_scope("clear", document, {}, {})
			local body = text:sub(assert(text:find("\n\n", 1, true) or text:find("top", 1, true)))
			for _, line in ipairs({ "top = 1\n", "\n[box]\n", '"a b" = "q\\"uote"\n', '"a.b" = false\n',
				"list = [1, 2]\n", "whole = 3\n", "part = 1.5\n", "big = 9.007199255e+15\n", "small = -9.007199255e+15\n",
				"edge = 9007199254740991\n", "\n[box.deeper.leaf]\nx = 1\n", "\n[box.empty]\n" }) do
				helpers.assert_true(text:find(line, 1, true) ~= nil, line .. " in " .. body)
			end
			helpers.assert_nil(text:find("[box.deeper]", 1, true), text)
			helpers.assert_nil(text:find("[]", 1, true), text)
		end)
	end)

	helpers.it("refuses a value the file cannot hold, saying which kind", function()
		session(function(writer, path, state)
			local ok, err = pcall(writer.edit_document, "home row", function(document) document.bad = print end)
			helpers.assert_eq({ ok, err }, { false, "tap_hold.toml cannot hold a function" })
			helpers.assert_eq({ logged(state), read(path) }, { {} })
		end)
	end)

	helpers.it("names the table of the file that is not one", function()
		session(function(writer, path, state)
			for _, case in ipairs({ { "tap_hold = 3\n", "tap_hold" }, { "[tap_hold]\nkeys = 3\n", "tap_hold.keys" },
				{ "[tap_hold.keys]\ntab = 3\n", "tap_hold.keys.tab" } }) do
				write(path, case[1])
				local _, expected = pcall(Shapes.require_table, 3, nil, case[2])
				helpers.assert_eq(writer.set_tap("tab", "copy"), false)
				helpers.assert_eq(logged(state), { "error Tap-hold change 'tab tap = copy' refused: " .. tostring(expected) .. "." })
				helpers.assert_eq(writer.import_recommended(path, { "tab" }, Loader.preset_keys(DEFAULTS)), false)
				helpers.assert_eq(logged(state)[2],
					"error Tap-hold import into '" .. path .. "' refused: " .. tostring(expected) .. ".")
			end
			write(path, '[_meta]\nschema_version = "x"\n')
			writer.set_tap("tab", "copy")
			local said = logged(state)[1]
			helpers.assert_true(said ~= nil and said:find(".lua:", 1, true) == nil, tostring(said))
		end)
	end)

	helpers.it("says why a file cannot be read", function()
		session(function(writer, path, state)
			local TomlWriter = require("core.text.engine.toml_codec.writer")
			replaced(TomlWriter, "read_classified", function() return nil, "error", "denied" end, function()
				writer.set_tap("tab", "copy")
			end)
			helpers.assert_eq(logged(state),
				{ "error '" .. path .. "' is denied — 'tab tap = copy' refused rather than overwrite it." })
		end)
	end)

	helpers.it("opens no file but its own once started", function()
		session(function(writer)
			replaced(require("core.fs.engine.file_head"), "read", function() error("read again") end, function()
				helpers.assert_eq(writer.set_tap("tab", "copy"), true)
			end)
		end)
	end)
end

local function layer_cases()
	helpers.it("says the layer it brought, and takes it back when the change is not saved", function()
		session(function(writer, path, state)
			local layers = state.dir .. "/layers.toml"
			helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), true)
			helpers.assert_eq(logged(state), { "info Recommended navigation layer imported into '" .. layers .. "'.",
				"info Tap-hold change saved: tab hold = layer:nav." })
			os.remove(layers)
			full_disk(function() helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), false) end)
			helpers.assert_nil(read(layers))
			logged(state)
			full_disk(function()
				replaced(LayerPreset, "undo", function() return false, "busy" end, function()
					writer.set_hold("tab", "layer", "nav")
				end)
			end)
			local said = logged(state)
			helpers.assert_eq(said[#said], "error The navigation layer '" .. layers
				.. "' an unsaved hold change created could not be removed: busy.")
			os.remove(layers)
			state.reload = false
			helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), false)
			helpers.assert_true(read(layers) ~= nil, "a saved key keeps the layer it enters")
		end, layers_in)
	end)

	helpers.it("writes nothing when the recommended layer cannot be brought", function()
		session(function(writer, path, state)
			for _, case in ipairs({ { function() return nil, "no space" end, "no space" },
				{ function() error("torn", 0) end, "torn" } }) do
				replaced(LayerPreset, "import_if_absent", case[1], function()
					helpers.assert_eq(writer.set_hold("tab", "layer", "nav"), false)
				end)
				helpers.assert_eq(logged(state), { "error set_hold: the recommended navigation layer cannot be imported ("
					.. case[2] .. ") — nothing written." })
			end
			helpers.assert_nil(read(path))
		end, layers_in)
	end)
end

--- A staging handle that counts what is done to it. `over` replaces a part.
local function fake(over, seen)
	local parts = { write = function() return true end, close = function() seen.closed = seen.closed + 1 return true end,
		remove = function() seen.removed = seen.removed + 1 return true end, image = function() return true end }
	for name, value in pairs(over) do parts[name] = value end
	return { write = parts.write, close = parts.close }, nil, nil, parts.remove or nil, parts.image or nil
end

local function staging_cases()
	helpers.it("removes and closes a staging file it cannot use, and says only that", function()
		session(function(writer, path, state)
			for _, case in ipairs({ { { image = false }, 1, 1 }, { { remove = false }, 0, 1 } }) do
				local seen = { closed = 0, removed = 0 }
				replaced(RegularWriter, "open", function() return fake(case[1], seen) end, function()
					helpers.assert_eq(writer.set_tap("tab", "copy"), false)
				end)
				helpers.assert_eq({ seen.removed, seen.closed }, { case[2], case[3] })
				local said = logged(state)
				helpers.assert_eq(#said, 1)
				helpers.assert_true(said[1]:find("error Cannot write '" .. path .. ".tmp' (", 1, true) == 1, said[1])
			end
			local seen = { closed = 0, removed = 0 }
			replaced(RegularWriter, "open", function()
				return fake({ write = function() return nil, "full" end }, seen)
			end, function() writer.set_tap("tab", "copy") end)
			helpers.assert_eq(logged(state),
				{ "error Cannot complete staging file '" .. path .. ".tmp' (full) — the change was not saved." })
			helpers.assert_eq(seen.removed, 1)
		end)
	end)

	helpers.it("removes the staging file of an editor that left while it was written", function()
		session(function(writer, path, state)
			local seen, current = { closed = 0, removed = 0 }, true
			replaced(RegularWriter, "open", function()
				return fake({ close = function() current = false return true end }, seen)
			end, function()
				helpers.assert_eq(writer.set_tap("tab", "copy", function() return current end), false)
			end)
			helpers.assert_eq(seen.removed, 1)
			local gone = "error Tap-hold editor is no longer current — nothing written."
			helpers.assert_eq(logged(state), { gone, gone })
			helpers.assert_eq({ read(path), state.reloads }, { nil, 0 })
			local opened, calls = 0, 0
			replaced(RegularWriter, "open", function() opened = opened + 1 end, function()
				writer.set_tap("tab", "copy", function() calls = calls + 1 return false end)
			end)
			helpers.assert_eq({ opened, calls }, { 0, 1 })
		end)
	end)

end

local function setting_cases()
	helpers.it("publishes no setting once the writer it started with is gone", function()
		session(function(writer, path, state)
			local base = { path = path, config_path = state.config, canonical_hold = canonical_hold,
				reload = function() return true end, is_tap_action = function() return true end }
			local function rebound(change)
				writer._reset_for_test()
				writer.init(base)
				local guard = function()
					writer._reset_for_test()
					local options = {}
					for name, value in pairs(base) do options[name] = value end
					for name, value in pairs(change) do options[name] = value end
					writer.init(options)
					return true
				end
				return writer.set_lone_tap_max_ms(120, guard)
			end
			helpers.assert_eq(rebound({ path = path .. ".other" }), false)
			helpers.assert_eq(rebound({ reload = function() return true end }), false)
			helpers.assert_eq(rebound({ config_path = state.config .. ".other" }), false)
			helpers.assert_eq({ read(state.config), read(state.config .. ".other") }, {})
			helpers.assert_eq(rebound({}), true)
		end)
	end)

	helpers.it("says whether the write was refused or failed", function()
		session(function(writer, _, state)
			local TomlWriter = require("core.text.engine.toml_codec.writer")
			for _, case in ipairs({ { function() return false, "locked" end, "locked" },
				{ function() error("torn", 0) end, "torn" } }) do
				replaced(TomlWriter, "batch_write", case[1], function()
					helpers.assert_eq(writer.set_enabled(true), false)
				end)
				helpers.assert_eq(logged(state), { "error Tap-hold change 'feature on' was not saved to '" .. state.config
					.. "': " .. case[2] .. "." })
			end
		end)
	end)
end

local function start_cases()
	helpers.it("blames the caller that started it wrongly", function()
		local writer = helpers.load_module("tap_hold.engine.writer")
		local call = assert(loadstring("return function(init, options) init(options) end", "=caller"))()
		local door = function() end
		local function options(over)
			local made = { path = "/nonexistent/p", reload = door, is_tap_action = door, canonical_hold = door }
			for name, value in pairs(over) do made[name] = value end
			return made
		end
		for _, case in ipairs({ options({ path = "" }), options({ reload = 3 }), options({ layers = 3 }),
			options({ layers = {} }), options({ config_path = 3 }) }) do
			local ok, err = pcall(call, writer.init, case)
			helpers.assert_true(not ok and tostring(err):find("caller:1: tap-hold writer ", 1, true) == 1, tostring(err))
		end
		helpers.assert_eq(writer.is_overridden("tab"), false)
		writer.init(options({}))
		local ok, err = pcall(call, writer.init, options({}))
		helpers.assert_true(not ok and tostring(err):find("caller:1: tap-hold writer already", 1, true) == 1, tostring(err))
		writer._reset_for_test()
		writer.init(options({}))
	end)
end

helpers.describe("tap-hold writer: what a change says (writer-outcomes)", naming_cases)
helpers.describe("tap-hold writer: what a key keeps (writer-outcomes)", entry_cases)
helpers.describe("tap-hold writer: what the file holds (writer-outcomes)", document_cases)
helpers.describe("tap-hold writer: the layer a hold brings (writer-outcomes)", layer_cases)
helpers.describe("tap-hold writer: staging and editors (writer-outcomes)", staging_cases)
helpers.describe("tap-hold writer: settings (writer-outcomes)", setting_cases)
helpers.describe("tap-hold writer: start (writer-outcomes)", start_cases)
