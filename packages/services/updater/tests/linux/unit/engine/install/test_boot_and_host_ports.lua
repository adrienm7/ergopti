--- tests/unit/updater/engine/install/test_boot_and_host_ports.lua

--- ==============================================================================
--- MODULE: Boot Report, Host Version And Refused Announcement
--- DESCRIPTION:
--- The daemon's report to the update watcher with its own pid and words, the
--- WebKitGTK version compared with a release's minimum, and the announcement of
--- a release an installation cannot take.
--- ==============================================================================

local helpers = require("tests.helpers")

local PATH = "/tmp/ergopti-boot-ready.a1B2/ready"

--- A fresh boot_ready over a recording logger.
local function boot()
	local lines, logger = {}, {}
	for _, level in ipairs({ "info", "warn", "error", "success" }) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
		end
	end
	local held = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	local module = helpers.load_module("updater.engine.boot_ready")
	package.loaded["core.logger.engine.shim"] = held
	package.loaded["updater.engine.boot_ready"] = nil
	return module, lines
end

--- Ports of a token written to memory.
local function ports(pid, path, fails)
	local written = {}
	return {
		pid = pid,
		getenv = function(name)
			if name == "ERGOPTI_UPDATER_BOOT_READY" then return path or PATH end
		end,
		io_open = function()
			if fails then return nil, "no folder" end
			return { write = function(_, ...) written.content = table.concat({ ... }); return true end,
				close = function() return true end }
		end,
		rename = function(_, to) written.path = to; return true end,
	}, written
end

local TAG = "updater.engine.boot_ready "

helpers.describe("daemon boot report", function()
	helpers.it("(boot-constants) names the variable and report the watcher reads", function()
		local module = boot()
		helpers.assert_eq({ module.ENVIRONMENT, module.QUIT_REPORT }, { "ERGOPTI_UPDATER_BOOT_READY", "quit" })
	end)

	helpers.it("(boot-report) writes its pid and says the daemon reported ready", function()
		local module, lines = boot()
		local given, written = ports(1)
		helpers.assert_eq(module.report("startup", given), true)
		helpers.assert_eq({ written.path, written.content }, { PATH, "1\n" })
		helpers.assert_eq(lines, { "success " .. TAG .. "Daemon reported ready to the update watcher (startup)." })
	end)

	helpers.it("(boot-report) speaks once, and again only once reset", function()
		local module = boot()
		helpers.assert_eq(module.report("startup", (ports(1))), true)
		local given, written = ports(1)
		helpers.assert_eq({ module.report("startup", given), written.content }, { false })
		module.reset_for_tests()
		helpers.assert_eq({ module.report("startup", given), written.content }, { true, "1\n" })
	end)

	helpers.it("(boot-pid) reports no pid that is not a positive whole number", function()
		for _, pid in ipairs({ 0, -4, 1.5, "1234" }) do
			local module, lines = boot()
			local given, written = ports(pid)
			helpers.assert_eq({ module.report("startup", given), written.content }, { false }, tostring(pid))
			helpers.assert_eq(lines, { "error " .. TAG .. "The daemon cannot report ready: its pid is unreadable." })
		end
	end)

	helpers.it("(boot-words) says why nothing was told to a watcher", function()
		local module, lines = boot()
		module.report("startup", (ports(5, "/etc/passwd")))
		helpers.assert_eq(lines, { "warn " .. TAG .. "Ignoring a boot-ready token outside the update watcher's folder." })
		local absent, said = boot()
		absent.report("startup", (ports(5, nil, true)))
		helpers.assert_eq(said, { "info " .. TAG .. "No update watcher is waiting for this daemon (no folder)." })
		local quit, told = boot()
		quit.report_quit("the menu", (ports(5)))
		helpers.assert_eq(told,
			{ "success " .. TAG .. "The update watcher was told that the menu quit the updated daemon." })
	end)
end)

helpers.describe("host version", function()
	helpers.it("(host-version) reads WebKitGTK once it answers, then keeps it", function()
		local asked, answer = 0, nil
		local held = package.loaded["core.ui.engine.gui_stack"]
		package.loaded["core.ui.engine.gui_stack"] = { webkit_version = function()
			asked = asked + 1
			return answer
		end }
		local host = helpers.load_module("updater.engine.host_system")
		local ok, failure = pcall(function()
			helpers.assert_eq({ host.version(), host.version(), asked }, { nil, nil, 2 })
			answer = "2.44.1"
			helpers.assert_eq({ host.version(), host.version(), asked }, { "2.44.1", "2.44.1", 3 })
		end)
		package.loaded["core.ui.engine.gui_stack"] = held
		package.loaded["updater.engine.host_system"] = nil
		assert(ok, failure)
	end)

	helpers.it("(host-refusal) refuses a release whose notes require a newer WebKitGTK", function()
		local MinimumSystem = require("updater.engine.minimum_system")
		local Parser = require("updater.engine.release_parser")
		local host = helpers.load_module("updater.engine.host_system")
		local held = { Parser.parse_notes, MinimumSystem.refusal }
		Parser.parse_notes = function(chunk) return "notes of " .. chunk end
		MinimumSystem.refusal = function(text, name, current) return { text, name, current } end
		local refusal = host.refusal("release", "2.40.0")
		Parser.parse_notes, MinimumSystem.refusal = held[1], held[2]
		helpers.assert_eq(refusal, { "notes of release", MinimumSystem.WEBKITGTK, "2.40.0" })
	end)
end)

helpers.describe("refused announcement", function()
	helpers.it("(notice-page) needs the releases page to announce a refused installation", function()
		local Origin = require("updater.engine.install_origin")
		local get = function(key) return key end
		for _, page in ipairs({ false, "", 7 }) do
			local ok, failure = pcall(function()
				Origin.release_notice({ tag = "v4.0.0" }, "package", get, page or nil)
			end)
			helpers.assert_eq(ok, false, tostring(page))
			helpers.assert_contains(tostring(failure), "an announcement for a refused installation needs the releases page")
			helpers.assert_contains(tostring(failure), "test_boot_and_host_ports.lua", "blames the caller")
		end
		helpers.assert_contains(Origin.release_notice({ tag = "v4.0.0" }, "package", get, "https://x.invalid/releases"),
			"https://x.invalid/releases/tag/v4.0.0")
	end)
end)
