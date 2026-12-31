--- tests/unit/settings/migration/test_legacy_folder_quoted_shortcuts.lua

--- ==============================================================================
--- MODULE: Legacy Folder Quoted Shortcuts
--- DESCRIPTION:
--- A shortcut that would still name the old folder after its rewrite keeps the
--- clone where it is, also when a quote closes that name and when the name
--- stands at the very first byte of the rewritten text.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local NEWEST, NAME = AppDirs.migration.former_linux[1], AppDirs.linux.folder_name

helpers.describe("legacy folder quoted shortcuts", function()
	for label, quote in pairs({ ["a single quote"] = "'", ["a double quote"] = '"' }) do
		helpers.it("keeps a clone whose rewritten text begins with the old folder and " .. label, function()
			-- The folder names repeat the new path inside itself, so that the new
			-- folder's first characters complete an old one cut short before them,
			-- followed by the quote.
			local data_home, id = "/d", "i"
			local profile = "p/i" .. quote .. "/d/" .. NAME .. "/p"
			local root = data_home .. "/" .. NEWEST .. "/" .. profile
			local old = root .. "/" .. id
			local completed = data_home .. "/" .. NAME .. "/p/" .. id
			local text = old:sub(1, #old - #completed) .. old .. "\n"
			local launcher = old .. "/launch.sh"
			local report, effects = { moved = {}, backed_up = {}, kept = {}, removed = {} }, {}
			local function recorded(verb)
				return function(path)
					effects[#effects + 1] = verb .. " " .. path
					return true
				end
			end
			Migration.move_clones(data_home, report, {
				exists = function(path) return path == root or path == launcher end,
				list = function() return { id } end,
				read = function() return text end,
				write = recorded("write"),
				make_dir = function() return true end,
				rename = recorded("rename"),
				remove_empty_dir = function() return false end,
			}, { profile_folder = profile, window_class_prefix = "app-clone-" })
			helpers.assert_eq(report.clones_kept, { { from = old, shortcut = launcher } })
			helpers.assert_eq({ effects, report.moved }, { {}, {} })
		end)
	end
end)
