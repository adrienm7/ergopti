--- tests/unit/settings/test_folder_volume_mutation.lua

--- ==============================================================================
--- MODULE: Network Folder Warning Details
--- DESCRIPTION:
--- The exact log line, notice and verdict of each answer the filesystem check
--- can give, with the module's own default ports and with injected ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local TAG = "settings.engine.folder_volume"
local TEXTS = {
	["menu.global.config_folder"] = "Folder…",
	["notify.config_folder_network.title"] = "Slow folder",
	["notify.config_folder_network.body"] = "{1} is remote; {2} moves it. {1}",
}
local REMOTE_LINE = "warn " .. TAG .. ": The configuration folder is on a network filesystem (nfs): every file access waits "
	.. "for the network, which can delay keys; move it with the paths menu."

--- Loads the check with a recording logger and default ports that answer.
--- @param verdict table|nil What the default filesystem reader answers.
--- @param reason string|nil Why it answers nothing.
--- @param body function Receives (module, logger, inspected paths).
local function with_check(verdict, reason, body)
	local logger, inspected = Doubles.logger(), {}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.fs.engine.network_volume"] = { inspect = function(path)
			inspected[#inspected + 1] = path
			return verdict, reason
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return assert(TEXTS[key], key) end },
		["settings.engine.paths"] = { get_config_dir = function() return "/net/50%1" end },
		["settings.engine.folder_volume"] = false,
	}, function() body(require("settings.engine.folder_volume"), logger, inspected) end)
end

--- A notifier that keeps what it was asked to post.
--- @return table notifier
local function notifier()
	local port = { sent = {} }
	port.send = function(body, options) port.sent[#port.sent + 1] = { body = body, options = options } end
	return port
end

local NOTICE = { body = "/net/50%1 is remote; Folder moves it. /net/50%1",
	options = { title = "Slow folder", level = "warning" } }

helpers.describe("network folder warning details", function()
	helpers.it("says an unidentified filesystem was not checked", function()
		with_check(nil, "statfs refused", function(Volume, logger, inspected)
			local port = notifier()
			helpers.assert_eq(select("#", Volume.check("/a", { notifier = port })), 1)
			helpers.assert_eq(Volume.check("/b"), nil)
			helpers.assert_eq(inspected, { "/a", "/b" })
			local line = "warn " .. TAG .. ": The configuration folder's filesystem could not be identified (statfs refused); "
				.. "it is not checked for a network share."
			helpers.assert_eq(logger.lines, { line, line })
			helpers.assert_eq(port.sent, {})
		end)
	end)

	helpers.it("answers false for a local folder and posts nothing", function()
		with_check({ network = false, kind = "ext4" }, nil, function(Volume, logger)
			local port = notifier()
			helpers.assert_eq(Volume.check("/a", { notifier = port }), false)
			helpers.assert_eq(logger.lines, { "debug " .. TAG .. ": The configuration folder is on a local filesystem." })
			helpers.assert_eq(port.sent, {})
		end)
	end)

	helpers.it("quotes the folder literally and the menu row without its ellipsis", function()
		with_check({ network = true, kind = "nfs" }, nil, function(Volume, logger)
			local port = notifier()
			helpers.assert_eq(Volume.check("/net/50%1", { notifier = port }), true)
			helpers.assert_eq(port.sent, { NOTICE })
			helpers.assert_eq(logger.lines, { REMOTE_LINE })
		end)
	end)

	helpers.it("warns in the log alone without a usable notifier", function()
		with_check({ network = true, kind = "nfs" }, nil, function(Volume, logger)
			helpers.assert_eq(Volume.check("/a"), true)
			helpers.assert_eq(Volume.check("/a", { notifier = {} }), true)
			helpers.assert_eq(logger.lines, { REMOTE_LINE, REMOTE_LINE })
		end)
	end)

	helpers.it("prefers the injected reader and texts", function()
		with_check(nil, "the default reader must not answer", function(Volume, _, inspected)
			local port = notifier()
			helpers.assert_eq(Volume.check("/a", { notifier = port, inspect = function() return { network = true, kind = "smb" } end,
				i18n = { get = function(key) return key .. " {1}|{2}" end } }), true)
			helpers.assert_eq(inspected, {})
			helpers.assert_eq(port.sent, { { body = "notify.config_folder_network.body /a|menu.global.config_folder {1}|{2}",
				options = { title = "notify.config_folder_network.title {1}|{2}", level = "warning" } } })
		end)
	end)

	helpers.it("keeps the warning and says so when the notice cannot be posted", function()
		with_check({ network = true, kind = "nfs" }, nil, function(Volume, logger)
			helpers.assert_eq(Volume.check("/a", { notifier = { send = function() error("no bus", 0) end } }), true)
			helpers.assert_eq(logger.lines, { REMOTE_LINE, "error " .. TAG
				.. ": The network folder notice could not be posted (no bus); the log keeps the warning." })
		end)
	end)

	helpers.it("checks the folder in use at start with the given notifier", function()
		with_check({ network = true, kind = "nfs" }, nil, function(Volume, _, inspected)
			local port = notifier()
			Volume.check_at_start(port)
			helpers.assert_eq(inspected, { "/net/50%1" })
			helpers.assert_eq(port.sent, { NOTICE })
		end)
	end)
end)
