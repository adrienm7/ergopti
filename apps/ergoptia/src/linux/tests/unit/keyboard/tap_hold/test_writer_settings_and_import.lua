--- tests/unit/keyboard/tap_hold/test_writer_settings_and_import.lua

--- ==============================================================================
--- MODULE: Tap-Hold Settings, Scope And Import Writes (Linux)
--- DESCRIPTION:
--- The switch and the two timings in config.toml, the scope restore and clear,
--- and the first-run import: what each refuses, what it keeps of the user's file
--- and what it says.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local Logger = require("core.logger.engine.shim")
local TomlCodec = require("core.text.engine.toml_codec")
local TomlWriter = require("core.text.engine.toml_codec.writer")
local RegularWriter = require("core.fs.engine.regular_file_writer")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

local function read(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "w"))
	handle:write(text)
	handle:close()
end

local function preset() return Loader.preset_keys(DEFAULTS) end

--- A writer on throwaway files, with what it logs as errors kept.
local function session(body)
	local path = os.tmpname()
	os.remove(path)
	local state = { errors = {}, reloads = 0, reload = true, config = path .. ".config.toml" }
	local writer = helpers.load_module("tap_hold.engine.writer")
	writer.init({ path = path, config_path = state.config,
		reload = function() state.reloads = state.reloads + 1 return state.reload end,
		is_tap_action = function() return true end, canonical_hold = function(_, id) return id end })
	local kept = Logger.error
	Logger.error = function(_, fmt, ...) state.errors[#state.errors + 1] = string.format(fmt, ...) end
	local ok, err = pcall(body, writer, path, state)
	Logger.error = kept
	os.remove(path)
	os.remove(state.config)
	if not ok then error(err, 0) end
end

local function said(state, text)
	return tostring(state.errors[#state.errors]):find(text, 1, true) ~= nil
end

local function settings_cases()
	helpers.it("publishes the two timings and the switch in config.toml, and reloads", function()
		session(function(writer, _, state)
			helpers.assert_eq({ writer.set_lone_tap_max_ms(0), writer.set_one_shot_timeout_ms(0), writer.set_enabled(true) },
				{ true, true, true })
			local stored = TomlCodec.decode(read(state.config)).tap_holds
			helpers.assert_eq(stored, { lone_modifier_tap_max_ms = 0, sticky_timeout_ms = 0, enabled = true })
			helpers.assert_eq(state.reloads, 3)
			writer.set_lone_tap_max_ms(120)
			writer.set_one_shot_timeout_ms(1500)
			writer.set_enabled(false)
			stored = TomlCodec.decode(read(state.config)).tap_holds
			helpers.assert_eq(stored, { lone_modifier_tap_max_ms = 120, sticky_timeout_ms = 1500 }, "off is the manifest default: absent")
		end)
	end)

	helpers.it("refuses a value that is none, and writes nothing", function()
		session(function(writer, _, state)
			helpers.assert_eq(writer.set_lone_tap_max_ms(-1), false)
			helpers.assert_true(said(state, "set_lone_tap_max_ms: -1"), tostring(state.errors[#state.errors]))
			helpers.assert_eq(writer.set_one_shot_timeout_ms(-1), false)
			helpers.assert_true(said(state, "set_one_shot_timeout_ms: -1"), tostring(state.errors[#state.errors]))
			helpers.assert_eq({ read(state.config), state.reloads }, { nil, 0 })
		end)
	end)

	helpers.it("says why a setting was not saved, or not in force", function()
		session(function(writer, _, state)
			write(state.config, "= = =\n")
			helpers.assert_eq(writer.set_enabled(true), false)
			helpers.assert_true(said(state, "was not saved to '" .. state.config .. "'"), tostring(state.errors[#state.errors]))
			helpers.assert_eq(read(state.config), "= = =\n")
			os.remove(state.config)
			state.reload = false
			helpers.assert_eq(writer.set_enabled(true), false)
			helpers.assert_true(said(state, "saved but the engine did not reload."))
			helpers.assert_true(read(state.config) ~= nil)
			local kept = TomlWriter.read_classified
			TomlWriter.read_classified = function() return nil, "denied", "no access" end
			local ok, result = pcall(writer.set_enabled, false)
			TomlWriter.read_classified = kept
			helpers.assert_eq({ ok, result }, { true, false })
			helpers.assert_true(said(state, "'" .. state.config .. "' is unreadable (no access) — "), tostring(state.errors[#state.errors]))
		end)
	end)

	helpers.it("saves no setting before it is started, nor for an editor that is gone", function()
		local writer = helpers.load_module("tap_hold.engine.writer")
		local errors, kept = {}, Logger.error
		Logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
		local ok, result = pcall(writer.set_enabled, true)
		Logger.error = kept
		helpers.assert_eq({ ok, result }, { true, false })
		helpers.assert_true(errors[1]:find("Tap-hold writer used before init() — ", 1, true) ~= nil, errors[1])
		session(function(started, _, state)
			helpers.assert_eq(started.set_lone_tap_max_ms(0, function() return false end), false)
			helpers.assert_eq(started.set_one_shot_timeout_ms(0, function() return false end), false)
			helpers.assert_eq(read(state.config), nil)
		end)
	end)
end

local function scope_cases()
	helpers.it("renders a restore as the recommendation and a clear as nothing, the rest kept", function()
		session(function(writer)
			local function document()
				return { tap_hold = { enabled = true, lone_modifier_tap_max_ms = 3, sticky_timeout_ms = 4,
					time_activation_seconds = 0.5, inherit_defaults = true,
					keys = { tab = { tap_action = "copy", colour = "red" }, caps_lock = { hold_action = "x" } } }, other = { a = 1 } }
			end
			local cleared = TomlCodec.decode(writer.render_scope("clear", document(), {}, preset()))
			helpers.assert_eq(cleared.tap_hold.keys, { tab = { colour = "red" } })
			helpers.assert_eq({ cleared.tap_hold.enabled, cleared.tap_hold.lone_modifier_tap_max_ms,
				cleared.tap_hold.sticky_timeout_ms }, {})
			helpers.assert_eq(cleared.other, { a = 1 })
			local restored = TomlCodec.decode(writer.render_scope("recommended", document(), {}, preset()))
			helpers.assert_eq(restored.tap_hold.keys.left_shift.hold_modifier, preset().left_shift.hold_modifier)
			helpers.assert_eq(restored.tap_hold.keys.tab.colour, "red")
			local empty = TomlCodec.decode(writer.render_scope("clear", {}, {}, preset())) or {}
			helpers.assert_eq(empty.tap_hold == nil or empty.tap_hold.keys, empty.tap_hold == nil or nil)
		end)
	end)
end

local function import_cases()
	helpers.it("imports only the keys asked for, keeps the user's own, and backs the file up", function()
		session(function(writer, path)
			write(path, '[tap_hold.keys.tab]\ntap_action = "copy"\n')
			local ok, err = writer.import_recommended(path, { "left_shift" }, preset(), path .. ".config.toml")
			helpers.assert_eq({ ok, err }, { true })
			local keys = TomlCodec.decode(read(path)).tap_hold.keys
			helpers.assert_eq({ keys.tab.tap_action, keys.left_shift.hold_modifier }, { "copy", preset().left_shift.hold_modifier })
			local listed = io.popen("ls " .. path .. ".tap_holds-*.bak")
			local backup = listed:read("*l")
			listed:close()
			helpers.assert_eq(read(backup), '[tap_hold.keys.tab]\ntap_action = "copy"\n')
			os.remove(backup)
		end)
	end)

	helpers.it("refuses a key without a recommendation, a key of the user's, or a file it cannot read", function()
		session(function(writer, path)
			local config = path .. ".config.toml"
			local function refused(ids, text)
				local ok, err = writer.import_recommended(path, ids, preset(), config)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, tostring(err))
			end
			refused({ "nose" }, "nose")
			write(path, '[tap_hold.keys.tab]\ntap_action = "cut"\n')
			refused({ "tab" }, "tab")
			write(path, "= = =\n")
			refused({ "left_shift" }, "malformed")
			helpers.assert_eq(read(path), "= = =\n")
		end)
	end)

	helpers.it("imports nothing when the backup cannot be made", function()
		session(function(writer, path)
			write(path, '[tap_hold.keys.tab]\ntap_action = "copy"\n')
			local kept = RegularWriter.open
			local ok, result, err
			for _, open in ipairs({
				function() error("no disk") end, function() return nil end,
				function() return { close = function() end }, nil, nil, function() end end,
				function() return { close = function() end }, nil, nil, nil, function() end end,
				function() return { write = function() return nil end, close = function() return true end }, nil, nil,
					function() end, function() return true end end,
				function() return { write = function(self) return self end, close = function() return false end }, nil, nil,
					function() end, function() return true end end,
				function() return { write = function() return true end, close = function() return true end }, nil, nil,
					function() end, function() return false end end }) do
				RegularWriter.open = open
				ok, result, err = pcall(writer.import_recommended, path, { "left_shift" }, preset(), path .. ".config.toml")
				RegularWriter.open = kept
				helpers.assert_eq({ ok, result }, { true, false }, tostring(err))
			end
			helpers.assert_eq(read(path), '[tap_hold.keys.tab]\ntap_action = "copy"\n')
		end)
	end)
end

local function guard_cases()
	helpers.it("renders no scope it was not asked for properly", function()
		session(function(writer)
			local function refused(message, ...)
				local ok, err = pcall(writer.render_scope, ...)
				helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, message .. ": " .. tostring(err))
			end
			refused("unknown tap-hold scope mode: all", "all", {}, {}, {})
			local whole = "tap-hold scope rendering requires a document, rows and the preset"
			refused(whole, "clear", 3, {}, {})
			refused(whole, "clear", {}, 3, {})
			refused(whole, "clear", {}, {}, 3)
			refused("tap-hold scope row has no tap_hold.toml owner: a.b", "clear", {}, { { section = "a", key = "b" } }, {})
		end)
	end)

	helpers.it("names what an import is missing", function()
		session(function(writer, path)
			local function refused(message, ...)
				local ok, err = writer.import_recommended(...)
				helpers.assert_eq({ ok, err }, { false, message })
			end
			local needs = "the import needs a file, at least one key and the shipped preset"
			refused(needs, "", { "tab" }, preset())
			refused(needs, 3, { "tab" }, preset())
			refused(needs, path, "tab", preset())
			refused(needs, path, {}, preset())
			refused(needs, path, { "tab" }, 3)
			refused("unknown tap-hold key 'nose'", path, { "nose" }, preset())
			refused("the shipped preset recommends nothing for 'tab'", path, { "tab" }, {})
			refused("'tab' is imported twice", path, { "tab", "tab" }, preset())
			helpers.assert_eq(read(path), nil)
		end)
	end)

	helpers.it("migrates only a file it can version, after a backup", function()
		session(function(writer, path)
			local ok = pcall(writer.migrate_file, "")
			helpers.assert_eq({ ok, (pcall(writer.migrate_file, 3)) }, { false, false })
			helpers.assert_eq({ writer.migrate_file(path) }, { "absent" })
			write(path, "= = =\n")
			helpers.assert_eq({ writer.migrate_file(path) }, { "failed", "malformed" })
			write(path, "[_meta]\nschema_version = 9999\n")
			helpers.assert_eq((writer.migrate_file(path)), "newer")
			helpers.assert_eq(read(path), "[_meta]\nschema_version = 9999\n")
			local before = "# kept\n[tap_hold.keys.tab]\ntap_action = \"copy\"\n"
			write(path, before)
			local status, backup = writer.migrate_file(path)
			helpers.assert_eq({ status, read(backup) }, { "migrated", before })
			helpers.assert_true(read(path):find("# kept", 1, true) ~= nil)
			os.remove(backup)
			helpers.assert_eq({ writer.migrate_file(path) }, { "current" })
		end)
	end)

	helpers.it("says which key the file names, and nothing before it is started", function()
		session(function(writer, path)
			helpers.assert_eq(writer.is_overridden("tab"), false)
			write(path, "[tap_hold.keys.tab]\ntap_action = \"copy\"\n")
			helpers.assert_eq({ writer.is_overridden("tab"), writer.is_overridden("enter") }, { true, false })
			write(path, "tap_hold = 3\n")
			helpers.assert_eq(writer.is_overridden("tab"), false)
			writer._reset_for_test()
			helpers.assert_eq(writer.is_overridden("tab"), false)
		end)
	end)
end

helpers.describe("tap-hold writer: arguments and migration (writer-settings)", guard_cases)
helpers.describe("tap-hold writer: settings (writer-settings)", settings_cases)
helpers.describe("tap-hold writer: scope (writer-settings)", scope_cases)
helpers.describe("tap-hold writer: import (writer-settings)", import_cases)
