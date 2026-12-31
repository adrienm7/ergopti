--- tests/unit/updater/engine/test_release_installer_arming_edges.lua

--- ==============================================================================
--- MODULE: Chosen Release Arming Edges (macOS)
--- DESCRIPTION:
--- The launcher environment, the swap's bounds, every answer of the detached
--- installer's arming, and the detach script's receipt protocol under /bin/sh
--- with a fake app launcher. Nothing is installed.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Fixture = require("tests.unit.updater.engine.release_installer_fixture")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local with_installer, logged = Fixture.with_installer, Fixture.logged

local STAGED = "/Applications/.stage-1/app/" .. APP_NAME .. ".app"
local LOG_PATH = "/Applications/.stage-1/swap.log"
local REFUSED = "the detached installer did not acknowledge arming"

--- Arms a swap whose dispatch the case drives; answers are recorded.
local function arm(Installer, run)
	local calls, answers = {}, {}
	Installer._run = function(executable, args, completed)
		calls[#calls + 1] = { executable = executable, args = args, completed = completed }
		if run then return run(completed) end
		return true
	end
	local admitted, reason = Installer.arm_swap(STAGED, function(...) answers[#answers + 1] = table.pack(...) end)
	return admitted, reason, calls, answers
end

helpers.describe("release arming: the launcher's environment", function()
	helpers.it("accepts only the launcher executable inside an app bundle", function()
		local inner = "/Contents/MacOS/" .. APP_NAME
		for value, expected in pairs({ [Fixture.EXECUTABLE] = Fixture.APP,
			[Fixture.EXECUTABLE:sub(2)] = false,
			[Fixture.APP .. "/Contents/MacOS/Other"] = false,
			["/Applications/" .. APP_NAME .. inner] = false,
			[Fixture.APP .. "s" .. inner] = false,
			[Fixture.EXECUTABLE:sub(1, -2) .. "x"] = false }) do
			with_installer({ env = { ERGOPTI_LAUNCHER_EXECUTABLE = value } }, function(Installer)
				helpers.assert_eq(Installer.app_bundle() or false, expected, value)
			end)
		end
	end)

	helpers.it("reads the updatable flag as three answers and a positive pid only", function()
		local env = {}
		with_installer({ env = env }, function(Installer)
			for value, expected in pairs({ ["1"] = "true", ["0"] = "false", ["2"] = "nil", [""] = "nil" }) do
				env.ERGOPTI_LAUNCHER_BUNDLE_UPDATABLE = value
				helpers.assert_eq(tostring(Installer.app_folder_updatable()), expected, value)
			end
			for value, expected in pairs({ ["42"] = "42", ["1"] = "1", ["0"] = false, ["042"] = false,
				["4a"] = false, ["a4"] = false, [""] = false }) do
				env.ERGOPTI_LAUNCHER_PID = value
				helpers.assert_eq(Installer.launcher_pid() or false, expected, value)
			end
			env.ERGOPTI_LAUNCHER_PID = 42
			helpers.assert_nil(Installer.launcher_pid())
		end)
	end)

	helpers.it("publishes the swap's bounds, exit codes and boot-report file", function()
		with_installer({}, function(Installer)
			helpers.assert_eq({ Installer.EXIT_DOWNLOAD, Installer.EXIT_VERIFY_FIRST, Installer.EXIT_SIGNATURE },
				{ 10, 20, 27 })
			helpers.assert_eq(Installer.SWAP_WAIT_TICKS, 1200)
			helpers.assert_eq(Installer.SWAP_WAIT_SECONDS, 120)
			helpers.assert_eq(Installer.SWAP_READY_TICKS, 600)
			-- The published folder still spells a former product name: only its shape is stated here.
			helpers.assert_true(Installer.BOOT_READY_CAPABILITY:match(
				"^/Contents/Resources/static/[%a_]+/macos/updater/engine/boot_ready%.lua$") ~= nil,
				Installer.BOOT_READY_CAPABILITY)
		end)
	end)

	for label, script in pairs({ missing = false, empty = "" }) do
		helpers.it("refuses to load without the native staging script (" .. label .. ")", function()
			local ok, err = pcall(with_installer, { files = { ["release_stage.sh"] = script } }, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("The native release staging script is unavailable", 1, true) ~= nil,
				tostring(err))
		end)
	end

	helpers.it("refuses to load a staging script without its signature exit", function()
		local ok, err = pcall(with_installer,
			{ files = { ["release_stage.sh"] = "codesign --verify \"$1\" || exit 28\n" } }, function() end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("names no code-signature exit", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("release arming: the release archive selection", function()
	local function release(digest)
		return { tag_name = Fixture.TAG, assets = { { name = APP_NAME .. ".app.zip",
			browser_download_url = Fixture.URL, digest = digest } } }
	end

	helpers.it("uses the shared declarations and logs only a failed integrity", function()
		with_installer({}, function(Installer, _, lines)
			helpers.assert_eq(Installer.find_asset(release("sha256:" .. Fixture.DIGEST)).url, Fixture.URL)
			helpers.assert_nil(Installer.find_asset({ tag_name = Fixture.TAG, assets = {} }))
			logged(lines, "error", {})
			helpers.assert_nil(Installer.find_asset(release("md5:0")))
			logged(lines, "error", { "The release archive selection refused: invalid-archive-integrity." })
		end)
	end)

	for label, content in pairs({ unreadable = false, undeclared = "{}" }) do
		helpers.it("says why the shared archive policy refused (" .. label .. ")", function()
			with_installer({ files = { ["updater/data/defaults.json"] = content } }, function(Installer, _, lines)
				helpers.assert_nil(Installer._identity())
				local reason = select(2, require("updater.engine.release_assets").resolve(
					content and {} or nil))
				logged(lines, "error", { "The shared release archive policy refused: " .. reason .. "." })
			end)
		end)
	end
end)

helpers.describe("release arming: the detached installer's answer", function()
	helpers.it("needs an observer, a packaged launch and a verified app", function()
		with_installer({}, function(Installer)
			helpers.assert_eq({ Installer.arm_swap(STAGED, "done") },
				{ false, "an asynchronous arming observer is required" })
			for _, path in ipairs({ "/x/app/" .. APP_NAME .. ".apps", "/x/app/Other.app",
				"/x/app/" .. APP_NAME .. "Xapp", 7 }) do
				helpers.assert_eq({ Installer.arm_swap(path, print) }, { false, "no verified app" }, tostring(path))
			end
		end)
		for _, env in ipairs({ { ERGOPTI_LAUNCHER_PID = "1" }, { ERGOPTI_LAUNCHER_EXECUTABLE = Fixture.EXECUTABLE } }) do
			with_installer({ env = env }, function(Installer)
				helpers.assert_eq({ Installer.arm_swap(STAGED, print) }, { false, "not a packaged launch" })
			end)
		end
	end)
end)

helpers.describe("release arming: the arming receipt", function()
	helpers.it("completes once, on the exact receipt, and logs where the swap writes", function()
		with_installer({}, function(Installer, _, lines)
			local admitted, _, calls, answers = arm(Installer)
			helpers.assert_eq(admitted, true)
			calls[1].completed(true, "ARMED", "")
			calls[1].completed(true, "ARMED", "")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], true)
			logged(lines, "start", { "Arming the verified app replacement (log: " .. LOG_PATH .. ")…" })
			local armed = Log.texts(lines, "success")
			helpers.assert_eq(#armed, 1)
			local head = "App replacement armed: " .. STAGED .. " replaces " .. Fixture.APP .. " once "
			helpers.assert_eq(armed[1]:sub(1, #head), head)
			helpers.assert_true(armed[1]:sub(#head + 1):match("^%a+ quits ") ~= nil, armed[1])
			helpers.assert_true(armed[1]:find("(log: " .. LOG_PATH .. ").", 1, true) ~= nil, armed[1])
			logged(lines, "error", {})
		end)
	end)

	helpers.it("delivers an answer that arrived during the dispatch, only the first one", function()
		with_installer({}, function(Installer)
			local admitted, _, _, answers = arm(Installer, function(completed)
				completed(true, "ARMED", "")
				completed(false, "", "")
				return true
			end)
			helpers.assert_eq(admitted, true)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], true)
		end)
	end)

	for _, case in ipairs({
		{ label = "failed child", ok = false, stdout = "ARMED" },
		{ label = "no receipt", ok = true, stdout = "" },
		{ label = "extra output", ok = true, stdout = "ARMED\n" },
		{ label = "truthy status", ok = "yes", stdout = "ARMED" },
		{ label = "absent backup", ok = false, stdout = "", classify = function() return nil, "absent" end },
		{ label = "unreadable backup", ok = false, stdout = "", classify = function() error("denied") end },
	}) do
		helpers.it("refuses an unacknowledged arming (" .. case.label .. ")", function()
			with_installer({ classify = case.classify }, function(Installer, _, lines)
				local _, _, calls, answers = arm(Installer)
				calls[1].completed(case.ok, case.stdout, "")
				helpers.assert_eq(answers[1][1], false)
				helpers.assert_eq(answers[1][2], REFUSED)
				logged(lines, "error", { "The detached installer refused its arming receipt (completion="
					.. tostring(case.ok) .. "; log: " .. LOG_PATH .. "). If " .. Fixture.APP
					.. ".previous exists, move it aside before retrying." })
				logged(lines, "success", {})
			end)
		end)
	end

	helpers.it("names an occupied backup", function()
		local asked = {}
		with_installer({ classify = function(path)
			asked[#asked + 1] = path
			return {}, "ok"
		end }, function(Installer)
			local _, _, calls, answers = arm(Installer)
			calls[1].completed(false, "", "")
			helpers.assert_eq(asked, { Fixture.APP .. ".previous" })
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq({ answers[1][1], answers[1][2] }, { false, "previous_backup_occupied" })
		end)
	end)
end)

helpers.describe("release arming: a dispatch that could not start", function()
	for _, case in ipairs({
		{ label = "refused", run = function() return false end,
			line = "The app replacement arming request could not start." },
		{ label = "truthy", run = function() return 1 end,
			line = "The app replacement arming request could not start." },
		{ label = "raised", run = function() error("no shell", 0) end,
			line = "The app replacement arming dispatch threw: no shell." },
	}) do
		helpers.it("says the replacement could not start and ignores late answers (" .. case.label .. ")", function()
			with_installer({}, function(Installer, _, lines)
				local admitted, reason, calls, answers = arm(Installer, case.run)
				helpers.assert_eq({ admitted, reason }, { false, "the replacement could not start" })
				calls[1].completed(true, "ARMED", "")
				helpers.assert_eq(#answers, 0)
				logged(lines, "error", { case.line })
			end)
		end)
	end
end)

--- Runs the detach script with a fake launcher that prints `printed` on fd 3.
local function detach(script, printed)
	local root = helpers.temp_dir() .. "/ergopti-detach-" .. tostring(os.time()) .. "-" .. tostring(math.random(1e9))
	local app = root .. "/" .. APP_NAME .. ".app"
	assert(os.execute("mkdir -p '" .. app .. "/Contents/MacOS'"))
	local launcher = assert(io.open(app .. "/Contents/MacOS/" .. APP_NAME, "wb"))
	launcher:write("#!/bin/sh\nprintf '%s\\n' \"$@\" >'" .. root .. "/argv'\necho logged\n"
		.. "printf '" .. printed .. "' >&3\n")
	launcher:close()
	assert(os.execute("chmod +x '" .. app .. "/Contents/MacOS/" .. APP_NAME .. "'"))
	local runner = assert(io.open(root .. "/detach.sh", "wb"))
	runner:write(script)
	runner:close()
	local pipe = assert(io.popen("sh '" .. root .. "/detach.sh' SWAP 77 '" .. app .. "' STAGED PREVIOUS '"
		.. root .. "/swap.log' 2>&1; echo \"status=$?\""))
	local output = pipe:read("*a")
	pipe:close()
	local function read(name)
		local handle = io.open(root .. "/" .. name, "rb")
		local text = handle and handle:read("*a") or ""
		if handle then handle:close() end
		return text
	end
	local argv, log = read("argv"), read("swap.log")
	os.execute("rm -rf '" .. root .. "'")
	return output, argv, log, app
end

helpers.describe("release arming: the detach script under /bin/sh", function()
	--- The script text the installer hands to /bin/sh.
	local function script()
		local text
		with_installer({}, function(Installer)
			local _, _, calls = arm(Installer)
			text = calls[1].args[2]
		end)
		return text
	end

	helpers.it("starts the launcher's locked swap with every value and forwards its receipt", function()
		local output, argv, log, app = detach(script(), "ARMED\\n")
		helpers.assert_eq(output, "ARMED\nstatus=0\n")
		helpers.assert_eq(argv, "--release-rename\nlock\n" .. app .. "\nSWAP\n77\nSTAGED\nPREVIOUS\n")
		helpers.assert_eq(log, "logged\n", "the swap's output goes to its log")
	end)

	for label, printed in pairs({ silent = "", other = "NO\\n", trailing_line = "ARMED\\nmore\\n",
		blank_line = "ARMED\\n\\n", trailing_text = "ARMED\\nmore", unterminated = "ARMED" }) do
		helpers.it("fails without forwarding anything but one exact receipt (" .. label .. ")", function()
			local output = detach(script(), printed)
			helpers.assert_eq(output, "status=1\n")
		end)
	end
end)
