--- tests/unit/keyboard/engine/config/test_tap_hold_small_modules.lua

--- ==============================================================================
--- MODULE: Tap-Hold Small Modules (macOS)
--- DESCRIPTION:
--- The tap-dance notices and their once-per-run memory, the tap a deployed rule
--- waits for, and the reading of the keyboards set apart.
--- ==============================================================================

local helpers = require("tests.helpers")

local Logger = require("core.logger.engine.logger")
local SharedFile = require("tap_hold.engine.shared_file")

--- Runs `body` with fields of `module` replaced, and puts them back.
local function with(module, replaced, body)
	local kept = {}
	for name, value in pairs(replaced) do kept[name], module[name] = module[name], value end
	local ok, err = pcall(body)
	for name in pairs(replaced) do module[name] = kept[name] end
	if not ok then error(err, 0) end
end

--- Loads a fresh `name` with `doubles` in place of the modules it requires.
local function fresh(name, doubles)
	local kept = { [name] = package.loaded[name] }
	package.loaded[name] = nil
	for double, value in pairs(doubles) do kept[double], package.loaded[double] = package.loaded[double], value end
	local module = require(name)
	local function restore()
		package.loaded[name] = kept[name]
		for double in pairs(doubles) do package.loaded[double] = kept[double] end
	end
	return module, restore
end

local function notice_cases()
	helpers.it("tells a refused slot and a risky key once, until forgotten", function()
		local Notices = require("tap_hold.engine.dance_notices")
		Notices.forget()
		local told, warned = {}, {}
		local fields = { max_count = 5, risky = { backspace = true, tab = true, space = true, enter = true },
			taps = { [2] = "tap_action_2" }, holds = {}, all = { "tap_action_2" } }
		local function is_table(value) return type(value) == "table" end
		local document = { [SharedFile.TAP_HOLD] = { keys = {
			backspace = { tap_action_2 = "cut" }, tab = { tap_action_2 = "cut", enabled = false },
			space = {}, enter = 3, caps_lock = { tap_action_2 = "cut" } } } }
		with(Notices, { notify_limit = function(...) told[#told + 1] = { ... } end,
			notify_risky = function(...) told[#told + 1] = { ... } end }, function()
			with(Logger, { warn = function(tag, fmt, ...) warned[#warned + 1] = tag .. ": " .. string.format(fmt, ...) end }, function()
				local note = { dance_limit = "tap_action_9", path = "tap_hold.keys.tab.tap_action_9" }
				Notices.tell_limit(note, fields)
				Notices.tell_limit(note, fields)
				Notices.tell_limit({ path = "tap_hold.keys.tab.colour" }, fields)
				Notices.warn_risky(document, "f.toml", is_table, fields)
				Notices.warn_risky(document, "f.toml", is_table, fields)
				Notices.warn_risky({}, "f.toml", is_table, fields)
				Notices.warn_risky({ [SharedFile.TAP_HOLD] = 3 }, "f.toml", is_table, fields)
				helpers.assert_eq(told, { { "tab", "tap_action_9", 5 }, { "backspace" } })
				Notices.forget()
				Notices.tell_limit(note, fields)
				Notices.warn_risky(document, "f.toml", is_table, fields)
			end)
		end)
		helpers.assert_eq(#told, 4)
		helpers.assert_eq(#warned, 3)
		helpers.assert_eq(warned[1], "karabiner: 'f.toml': the tap dance of 'backspace' can run by accident — "
			.. "that key is often pressed several times in a row.")
		Notices.forget()
	end)

	helpers.it("hands both notices to the shared ones, as macOS warnings", function()
		local seen = {}
		local Notices = require("tap_hold.engine.dance_notices")
		local get = require("core.i18n.engine.i18n").get
		with(require("tap_hold.engine.tap_dance_notice"), { notify_limit = function(...) seen.limit = { ... } end,
			notify_risky = function(...) seen.risky = { ... } end }, function()
			Notices.notify_limit("tab", "f", 3)
			Notices.notify_risky("tab")
		end)
		helpers.assert_eq(seen.limit, { "tab", "f", 3, "macos", { kind = "warn" }, get, Logger, "karabiner" })
		helpers.assert_eq(seen.risky, { "tab", "macos", { kind = "warn" }, get, Logger, "karabiner" })
	end)
end

local function deployed_cases()
	helpers.it("answers the tap and the delay of the deployed rule, then of the settings, and nothing when off", function()
		local Deployed = require("tap_hold.engine.deployed_tap")
		local enabled, deployed, own = true, { caps_lock = 0.3 }, 0.2
		local remap = { get_tap_holds_enabled = function() return enabled end,
			get_tap_action = function(id) return "tap of " .. id end,
			get_tap_timeout = function() return own end, get_tap_hold_timeout = function() return 0.5 end }
		local generator = { last_tap_timeouts = function() return deployed end }
		local read = Deployed(function() return remap, generator end)
		helpers.assert_eq({ read("caps_lock") }, { "tap of caps_lock", 0.3 })
		helpers.assert_eq({ read("tab") }, { "tap of tab", 0.2 })
		own, deployed = nil, nil
		helpers.assert_eq({ read("tab") }, { "tap of tab", 0.5 })
		for _, off in ipairs({ false, "yes" }) do
			enabled = off
			helpers.assert_eq({ read("tab") }, {})
		end
	end)
end

local KEYS = {
	CapsLock = { karabiner = { key_code = "caps_lock" } },
	KeyA = { karabiner = { key_code = "a" }, kind = "key" },
	ShiftLeft = { karabiner = { key_code = "left_shift" } },
	Volume = { karabiner = { consumer_key_code = "volume_increment" } },
	KeyM = { karabiner = { key_code = "m" }, kind = "media" },
	KeyN = {},
}

--- The keyboards module over a double of the file reader.
local function apart(body)
	local reports, asked = {}, {}
	local File = { physical_keys = function() return KEYS end,
		key_binding = function(entry, at, path, key_id)
			asked[#asked + 1] = { at = at, path = path, key_id = key_id }
			return { tap = entry.tap_action ~= "gone" and entry.tap_action or nil, hold = entry.hold_modifier, timeout_ms = entry.time_activation_seconds and 250 or nil }
		end }
	local infos = {}
	local module, restore = fresh("tap_hold.engine.keyboards_apart", { ["tap_hold.engine.file"] = File,
		["settings.engine.migration.outdated"] = { report_in_file = function(path, segments, detail, logger)
			reports[#reports + 1] = { path, table.concat(segments, "."), detail, logger }
		end } })
	local ok, err = pcall(function()
		with(Logger, { info = function(tag, fmt, ...) infos[#infos + 1] = tag .. ": " .. string.format(fmt, ...) end }, function()
			body(module, reports, infos, asked)
		end)
	end)
	restore()
	if not ok then error(err, 0) end
end

local DEFS = { { id = "caps_lock", from = { key_code = "caps_lock" } } }

local function document(keys, chords)
	return { keyboards = { built_in = { keys = keys, chords = chords } } }
end

local function key_cases()
	helpers.it("names each key as the catalogue does, else one that types itself under a modifier", function()
		apart(function(Apart, reports, infos, asked)
			local result = Apart.read(document({ CapsLock = { tap_action = "copy" }, KeyA = { hold_modifier = "shift" },
				ShiftLeft = {}, Volume = {}, KeyM = {}, KeyN = {}, usage_000c_00e9 = {}, usage_0007_0065 = {},
				usage_0007_00e1 = {}, usage_0007_00df = {}, usage_0007_00e8 = {}, usage_0009_0001 = {} }), nil, DEFS, "f")
			local board = result.built_in
			helpers.assert_eq(board.keys.caps_lock, { tap = "copy", hold = "none" })
			helpers.assert_eq(board.keys.KeyA, { tap = "none", hold = "shift" })
			local added = {}
			for _, key_def in ipairs(board.definitions) do added[key_def.id] = key_def end
			helpers.assert_eq(added.KeyA, { id = "KeyA", label = "KeyA", added = true, typing = true,
				from = { key_code = "a", modifiers = { optional = { "caps_lock" } } } })
			helpers.assert_eq({ added.ShiftLeft.typing, added.ShiftLeft.from.modifiers.optional }, { false, { "any" } })
			helpers.assert_eq(added.Volume.from.consumer_key_code, "volume_increment")
			helpers.assert_eq(added.usage_000c_00e9, { id = "usage_000c_00e9", label = "usage_000c_00e9", added = true, typing = true,
				from = { consumer_key_code = 0xe9, modifiers = { optional = { "caps_lock" } } } })
			for _, code in ipairs({ "usage_0007_0065", "usage_0007_00df", "usage_0007_00e8" }) do
				helpers.assert_true(added[code] ~= nil and added[code].from.key_code ~= nil, code)
			end
			helpers.assert_eq(added.caps_lock, nil, "the catalogue's definition is not added again")
			table.sort(infos)
			local unknown = "karabiner: Key '%s' set apart on 'built_in' is unknown to this build: it stays the keyboard's."
			helpers.assert_eq(infos, { unknown:format("KeyM"), unknown:format("KeyN"), unknown:format("usage_0007_00e1"),
				unknown:format("usage_0009_0001") })
			helpers.assert_eq(reports, {})
			helpers.assert_eq(asked[1], { at = "keyboards.built_in.keys.CapsLock", path = "f", key_id = "caps_lock" })
		end)
	end)

	helpers.it("reports a delay it cannot deploy and follows the global one", function()
		apart(function(Apart, reports)
			local result = Apart.read(document({ CapsLock = { time_activation_seconds = 0.25 } }), nil, DEFS, "f")
			helpers.assert_eq({ result.built_in.keys.caps_lock.timeout_ms, #reports }, { 250, 0 })
			result = Apart.read(document({ CapsLock = { time_activation_seconds = 999999 } }), nil, DEFS, "f")
			helpers.assert_eq(result.built_in.keys.caps_lock.timeout_ms, nil)
			helpers.assert_eq({ #reports, reports[1][1], reports[1][2], reports[1][4] },
				{ 1, "f", "keyboards.built_in.keys.CapsLock.time_activation_seconds", Logger })
			helpers.assert_true(reports[1][3]:find("^a key's delay is refused %(.+, .+%.%..+ s%); the key follows the global delay$") ~= nil,
				reports[1][3])
		end)
	end)
end

local function chord_cases()
	helpers.it("ends a chord with a key that is no modifier", function()
		apart(function(Apart, reports, infos)
			local result = Apart.read(document({}, { ctrl_CapsLock = "copy", alt_KeyA = "cut", ctrl_ShiftLeft = "undo",
				shift_KeyN = "paste" }), nil, DEFS, "f")
			local chords = result.built_in.chords
			helpers.assert_eq(chords[1], { name = "alt_KeyA", mods = { alt = true }, tap = "cut",
				from = { key_code = "a", modifiers = { optional = { "caps_lock" } } } })
			helpers.assert_eq({ chords[2].name, chords[2].key_id, #chords }, { "ctrl_CapsLock", "caps_lock", 2 })
			helpers.assert_eq(reports, { { "f", "keyboards.built_in.chords.ctrl_ShiftLeft",
				"a chord ends with a key that is no modifier", Logger } })
			helpers.assert_eq(infos,
				{ "karabiner: Chord 'shift_KeyN' set apart on 'built_in' is unknown to this build: it stays the keyboard's." })
			result = Apart.read(document({ CapsLock = {} }), nil, DEFS, "f")
			helpers.assert_eq(result.built_in.chords, {})
		end)
	end)

	helpers.it("reads nothing when nothing is set apart, and refuses an array for a table", function()
		apart(function(Apart, reports)
			helpers.assert_eq(Apart.read({}, nil, DEFS, "f"), nil)
			helpers.assert_eq(Apart.read(document({ KeyN = {} }), nil, DEFS, "f"), nil)
			local section = {}
			helpers.assert_eq(Apart.read({ keyboards = section }, { arrays = { [section] = true } }, DEFS, "f"), nil)
			helpers.assert_eq(reports[1][2], "keyboards")
		end)
	end)

	helpers.it("lists every binding, the general table itself when no keyboard is set apart", function()
		local Apart = require("tap_hold.engine.keyboards_apart")
		local general = { caps_lock = { tap = "copy" } }
		helpers.assert_true(Apart.all_bindings({ tap_hold_config = general }) == general)
		local all = Apart.all_bindings({ tap_hold_config = general, keyboards_apart = { one = {
			keys = { tab = { tap = "cut" } }, chords = { { name = "ctrl_KeyA", tap = "undo" } } } } })
		helpers.assert_eq(all, { caps_lock = { tap = "copy" }, ["tap_hold__one__tab"] = { tap = "cut" },
			["tap_hold__one__ctrl_KeyA"] = { tap = "undo", hold = "none" } })
		helpers.assert_eq(general, { caps_lock = { tap = "copy" } })
	end)
end

local function chord_binding_cases()
	helpers.it("names a chord's binding by its place in the file, an empty one as none", function()
		apart(function(Apart, _, _, asked)
			local result = Apart.read(document({}, { alt_KeyA = "gone", ctrl_CapsLock = "copy" }), nil, DEFS, "f")
			helpers.assert_eq(asked[1], { at = "keyboards.built_in.chords.alt_KeyA", path = "f", key_id = "KeyA" })
			helpers.assert_eq({ result.built_in.chords[1].tap, result.built_in.chords[1].key_id }, { "none" })
		end)
	end)

	helpers.it("keeps each modifier key what it is: any modifier with it, and no typing", function()
		apart(function(Apart)
			local names = { "ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight", "MetaLeft", "MetaRight" }
			local set = {}
			for _, name in ipairs(names) do
				KEYS[name] = KEYS[name] or { karabiner = { key_code = name } }
				set[name] = {}
			end
			local result = Apart.read(document(set), nil, DEFS, "f")
			for _, key_def in ipairs(result.built_in.definitions) do
				helpers.assert_eq({ key_def.typing, key_def.from.modifiers.optional }, { false, { "any" } }, key_def.id)
			end
			helpers.assert_eq(#result.built_in.definitions, #names)
		end)
	end)
end

helpers.describe("keyboards set apart: chord bindings (mac-small-modules)", chord_binding_cases)
helpers.describe("tap-hold notices (mac-small-modules)", notice_cases)
helpers.describe("deployed tap (mac-small-modules)", deployed_cases)
helpers.describe("keyboards set apart: keys (mac-small-modules)", key_cases)
helpers.describe("keyboards set apart: chords (mac-small-modules)", chord_cases)

local CATALOGUE = { magic_key_result = "J", results = { { char = " ", result = "-" } } }

local function shift_cases()
	helpers.it("refuses a result catalogue that is not whole, by name", function()
		local Shift = require("tap_hold.engine.one_shot_shift")
		local function refused(data, message)
			local ok, err = pcall(Shift.new, data)
			helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, message .. ": " .. tostring(err))
		end
		local whole = "invalid one-shot result catalogue"
		refused(nil, whole)
		refused("x", whole)
		refused({ magic_key_result = "J" }, whole)
		refused({ results = {} }, whole)
		refused({ results = {}, magic_key_result = 3 }, whole)
		for _, entry in ipairs({ { char = "", result = "a" }, { char = 3, result = "a" }, { char = "a", result = "" },
			{ char = "a", result = 3 }, { char = " ", result = "x" } }) do
			refused({ magic_key_result = "J", results = { CATALOGUE.results[1], entry } }, "invalid or duplicate one-shot result")
		end
	end)

	helpers.it("takes a timeout from none to any finite number of seconds, and nothing else", function()
		local owner = require("tap_hold.engine.one_shot_shift").new(CATALOGUE)
		for _, bad in ipairs({ { "1", 1 }, { 1, "1" }, { 1, -1 }, { 1, math.huge } }) do
			local ok, err = pcall(owner.arm, owner, bad[1], bad[2])
			helpers.assert_true(not ok and tostring(err):find("requires a valid configured timeout", 1, true) ~= nil,
				tostring(err))
		end
		owner:arm(1, 0)
		helpers.assert_true(owner:active())
	end)

	helpers.it("spends itself up to its last instant, and stops being active once canceled", function()
		local owner = require("tap_hold.engine.one_shot_shift").new(CATALOGUE)
		local function take(now) return owner:take(1, nil, "a", now, "*", function() return true end) end
		owner:arm(10, 2)
		helpers.assert_eq(take(12), "shift")
		owner:arm(10, 2)
		helpers.assert_eq(take(12.001), nil)
		owner:arm(10, 2)
		owner:disarm()
		helpers.assert_eq({ owner:active(), take(10) }, { false })
		owner:arm(10, 2)
		owner:commit(5, "shift")
		owner:reset()
		helpers.assert_eq({ owner:active(), owner:claims(5) }, { false, false })
	end)

	helpers.it("claims a key only under a kind it knows", function()
		local owner = require("tap_hold.engine.one_shot_shift").new(CATALOGUE)
		local ok, err = pcall(owner.commit, owner, 4, "other")
		helpers.assert_true(not ok and tostring(err):find("invalid one-shot ownership kind", 1, true) ~= nil, tostring(err))
		helpers.assert_eq(owner:claims(4), false)
	end)
end

helpers.describe("one-shot Shift owner (mac-small-modules)", shift_cases)
