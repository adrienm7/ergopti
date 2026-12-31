--- tests/unit/menu/ui/tray/test_menu_leaf_modules_mut.lua

--- ==============================================================================
--- MODULE: Menu Leaf Modules
--- DESCRIPTION:
--- States what the script switch, the keyboard row, the chord labels and the
--- logo choice call, return and log, with every value written out.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")





-- ================================
-- ================================
-- ======= 1/ Script Switch =======
-- ================================
-- ================================

--- Runs a body over a setting that starts at a value and may refuse to save.
local function with_switch(current, saved, body)
	local logger, take = Recorder.logger()
	local calls = {}
	Recorder.with_modules({ "menu.ui.script_switch" }, {
		["core.logger.engine.logger"] = logger,
		["tests.fake.script_choice"] = {
			get = function() calls[#calls + 1] = "get"; return current end,
			set = function(value) calls[#calls + 1] = { "set", value }; return saved end,
		},
	}, function() body(require("menu.ui.script_switch"), calls, take) end)
end

helpers.describe("script switch: flip", function()
	helpers.it("saves the opposite value and logs it", function()
		for _, case in ipairs({
			{ current = false, wanted = true, word = "enabled" },
			{ current = true, wanted = false, word = "disabled" },
		}) do
			with_switch(case.current, true, function(switch, calls, take)
				helpers.assert_eq(switch.flip("tests.fake.script_choice", "Auto start"), true)
				helpers.assert_eq(calls, { "get", { "set", case.wanted } })
				helpers.assert_eq(take(), { "info menu: Auto start " .. case.word .. "." })
			end)
		end
	end)

	helpers.it("reports a refused save and nothing else", function()
		with_switch(false, false, function(switch, calls, take)
			helpers.assert_eq(switch.flip("tests.fake.script_choice", "Auto start"), false)
			helpers.assert_eq(calls, { "get", { "set", true } })
			helpers.assert_eq(take(), { "error menu: Auto start could not be saved; it is unchanged." })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Keyboard Row =======
-- ===============================
-- ===============================

--- Runs a body over the keyboard row with its manifest, timer and window faked.
local function with_keyboard(refused, body)
	local f = { calls = {} }
	Recorder.with_modules({ "menu.ui.keyboard_map" }, {
		["settings._generated.keys"] = { COMMAND = { KEYBOARD_MAP = "keyboard.map.command" } },
		["menu.engine.manifest_menu"] = { command_row = function(section, id, commands)
			f.section, f.id, f.commands = section, id, commands
			if refused then return nil end
			return { label = "See my keyboard" }
		end },
		["core.timing.engine.timings"] = { sec = function(group, name)
			f.calls[#f.calls + 1] = { "sec", group, name }
			return 0.25
		end },
		["core.timing.engine.deferred_work"] = { after = function(delay, callback, label)
			f.calls[#f.calls + 1] = { "after", delay, label }
			f.deferred = callback
			return "deferred-result"
		end },
		["core.ui.ui.window_toggle"] = { show = function(command)
			f.calls[#f.calls + 1] = { "show", command }
			return "shown"
		end },
	}, function() body(require("menu.ui.keyboard_map"), f) end)
end

helpers.describe("keyboard map row", function()
	helpers.it("declares one row whose command opens the window after the hand-off delay", function()
		with_keyboard(false, function(map, f)
			helpers.assert_eq(map.rows(), { { label = "See my keyboard" } })
			helpers.assert_eq(f.section, "top_level")
			helpers.assert_eq(f.id, "keyboard.map.command")
			helpers.assert_eq(f.calls, {})
			helpers.assert_eq(f.commands["keyboard.map.command"](), "deferred-result")
			helpers.assert_eq(f.calls, {
				{ "sec", "ui", "ui_handoff_ms" },
				{ "after", 0.25, "keyboard_map.open" },
			})
			helpers.assert_eq(f.deferred(), "shown")
			helpers.assert_eq(f.calls[3], { "show", "keyboard.map.command" })
		end)
	end)

	helpers.it("has no row when the manifest refuses it", function()
		with_keyboard(true, function(map)
			local rows = map.rows()
			helpers.assert_eq(type(rows), "table")
			helpers.assert_eq(next(rows), nil)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Chord Labels =======
-- ===============================
-- ===============================

--- Runs a body over the chord labels with a translator that names its key.
local function with_labels(body)
	Recorder.with_modules({ "menu.ui.script_chord_labels" }, {
		["core.i18n.engine.i18n"] = { get = function(key) return "T<" .. key .. ">" end },
	}, function() body(require("menu.ui.script_chord_labels")) end)
end

helpers.describe("script chord labels", function()
	helpers.it("names each of the four slots", function()
		with_labels(function(labels)
			helpers.assert_eq(labels.label("script_altgr_enter", "right_option"), "T<sg_labels.script_ropt_return>")
			helpers.assert_eq(labels.label("script_altgr_backspace", "right_option"),
				"T<sg_labels.script_ropt_backspace>")
			helpers.assert_eq(labels.label("script_altgr_delete", "right_option"), "T<sg_labels.script_ropt_delete>")
			helpers.assert_eq(labels.label("script_altgr_escape", "right_option"), "T<sg_labels.script_ropt_escape>")
		end)
	end)

	helpers.it("raises at the caller for an unknown holder or slot", function()
		with_labels(function(labels)
			for _, case in ipairs({
				{ "script_altgr_enter", "left_option", "script chord labels: unknown holder left_option" },
				{ "script_altgr_tab", "right_option", "script chord labels: unknown slot script_altgr_tab" },
			}) do
				local ok, err = pcall(function()
					local label = labels.label(case[1], case[2])
					return label
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": " .. case[3])
				helpers.assert_contains(err, "test_menu_leaf_modules_mut.lua:")
			end
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Logo Choice ========
-- ===============================
-- ===============================

--- Runs a body over a fresh logo module.
local function with_logo(body)
	Recorder.with_modules({ "menu.ui.menubar_logo" }, {}, function() body(require("menu.ui.menubar_logo")) end)
end

helpers.describe("menu-bar logo choice", function()
	helpers.it("draws one file per variant and pause state", function()
		with_logo(function(logo)
			helpers.assert_eq(logo.MISSING_TITLE, "\226\154\160\239\184\142")
			for _, case in ipairs({
				{ "v1", false, "/logos/data/ergopti_tray.png" },
				{ "v1", true, "/logos/_generated/ergopti_tray_paused.png" },
				{ "v2", false, "/logos/data/ergopti_tray_white.png" },
				{ "v2", true, "/logos/_generated/ergopti_tray_black.png" },
			}) do
				local probed = {}
				local path, missing = logo.choose("/logos/", case[1], case[2], function(candidate)
					probed[#probed + 1] = candidate
					return true
				end)
				helpers.assert_eq(path, case[3])
				helpers.assert_eq(missing, nil)
				helpers.assert_eq(probed, { case[3] })
				path, missing = logo.choose("/logos/", case[1], case[2], function() return false end)
				helpers.assert_eq(path, nil)
				helpers.assert_eq(missing, case[3])
			end
		end)
	end)

	helpers.it("raises at the caller for an unknown variant", function()
		with_logo(function(logo)
			local ok, err = pcall(function()
				local path = logo.choose("/logos/", "v3", false, function() return true end)
				return path
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": unknown menu-bar icon variant 'v3'")
			helpers.assert_contains(err, "test_menu_leaf_modules_mut.lua:")
		end)
	end)

	helpers.it("names the tooltip for each state", function()
		with_logo(function(logo)
			helpers.assert_eq(logo.tooltip_key(false, false), "accessibility.tray_tip")
			helpers.assert_eq(logo.tooltip_key(true, false), "accessibility.tray_tip_paused")
			helpers.assert_eq(logo.tooltip_key(false, true), "accessibility.tray_tip_icon_missing")
			helpers.assert_eq(logo.tooltip_key(true, true), "accessibility.tray_tip_paused_icon_missing")
		end)
	end)

	helpers.it("probes a file by opening it for reading and closing it", function()
		with_logo(function(logo)
			local previous, events = io.open, {}
			io.open = function(path, mode)
				events[#events + 1] = { "open", path, mode }
				if path ~= "/logos/present.png" then return nil end
				return { close = function() events[#events + 1] = "close" end }
			end
			local ok, present, absent = pcall(function()
				return logo.file_exists("/logos/present.png"), logo.file_exists("/logos/absent.png")
			end)
			io.open = previous
			helpers.assert_eq(ok, true)
			helpers.assert_eq(present, true)
			helpers.assert_eq(absent, false)
			helpers.assert_eq(events, { { "open", "/logos/present.png", "r" }, "close",
				{ "open", "/logos/absent.png", "r" } })
		end)
	end)
end)

helpers.describe("menu-bar logo choice", function()
	helpers.it("decodes through hs.image and says why it could not", function()
		with_logo(function(logo)
			local image, asked = {}, {}
			for _, case in ipairs({
				{ answer = function() return image end, image = image },
				{ answer = function() return nil end, reason = "hs.image returned nothing" },
				{ answer = function() error("broken png", 0) end, reason = "broken png" },
			}) do
				Recorder.with_hs({ image = { imageFromPath = function(path)
					asked[#asked + 1] = path
					return case.answer()
				end } }, function()
					local decoded, reason = logo.load_image("/logos/a.png")
					helpers.assert_true(rawequal(decoded, case.image), "the decoded image")
					helpers.assert_eq(reason, case.reason)
				end)
			end
			helpers.assert_eq(asked, { "/logos/a.png", "/logos/a.png", "/logos/a.png" })
		end)
	end)
end)
