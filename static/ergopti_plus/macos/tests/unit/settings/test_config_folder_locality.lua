--- tests/unit/settings/test_config_folder_locality.lua

--- ==============================================================================
--- MODULE: Config Folder On A Network Volume
--- DESCRIPTION:
--- A configuration folder on a network share slowed typing in the field (every
--- file access from a tap callback or timer waits for the network on the one
--- Hammerspoon thread). The driver now warns in the log and with a notification
--- at startup and when the folder moves (config-folder-network).
--- ==============================================================================

local helpers = require("tests.helpers")

local TEXT = {
	["menu.global.config_folder"] = "Paths %1…",
	["notify.config_folder_network.title"] = "On the network",
	["notify.config_folder_network.body"] = "Folder {1} via {2}.",
}

--- Loads the checker over a recording logger and fake ports.
--- @param volumes table|nil Fake volume table.
--- @return table checker, table ports, table seen
local function load(volumes)
	local seen = { warnings = 0, notices = {} }
	local logger = helpers.make_logger_stub()
	logger.warn = function() seen.warnings = seen.warnings + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["settings.engine.config_folder_locality"] = nil
	local checker = require("settings.engine.config_folder_locality")
	local ports = {
		volumes = function() return volumes, "refused" end,
		resolve = function(path) return path end,
		text = function(key) return assert(TEXT[key], key) end,
		notify = function(title, body) seen.notices[#seen.notices + 1] = { title = title, body = body }; return true end,
	}
	return checker, ports, seen
end

helpers.describe("config folder network warning (config-folder-network)", function()
	helpers.it("warns and notifies with the folder and the menu row", function()
		local checker, ports, seen = load({
			["/"] = { NSURLVolumeIsLocalKey = true },
			["/Volumes/share"] = { NSURLVolumeIsLocalKey = false },
		})
		helpers.assert_eq(checker.check("/Volumes/share/100%/ergopti/", ports), "network")
		helpers.assert_eq(seen.warnings, 1, "one log warning")
		helpers.assert_eq(#seen.notices, 1, "one notification")
		helpers.assert_eq(seen.notices[1].title, "On the network")
		helpers.assert_eq(seen.notices[1].body, "Folder /Volumes/share/100%/ergopti/ via Paths %1….",
			"both placeholders are replaced literally, a % included")
	end)

	helpers.it("stays silent for a local folder", function()
		local checker, ports, seen = load({ ["/"] = { NSURLVolumeIsLocalKey = true } })
		helpers.assert_eq(checker.check("/Users/me/cfg/", ports), "local")
		helpers.assert_eq(seen.warnings + #seen.notices, 0)
	end)

	helpers.it("logs an unreadable volume table without a notification", function()
		local checker, ports, seen = load(nil)
		helpers.assert_eq(checker.check("/Users/me/cfg/", ports), "unknown")
		helpers.assert_eq(seen.warnings, 1)
		helpers.assert_eq(#seen.notices, 0, "an unknown volume is never reported as a network one")
	end)

	helpers.it("is checked when set_paths moves the folder, and only then", function()
		local checked = {}
		package.loaded["settings.engine.config_folder_locality"] = {
			check = function(dir) checked[#checked + 1] = dir end,
		}
		local paths = helpers.load_with_stubs("settings.engine.paths", {
			fs = { attributes = function() return { mode = "directory" } end, mkdir = function() return true end },
		})
		local FileSystem = require("core.fs.adapters.file_system")
		local saved = { FileSystem.read_with_status, FileSystem.create_if_absent, FileSystem.write_if_unchanged }
		FileSystem.read_with_status = function() return nil, "absent" end
		FileSystem.create_if_absent = function() return true, "created" end
		FileSystem.write_if_unchanged = function() return true end
		local ok, err = pcall(function()
			local changed = paths.set_config_dir("/Volumes/share/cfg")
			helpers.assert_eq(changed, true)
			helpers.assert_eq(#checked, 1, "a moved folder is checked")
			helpers.assert_eq(checked[1], "/Volumes/share/cfg/")
			paths.set_config_dir("/Volumes/share/cfg")
			helpers.assert_eq(#checked, 1, "an unchanged folder is not checked again")
		end)
		FileSystem.read_with_status, FileSystem.create_if_absent, FileSystem.write_if_unchanged = table.unpack(saved)
		package.loaded["settings.engine.config_folder_locality"] = nil
		if not ok then error(err, 0) end
	end)
end)

return true
