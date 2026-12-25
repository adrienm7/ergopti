--- tests/unit/settings/paths/test_folder_locality_mutation.lua

--- ==============================================================================
--- MODULE: Config Folder Locality, Exact Ports And Messages
--- DESCRIPTION:
--- Drives the checker through its production ports (volume adapter, i18n and
--- notifications doubled at their own module boundary) and pins the log line and
--- the notification of every outcome.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.folder_locality"
local OWNED = {
	TARGET, "core.logger.engine.logger", "core.fs.adapters.volumes",
	"core.i18n.engine.i18n", "core.ui.engine.notifications",
}
local TEXT = {
	["menu.global.config_folder"] = "Folder menu",
	["notify.config_folder_network.title"] = "Network title",
	["notify.config_folder_network.body"] = "{1} | {2}",
}
local SHARE = {
	["/"] = { NSURLVolumeIsLocalKey = true },
	["/Volumes/nas"] = { NSURLVolumeIsLocalKey = false },
}

--- Runs one case over recorded production ports.
--- @param options table { volumes, detail, resolve, sent, refusal }.
--- @param body function Receives the checker, the log lines and the notices.
local function with_ports(options, body)
	helpers.with_fresh_modules(OWNED, function()
		local lines, notices, logger = {}, {}, helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "warn" }) do
			logger[level] = function(tag, message, ...)
				lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.volumes"] = {
			all_volumes = function() return options.volumes, options.detail end,
			resolve = options.resolve or function(path) return path end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return assert(TEXT[key], key) end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(...)
			notices[#notices + 1] = { ... }
			return options.sent, options.refusal
		end }
		body(require(TARGET), lines, notices)
	end)
end

helpers.describe("config folder locality through its production ports", function()
	helpers.it("notifies a warning and logs the folder with its mount for a network volume", function()
		with_ports({ volumes = SHARE, sent = true }, function(checker, lines, notices)
			helpers.assert_eq(checker.check("/Volumes/nas/cfg/"), "network")
			helpers.assert_eq(notices, { { "Network title", "/Volumes/nas/cfg/ | Folder menu", "warning" } })
			helpers.assert_eq(#lines, 1, "a dispatched notice adds no second line")
			helpers.assert_contains(lines[1],
				"warn folder_locality The configuration folder '/Volumes/nas/cfg/' is on the network volume '/Volumes/nas'")
		end)
	end)

	helpers.it("follows the resolved folder, not its spelling", function()
		with_ports({ volumes = SHARE, sent = true, resolve = function(path)
			helpers.assert_eq(path, "/Users/me/link/")
			return "/Volumes/nas/cfg"
		end }, function(checker, _, notices)
			helpers.assert_eq(checker.check("/Users/me/link/"), "network")
			helpers.assert_eq(notices[1][2], "/Users/me/link/ | Folder menu", "the notice names the folder the user chose")
		end)
	end)

	helpers.it("logs why a notice was not dispatched", function()
		with_ports({ volumes = SHARE, sent = false, refusal = "centre refused" }, function(checker, lines, notices)
			helpers.assert_eq(checker.check("/Volumes/nas/cfg/"), "network")
			helpers.assert_eq(#notices, 1)
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(lines[2],
				"warn folder_locality The network configuration folder notice was not dispatched: centre refused.")
		end)
	end)

	helpers.it("logs a local volume at debug level without a notice", function()
		with_ports({ volumes = SHARE }, function(checker, lines, notices)
			helpers.assert_eq(checker.check("/Users/me/cfg/"), "local")
			helpers.assert_eq(lines, { "debug folder_locality Configuration folder '/Users/me/cfg/' volume: local." })
			helpers.assert_eq(notices, {})
		end)
	end)

	helpers.it("logs an unreadable volume table with its cause", function()
		with_ports({ detail = "volume table unavailable" }, function(checker, lines, notices)
			helpers.assert_eq(checker.check("/Users/me/cfg/"), "unknown")
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], "warn folder_locality Mounted volumes could not be read")
			helpers.assert_contains(lines[1], "(volume table unavailable)")
			helpers.assert_eq(notices, {})
		end)
	end)
end)
