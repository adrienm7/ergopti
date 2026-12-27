--- tests/unit/keyboard/tap_hold/loader/test_loader_user_entries.lua

--- ==============================================================================
--- MODULE: The Entries Of A User's Tap-Hold File (Linux)
--- DESCRIPTION:
--- What each entry of the file becomes, read from the file as the daemon reads
--- it: what is said of it, once per entry, and what the wizard's report calls a
--- key that differs from the recommendation in one setting.
--- ==============================================================================

local helpers = require("tests.helpers")

local Logger = require("core.logger.engine.shim")
local Outdated = require("settings.engine.migration.outdated")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
local INHERIT = "[tap_hold]\ninherit_defaults = true\n"

--- A loader that has read nothing, on a file holding `text`; `body` takes the
--- loader, the path and everything said: a "warning" of the file, an "error"
--- of the log or a "notice" to the user.
local function on_file(text, body)
	local path = os.tmpname()
	Fixture.write(path, text)
	local kept_loader = package.loaded["tap_hold.engine.loader"]
	local Loader, said = helpers.load_module("tap_hold.engine.loader"), {}
	local report, log = Outdated.report_in_file, Logger.error
	Outdated.report_in_file = function(file, place, detail)
		said[#said + 1] = "warning " .. file .. " " .. table.concat(place, ".") .. ": " .. detail
	end
	Logger.error = function(_, fmt, ...) said[#said + 1] = "error " .. string.format(fmt, ...) end
	Loader.notify_unknown_hold = function(key_id, value) said[#said + 1] = "notice " .. key_id .. "=" .. value end
	local ok, err = pcall(body, Loader, path, said)
	Outdated.report_in_file, Logger.error = report, log
	package.loaded["tap_hold.engine.loader"] = kept_loader
	os.remove(path)
	if not ok then error(err, 0) end
end

local NOT_A_TABLE = ": it must be a table, not a scalar or array; repair the stored entry by hand"

local function said_cases()
	helpers.it("says nothing of a file it reads whole, nor of one that is absent", function()
		on_file('[tap_hold.keys.tab]\ntap_action = "copy"\n', function(Loader, path, said)
			local loaded = Loader.load(DEFAULTS, path)
			helpers.assert_eq({ loaded.keys.tab.tap_action, loaded.user_error }, { "copy", nil })
			helpers.assert_nil(Loader.load(DEFAULTS, path .. ".absent").user_error)
			helpers.assert_eq(Loader.key_report(DEFAULTS, path .. ".absent"), { enabled = false, keys = {} })
			helpers.assert_eq(said, {})
		end)
	end)

	helpers.it("names an empty list where a table goes, by its place in the file", function()
		on_file("[tap_hold.keys]\ntab = []\n", function(Loader, path, said)
			helpers.assert_eq(Loader.load(DEFAULTS, path).keys, {})
			helpers.assert_eq(Loader.key_report(DEFAULTS, path).keys, {})
			local line = "warning " .. path .. " tap_hold.keys.tab" .. NOT_A_TABLE
			helpers.assert_eq(said, { line, line })
		end)
		on_file("[tap_hold]\nkeys = []\n", function(Loader, path, said)
			Loader.load(DEFAULTS, path)
			helpers.assert_eq(said, { "warning " .. path .. " tap_hold.keys" .. NOT_A_TABLE })
		end)
	end)

	helpers.it("names an unknown hold of the user's file, and tells it once per key and value", function()
		on_file('[tap_hold.keys.tab]\ntap_action = "copy"\nhold_modifier = "Maj"\n', function(Loader, path, said)
			local tab = Loader.load(DEFAULTS, path).keys.tab
			helpers.assert_eq({ tab.tap_action, tab.hold_modifier }, { "copy", nil })
			helpers.assert_true(said[1]:find("warning " .. path .. " tap_hold.keys.tab.hold_modifier: 'Maj': ", 1, true) == 1
				and said[1]:sub(-#"; the key keeps its tap and holds nothing") == "; the key keeps its tap and holds nothing", said[1])
			helpers.assert_eq({ #said, said[2] }, { 2, "notice tab=Maj" })
		end)
		-- Two keys of a keyboard set apart, whose name and value read the same end to end.
		on_file('[keyboards.046d_c31c.keys.F1]\nhold_modifier = "3x"\n[keyboards.046d_c31c.keys.F13]\nhold_modifier = "x"\n',
			function(Loader, path, said)
				for _ = 1, 2 do Loader.load(DEFAULTS, path) end
				local told = {}
				for _, line in ipairs(said) do if line:find("notice", 1, true) then told[#told + 1] = line end end
				table.sort(told)
				helpers.assert_eq(told, { "notice F13=x", "notice F1=3x" })
			end)
	end)

	helpers.it("logs a bad hold of the shipped keys as the shipped file's fault, and tells the user nothing", function()
		on_file(Fixture.read(DEFAULTS):gsub('(%[tap_hold%.keys%.caps_lock%][^%[]-hold_modifier%s*=%s*)"ctrl"', '%1"hyper"', 1),
			function(Loader, shipped, said)
				local user = shipped .. ".user"
				Fixture.write(user, INHERIT .. '[tap_hold.keys.caps_lock]\ntap_action = "copy"\n')
				local caps = Loader.load(shipped, user).keys.caps_lock
				os.remove(user)
				helpers.assert_eq({ caps.tap_action, caps.hold_modifier }, { "copy", nil })
				helpers.assert_eq(#said, 1)
				helpers.assert_true(said[1]:find("error Shipped tap-hold defaults '" .. shipped
					.. "': [tap_hold.keys.caps_lock] hold_modifier — 'hyper': ", 1, true) == 1, said[1])
			end)
	end)
end

local function kept_cases()
	helpers.it("keeps the rest of the recommendation, and one hold of the two", function()
		on_file(INHERIT .. '[tap_hold.keys.caps_lock]\ntap_action = "copy"\n[tap_hold.keys.left_alt]\nhold_modifier = "Shift + Ctrl"\n'
			.. '[tap_hold.keys.left_ctrl]\nhold_layer = "nav"\n', function(Loader, path)
			local keys = Loader.load(DEFAULTS, path).keys
			helpers.assert_eq({ keys.caps_lock.tap_action, keys.caps_lock.hold_modifier }, { "copy", "ctrl" })
			helpers.assert_eq({ keys.left_alt.hold_modifier, keys.left_alt.hold_layer }, { "ctrl+shift", nil })
			helpers.assert_eq({ keys.left_ctrl.hold_modifier, keys.left_ctrl.hold_layer }, { nil, "nav" })
		end)
	end)

	helpers.it("keeps every PC key's own entry over the Mac thumb key at its place", function()
		on_file("", function(Loader)
			local mac = { left_alt = "left_command", alt_gr = "right_command", right_ctrl = "right_option" }
			for _, order in ipairs({ { "left_alt", "alt_gr", "right_ctrl" }, { "right_ctrl", "alt_gr", "left_alt" } }) do
				for _, mac_first in ipairs({ true, false }) do
					local entries = {}
					for _, pc in ipairs(order) do
						if mac_first then entries[mac[pc]] = { tap_action = "copy" } end
						entries[pc] = { tap_action = "cut" }
						entries[mac[pc]] = { tap_action = "copy" }
					end
					local keys = Loader.load_document(DEFAULTS, { tap_hold = { keys = entries } }).keys
					for _, pc in ipairs(order) do helpers.assert_eq(keys[pc].tap_action, "cut", pc) end
				end
			end
		end)
	end)

	helpers.it("reads the dances of a file that sets only one keyboard apart", function()
		on_file('[keyboards.046d_c31c.keys.CapsLock]\ntap_action = "copy"\ntap_action_2 = "cut"\n', function(Loader, path, said)
			local apart = Loader.load(DEFAULTS, path).keyboards["046d_c31c"].keys.caps_lock
			helpers.assert_eq({ apart.config.tap_action, apart.config.tap_action_2 }, { "copy", "cut" })
			helpers.assert_eq(said, {})
		end)
	end)
end

--- What the wizard's report calls `key` of a file holding `text`.
local function called(key, text)
	local answer
	on_file("[tap_hold.keys." .. key .. "]\n" .. text, function(Loader, path)
		answer = assert(Loader.key_report(DEFAULTS, path)).keys[key]
	end)
	return answer
end

local function report_cases()
	helpers.it("tells a key with one setting of its own from the recommendation, whichever it is", function()
		local caps = 'tap_action = "enter"\n'
		helpers.assert_eq(called("caps_lock", caps .. 'hold_modifier = "ctrl"\n'), "recommended")
		helpers.assert_eq(called("caps_lock", caps .. 'hold_modifier = "shift"\n'), "customised")
		local ctrl = 'tap_action = "paste"\nhold_modifier = "ctrl"\nhold_after_taps_1 = "ctrl"\n'
		helpers.assert_eq(called("left_ctrl", ctrl .. 'tap_action_2 = "paste_plain"\n'), "recommended")
		helpers.assert_eq(called("left_ctrl", ctrl .. 'tap_action_2 = "cut"\n'), "customised")
		helpers.assert_eq(called("left_ctrl", ctrl), "customised")
	end)
end

helpers.describe("tap-hold loader entries: what is said (loader-entries)", said_cases)
helpers.describe("tap-hold loader entries: what is kept (loader-entries)", kept_cases)
helpers.describe("tap-hold loader entries: the wizard's report (loader-entries)", report_cases)
