--- tests/unit/keyboard/tap_hold/manager/test_manager_capture_refusals.lua

--- ==============================================================================
--- MODULE: What An Editor Or A Native Action May Not Rest On (Linux)
--- DESCRIPTION:
--- The menu's editor and a native tap action are admitted only when the files
--- describe what runs. Each way the two can differ is refused alone, a change
--- that lands during the readings included.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")

local BINDING = "tap_hold__caps_lock"
local PAD = '[keyboards.046d_c31c]\nname = "Pad"\n[keyboards.046d_c31c.keys.CapsLock]\ntap_action = "copy"\n'

local function edit(s) return function() return s.manager.capture_configuration_edit() end end
local function native(s) return function() return (s.manager.capture_tap_action(BINDING, "enter")) end end

local function editor_cases()
	helpers.it("edits nothing before the start, after a refused one, or with another loader", function()
		Session.run({ idle = true }, function(s)
			Session.assert_unanswered(s, 0, edit(s), "before the start")
			s.install = function() return false end
			helpers.assert_eq(s.start(), false)
			Session.assert_unanswered(s, 0, edit(s), "after a refused start")
		end)
		Session.run(nil, function(s)
			require("tap_hold.engine.loader").load = function() end
			Session.assert_unanswered(s, 0, edit(s), "another loader")
		end)
	end)

	helpers.it("edits a configuration whose files do not exist yet", function()
		for _, name in ipairs({ "path", "config_path" }) do
			Session.run(nil, function(s)
				assert(os.remove(s[name]))
				helpers.assert_eq(s.manager.reload(), true)
				local current = assert(s.manager.capture_configuration_edit(), name)
				helpers.assert_eq(current(), true, name)
				Session.save(s, "")
				helpers.assert_eq(current(), false, name .. " appeared")
			end)
		end
	end)

	helpers.it("edits nothing over a file read without a content", function()
		for _, name in ipairs({ "path", "defaults" }) do
			Session.run(nil, function(s)
				s.on_read = function(path) if path == s[name] then return { nil, "ok" } end end
				Session.assert_unanswered(s, 3, edit(s), name)
			end)
		end
	end)

	helpers.it("edits nothing when what runs is not what the files say", function()
		for _, field in ipairs({ "enabled", "lone_tap_max_ms", "one_shot_timeout_ms", "keys", "roll_keys", "catalog",
			"hold_picker" }) do
			Session.run(nil, function(s)
				local loaded = s.manager.configuration_snapshot().loaded
				if type(loaded[field]) == "table" then loaded[field].invented = {}
				elseif field == "enabled" then loaded[field] = false
				else loaded[field] = loaded[field] + 1 end
				Session.assert_unanswered(s, 3, edit(s), field)
			end)
		end
	end)

	helpers.it("takes no failure of the loader for a configuration", function()
		Session.run(nil, function(s)
			local loaded = s.manager.configuration_snapshot().loaded
			require("tap_hold.engine.loader").read_config = function() error(loaded, 0) end
			Session.assert_unanswered(s, 3, edit(s))
		end)
	end)

	helpers.it("edits nothing when a pause lands during its readings", function()
		Session.run(nil, function(s)
			local Loader, builds = require("tap_hold.engine.loader"), 0
			local read = Loader.read_config
			Loader.read_config = function(path) builds = builds + 1; return read(path) end
			Session.at_reading(s, 1, function() s.manager.set_paused(true) end)
			Session.assert_unanswered(s, 3, edit(s), "at the first")
			helpers.assert_eq(builds, 0, "the configuration is not even built again")
			s.on_read = nil
			helpers.assert_eq(s.manager.set_paused(false), true)
			Session.at_reading(s, 4, function() s.manager.set_paused(true) end)
			Session.assert_unanswered(s, 6, edit(s), "at the first check")
		end)
	end)

	helpers.it("retires an editor for each file, and reads nothing more after", function()
		Session.run(nil, function(s)
			Session.assert_reads_all(s, assert(s.manager.capture_configuration_edit()))
		end)
	end)
end

local function native_cases()
	helpers.it("runs no native action under a wrong name or without one", function()
		Session.run({ text = Session.PRESET .. "[tap_hold.keys.space]\ntap_action = \"\"\nhold_modifier = \"ctrl\"\n" }, function(s)
			local m = s.manager
			helpers.assert_eq(m.get_tap_action("space"), "", "a held key that taps itself")
			for name, asked in pairs({ ["no action of no key"] = { "tap_hold__nowhere" }, ["an empty action"] = { "tap_hold__space", "" },
				["nothing at all"] = {}, ["a number for a binding"] = { 3, "enter" } }) do
				Session.assert_unanswered(s, 0, function() return (m.capture_tap_action(asked[1], asked[2])) end, name)
			end
		end)
	end)

	helpers.it("runs no native action over a file that could not be read once", function()
		for reading, name in ipairs({ "path", "defaults", "config_path" }) do
			Session.run(nil, function(s)
				local text = require("core.fs.adapters.file_system").read_with_status(s[name])
				local Loader, builds = require("tap_hold.engine.loader"), 0
				local load = Loader.load_document
				Loader.load_document = function(...) builds = builds + 1; return load(...) end
				Session.at_reading(s, reading, function() return { text, "error" } end)
				Session.assert_unanswered(s, 3, native(s), name)
				helpers.assert_eq(builds, 0, name .. ": nothing is built from it")
			end)
		end
	end)

	helpers.it("runs no native action the files no longer describe", function()
		for name, text in pairs({ ["the switch"] = "[tap_hold]\nenabled = false\ninherit_defaults = true\n",
			["another key"] = Session.PRESET .. "[tap_hold.keys.tab]\nenabled = false\n",
			["a keyboard set apart"] = Session.PRESET .. PAD }) do
			Session.run(nil, function(s)
				Session.save(s, text)
				Session.assert_unanswered(s, 3, native(s), name)
				helpers.assert_eq(s.manager.get_tap_action("caps_lock"), "enter", name)
			end)
		end
	end)

	helpers.it("judges a removed config.toml by the defaults, which leave the tap-holds off", function()
		Session.run(nil, function(s)
			assert(os.remove(s.config_path))
			local Loader, judged = require("tap_hold.engine.loader"), {}
			local load = Loader.load_document
			Loader.load_document = function(...)
				local loaded = load(...)
				judged[#judged + 1] = loaded.enabled
				return loaded
			end
			Session.assert_unanswered(s, 3, native(s))
			helpers.assert_eq(judged, { false })
		end)
	end)

	helpers.it("retires a native action for each file, a pause during its first check included", function()
		Session.run(nil, function(s)
			Session.at_reading(s, 4, function() s.manager.set_paused(true) end)
			Session.assert_unanswered(s, 6, native(s))
		end)
		Session.run(nil, function(s)
			Session.assert_reads_all(s, assert(s.manager.capture_tap_action(BINDING, "enter")))
		end)
	end)
end

helpers.describe("tap-hold manager: what an editor may not rest on (capture-refusals)", editor_cases)
helpers.describe("tap-hold manager: what a native action may not rest on (capture-refusals)", native_cases)
