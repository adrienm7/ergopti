--- tests/unit/menu/ui/configuration/test_cleanup_retired_integration.lua

--- ==============================================================================
--- MODULE: The Cleanup Removes The Retired Karabiner Switch (macOS)
--- DESCRIPTION:
--- Issue 122: builds before 2026-09-22 wrote `[karabiner] enabled` in
--- tap_hold.toml themselves, and every start since asked the user to delete it by
--- hand. Runs the real menu action, session and engine over both files, and
--- proves that nothing else of a file three drivers share is ever offered.
--- ==============================================================================

local helpers = require("tests.helpers")

local CONFIG, TAP_HOLD = "/synthetic/retired/config.toml", "/synthetic/retired/tap_hold.toml"

--- Runs a body over an in-memory pair of files.
--- @param tap_hold string|nil The tap_hold.toml text; nil for no file.
--- @param body function body(files, session).
local function with_cleanup(tap_hold, body)
	helpers.with_stub_scope({ "core.fs.adapters.storage", "settings.engine.overrides",
		"settings.engine.preferences.preferences", "settings.engine.migration.cleanup_session", "onboarding.ui",
		"settings.ui.menu.unused_keys_cleanup", "tap_hold.engine.retired_integration" }, function()
		local files, session = { [CONFIG] = "", [TAP_HOLD] = tap_hold }, nil
		local adapter = {
			read_with_status = function(path)
				if files[path] == nil then return nil, "absent" end
				return files[path], "ok"
			end,
			write_if_unchanged = function(path, content, expected)
				if expected.status == "ok" and files[path] ~= expected.content then return false end
				if expected.status == "absent" and files[path] ~= nil then return false end
				files[path] = content
				return true
			end,
		}
		local opened = helpers.load_with_stubs("settings.ui.menu.unused_keys_cleanup").run_from_menu({
			path = CONFIG, tap_hold_path = TAP_HOLD, file_adapter = adapter,
			preferences = { adopt_cleanup = function() return true end },
			host = { open = function(options)
				session = require("settings.engine.migration.cleanup_session").new(options)
				return true
			end },
		})
		helpers.assert_true(opened)
		body(files, session)
	end)
end

local STAMP = "[_meta]\nschema_version = " .. require("tap_hold.engine.file").registry().current .. "\n"

--- Every section another driver, or a hand edit, may own beside the retired key.
local OTHERS = "[karabiner.future]\nnote = \"keep\"\n[tap_hold.keys.capslock]\ntap_action = \"copy\"\n"
	.. "[another_driver]\nenabled = true\n"

helpers.describe("cleanup of the retired Karabiner switch (issue-122)", function()
	helpers.it("offers and removes that key alone, after an exact backup", function()
		local before = STAMP .. "# mine\n[karabiner]\nenabled = false\nintegration_enabled = true\n" .. OTHERS
		with_cleanup(before, function(files, session)
			local preview = session:handle("ready")
			helpers.assert_eq({ preview.status, preview.path, #preview.keys }, { "ready", TAP_HOLD, 1 })
			helpers.assert_eq({ preview.keys[1].section, preview.keys[1].key, preview.keys[1].value },
				{ "karabiner", "enabled", "false" })
			local result = session:handle({ action = "clean", session = preview.session })
			helpers.assert_eq(result.status, "removed")
			helpers.assert_eq(files[TAP_HOLD], STAMP .. "# mine\n[karabiner]\nintegration_enabled = true\n" .. OTHERS)
			helpers.assert_eq(files[result.backup], before)
			helpers.assert_eq(session:handle({ action = "refresh", session = preview.session }).status, "empty")
		end)
	end)

	helpers.it("removes the header with it when the section holds nothing else", function()
		with_cleanup("[karabiner]\nenabled = true\n" .. STAMP, function(files, session)
			local token = session:handle("ready").session
			helpers.assert_eq(session:handle({ action = "clean", session = token }).status, "removed")
			helpers.assert_eq(files[TAP_HOLD], STAMP)
		end)
	end)

	for name, text in pairs({
		["a file without the key"] = STAMP .. "[karabiner]\nintegration_enabled = true\n" .. OTHERS,
		["a file a newer build saved"] = "[_meta]\nschema_version = 9999\n[karabiner]\nenabled = false\n",
		["a file with an unusable stamp"] = "[_meta]\nschema_version = \"x\"\n[karabiner]\nenabled = false\n",
		["a section that is no table"] = "karabiner = 3\n" .. STAMP,
		["an empty quoted name"] = STAMP .. "[karabiner]\n\"\" = 1\n",
	}) do
		helpers.it("offers nothing in " .. name, function()
			with_cleanup(text, function(files, session)
				local preview = session:handle("ready")
				helpers.assert_eq({ preview.status, preview.path }, { "empty", CONFIG })
				helpers.assert_eq(files[TAP_HOLD], text)
			end)
		end)
	end

	helpers.it("offers nothing when there is no tap_hold.toml", function()
		with_cleanup(nil, function(_, session) helpers.assert_eq(session:handle("ready").status, "empty") end)
	end)
end)
