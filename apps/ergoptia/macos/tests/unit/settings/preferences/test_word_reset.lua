--- tests/unit/settings/preferences/test_word_reset.lua

--- ==============================================================================
--- MODULE: Word-Reset Preferences
--- DESCRIPTION:
--- hotstrings.idle_reset_seconds and hotstrings.click_resets_word reach the
--- menu state from config.toml, survive a save and a restart, and an invalid
--- stored value is an outdated entry: a WARNING, read as absent so the manifest
--- default applies, never a refused file.
--- ==============================================================================

local helpers = require("tests.helpers")
local OutputFixture = require("tests.support.settings.toml_output_fixture")

--- Loads a private config.toml through the real preferences owner.
--- @param source string config.toml bytes.
--- @param body function Receives (preferences, path, warnings).
local function with_source(source, body)
	helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim",
		"settings.engine.migration.outdated" }, function()
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, fmt, ...)
			warnings[#warnings + 1] = select("#", ...) > 0 and string.format(fmt, ...) or fmt
		end
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		package.loaded["core.fs.adapters.file_system"] = nil
		local config_outdated = require("settings.engine.migration.outdated")
		if type(config_outdated.reset_for_tests) == "function" then config_outdated.reset_for_tests() end
		local preferences = helpers.load_with_stubs("settings.engine.preferences.preferences")
		OutputFixture.with_output(function(path)
			local file = assert(io.open(path, "wb")); assert(file:write(source)); assert(file:close())
			body(preferences, path, warnings)
		end)
	end)
end

helpers.describe("word-reset preferences", function()
	helpers.it("reads, saves and reloads both settings", function()
		with_source("[hotstrings]\nidle_reset_seconds = 4.5\nclick_resets_word = false\n", function(preferences, path)
			local state, status = preferences.load(path)
			helpers.assert_eq(status, "ok")
			helpers.assert_eq(state.idle_reset_seconds, 4.5)
			helpers.assert_eq(state.click_resets_word, false)
			helpers.assert_eq(preferences.save(path, { idle_reset_seconds = 0, click_resets_word = true }, {}, {}), true)
			package.loaded["settings.engine.preferences.preferences"] = nil
			local restarted = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
			helpers.assert_eq(restarted.idle_reset_seconds, 0)
			-- A save is sparse: a value equal to the manifest default deletes its
			-- key, so the restarted state reads it as absent and the default applies.
			helpers.assert_nil(restarted.click_resets_word, "the default click setting is stored as absent")
			helpers.assert_eq(preferences.save(path, { idle_reset_seconds = 7.5, click_resets_word = false }, {}, {}), true)
			package.loaded["settings.engine.preferences.preferences"] = nil
			local again = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
			helpers.assert_eq(again.idle_reset_seconds, 7.5)
			helpers.assert_eq(again.click_resets_word, false)
		end)
	end)

	helpers.it("reads, saves and reloads the arrow and shortcut settings", function()
		with_source("[hotstrings]\narrow_resets_word = false\nshortcut_resets_word = false\n", function(preferences, path)
			local state, status = preferences.load(path)
			helpers.assert_eq(status, "ok")
			helpers.assert_eq(state.arrow_resets_word, false)
			helpers.assert_eq(state.shortcut_resets_word, false)
			helpers.assert_eq(preferences.save(path, { arrow_resets_word = true, shortcut_resets_word = false }, {}, {}),
				true)
			package.loaded["settings.engine.preferences.preferences"] = nil
			local restarted = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
			-- A save is sparse: the default (on) is stored as absent.
			helpers.assert_nil(restarted.arrow_resets_word, "the default arrow setting is stored as absent")
			helpers.assert_eq(restarted.shortcut_resets_word, false)
			local file = assert(io.open(path, "rb")); local text = file:read("*a"); assert(file:close())
			helpers.assert_true(text:find("shortcut_resets_word = false", 1, true) ~= nil,
				"the off value is written under [hotstrings]: " .. text)
		end)
	end)

	helpers.it("reads, saves and reloads the cascade arrow count, the default stored as absent", function()
		with_source("[hotstrings]\ncascade_max_arrows = 2\n", function(preferences, path)
			local state, status = preferences.load(path)
			helpers.assert_eq(status, "ok")
			helpers.assert_eq(state.cascade_max_arrows, 2)
			helpers.assert_eq(preferences.save(path, { cascade_max_arrows = 4 }, {}, {}), true)
			package.loaded["settings.engine.preferences.preferences"] = nil
			local again = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
			helpers.assert_eq(again.cascade_max_arrows, 4)
			helpers.assert_eq(preferences.save(path, { cascade_max_arrows = 3 }, {}, {}), true)
			package.loaded["settings.engine.preferences.preferences"] = nil
			local restarted = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
			helpers.assert_nil(restarted.cascade_max_arrows, "the default arrow count is stored as absent")
		end)
	end)

	helpers.it("reads, saves and reloads the Backspace undo and its window (backspace-restore-preferences)", function()
		with_source("[hotstrings]\nbackspace_restore_enabled = false\nbackspace_restore_window_ms = 1000\n",
			function(preferences, path)
				local state, status = preferences.load(path)
				helpers.assert_eq(status, "ok")
				helpers.assert_eq(state.backspace_restore_enabled, false)
				helpers.assert_eq(state.backspace_restore_window_ms, 1000)
				helpers.assert_eq(preferences.save(path,
					{ backspace_restore_enabled = false, backspace_restore_window_ms = 2000 }, {}, {}), true)
				package.loaded["settings.engine.preferences.preferences"] = nil
				local again = helpers.load_with_stubs("settings.engine.preferences.preferences").load(path)
				helpers.assert_eq(again.backspace_restore_enabled, false)
				helpers.assert_eq(again.backspace_restore_window_ms, 2000)
				local file = assert(io.open(path, "rb")); local text = file:read("*a"); assert(file:close())
				helpers.assert_true(text:find("backspace_restore_window_ms = 2000", 1, true) ~= nil,
					"the window is written under [hotstrings]: " .. text)
			end)
	end)

	for _, bad in ipairs({ "10", "20000", "1.5", '"500"', "true" }) do
		helpers.it("reads the outdated Backspace undo window " .. bad .. " as absent with a warning", function()
			with_source("[hotstrings]\nbackspace_restore_window_ms = " .. bad .. "\n", function(preferences, path, warnings)
				local state, status = preferences.load(path)
				helpers.assert_eq(status, "ok", "an outdated value is never a refused file")
				helpers.assert_nil(state.backspace_restore_window_ms)
				helpers.assert_true(#warnings >= 1, "one warning names the outdated leaf")
			end)
		end)
	end

	for _, bad in ipairs({ "0", "11", "-1", "1.5", '"deep"', "true" }) do
		helpers.it("reads the outdated cascade arrow count " .. bad .. " as absent with a warning", function()
			with_source("[hotstrings]\ncascade_max_arrows = " .. bad .. "\n", function(preferences, path, warnings)
				local state, status = preferences.load(path)
				helpers.assert_eq(status, "ok", "an outdated value is never a refused file")
				helpers.assert_nil(state.cascade_max_arrows)
				helpers.assert_true(#warnings >= 1, "one warning names the outdated leaf")
			end)
		end)
	end

	for _, vector in ipairs({
		{ name = "a negative idle delay", source = "[hotstrings]\nidle_reset_seconds = -2\n", key = "idle_reset_seconds" },
		{ name = "a text idle delay", source = '[hotstrings]\nidle_reset_seconds = "3"\n', key = "idle_reset_seconds" },
		{ name = "a text click flag", source = '[hotstrings]\nclick_resets_word = "yes"\n', key = "click_resets_word" },
		{ name = "a text arrow flag", source = '[hotstrings]\narrow_resets_word = "yes"\n', key = "arrow_resets_word" },
		{ name = "a numeric shortcut flag", source = '[hotstrings]\nshortcut_resets_word = 1\n',
			key = "shortcut_resets_word" },
	}) do
		helpers.it("reports " .. vector.name .. " as outdated and reads it as absent", function()
			with_source(vector.source, function(preferences, path, warnings)
				local state, status = preferences.load(path)
				helpers.assert_eq(status, "ok", "an outdated entry never refuses the file")
				helpers.assert_nil(state[vector.key])
				local named = false
				for _, line in ipairs(warnings) do
					if line:find(vector.key, 1, true) then named = true end
				end
				helpers.assert_true(named, "one WARNING names the entry: " .. table.concat(warnings, " | "))
			end)
		end)
	end
end)

return true
