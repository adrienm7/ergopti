--- tests/unit/keyboard/engine/config/test_tap_hold_file_reads.lua

--- ==============================================================================
--- MODULE: What A Read Of The Tap-Hold File Hands On (macOS)
--- DESCRIPTION:
--- The shipped data a read stands on, the model it returns with the copy a save
--- compares it to, what the user is told of an entry macOS cannot run, and what a
--- reset and the import of the old file keep of the values they carry.
--- ==============================================================================

local helpers = require("tests.helpers")

local FileLog = require("tests.unit.keyboard.engine.config.tap_hold_file_log")
local TomlCodec = require("core.text.engine.toml.codec")

--- Puts `value` at `owner[name]` while `body` runs.
local function replaced(owner, name, value, body)
	local real = owner[name]
	owner[name] = value
	local ok, err = pcall(body, real)
	owner[name] = real
	assert(ok, err)
end

--- Runs `body` and returns every notice the user was shown.
local function notices(body)
	local shown = {}
	local kept = package.loaded["platform.system.notifier"]
	package.loaded["platform.system.notifier"] = { send = function(text, options)
		shown[#shown + 1] = { text = text, kind = options.kind }
		return true
	end }
	local ok, err = pcall(body)
	package.loaded["platform.system.notifier"] = kept
	assert(ok, err)
	return shown
end

local function decoded(source)
	return TomlCodec.decode_with_shapes(source)
end

local function data_cases()
	helpers.it("closes every shipped file it opened", function()
		FileLog.with_file(function(File)
			local opened = {}
			replaced(io, "open", nil, function(open)
				io.open = function(...)
					local handle, err = open(...)
					opened[#opened + 1] = handle
					return handle, err
				end
				File.context()
			end)
			helpers.assert_true(#opened >= 5, "defaults, spec, keys, combinations and actions: " .. #opened)
			for index, handle in ipairs(opened) do helpers.assert_eq(io.type(handle), "closed file", "file " .. index) end
		end)
	end)

	helpers.it("gives the retired delays to the first who asks", function()
		FileLog.with_file(function(File)
			local delays = File.retired_delays()
			helpers.assert_eq(type(delays), "table")
			helpers.assert_true(next(delays) ~= nil)
			helpers.assert_true(File.retired_delays() == delays, "read once")
		end)
	end)

	helpers.it("looks for the driver's own data from the working folder when its path names none", function()
		local NativePath = require("core.fs.engine.native_path")
		local loaded = package.loaded["tap_hold.engine.file"]
		package.loaded["tap_hold.engine.file"] = nil
		local ok, err
		replaced(NativePath, "directory_prefix", function() return nil end, function()
			ok, err = pcall(require, "tap_hold.engine.file")
		end)
		local fresh = package.loaded["tap_hold.engine.file"]
		package.loaded["tap_hold.engine.file"] = loaded
		assert(ok, err)
		ok, err = pcall(fresh.context)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "cannot read shipped tap-hold data './../../keyboard/data/tap_hold_keys.json'")
	end)

	helpers.it("names a shipped JSON file that does not parse", function()
		FileLog.with_file(function(File)
			local JsonCodec = require("core.fs.adapters.json_codec")
			replaced(JsonCodec, "decode", function() return nil end, function()
				local ok, err = pcall(File.context)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:match("^shipped tap%-hold data does not parse: .*/([%w_]+%.json)$"), "tap_hold_keys.json", err)
			end)
		end)
	end)
end

local function read_cases()
	helpers.it("keeps the model it read apart from the one the menu edits", function()
		FileLog.with_file(function(File)
			local document, shapes = decoded('[tap_hold.keys.tab]\ntap_action = "copy"\n\n[other]\nlist = [1]\n')
			local file = File.read(document, shapes, "u.toml")
			helpers.assert_true(file.document == document and file.shapes == shapes)
			helpers.assert_eq({ file.writable, file.before }, { true, file.model })
			file.model.tap_holds.config.tab.tap = "paste"
			helpers.assert_eq(file.before.tap_holds.config.tab.tap, "copy")
			helpers.assert_true(file.before.other == file.model.other, "a section macOS does not own is the same one")
			helpers.assert_true(file.model_shapes.arrays[file.model.other.list], "its arrays stay arrays")
			helpers.assert_eq({ file.model_shapes.arrays == shapes.arrays, file.model_shapes.numbers, file.model_shapes.strings },
				{ true, {}, {} })
			helpers.assert_true(file.model_shapes.document == file.model)
			helpers.assert_nil(File.read({}, nil, "u.toml").model_shapes)
		end)
	end)

	helpers.it("keeps the Karabiner section a save did not change", function()
		FileLog.with_file(function(File)
			local document, shapes = decoded("[karabiner]\nintegration_enabled = true\nlist = [1]\n")
			local file = File.read(document, shapes, "u.toml")
			helpers.assert_eq(file.before.karabiner, { integration_enabled = true, list = { 1 } })
			local model = { karabiner = { integration_enabled = false } }
			helpers.assert_eq(TomlCodec.decode(File.encode(file, model)).karabiner, { integration_enabled = false })
		end)
	end)
end

local function told_cases()
	helpers.it("shows the user the key and the word of a hold that names no modifier", function()
		FileLog.with_file(function(File, lines)
			local shown = notices(function()
				for _ = 1, 2 do
					File.key_binding({ hold_modifier = "Maj" }, "keyboards.046d_c31c.keys.AltRight", "u.toml", "right_command")
				end
			end)
			helpers.assert_eq({ #shown, shown[1].kind }, { 1, "warn" })
			helpers.assert_contains(shown[1].text, "Maj")
			local label = require("platform.input.keycodes.key_names").label("alt_gr", "macos",
				require("core.i18n.engine.i18n").get)
			helpers.assert_contains(shown[1].text, label)
			helpers.assert_true(FileLog.count(lines, "keyboards.046d_c31c.keys.AltRight.hold_modifier") > 0,
				table.concat(lines, "\n"))
		end)
	end)

	helpers.it("shows a risky tap dance again to one who has not been told", function()
		local first = require("tap_hold.engine.file").context().spec.tap_dance.taps[2]
		local shown = notices(function()
			for _ = 1, 2 do
				FileLog.with_file(function(File)
					for _ = 1, 2 do File.read({ tap_hold = { keys = { backspace = { [first] = "cut" } } } }, nil, "u.toml") end
				end)
			end
		end)
		helpers.assert_eq(#shown, 2, "once in each session")
	end)

	helpers.it("logs a notice that was not shown under its own tag", function()
		FileLog.with_file(function(File, lines)
			local kept = package.loaded["platform.system.notifier"]
			package.loaded["platform.system.notifier"] = { send = function() return false end }
			local ok, err = pcall(File.notify_unknown_hold, "tab", "Maj")
			package.loaded["platform.system.notifier"] = kept
			assert(ok, err)
			helpers.assert_eq(lines, { "warn karabiner The unknown hold notice for 'tab' was not shown." })
		end)
	end)

	helpers.it("names in config.toml each combination macOS cannot run", function()
		FileLog.with_file(function(File, lines)
			local document, shapes = decoded('[mod_combos.config.nose_then_ear]\ncombo = "copy"\n')
			local part = File.read_config(document, shapes, "c.toml")
			helpers.assert_nil(next((part.mod_combos or {}).config or {}))
			helpers.assert_true(FileLog.count(lines, "c.toml") > 0 and FileLog.count(lines, "nose_then_ear") > 0,
				table.concat(lines, "\n"))
		end)
	end)
end

local function reset_cases()
	helpers.it("keeps the other drivers' values and their spelling through a reset, and stamps it", function()
		FileLog.with_file(function(File)
			local document, shapes = decoded('[tap_hold.keys.tab]\ntap_action = "copy"\n\n[other]\nhex = 0x10\nlist = []\n')
			local text = File.encode_reset(document, shapes, {})
			local again = TomlCodec.decode(text)
			helpers.assert_eq(again, { _meta = { schema_version = File.registry().current }, other = { hex = 16, list = {} } })
			helpers.assert_contains(text, "hex = 0x10")
			helpers.assert_contains(text, "list = []")
		end)
	end)

	helpers.it("writes the keys a reset gives in place of the ones it takes away", function()
		FileLog.with_file(function(File)
			local document, shapes = decoded('[tap_hold.keys.tab]\ntap_action = "copy"\n')
			local text = File.encode_reset(document, shapes, { tap_holds = { config = { escape = { tap = "paste" } } } })
			helpers.assert_eq(TomlCodec.decode(text).tap_hold, { keys = { escape = { tap_action = "paste" } } })
		end)
	end)

	helpers.it("stamps a reset with the whole number of the version, however the file wrote it", function()
		FileLog.with_file(function(File)
			for _, stamp in ipairs({ "", "[_meta]\nschema_version = 0\n", "[_meta]\nschema_version = 1.0\n", "[_meta]\nnote = 1\n" }) do
				local document, shapes = decoded(stamp)
				local text = File.encode_reset(document, shapes, {})
				helpers.assert_contains(text, "schema_version = " .. File.registry().current .. "\n", "from: " .. stamp)
			end
		end)
	end)

	helpers.it("refuses to reset a file with an unusable version", function()
		FileLog.with_file(function(File)
			local document, shapes = decoded('[_meta]\nschema_version = "x"\n')
			local ok, err = pcall(File.encode_reset, document, shapes, {})
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err:find("the tap-hold file was saved by a newer build or carries an unusable version (", 1, true), 1, err)
		end)
	end)

	helpers.it("renders a file read without its bytes with the spelling it had", function()
		FileLog.with_file(function(File, lines)
			local document, shapes = decoded("[other]\nhex = 0x10\nlist = []\n")
			local file = File.read(document, shapes, "u.toml")
			local text = File.encode(file, file.model)
			helpers.assert_contains(text, "hex = 0x10")
			helpers.assert_contains(text, "list = []")
			helpers.assert_eq(lines, {})
		end)
	end)
end

local function old_file_cases()
	helpers.it("carries the old file's values over as they were spelled, beside a target with no folder", function()
		FileLog.with_file(function(File)
			local asked, published = {}, nil
			local files = {
				read_with_status = function(path)
					asked[#asked + 1] = path
					if path == "config_karabiner.toml" then return "[other]\nhex = 0x10\nlist = []\nday = 2026-01-02\n", "ok" end
					return nil, "absent"
				end,
				write_if_unchanged = function(path, text, expected)
					published = { path = path, text = text, expected = expected }
					return true
				end,
			}
			helpers.assert_eq({ File.import_legacy("tap_hold.toml", files) }, { true, "imported" })
			helpers.assert_eq(asked, { "config_karabiner.toml", "tap_hold.toml" })
			helpers.assert_eq({ published.path, published.expected }, { "tap_hold.toml", { status = "absent" } })
			for _, line in ipairs({ "hex = 0x10", "list = []", "day = 2026-01-02" }) do helpers.assert_contains(published.text, line) end
		end)
	end)

	helpers.it("stops when the registry declares no import of the old file", function()
		FileLog.with_file(function(File)
			local imports = File.registry().legacy_imports
			for _, declared in ipairs({ false, { translate = "other", source = "x.toml" } }) do
				replaced(imports, "hs", declared or nil, function()
					local ok, err = pcall(File.import_legacy, "tap_hold.toml", {})
					helpers.assert_eq(ok, false)
					helpers.assert_contains(err, "the macOS legacy import is not declared")
				end)
			end
		end)
	end)
end

helpers.describe("Tap-hold file reads: shipped data (tap-hold-file-reads)", data_cases)
helpers.describe("Tap-hold file reads: the model (tap-hold-file-reads)", read_cases)
helpers.describe("Tap-hold file reads: what is told (tap-hold-file-reads)", told_cases)
helpers.describe("Tap-hold file reads: resets (tap-hold-file-reads)", reset_cases)
helpers.describe("Tap-hold file reads: the old file (tap-hold-file-reads)", old_file_cases)
