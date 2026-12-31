--- tests/unit/keyboard/engine/runtime_install/test_vhid_update_run.lua

--- ==============================================================================
--- MODULE: VirtualHIDDevice Update Run
--- DESCRIPTION:
--- The exact commands of a driver update and of a first install's download, and
--- what the caller, the log and the progress window are told at each outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")
local AppDirs = require("core.fs._generated.app_dirs")

local MODULE = "keyboard.adapters.runtime.vhid_update"
local TAG = "remap.runtime_vhid_update"
local HOME = "/Users/test/" .. AppDirs.macos.support_relative .. "/RemapRuntime/VirtualHIDDevice/8.5.0"
local FILE = "driver-1.pkg"
local URL = "https://example.org/r/driver-1.pkg"
local PARTIAL = HOME .. "/.driver-1.pkg.partial"
local PACKAGE = HOME .. "/" .. FILE
local DIGEST = string.rep("ab", 32)
local MANAGER = "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager"

local function pin()
	return { version = "8.5.0", team_identifier = "G43BCU2T37", file_name = FILE, source_url = URL,
		sha256 = DIGEST, size = 4096 }
end

--- Builds an updater over a fake Mac.
--- @param answers table Answers by executable basename.
--- @param body function fn(world) with updater, commands, lines, events, Update.
--- @param network_command function|nil Replaces the network route.
local function with_updater(answers, body, network_command)
	Harness.with_module(MODULE, function(Update, lines)
		local defaults = {
			stat = function() return 0, "4096\n" end,
			shasum = function() return 0, DIGEST .. "  file\n" end,
		}
		local exec, commands = Harness.runner(function(executable)
			local name = executable:match("[^/]+$")
			local answer = answers[name] or defaults[name]
			if answer then return answer() end
			return 0, "", ""
		end)
		local reporter, events = Harness.reporter()
		body({ commands = commands, lines = lines, events = events, Update = Update, updater = Update.new({
			exec = exec, progress = reporter,
			network_command = network_command or function(args) return "/usr/bin/curl", args end,
			expand = function(path) return (path:gsub("^~", "/Users/test")) end,
		}) })
	end)
end

--- Runs `update` or `fetch` and returns its one answer.
local function run(world, role)
	local answers = {}
	world.updater[role](pin(), function(...) answers[#answers + 1] = { ... } end)
	helpers.assert_eq(#answers, 1, "the caller is answered once")
	return answers[1]
end

local DOWNLOAD = {
	{ "/bin/rm", { "-f", PARTIAL, PACKAGE }, 60 },
	{ "/bin/mkdir", { "-p", HOME }, 60 },
	{ "/usr/bin/curl", { "-L", "--fail", "--silent", "--show-error", "--proto", "=https",
		"--max-filesize", "4096", "--output", PARTIAL, URL }, 600 },
	{ "/usr/bin/stat", { "-f", "%z", PARTIAL }, 60 },
	{ "/usr/bin/shasum", { "-a", "256", PARTIAL }, 60 },
	{ "/bin/mv", { PARTIAL, PACKAGE }, 60 },
}

helpers.describe("VirtualHIDDevice driver update: a run that succeeds", function()
	helpers.it("downloads, installs and activates with these commands and deadlines", function()
		with_updater({}, function(world)
			helpers.assert_eq(run(world, "update"), { true })
			local expected = table.move(DOWNLOAD, 1, #DOWNLOAD, 1, {})
			expected[7] = { "/usr/bin/osascript", world.Update.install_args(PACKAGE, pin()), 900 }
			expected[8] = { MANAGER, { "forceActivate" }, 60 }
			helpers.assert_eq(Harness.vectors(world.commands), expected)
			helpers.assert_eq(world.events, { { "step", "download" }, { "step", "install" }, { "step", "activate" }, { "done" } })
			helpers.assert_eq(world.lines, {
				"start " .. TAG .. ": Updating the VirtualHIDDevice driver to 8.5.0 on the user's request…",
				"success " .. TAG .. ": VirtualHIDDevice driver update installed and activation requested.",
			})
		end)
	end)

	helpers.it("only downloads and verifies for a first install, without a progress step of its own", function()
		with_updater({}, function(world)
			run(world, "update")
			local shown, ran, logged = #world.events, #world.commands, #world.lines
			helpers.assert_eq(run(world, "fetch"), { true })
			helpers.assert_eq(#world.events, shown, "the install that asked reports the step")
			helpers.assert_eq(table.move(Harness.vectors(world.commands), ran + 1, ran + 7, 1, {}), DOWNLOAD)
			helpers.assert_eq(table.move(world.lines, logged + 1, #world.lines, 1, {}), {
				"start " .. TAG .. ": Downloading the VirtualHIDDevice driver 8.5.0 for the first install…",
				"success " .. TAG .. ": VirtualHIDDevice driver downloaded and verified for the first install.",
			})
		end)
	end)

	helpers.it("accepts an escaped or capital digest line", function()
		for _, line in ipairs({ "\\" .. DIGEST .. "  a\n", DIGEST:upper() .. "  a\n" }) do
			with_updater({ shasum = function() return 0, line end }, function(world)
				helpers.assert_eq(run(world, "fetch"), { true }, line)
			end)
		end
	end)
end)

--- Asserts one refused update: its answer, its last command, its log line and what the user is shown.
local function assert_refused(answers, reason, detail, last, network_command)
	with_updater(answers, function(world)
		helpers.assert_eq(run(world, "update"), { false, reason, detail })
		helpers.assert_eq(world.commands[#world.commands].executable:match("[^/]+$"), last)
		helpers.assert_eq(world.events[#world.events], { "failed", reason, detail })
		helpers.assert_eq(world.lines[#world.lines],
			"error " .. TAG .. ": VirtualHIDDevice driver update refused (" .. reason .. "): " .. detail)
	end, network_command)
end

helpers.describe("VirtualHIDDevice driver update: a run that is refused", function()
	helpers.it("names the step, the command, its status and its error", function()
		local steps = {
			{ "rm", "vhid_update_store_failed", "the driver folder could not be cleared" },
			{ "mkdir", "vhid_update_store_failed", "the driver folder could not be created" },
			{ "curl", "vhid_update_download_failed", "the driver could not be downloaded from " .. URL },
			{ "stat", "vhid_update_size_mismatch", "the download size could not be read" },
			{ "shasum", "vhid_update_digest_mismatch", "the download digest could not be computed" },
			{ "mv", "vhid_update_store_failed", "the verified driver could not be kept" },
			{ "osascript", "vhid_update_install_failed", "the privileged install did not complete" },
			{ "Karabiner-VirtualHIDDevice-Manager", "vhid_update_activation_failed",
				"macOS was not asked to activate the new driver" },
		}
		for _, case in ipairs(steps) do
			local where = case[3] .. " (" .. case[1] .. " status "
			assert_refused({ [case[1]] = function() return 1, "", "denied: x\n\n" end }, case[2], where .. "1: denied: x)", case[1])
			assert_refused({ [case[1]] = function() return 2, "", "" end }, case[2], where .. "2)", case[1])
			assert_refused({ [case[1]] = function() return nil end }, case[2], where .. "nil)", case[1])
		end
	end)

	helpers.it("prefers the network route's description of a failed download", function()
		for named, detail in pairs({ ["the proxy refused"] = "the proxy refused", [false] = "sh status 7: raw" }) do
			local seen
			assert_refused({ sh = function() return 7, "", "raw" end }, "vhid_update_download_failed",
				"the driver could not be downloaded from " .. URL .. " (" .. detail .. ")", "sh", function(args)
					return "/bin/sh", args, function(code, stderr) seen = { code, stderr }; return named or nil end
				end)
			helpers.assert_eq(seen, { 7, "raw" })
		end
		assert_refused({}, "vhid_update_download_failed", "the network route is unavailable: no proxy settings", "mkdir",
			function() return nil, "no proxy settings" end)
	end)

	helpers.it("names both sizes and both digests of another download", function()
		local other = string.rep("cd", 32)
		assert_refused({ stat = function() return 0, "12\n" end }, "vhid_update_size_mismatch",
			"the download has 12 bytes, the pin says 4096", "stat")
		assert_refused({ stat = function() return 0 end }, "vhid_update_size_mismatch",
			"the download has nil bytes, the pin says 4096", "stat")
		assert_refused({ shasum = function() return 0, other .. "  a\n" end }, "vhid_update_digest_mismatch",
			"the download digest " .. other .. " is not the pinned " .. DIGEST, "shasum")
		assert_refused({ shasum = function() return 0 end }, "vhid_update_digest_mismatch",
			"the download digest nil is not the pinned " .. DIGEST, "shasum")
	end)

	helpers.it("treats a closed administrator prompt as the user's choice, not an error", function()
		with_updater({ osascript = function() return 1, "", "User canceled. (-128)\n" end }, function(world)
			helpers.assert_eq(run(world, "update"), { false, "vhid_update_cancelled",
				"the privileged install did not complete (osascript status 1: User canceled. (-128))" })
			helpers.assert_eq(world.events[#world.events], { "cancelled" })
			helpers.assert_eq(world.lines[#world.lines],
				"info " .. TAG .. ": VirtualHIDDevice driver update cancelled at the administrator prompt.")
		end)
	end)

	helpers.it("answers an incomplete pin at once, for an update and for a download", function()
		with_updater({}, function(world)
			for _, role in ipairs({ "update", "fetch" }) do
				local answer
				world.updater[role]({}, function(...) answer = { ... } end)
				helpers.assert_eq(answer, { false, "vhid_update_unpinned",
					"the VirtualHIDDevice driver is not pinned in the manifest" })
			end
			helpers.assert_eq({ world.commands, world.events, world.lines }, { {}, {}, {} })
		end)
	end)
end)

helpers.describe("VirtualHIDDevice driver update: the callers that wait", function()
	helpers.it("answers every waiter although one raises, then runs again when asked", function()
		with_updater({ rm = function() return "hold" end }, function(world)
			local answers = {}
			local function answer(...) answers[#answers + 1] = { ... } end
			world.updater.update(pin(), function() error("broken caller", 0) end)
			world.updater.update(pin(), answer)
			world.updater.fetch(pin(), answer)
			helpers.assert_eq(#world.commands, 1, "one run at a time")
			world.commands[1].callback(1, "", "")
			local refused = { false, "vhid_update_store_failed", "the driver folder could not be cleared (rm status 1)" }
			helpers.assert_eq(answers, { refused, refused })
			helpers.assert_eq(world.lines[#world.lines], "error " .. TAG .. ": Driver update callback failed: broken caller.")
			world.updater.fetch(pin(), answer)
			helpers.assert_eq(#world.commands, 2, "a settled run leaves the updater free")
			helpers.assert_eq(#answers, 2)
		end)
	end)

	helpers.it("works without a progress reporter", function()
		Harness.with_module(MODULE, function(Update)
			local updater = Update.new({ expand = function(path) return path end, network_command = function() end,
				exec = function(_, _, _, callback) callback(1, "", "") end })
			local answer
			updater.update(pin(), function(ok) answer = ok end)
			helpers.assert_eq(answer, false)
		end)
	end)

	helpers.it("keeps nothing of a finished download's command", function()
		Harness.with_module(MODULE, function(Update)
			local seen, reasons = setmetatable({}, { __mode = "k" }), {}
			local updater = Update.new({
				network_command = function(args) return "/bin/sh", args, function() return "described" end end,
				exec = function(executable, args, _, callback)
					if executable == "/bin/sh" then seen[args] = true end
					callback(executable == "/bin/sh" and 7 or 0, "", "")
				end,
				expand = function(path) return path end,
			})
			local function answer(_, reason) reasons[#reasons + 1] = reason end
			updater.fetch(pin(), answer)
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(seen), "a long-lived updater must not collect old commands")
			updater.fetch({}, answer)
			helpers.assert_eq(reasons, { "vhid_update_download_failed", "vhid_update_unpinned" })
		end)
	end)
end)
