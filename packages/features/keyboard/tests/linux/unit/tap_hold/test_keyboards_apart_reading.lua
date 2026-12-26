--- tests/unit/keyboard/tap_hold/test_keyboards_apart_reading.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart, Read and Run (Linux)
--- DESCRIPTION:
--- What the Linux driver makes of a `[keyboards]` table: which key each name is,
--- what it reports of the user's file, what the engine is given and which tap a
--- binding runs. The key registries, the loader's port and the logger are
--- doubles.
--- ==============================================================================

local helpers = require("tests.helpers")

local Apart = require("tap_hold.engine.keyboards_apart")
local DanceConfig = require("tap_hold.engine.dance_config")
local Outdated = require("settings.engine.migration.outdated")
local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")

local REGISTRIES = {
	["layouts/data/keycodes/physical_keys.json"] = { keys = { CapsLock = { evdev = 58 }, KeyA = { evdev = 30, kind = "key" },
		ControlLeft = { evdev = 29 }, KeyM = { evdev = 113, kind = "media" }, KeyB = {} } },
	["tap_hold/data/keyboard_only_keys.json"] = { keys = { F13 = { evdev = 183 } } },
	["tap_hold/data/hid_usage_keys.json"] = { keys = { usage_0007_0068 = 183, usage_0007_0010 = 190, usage_0007_0002 = 190,
		usage_0007_0090 = 190 } },
}

local function with(module, replaced, body)
	local kept = {}
	for name, value in pairs(replaced) do kept[name], module[name] = module[name], value end
	local ok, a = pcall(body)
	for name in pairs(replaced) do module[name] = kept[name] end
	if not ok then error(a, 0) end
	return a
end

--- Reads `user` with doubles; returns the result and everything that was said.
local function read(user, shapes)
	local said = { reports = {}, info = {}, reads = {}, validated = {}, risky = {}, refused = {} }
	local port = { fields = { tap_action = true, hold_modifier = true }, hold_picker = "picker", global_seconds = 0.2,
		dance_fields = "dance", translate = "translate",
		read_shared = function(path)
			said.reads[#said.reads + 1] = path
			return Json.encode(REGISTRIES[path])
		end,
		validated = function(key_id, path, fields, picker, owner, seconds)
			said.validated[key_id] = { path = path, fields = fields, picker = picker, seconds = seconds, owner = { owner() } }
			return fields
		end }
	local result
	with(DanceConfig, { refuses = function(_, code, field)
		said.refused[#said.refused + 1] = code .. " " .. field
		return field == "tap_action_9"
	end, warn_if_risky = function(...) said.risky[#said.risky + 1] = { ... } end }, function()
		with(Outdated, { report_in_file = function(file, path, detail)
			said.reports[#said.reports + 1] = file .. " " .. table.concat(path, ".") .. ": " .. detail
		end }, function()
			with(Logger, { info = function(tag, fmt, ...)
				said.info[#said.info + 1] = string.format(fmt, ...)
				said.tag = tag
			end }, function()
				result = Apart.read(user, shapes, "u.toml", port)
			end)
		end)
	end)
	table.sort(said.reports)
	table.sort(said.info)
	return result, said, port
end

local function user_of(keys, chords)
	return { keyboards = { built_in = { name = "Mine", keys = keys, chords = chords } } }
end

local function reading_cases()
	helpers.it("reads nothing, and opens no registry, for a file that sets no keyboard apart", function()
		local result, said = read({})
		helpers.assert_eq({ result, #said.reads }, { nil, 0 })
		_, said = read(user_of({ KeyZ = {} }))
		helpers.assert_eq(said.tag, "tap_hold.engine.keyboards_apart")
		for _, path in ipairs(said.reads) do
			helpers.assert_true(path ~= "tap_hold/data/hid_usage_keys.json", "no usage is named, so none is read")
		end
	end)

	helpers.it("names each key as the catalogue or the layout does, with its own fields", function()
		local result, said = read(user_of({
			CapsLock = { tap_action = "copy", hold_action = "cmd", colour = 1, tap_action_9 = "x" },
			KeyA = { tap_action = "paste" }, ControlLeft = { hold_modifier = "shift" },
			F13 = { tap_action = "cut" }, usage_0007_0068 = { tap_action = "undo" },
			KeyM = {}, KeyB = {}, usage_0007_0001 = {} }))
		local keys = result.built_in.keys
		helpers.assert_eq(result.built_in.name, "Mine")
		helpers.assert_eq({ keys.caps_lock.code, keys.caps_lock.evdev, keys.caps_lock.typing, keys.caps_lock.binding },
			{ "CapsLock", 58, false, "tap_hold__built_in__CapsLock" })
		helpers.assert_eq({ keys.KeyA.evdev, keys.KeyA.typing }, { 30, true })
		helpers.assert_eq({ keys.left_ctrl.evdev, keys.left_ctrl.typing }, { 29, false })
		helpers.assert_eq({ keys.F13.evdev, keys.usage_0007_0068.evdev }, { 183, 183 })
		helpers.assert_eq(said.validated.caps_lock.fields, { tap_action = "copy" })
		helpers.assert_eq(said.validated.caps_lock.path, { "keyboards", "built_in", "keys", "CapsLock" })
		helpers.assert_eq({ said.validated.caps_lock.picker, said.validated.caps_lock.seconds }, { "picker", 0.2 })
		helpers.assert_eq(said.validated.caps_lock.owner, { "u.toml", true })
		helpers.assert_eq(said.reports, { "u.toml keyboards.built_in.keys.CapsLock.colour: no tap-hold key has this field" })
		table.sort(said.refused)
		helpers.assert_eq(said.refused, { "CapsLock colour", "CapsLock tap_action_9" })
		helpers.assert_eq(said.info, {
			"Key 'KeyB' set apart on 'built_in' is unknown to this build: it stays the keyboard's.",
			"Key 'KeyM' set apart on 'built_in' is unknown to this build: it stays the keyboard's.",
			"Key 'usage_0007_0001' set apart on 'built_in' is unknown to this build: it stays the keyboard's." })
		helpers.assert_eq(#said.risky, 5)
		for _, call in ipairs(said.risky) do
			helpers.assert_eq({ call[1], call[4], call[5] }, { "u.toml", "dance", "translate" })
			helpers.assert_true(call[3] == keys[call[2]].config)
		end
	end)

	helpers.it("ends a chord with a key that is no modifier, in the order of the names", function()
		local result, said = read(user_of({}, { ctrl_KeyA = "copy", alt_CapsLock = "cut", ctrl_ControlLeft = "undo",
			shift_KeyB = "paste" }))
		local chords = result.built_in.chords
		helpers.assert_eq({ #chords, chords[1].name, chords[2].name }, { 2, "alt_CapsLock", "ctrl_KeyA" })
		helpers.assert_eq(chords[2], { name = "ctrl_KeyA", evdev = 30, mods = { ctrl = true },
			binding = "tap_hold__built_in__ctrl_KeyA", config = { tap_action = "copy" } })
		helpers.assert_eq(said.reports,
			{ "u.toml keyboards.built_in.chords.ctrl_ControlLeft: a chord ends with a key that is no modifier" })
		helpers.assert_eq(said.info, { "Chord 'shift_KeyB' set apart on 'built_in' is unknown to this build: it stays the keyboard's." })
	end)

	helpers.it("names what the file holds where a table of keyboards belongs", function()
		local section = {}
		local result, said = read({ keyboards = section }, { arrays = { [section] = true } })
		helpers.assert_eq(result, nil)
		helpers.assert_eq(said.reports, { "u.toml keyboards: it must be a table of keyboards" })
	end)

	helpers.it("names a key by its lowest HID usage only when it has no physical code", function()
		local function read_shared(path) return Json.encode(REGISTRIES[path]) end
		helpers.assert_eq(Apart.usage_of(190, read_shared), "usage_0007_0002")
		helpers.assert_eq(Apart.usage_of(183, read_shared), nil)
		helpers.assert_eq(Apart.usage_of(30, read_shared), nil)
		helpers.assert_eq(Apart.usage_of(999, read_shared), nil)
		local path = { "a", "b" }
		helpers.assert_eq(Apart.path_to(path, 3), { "a", "b", "3" })
		helpers.assert_eq(path, { "a", "b" })
	end)
end

local function keyboards()
	return {
		one = { keys = { caps_lock = { code = "CapsLock", config = { tap_action = "copy" } },
			KeyA = { code = "KeyA", config = { tap_action = "dry" } } },
			chords = { { name = "ctrl_KeyA", config = { tap_action = "cut" } }, { name = "alt_KeyA", config = { tap_action = "dry" } } } },
		two = { keys = {}, chords = { { name = "ctrl_KeyB", config = { tap_action = "cut" } } } },
		three = { keys = {}, chords = {} },
	}
end

local function running_cases()
	helpers.it("warns of each tap set apart that no one runs", function()
		local reports = {}
		local function loaded(tap, enabled, chord)
			return { user_path = "u.toml", keyboards = { one = {
				keys = { caps_lock = { code = "CapsLock", config = { tap_action = tap, enabled = enabled } } },
				chords = { { name = "ctrl_KeyA", config = { tap_action = chord } } } } } }
		end
		with(Outdated, { report_in_file = function(file, path, detail)
			reports[#reports + 1] = file .. " " .. table.concat(path, ".") .. ": " .. detail
		end }, function()
			for _, case in ipairs({ { nil, nil, "none" }, { "", nil, "" }, { "none", nil, "copy" }, { "copy", nil, "copy" },
				{ "gone", false, "copy" } }) do
				Apart.report_unsupported(loaded(case[1], case[2], case[3]), { copy = true })
			end
			Apart.report_unsupported({}, {})
			helpers.assert_eq(reports, {})
			Apart.report_unsupported(loaded("gone", nil, "lost"), { copy = true })
		end)
		helpers.assert_eq(reports, {
			"u.toml keyboards.one.keys.CapsLock.tap_action: this driver runs no tap action 'gone'; the tap does nothing",
			"u.toml keyboards.one.chords.ctrl_KeyA: this driver runs no tap action 'lost'; the tap does nothing" })
	end)

	helpers.it("gives the engine its own copy, without the taps a dry run refuses", function()
		local read_keys = keyboards()
		local asked = {}
		local result = Apart.runtime(read_keys, function(action)
			asked[#asked + 1] = action
			return action ~= "dry"
		end)
		helpers.assert_eq(result.one.keys.caps_lock.config.tap_action, "copy")
		helpers.assert_eq(result.one.keys.KeyA.config.tap_action, "")
		helpers.assert_eq(read_keys.one.keys.KeyA.config.tap_action, "dry", "what was read is not edited")
		helpers.assert_eq({ #result.one.chords, result.one.chords[1].name }, { 1, "ctrl_KeyA" })
		helpers.assert_eq({ #result.two.chords, result.three }, { 1 })
		helpers.assert_eq(Apart.runtime({ three = read_keys.three }, function() return true end), nil)
		helpers.assert_eq(Apart.runtime(nil, error), nil)
		local bare = { one = { keys = { caps_lock = { config = {} } }, chords = {} } }
		local seen
		local out = Apart.runtime(bare, function(action) seen = action return true end)
		helpers.assert_eq({ seen, out.one.keys.caps_lock.config.tap_action }, { "" })
	end)

	helpers.it("tells the device finder of the keyboards, and once when the last one goes", function()
		local kept = package.loaded["hotstrings.engine.device_finder"]
		local told = {}
		package.loaded["hotstrings.engine.device_finder"] = { set_keyboards_apart = function(ids) told[#told + 1] = ids end }
		local fresh_name = "tap_hold.engine.keyboards_apart"
		local module = package.loaded[fresh_name]
		package.loaded[fresh_name] = nil
		local fresh = require(fresh_name)
		package.loaded[fresh_name] = module
		local ok, err = pcall(function()
			fresh.read_every_node(nil)
			helpers.assert_eq(told, {})
			fresh.read_every_node({ b = {}, a = {} })
			fresh.read_every_node(nil)
			fresh.read_every_node(nil)
		end)
		package.loaded["hotstrings.engine.device_finder"] = kept
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(told, { { "a", "b" }, {} })
	end)
end

local function binding_cases()
	helpers.it("answers the tap of a general key, of one set apart, and of nothing else", function()
		local engine = { keyboards = {}, by_code = { [58] = { tap = "copy" }, [1000] = { tap = "cut", binding = "tap_hold__one__KeyA" } } }
		helpers.assert_eq(Apart.tap_of(engine, "caps_lock"), "copy")
		helpers.assert_eq(Apart.tap_of(engine, "tab"), nil)
		helpers.assert_eq(Apart.tap_of(engine, "one__KeyA"), "cut")
		helpers.assert_eq(Apart.tap_of(engine, "one__KeyB"), nil)
		helpers.assert_eq(Apart.tap_of({ by_code = engine.by_code }, "one__KeyA"), nil)
	end)

	helpers.it("claims each key set apart that does not type, on every keyboard", function()
		local engine = { keyboards = { one = { [58] = 1000, [30] = 1001, [31] = 1002 } },
			by_code = { [1000] = { binding = "b58" }, [1001] = { binding = "b30", typing = true } } }
		local claims = { "kept" }
		Apart.append_claims(engine, claims)
		helpers.assert_eq(claims, { "kept", { kind = "prefix", binding = "b58", codes = { 58 }, unmodified_only = true } })
		Apart.append_claims(nil, claims)
		Apart.append_claims({}, claims)
		helpers.assert_eq(#claims, 2)
	end)
end

helpers.describe("keyboards set apart: reading (keyboards-apart-reading)", reading_cases)
helpers.describe("keyboards set apart: running (keyboards-apart-reading)", running_cases)
helpers.describe("keyboards set apart: bindings (keyboards-apart-reading)", binding_cases)
