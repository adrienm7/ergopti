--- tests/unit/keyboard/tap_hold/test_loader_reports.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Loader Says About A File (Linux)
--- DESCRIPTION:
--- Every entry the loader cannot use is named: in which file, at which place and
--- why, and what applies instead. A shipped defaults file it cannot use stops it
--- with the reason.
--- ==============================================================================

local helpers = require("tests.helpers")

local Config = helpers.load_module("tap_hold.engine.loader")
local Outdated = require("settings.engine.migration.outdated")
local Logger = require("core.logger.engine.shim")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

--- Runs `body` with what is reported and logged kept, "file|path|detail".
local function listening(body)
	local told = {}
	local kept = { Outdated.report_in_file, Logger.error, Logger.warn }
	Outdated.report_in_file = function(file, path, detail)
		local parts = {}
		for index, part in ipairs(path) do parts[index] = tostring(part) end
		told[#told + 1] = file .. "|" .. table.concat(parts, ".") .. "|" .. detail
	end
	Logger.error = function(tag, fmt, ...) told[#told + 1] = tag .. "|error|" .. string.format(fmt, ...) end
	Logger.warn = function(tag, fmt, ...) told[#told + 1] = tag .. "|warn|" .. string.format(fmt, ...) end
	local ok, err = pcall(body, told)
	Outdated.report_in_file, Logger.error, Logger.warn = kept[1], kept[2], kept[3]
	if not ok then error(err, 0) end
end

local function load(user, config, user_path, config_path)
	return Config.load_document(DEFAULTS, user, nil, user_path, nil, config, config_path)
end

local function file(text)
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write(text)
	handle:close()
	return path
end

local function entry_cases()
	helpers.it("disables a key whose field is no string, or whose switch is no boolean", function()
		listening(function(told)
			for _, field in ipairs({ "tap_action", "hold_modifier", "hold_layer" }) do
				local loaded = load({ tap_hold = { keys = { tab = { [field] = 3 } } } }, nil, "u.toml")
				helpers.assert_eq(loaded.keys.tab.enabled, false, field)
				helpers.assert_eq(told[#told], "u.toml|tap_hold.keys.tab." .. field .. "|it must be a string; the key is disabled")
			end
			local loaded = load({ tap_hold = { keys = { tab = { enabled = "no" } } } }, nil, "u.toml")
			helpers.assert_eq({ loaded.keys.tab.enabled, told[#told] },
				{ false, "u.toml|tap_hold.keys.tab.enabled|it must be true or false; the key is disabled" })
			local count = #told
			helpers.assert_eq(load({ tap_hold = { keys = { tab = { enabled = true } } } }).keys.tab.enabled, true)
			helpers.assert_eq(#told, count)
		end)
	end)

	helpers.it("names a refused delay with its bounds and the delay used instead", function()
		listening(function(told)
			local loaded = load({ tap_hold = { time_activation_seconds = 0.5,
				keys = { tab = { tap_action = "copy", time_activation_seconds = 99 } } } }, nil, "u.toml")
			helpers.assert_eq(loaded.keys.tab.time_activation_seconds, 0.5)
			helpers.assert_eq(#told, 1)
			helpers.assert_true(told[1]:find("^u%.toml|tap_hold%.keys%.tab%.time_activation_seconds|99 is refused %(.+, .+%.%..+ s%); "
				.. "the global delay 0%.500 s is used$") ~= nil, told[1])
			local refused = load({ tap_hold = { time_activation_seconds = 99 } }, nil, "u.toml")
			helpers.assert_eq({ refused.global_seconds, refused.global_user_set }, { Config.GLOBAL_DEFAULT_SECONDS, false })
			helpers.assert_true(told[#told]:find(string.format("; the global delay stays %.3f s", Config.GLOBAL_DEFAULT_SECONDS),
				1, true) ~= nil and told[#told]:find("u.toml|tap_hold.time_activation_seconds|99 is refused (", 1, true) == 1,
				told[#told])
		end)
		local plain = load({})
		helpers.assert_eq({ plain.global_user_set, plain.global_seconds },
			{ false, require("core.timing.engine.timings").ms("tap_hold", "default_activation_ms") / 1000 })
		helpers.assert_eq(load({ tap_hold = { time_activation_seconds = 0.5 } }).global_user_set, true)
	end)

	helpers.it("names an entry no key, or no field, of this driver", function()
		listening(function(told)
			local loaded = load({ tap_hold = { inherit_defaults = 1, enabled = true,
				keys = { nothing = { tap_action = "copy" }, tab = { colour = "red", hold_action = "x" }, enter = 3 } } }, nil, "u.toml")
			table.sort(told)
			helpers.assert_eq(told, {
				"u.toml|tap_hold.enabled|kept in config.toml [tap_holds] since config schema v22",
				"u.toml|tap_hold.inherit_defaults|it must be true or false; the stored value is ignored",
				"u.toml|tap_hold.keys.enter|it must be a table, not a scalar or array; repair the stored entry by hand",
				"u.toml|tap_hold.keys.nothing|the Linux engine has no such tap-hold key",
				"u.toml|tap_hold.keys.tab.colour|no tap-hold key has this field",
				"u.toml|tap_hold.keys.tab.hold_action|a macOS hold action; the key keeps its tap and holds nothing here",
			})
			helpers.assert_eq(loaded.keys, {})
			helpers.assert_eq(#told, 6)
		end)
	end)

	helpers.it("lets a chosen hold or layer drop the other of the recommendation", function()
		local loaded = load({ tap_hold = { inherit_defaults = true,
			keys = { left_shift = { hold_layer = "nav" } } } })
		helpers.assert_eq({ loaded.keys.left_shift.hold_modifier, loaded.keys.left_shift.hold_layer }, { nil, "nav" })
	end)

end

local function section_cases()
	helpers.it("names a section of the wrong kind, in the file it is in", function()
		listening(function(told)
			load({ tap_hold = 3 })
			helpers.assert_eq(told, { "tap_hold.toml|tap_hold|it must be a table, not a scalar or array; repair the stored entry by hand" })
			load({}, { tap_holds = 3 })
			helpers.assert_eq(told[2], "config.toml|tap_holds|it must be a table; the tap-hold switch and timings take their defaults")
			load({}, { tap_holds = { enabled = "yes", lone_modifier_tap_max_ms = -1, sticky_timeout_ms = -1 } }, nil, "c.toml")
			helpers.assert_eq(told[3], "c.toml|tap_holds.enabled|it must be true or false; the stored value is ignored")
			helpers.assert_eq(told[4], "c.toml|tap_holds.lone_modifier_tap_max_ms|-1 is not 0 or a whole number of milliseconds "
				.. "up to the declared maximum; the window stays " .. Config.LONE_TAP_DEFAULT_MS .. " ms")
			helpers.assert_eq(told[5], "c.toml|tap_holds.sticky_timeout_ms|-1 is not 0 (no time limit) or a positive whole number "
				.. "of milliseconds; the one-shot timeout stays " .. Config.ONE_SHOT_TIMEOUT_DEFAULT_MS .. " ms")
		end)
	end)

	helpers.it("takes the switch and the timings of config.toml when they are usable", function()
		local loaded = load({}, { tap_holds = { enabled = true, lone_modifier_tap_max_ms = 120, sticky_timeout_ms = 0 } })
		helpers.assert_eq({ loaded.enabled, loaded.lone_tap_max_ms, loaded.one_shot_timeout_ms }, { true, 120, 0 })
		helpers.assert_eq(load({}, { tap_holds = { enabled = false } }).enabled, false)
	end)

	helpers.it("says a file from a newer build, or with an unreadable version, is only read", function()
		listening(function(told)
			load({ _meta = { schema_version = 9999 } }, nil, "u.toml")
			helpers.assert_eq(told[1],
				"tap_hold.engine.loader|warn|'u.toml' was saved by a newer build (schema v9999); it is read as it is and never written.")
			load({ _meta = { schema_version = "x" } }, nil, "u.toml")
			helpers.assert_true(told[2]:find("^u%.toml|_meta%.schema_version|.+; the file is read as it is and never written$") ~= nil,
				told[2])
		end)
	end)
end

local function file_cases()
	helpers.it("refuses a shape receipt of another document", function()
		for _, shapes in ipairs({ 3, {}, { arrays = {}, document = {} } }) do
			local ok, err = pcall(Config.load_document, DEFAULTS, {}, nil, nil, shapes)
			helpers.assert_true(not ok and tostring(err):find("tap-hold shape receipt belongs to another document", 1, true) ~= nil,
				tostring(err))
		end
	end)

	helpers.it("stops on shipped defaults it cannot use, naming them and why", function()
		local function refused(path, message)
			local ok, err = pcall(Config.load_document, path, {})
			helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, tostring(err))
		end
		refused("/nonexistent/defaults.toml", "tap-hold defaults unreadable (absent): /nonexistent/defaults.toml")
		local empty = file('[tap_hold.catalog]\nkeys = []\n')
		local ok, err = pcall(Config.load_document, empty, {})
		helpers.assert_true(not ok, tostring(err))
		os.remove(empty)
		helpers.assert_eq(Config.preset_keys(DEFAULTS).left_shift.hold_modifier, "shift")
	end)

	helpers.it("says which file it cannot read or understand", function()
		listening(function(told)
			local bad = file("= = =\n")
			local loaded = Config.load(DEFAULTS, bad)
			helpers.assert_eq(loaded.user_error, "malformed")
			helpers.assert_eq(told[1], "tap_hold.engine.loader|error|User tap_hold.toml '" .. bad
				.. "' is malformed — tap-holds remain neutral.")
			local document, err = Config.read_config(bad)
			helpers.assert_eq({ document, err }, { nil, "malformed" })
			helpers.assert_eq(told[2], "tap_hold.engine.loader|error|'" .. bad
				.. "' is malformed — the tap-hold switch and timings take their defaults.")
			helpers.assert_eq({ Config.read_config("/nonexistent/config.toml") }, {})
			helpers.assert_eq({ Config.read_config(nil) }, {})
			helpers.assert_eq(#told, 2)
			local report, why = Config.key_report(DEFAULTS, bad)
			helpers.assert_eq({ report, why }, { nil, "'" .. bad .. "' is malformed" })
			local good = file("")
			report, why = Config.key_report(DEFAULTS, good, bad)
			helpers.assert_eq({ report, why }, { nil, "'" .. bad .. "' is malformed" })
			os.remove(bad)
			os.remove(good)
		end)
	end)

	helpers.it("needs a folder for the file, to find the config beside it", function()
		helpers.assert_eq(Config.config_path_for("/a/b/tap_hold.toml"), "/a/b/config.toml")
	end)
end

--- What `load_document` raises on a defaults file holding `text`, or nil.
local function raised(text)
	local path = file(text)
	local ok, err = pcall(Config.load_document, path, {})
	os.remove(path)
	return not ok and tostring(err) or nil, path
end

--- The shipped defaults with one section cut out.
local function shipped_without(section)
	local handle = assert(io.open(DEFAULTS))
	local text = handle:read("*a")
	handle:close()
	local from = assert(text:find("\n[" .. section .. "]", 1, true))
	local to = text:find("\n[", from + 2, true) or #text + 1
	return text:sub(1, from) .. text:sub(to)
end

local function shipped_cases()
	helpers.it("says exactly which shipped list or file it lacks, with no source position", function()
		local err, path = raised(shipped_without("tap_hold.rollover"))
		helpers.assert_eq(err, path .. ": [tap_hold.rollover] declares no keys")
		local ok, unreadable = pcall(Config.load_document, "/nonexistent/defaults.toml", {})
		helpers.assert_eq({ ok, unreadable },
			{ false, "tap-hold defaults unreadable (absent): /nonexistent/defaults.toml" })
		local Paths = require("core.fs.engine.paths")
		local kept = Paths.shared
		Paths.shared = function(relative)
			if relative == "tap_hold/data/home_row.toml" then return "/nonexistent/home_row.toml" end
			return kept(relative)
		end
		ok, unreadable = pcall(Config.load_document, DEFAULTS, {})
		Paths.shared = kept
		helpers.assert_eq({ ok, unreadable }, { false, "shared tap-hold file unreadable: tap_hold/data/home_row.toml" })
	end)

	helpers.it("skips a shipped key that is no table", function()
		local path = file("[tap_hold.keys]\ncaps_lock = 3\n[tap_hold.keys.tab]\ntap_action = \"copy\"\n")
		local keys = Config.preset_keys(path)
		os.remove(path)
		helpers.assert_eq(keys, { tab = { tap_action = "copy" } })
		local handle = assert(io.open(DEFAULTS))
		local text = handle:read("*a")
		handle:close()
		path = file(text .. "\n[tap_hold.keys]\nspace = 3\n")
		local ok, loaded = pcall(Config.load_document, path, { tap_hold = { inherit_defaults = true } })
		os.remove(path)
		if ok then helpers.assert_nil(loaded.keys.space) end
	end)

	helpers.it("needs a folder in the path it looks for config.toml beside", function()
		local ok, err = pcall(Config.config_path_for, "tap_hold.toml")
		helpers.assert_true(not ok and tostring(err):find("tap_hold.toml needs a configuration folder", 1, true) ~= nil,
			tostring(err))
	end)

	helpers.it("loads without a user file", function()
		local loaded = Config.load(DEFAULTS, nil)
		helpers.assert_eq({ loaded.keys, loaded.user_error }, { {} })
	end)

	helpers.it("takes the switch's declared default only when config.toml does not set it", function()
		local Manifest = require("menu.engine.manifest_reader")
		local kept = Manifest.default_for
		Manifest.default_for = function(key)
			if key == require("settings._generated.keys").KEY.TAP_HOLDS_ENABLED then return true end
			return kept(key)
		end
		local unset, off = load({}).enabled, load({}, { tap_holds = { enabled = false } }).enabled
		Manifest.default_for = kept
		helpers.assert_eq({ unset, off }, { true, false })
	end)
end

--- Runs `body` on a loader that has not read anything yet.
local function on_first_load(body)
	local kept = package.loaded["tap_hold.engine.loader"]
	local fresh = helpers.load_module("tap_hold.engine.loader")
	local ok, err = pcall(body, fresh)
	package.loaded["tap_hold.engine.loader"] = kept
	if not ok then error(err, 0) end
end

local function user_key_cases()
	helpers.it("admits the tap-dance fields of a first load", function()
		on_first_load(function(fresh)
			local loaded = fresh.load_document(DEFAULTS, { tap_hold = { keys = { tab = { tap_action_2 = "cut" } } } })
			helpers.assert_eq(loaded.keys.tab.tap_action_2, "cut")
		end)
	end)

	helpers.it("words what a dance notice says through the translations", function()
		local Dance = require("tap_hold.engine.dance_config")
		local kept, worded = Dance.notify_limit, {}
		Dance.notify_limit = function(_, _, _, translate) worded[#worded + 1] = translate("common.cancel") end
		listening(function()
			load({ tap_hold = { keys = { tab = { tap_action_9 = "cut" } } } })
		end)
		Dance.notify_limit = kept
		helpers.assert_eq(worded, { require("core.i18n.engine.i18n").get("common.cancel") })
	end)

	helpers.it("tells an unknown hold once, however often the file is read", function()
		on_first_load(function(fresh)
			local told = 0
			fresh.notify_unknown_hold = function() told = told + 1 end
			listening(function()
				for _ = 1, 2 do fresh.load_document(DEFAULTS, { tap_hold = { keys = { tab = { hold_modifier = "Maj" } } } }) end
			end)
			helpers.assert_eq(told, 1)
		end)
	end)

	helpers.it("keeps the PC key's own entry over a Mac thumb key at its place", function()
		local keys = load({ tap_hold = { keys = { right_command = { tap_action = "copy" },
			alt_gr = { tap_action = "paste" } } } }).keys
		helpers.assert_eq(keys.alt_gr.tap_action, "paste")
		helpers.assert_eq(load({ tap_hold = { keys = { right_command = { tap_action = "copy" } } } }).keys.alt_gr.tap_action,
			"copy")
	end)

	helpers.it("keeps the recommended layer of a key whose tap alone is chosen", function()
		local loaded = load({ tap_hold = { inherit_defaults = true, keys = { left_alt = { tap_action = "copy" } } } })
		helpers.assert_eq({ loaded.keys.left_alt.tap_action, loaded.keys.left_alt.hold_layer }, { "copy", "nav" })
	end)

	helpers.it("remembers the left key a hold names, whatever layer the entry also names", function()
		local loaded = load({ tap_hold = { keys = { tab = { hold_modifier = "lctrl", hold_layer = "nav" } } } })
		helpers.assert_eq(loaded.keys.tab.hold_left_modifiers, "ctrl")
	end)
end

--- Whether the report calls the left Alt key of a user file the recommendation.
local function judged(text)
	local path = file("[tap_hold.keys.left_alt]\n" .. text)
	local report = assert(Config.key_report(DEFAULTS, path))
	os.remove(path)
	return assert(report.keys.left_alt) == "recommended"
end

local function report_cases()
	helpers.it("calls a key recommended only when it does what the recommendation does", function()
		local same = 'tap_action = "backspace"\nhold_layer = "nav"\n'
		helpers.assert_eq(judged(same), true)
		helpers.assert_eq(judged(same .. "enabled = true\n"), true)
		helpers.assert_eq(judged(same .. "enabled = false\n"), false)
		helpers.assert_eq(judged(same .. "time_activation_seconds = 0.5\n"), false)
		helpers.assert_eq(judged('tap_action = "copy"\nhold_layer = "nav"\n'), false)
		helpers.assert_eq(judged('tap_action = "backspace"\n'), false)
		helpers.assert_eq(judged('tap_action = "backspace"\nhold_modifier = "ctrl"\n'), false)
		local path = file('[tap_hold.keys.enter]\ntap_action = "copy"\n')
		local report = assert(Config.key_report(DEFAULTS, path))
		os.remove(path)
		helpers.assert_true(report.keys.enter ~= nil and report.keys.enter ~= "recommended")
	end)

	helpers.it("reads the user's file with its shapes, so an array is told as one", function()
		listening(function(told)
			local path = file('[tap_hold.keys]\ntab = ["copy"]\n')
			local report = assert(Config.key_report(DEFAULTS, path))
			os.remove(path)
			helpers.assert_eq(report.keys, {})
			helpers.assert_eq(told[1],
				path .. "|tap_hold.keys.tab|it must be a table, not a scalar or array; repair the stored entry by hand")
		end)
	end)
end

helpers.describe("tap-hold loader reports: entries (loader-reports)", entry_cases)
helpers.describe("tap-hold loader reports: sections (loader-reports)", section_cases)
helpers.describe("tap-hold loader reports: files (loader-reports)", file_cases)
helpers.describe("tap-hold loader reports: shipped files (loader-reports)", shipped_cases)
helpers.describe("tap-hold loader reports: user keys (loader-reports)", user_key_cases)
helpers.describe("tap-hold loader reports: key report (loader-reports)", report_cases)
