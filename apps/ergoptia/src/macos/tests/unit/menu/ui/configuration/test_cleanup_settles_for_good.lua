--- tests/unit/menu/ui/configuration/test_cleanup_settles_for_good.lua

--- ==============================================================================
--- MODULE: The Configuration Cleanup Settles For Good (macOS)
--- DESCRIPTION:
--- Issue 122: a configuration written by many older versions was warned about at
--- every start. Runs the real readers, the real cleanup session and the real
--- preference save over the kinds of entries that log named, and proves that one
--- cleanup takes every one of them and that the next save brings none back.
--- ==============================================================================

local helpers    = require("tests.helpers")
local TomlWriter = require("core.text.engine.toml_codec.writer")

local PATH = "/synthetic/cleanup-settles/config.toml"

-- One entry of each kind of the log: no reader uses it, its owner refuses the
-- value, the catalogue no longer ships it, and a table of a retired category.
local SOURCE = [==[
[gestures]
Enabled = true
tap_3 = "open_url"

[layout]
on_pause = false
on_resume = false

[llm.trigger]
debounce = 0.3

[metrics]
apps_shortcut = "x"
float_colors = true

[hotstrings.editor.shortcut]
key = "e"
mods = ["cmd"]

[hotstrings.groups]
defaults = true
autocorrection = false

[hotstrings.modules.autocorrection]
accents = false
caps = false

[hotstrings.modules.defaults.colors]
a = 1

[mod_combos.config.alt_gr_then_fn]
combo = "x"
tap = "y"

[shortcuts.keys]
at_hash = true
cmd_star = false

[tap_holds]
enabled = true
]==]

local OUTDATED = {
	"gestures.Enabled",
	"hotstrings.editor.shortcut.key",
	"hotstrings.editor.shortcut.mods",
	"hotstrings.groups.defaults",
	"hotstrings.modules.autocorrection.accents",
	"hotstrings.modules.defaults.colors.a",
	"layout.on_pause",
	"layout.on_resume",
	"llm.trigger.debounce",
	"metrics.apps_shortcut",
	"metrics.float_colors",
	"mod_combos.config.alt_gr_then_fn.combo",
	"mod_combos.config.alt_gr_then_fn.tap",
	"shortcuts.keys.at_hash",
	"shortcuts.keys.cmd_star",
	"tap_holds.enabled",
}

--- What boot publishes: the bundled catalogue ships one category of one section.
--- @param id string Category id.
--- @return table|nil category
local function catalogue(id)
	if id == "autocorrection" then return { sections = { caps = true } } end
	return nil
end

--- The loaded modules a save reads, as a running driver holds them.
local MODULES = {
	keymap = {
		is_group_enabled = function() return false end,
		get_sections = function() return { { name = "caps" } } end,
		is_section_enabled = function() return false end,
	},
	gestures = { get_all_actions = function() return { tap_3 = "open_url" } end },
	shortcuts_mod = {
		list_shortcuts = function() return { { id = "wrap_text_if_selected", enabled = false } } end,
	},
}

helpers.describe("configuration cleanup settles for good (issue-122)", function()
	helpers.it("takes every warned entry in one cleanup, and no later save brings one back", function()
		helpers.with_stub_scope({
			"core.fs.adapters.storage", "core.fs.adapters.file_system", "settings.engine.overrides",
			"settings.engine.preferences.preferences", "settings.engine.migration.cleanup_session", "onboarding.ui",
			"settings.ui.menu.unused_keys_cleanup", "hotstrings.engine.matcher.choice_catalogue",
		}, function()
			local files = { [PATH] = SOURCE }
			package.loaded["core.fs.adapters.file_system"] = {
				read_with_status = function(path)
					if files[path] == nil then return nil, "absent" end
					return files[path], "ok"
				end,
				-- Shipped data: the setup wizard's catalogue names the keys it reads.
				read = function(path)
					if files[path] ~= nil then return files[path] end
					local content, status = TomlWriter.read_classified(path, nil)
					return status == "ok" and content or nil
				end,
				write_if_unchanged = function(path, content, expected)
					local current = files[path]
					if expected.status == "absent" and current ~= nil then return false end
					if expected.status == "ok" and current ~= expected.content then return false end
					files[path] = content
					return true
				end,
			}
			local Preferences = helpers.load_with_stubs("settings.engine.preferences.preferences")
			local Cleanup = require("settings.ui.menu.unused_keys_cleanup")
			helpers.assert_eq(select(2, Preferences.load(PATH)), "ok")
			helpers.assert_true(require("hotstrings.engine.matcher.choice_catalogue").publish(catalogue))

			--- Sorted paths the cleanup would offer now.
			local function offered()
				local scan, paths = Cleanup.find(PATH), {}
				helpers.assert_eq(scan.status, "ok")
				for index, key in ipairs(scan.keys) do paths[index] = table.concat(key.path, ".") end
				table.sort(paths)
				return paths
			end
			helpers.assert_eq(offered(), OUTDATED)

			local session
			helpers.assert_true(Cleanup.run_from_menu({ path = PATH, host = { open = function(options)
				session = require("settings.engine.migration.cleanup_session").new(options)
				return true
			end } }))
			local result = session:handle({ action = "clean", session = session:handle("ready").session })
			helpers.assert_eq({ result.status, result.removed }, { "removed", #OUTDATED })
			helpers.assert_eq(offered(), {}, "one cleanup must leave nothing to warn about")

			-- The next start reads the cleaned file, and any menu change saves it whole.
			local state, status = Preferences.load(PATH)
			helpers.assert_eq(status, "ok")
			helpers.assert_true(Preferences.save(PATH, state, { "autocorrection" }, MODULES))
			helpers.assert_eq(offered(), {}, "a save must not bring a cleaned entry back")
			helpers.assert_contains(files[PATH], "tap_3 = \"open_url\"", "a live setting must survive both")
		end)
	end)
end)
