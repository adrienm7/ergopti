--- tests/unit/keyboard/tap_hold/test_writer_refusals.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Writer Refuses (Linux)
--- DESCRIPTION:
--- A change it cannot make leaves the user's file as it was, removes its own
--- staging file and says why: a bad argument, a missing start, a staging file it
--- cannot open, fill or publish, a source that moved, an engine that did not
--- reload.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local Logger = require("core.logger.engine.shim")
local RegularWriter = require("core.fs.engine.regular_file_writer")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local read = Fixture.read
local write = Fixture.write

--- A writer on a throwaway file, with what it logs as errors kept.
local function session(body, over)
	local path = os.tmpname()
	os.remove(path)
	local state = { errors = {}, reloads = 0, reload = true }
	local writer = helpers.load_module("tap_hold.engine.writer")
	local options = { path = path,
		reload = function() state.reloads = state.reloads + 1 return state.reload end,
		is_tap_action = function(id) return id == "copy" end,
		canonical_hold = function(kind, id)
			return require("tap_hold.engine.hold_options").canonical(kind, id, Loader.load(DEFAULTS, nil).hold_picker)
		end }
	for name, value in pairs(over or {}) do options[name] = value end
	writer.init(options)
	local kept = Logger.error
	Logger.error = function(_, fmt, ...) state.errors[#state.errors + 1] = string.format(fmt, ...) end
	local ok, err = pcall(body, writer, path, state)
	Logger.error = kept
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- Runs `body` with the staging writer replaced by `open`.
local function staging(open, body)
	local kept = RegularWriter.open
	RegularWriter.open = open
	local ok, err = pcall(body)
	RegularWriter.open = kept
	if not ok then error(err, 0) end
end

--- A staging handle whose parts answer what `parts` says.
local function handle(parts, seen)
	return function()
		local fh = { write = parts.write or function(self) return self end, close = parts.close or function() return true end }
		local remove = parts.remove or function() seen.removed = (seen.removed or 0) + 1 return true end
		return fh, nil, nil, remove, parts.image or function() return true end
	end
end

local function said(state, text)
	return tostring(state.errors[#state.errors]):find(text, 1, true) ~= nil
end

local function start_cases()
	helpers.it("needs a path, the three doors, and folders for the layer", function()
		local writer = helpers.load_module("tap_hold.engine.writer")
		local function refused(options, message)
			local ok, err = pcall(writer.init, options)
			helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, message .. ": " .. tostring(err))
		end
		local door = function() end
		refused(nil, "tap-hold writer requires a path")
		refused({ path = "" }, "tap-hold writer requires a path")
		refused({ path = 3 }, "tap-hold writer requires a path")
		for _, name in ipairs({ "reload", "is_tap_action", "canonical_hold" }) do
			local options = { path = "/tmp/p", reload = door, is_tap_action = door, canonical_hold = door }
			options[name] = nil
			refused(options, "tap-hold writer requires " .. name)
		end
		local function with(field, value)
			local options = { path = "/tmp/p", reload = door, is_tap_action = door, canonical_hold = door }
			options[field] = value
			return options
		end
		refused(with("layers", 3), "tap-hold writer layers must be a table")
		refused(with("layers", { config_dir = "d" }), "tap-hold writer layers require shared_root")
		refused(with("layers", { shared_root = "r", config_dir = "" }), "tap-hold writer layers require config_dir")
		refused(with("config_path", ""), "tap-hold writer config_path must be a path")
		refused(with("config_path", 3), "tap-hold writer config_path must be a path")
		writer.init(with("layers", nil))
		refused(with("layers", nil), "tap-hold writer already initiali")
	end)

	helpers.it("saves nothing before it is started", function()
		local writer = helpers.load_module("tap_hold.engine.writer")
		local errors, kept = {}, Logger.error
		Logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
		local ok, result = pcall(writer.set_tap, "tab", "")
		Logger.error = kept
		helpers.assert_eq({ ok, result, errors }, { true, false, { "Tap-hold writer used before init() — 'tab tap = <native>' not saved." } })
	end)

	helpers.it("names the key, the action, the hold or the delay it refuses", function()
		session(function(writer, path, state)
			local function refused(call, text)
				helpers.assert_eq(call(), false)
				helpers.assert_true(said(state, text), text .. " / " .. tostring(state.errors[#state.errors]))
			end
			refused(function() return writer.set_tap("nose", "") end, "set_tap: unknown tap-hold key 'nose' — nothing written.")
			refused(function() return writer.set_tap(3, "") end, "set_tap: unknown tap-hold key '3'")
			refused(function() return writer.set_tap("tab", "dance") end, "set_tap: 'dance' is not a tap action here — nothing written.")
			refused(function() return writer.set_hold("nose", "none", "") end, "set_hold: unknown tap-hold key")
			refused(function() return writer.set_hold("tab", "modifier", "meh") end, "set_hold: 'modifier:meh' is not a hold option (")
			refused(function() return writer.set_dance_slot("nose", "tap_action_2", "copy") end, "set_dance_slot: unknown tap-hold key")
			refused(function() return writer.set_dance_slot("tab", "color", "copy") end,
				"set_dance_slot: 'color' is not a tap-dance slot — nothing written.")
			refused(function() return writer.set_dance_slot("tab", "tap_action_2", 3) end, "is not a tap-dance slot")
			refused(function() return writer.set_dance_slot("tab", "tap_action_2", "meh") end,
				"set_dance_slot: 'meh' is not an action here — nothing written.")
			refused(function() return writer.set_native("nose") end, "set_native: unknown tap-hold key")
			for _, seconds in ipairs({ "1", 0 / 0, 0, -1, 1000 }) do
				refused(function() return writer.set_threshold("tab", seconds) end, "set_threshold: ")
				helpers.assert_true(said(state, "s is outside 0..10 s — nothing written."))
				refused(function() return writer.set_global_threshold(seconds) end, "set_global_threshold: ")
			end
			refused(function() return writer.set_threshold("nose", 1) end, "set_threshold: unknown tap-hold key")
			helpers.assert_eq({ read(path), state.reloads }, { nil, 0 })
			helpers.assert_eq(writer.set_threshold("tab", 10), true)
		end)
	end)
end

local function write_cases()
	helpers.it("says a source it will not rewrite, and why", function()
		session(function(writer, path, state)
			write(path, "= = =\n")
			helpers.assert_eq(writer.set_tap("tab", "copy"), false)
			helpers.assert_true(said(state, "' is malformed — 'tab tap = copy' refused rather than overwrite it."))
			write(path, "[_meta]\nschema_version = 9999\n")
			helpers.assert_eq(writer.set_tap("tab", "copy"), false)
			helpers.assert_true(said(state, "Tap-hold change 'tab tap = copy' refused: the file was saved by a newer build "
				.. "(schema v9999); update before changing it."), tostring(state.errors[#state.errors]))
			write(path, '[_meta]\nschema_version = "x"\n')
			helpers.assert_eq(writer.set_tap("tab", "copy"), false)
			helpers.assert_true(said(state, "refused: "))
			helpers.assert_eq(state.reloads, 0)
		end)
	end)

	helpers.it("cannot open its staging file: says so and writes nothing", function()
		session(function(writer, path, state)
			local closed, removed = 0, 0
			local fh = { close = function() closed = closed + 1 end }
			local cases = {
				{ function() error("no disk") end, "no disk" }, { function() return nil, "denied" end, "denied" },
				{ function() return fh, nil, nil, function() removed = removed + 1 end end, "table:" },
				{ function() return fh, nil, nil, nil, function() end end, "table:" },
			}
			for _, case in ipairs(cases) do
				staging(case[1], function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
				helpers.assert_true(said(state, "Cannot write '" .. path .. ".tmp' (") and said(state, case[2])
					and said(state, ") — the change was not saved."), tostring(state.errors[#state.errors]))
			end
			helpers.assert_eq({ closed, removed, read(path) }, { 2, 1, nil })
		end)
	end)

	helpers.it("discards a staging file it could not fill or close", function()
		session(function(writer, path, state)
			local cases = {
				{ { write = function() error("torn") end }, "torn" }, { { write = function() return nil, "full" end }, "full" },
				{ { close = function() error("lost") end }, "lost" }, { { close = function() return nil, "eio" end }, "eio" },
				{ { close = function() return false end }, "write or close ack" },
			}
			for _, case in ipairs(cases) do
				local seen = {}
				staging(handle(case[1], seen), function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
				helpers.assert_eq(seen.removed, 1, case[2])
				helpers.assert_true(said(state, "Cannot complete staging file '" .. path .. ".tmp' (") and said(state, case[2]),
					tostring(state.errors[#state.errors]))
			end
			for _, remove in ipairs({ function() error("stuck") end, function() return false, "stuck" end }) do
				staging(handle({ write = function() return nil end, remove = remove }, {}),
					function() writer.set_tap("tab", "copy") end)
				helpers.assert_true(state.errors[#state.errors - 1]:find("Cannot remove refused staging file '" .. path .. ".tmp' (", 1, true)
					~= nil and state.errors[#state.errors - 1]:find("stuck", 1, true) ~= nil, state.errors[#state.errors - 1])
			end
		end)
	end)

end

local function publish_cases()
	helpers.it("publishes nothing over a source that moved, or a staging file no longer its own", function()
		session(function(writer, path, state)
			local seen = {}
			staging(handle({ close = function() write(path, "[tap_hold]\n") return true end }, seen),
				function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
			helpers.assert_true(said(state, "' changed before tap-hold publication — the source is preserved."))
			helpers.assert_eq({ seen.removed, read(path) }, { 1, "[tap_hold]\n" })
			for _, image in ipairs({ function() return false end, function() error("gone") end }) do
				staging(handle({ image = image }, seen), function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
				helpers.assert_true(said(state, "Tap-hold staging image is no longer owned — the change was not saved."))
			end
			staging(handle({}, seen), function() helpers.assert_eq(writer.set_tap("tab", "copy"), false) end)
			helpers.assert_true(said(state, "Cannot replace '" .. path .. "' ("), state.errors[#state.errors])
			helpers.assert_eq(seen.removed, 2)
			helpers.assert_eq(state.reloads, 0)
		end)
	end)

	helpers.it("takes back a change the engine refused, and says so when it cannot", function()
		session(function(writer, path, state)
			state.reload = false
			helpers.assert_eq(writer.set_tap("tab", "copy"), false)
			helpers.assert_nil(read(path), "the file it created is gone")
			local TomlWriter = require("core.text.engine.toml_codec.writer")
			local kept = TomlWriter.remove_if_unchanged
			TomlWriter.remove_if_unchanged = function() return false, "busy" end
			local ok, result = pcall(writer.set_tap, "tab", "copy")
			TomlWriter.remove_if_unchanged = kept
			helpers.assert_eq({ ok, result }, { true, false })
			helpers.assert_true(said(state, "The engine refused tap-hold change 'tab tap = copy', which stays in '"
				.. path .. "' for the next start: busy."), tostring(state.errors[#state.errors]))
			helpers.assert_true(read(path):find('tap_action = "copy"', 1, true) ~= nil)
		end)
	end)

	helpers.it("writes nothing for an editor that is gone", function()
		session(function(writer, path, state)
			for _, guard in ipairs({ function() return false end, function() return 1 end, function() error("x") end }) do
				helpers.assert_eq(writer.set_tap("tab", "copy", guard), false)
				helpers.assert_true(said(state, "Tap-hold editor is no longer current — nothing written."))
			end
			helpers.assert_eq(read(path), nil)
			helpers.assert_eq(writer.set_tap("tab", "copy", function() return true end), true)
		end)
	end)
end

helpers.describe("tap-hold writer: start and arguments (writer-refusals)", start_cases)
helpers.describe("tap-hold writer: refused writes (writer-refusals)", write_cases)
helpers.describe("tap-hold writer: publication (writer-refusals)", publish_cases)
