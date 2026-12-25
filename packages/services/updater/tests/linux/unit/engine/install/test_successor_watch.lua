--- tests/unit/updater/engine/install/test_successor_watch.lua

--- ==============================================================================
--- MODULE: Updated daemon start watch (linux-update-successor-ready)
--- DESCRIPTION:
--- After an update the Linux restart only smoked the wrapper and asked systemd
--- or a relay to start the new daemon; nothing checked that it came up. The
--- Windows swap keeps a new build only once it signals boot-ready and survives
--- a probation. The watcher must keep an installation whose daemon reports its
--- pid and lives on, and otherwise stop it, move it aside, put the previous
--- installation back and start that one; a Quit or a refused restart must
--- never trigger that rollback.
--- ==============================================================================

local helpers = require("tests.helpers")
local Restarter = require("updater.engine.restarter")
local COMMAND = require("updater.engine.public_names").COMMAND

local UNIT_CGROUP = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/" .. COMMAND .. ".service\n"

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

--- Builds an installation root, its previous copy and a fresh token.
--- @param opts table { reporter? } whether the new tree carries the boot reporter.
--- @return table scenario
local function scenario(opts)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p " .. quote(dir .. "/install/linux/updater/engine") .. " " .. quote(dir .. "/install.old")))
	write(dir .. "/install/marker", "new")
	write(dir .. "/install.old/marker", "old")
	if opts.reporter ~= false then write(dir .. "/install/linux/updater/engine/boot_ready.lua", "-- reporter\n") end
	local token = Restarter.allocate_token()
	assert(token, "a token folder must be allocated")
	return { dir = dir, root = dir .. "/install", token = token, log = dir .. "/watch.log", runs = dir .. "/runs" }
end

--- Writes a stand-in launcher: it records each run and reports pid to the token or stays silent.
--- @param s table Scenario.
--- @param report string|nil "self", a literal pid, or nil for none.
--- @return string path
local function launcher(s, report)
	local path = s.dir .. "/launcher"
	local lines = { "#!/bin/sh", "echo run >> " .. quote(s.runs) }
	if report == "self" then
		lines[#lines + 1] = 'if [ -n "$ERGOPTI_UPDATER_BOOT_READY" ]; then echo $$ > "$ERGOPTI_UPDATER_BOOT_READY.tmp"; mv "$ERGOPTI_UPDATER_BOOT_READY.tmp" "$ERGOPTI_UPDATER_BOOT_READY"; fi'
		lines[#lines + 1] = "echo $$ > " .. quote(s.dir .. "/daemon.pid")
		lines[#lines + 1] = "exec sleep 3"
	elseif report then
		lines[#lines + 1] = 'if [ -n "$ERGOPTI_UPDATER_BOOT_READY" ]; then echo ' .. report .. ' > "$ERGOPTI_UPDATER_BOOT_READY"; fi'
	end
	write(path, table.concat(lines, "\n") .. "\n")
	assert(os.execute("chmod +x " .. quote(path)))
	return path
end

--- Runs the watcher with a short wait so a silent daemon fails fast.
--- @param mode string "relay" or "systemd".
--- @param s table Scenario.
--- @param tail table Launcher argv (relay) or unit (systemd).
--- @return boolean exited_zero
local function watch(mode, s, tail)
	local original = Restarter.WATCH_SCRIPT
	Restarter.WATCH_SCRIPT = original:gsub('%[ "%$ready_ticks" %-gt %d+ %]', '[ "$ready_ticks" -gt 5 ]')
	local command = Restarter.watch_command(mode, { root = s.root, token = s.token, log = s.log }, tail)
	Restarter.WATCH_SCRIPT = original
	local ok = os.execute(command .. " >/dev/null 2>&1")
	return ok == true or ok == 0
end

--- Runs fn while the trusted resolver names a private stand-in for one program.
--- @param name string Program name, such as "systemctl".
--- @param stand_in string Absolute path of the private executable.
--- @param fn function
local function with_program(name, stand_in, fn)
	local resolver = require("core.process.engine.system_commands")
	local path = resolver.path
	resolver.path = function(asked) if asked == name then return stand_in end; return path(asked) end
	local ok, err = pcall(fn)
	resolver.path = path
	if not ok then error(err, 0) end
end

local function runs(s)
	local _, count = (read(s.runs) or ""):gsub("run\n", "")
	return count
end

local function cleanup(s)
	local pid = (read(s.dir .. "/daemon.pid") or ""):match("^(%d+)")
	if pid then os.execute("kill " .. pid .. " >/dev/null 2>&1") end
	os.execute("rm -rf " .. quote(s.dir) .. " " .. quote((s.token:gsub("/ready$", ""))))
end

helpers.describe("updated daemon start watch (linux-update-successor-ready)", function()
	helpers.it("(update-successor-watch) keeps the installation once the daemon reports ready and survives the probation", function()
		local s = scenario({})
		local ok = watch("relay", s, { launcher(s, "self") })
		helpers.assert_eq(ok, true, tostring(read(s.log)))
		helpers.assert_eq(read(s.root .. "/marker"), "new")
		helpers.assert_eq(read(s.root .. ".old/marker"), "old", "the previous installation stays as the backup")
		helpers.assert_eq(runs(s), 1)
		helpers.assert_contains(read(s.log) or "", "reported a healthy start")
		helpers.assert_nil(read(s.token), "the token folder is removed once decided")
		cleanup(s)
	end)

	helpers.it("(update-successor-watch) puts the previous installation back and starts it when the daemon never reports", function()
		local s = scenario({})
		watch("relay", s, { launcher(s, nil) })
		helpers.assert_eq(read(s.root .. "/marker"), "old", "the previous installation is back")
		local log = read(s.log) or ""
		local failed = log:match("the new one is at (%S+)%.\n")
		helpers.assert_true(failed ~= nil, log)
		helpers.assert_eq(read(failed .. "/marker"), "new", "the build that did not start is kept aside")
		helpers.assert_contains(log, "did not start (no boot report)")
		helpers.assert_eq(runs(s), 2, "the new launcher, then the previous one in its place")
		cleanup(s)
	end)

	-- Every failed start used to leave its whole build aside, one more per failure.
	helpers.it("(update-failed-latest) keeps only the latest build that did not start and deletes earlier ones", function()
		local s = scenario({})
		local older = s.root .. ".failed-12345"
		assert(os.execute("mkdir -p " .. quote(older)))
		write(older .. "/marker", "older")
		watch("relay", s, { launcher(s, nil) })
		local log = read(s.log) or ""
		local failed = log:match("the new one is at (%S+)%.\n")
		helpers.assert_true(failed ~= nil, log)
		helpers.assert_eq(read(failed .. "/marker"), "new", "the latest failed build is kept")
		helpers.assert_nil(read(older .. "/marker"), "an earlier failed build is deleted")
		helpers.assert_contains(log, "The earlier failed build " .. older .. " is removed.")
		cleanup(s)
	end)

	helpers.it("(update-successor-watch) rolls back a daemon that quits during the probation or reports garbage", function()
		for _, case in ipairs({ { "999999999", "quit during the probation" }, { "x1", "an invalid boot report" } }) do
			local s = scenario({})
			watch("relay", s, { launcher(s, case[1]) })
			helpers.assert_eq(read(s.root .. "/marker"), "old", case[2])
			helpers.assert_contains(read(s.log) or "", case[2])
			cleanup(s)
		end
	end)

	helpers.it("(update-quit-kept) keeps the update and starts nothing when the new daemon is quit before it reports", function()
		local s = scenario({})
		helpers.assert_true(watch("relay", s, { launcher(s, "quit") }), "a Quit is no failed start")
		helpers.assert_eq(read(s.root .. "/marker"), "new", "the update stays installed")
		helpers.assert_eq(runs(s), 1, "the previous daemon is not started")
		helpers.assert_contains(read(s.log) or "", "quit before it reported ready")
		cleanup(s)
	end)

	helpers.it("(update-quit-kept) keeps the update when the new daemon is quit during its probation", function()
		local s = scenario({})
		local path = s.dir .. "/launcher"
		write(path, table.concat({ "#!/bin/sh", "echo run >> " .. quote(s.runs), "[ -n \"$ERGOPTI_UPDATER_BOOT_READY\" ] || exit 0",
			'echo $$ > "$ERGOPTI_UPDATER_BOOT_READY.tmp"; mv "$ERGOPTI_UPDATER_BOOT_READY.tmp" "$ERGOPTI_UPDATER_BOOT_READY"',
			"sleep 0.2",
			'echo quit > "$ERGOPTI_UPDATER_BOOT_READY.tmp"; mv "$ERGOPTI_UPDATER_BOOT_READY.tmp" "$ERGOPTI_UPDATER_BOOT_READY"',
			"" }, "\n"))
		assert(os.execute("chmod +x " .. quote(path)))
		helpers.assert_true(watch("relay", s, { path }), "a Quit is no failed start")
		helpers.assert_eq(read(s.root .. "/marker"), "new", "the update stays installed")
		helpers.assert_eq(runs(s), 1, "the previous daemon is not started")
		helpers.assert_contains(read(s.log) or "", "quit during its probation")
		cleanup(s)
	end)

	helpers.it("(update-successor-watch) only starts an installation that predates the boot reporter", function()
		local s = scenario({ reporter = false })
		watch("relay", s, { launcher(s, nil) })
		helpers.assert_eq(read(s.root .. "/marker"), "new", "an older release cannot report and is kept as before")
		helpers.assert_eq(runs(s), 1)
		cleanup(s)
	end)

	--- An AppImage scenario: the root is one executable file (the stand-in "AppImage") whose
	--- previous version is its <file>.old hard link, as appimage_update.commit leaves it.
	local function image_scenario()
		local s = scenario({ reporter = false })
		os.execute("rm -rf " .. quote(s.root) .. " " .. quote(s.root .. ".old"))
		return s
	end
	local function install_image(s, report_new)
		-- The old image: reports nothing, records a run. The new one: the given behaviour.
		local old = launcher(s, "self")
		os.execute("mv " .. quote(old) .. " " .. quote(s.root .. ".old.src") .. " && ln " .. quote(s.root .. ".old.src") .. " " .. quote(s.root .. ".old"))
		os.execute("rm -f " .. quote(s.root .. ".old.src"))
		write(s.root, "#!/bin/sh\necho run >> " .. quote(s.runs) .. "\necho new-image > " .. quote(s.dir .. "/which") .. "\n"
			.. (report_new and 'if [ -n "$ERGOPTI_UPDATER_BOOT_READY" ]; then echo $$ > "$ERGOPTI_UPDATER_BOOT_READY.tmp"; mv "$ERGOPTI_UPDATER_BOOT_READY.tmp" "$ERGOPTI_UPDATER_BOOT_READY"; fi\nexec sleep 3\n' or ""))
		assert(os.execute("chmod +x " .. quote(s.root)))
	end

	helpers.it("(appimage-restart-watch) keeps a new AppImage that reports a healthy start", function()
		local s = image_scenario()
		install_image(s, true)
		helpers.assert_true(watch("relay", s, { s.root }), tostring(read(s.log)))
		helpers.assert_eq(read(s.dir .. "/which"), "new-image\n", "the new file ran")
		helpers.assert_true((read(s.root) or ""):find("new-image", 1, true) ~= nil, "the new file stays in place")
		helpers.assert_true(read(s.root .. ".old") ~= nil, "the previous file stays as the backup")
		helpers.assert_contains(read(s.log) or "", "reported a healthy start")
		cleanup(s)
	end)

	helpers.it("(appimage-restart-watch) puts <file>.old back and starts it when the new AppImage never reports", function()
		local s = image_scenario()
		install_image(s, false)
		watch("relay", s, { s.root })
		helpers.assert_true((read(s.root) or ""):find("new-image", 1, true) == nil, "the previous AppImage is back at the user's path")
		helpers.assert_nil(read(s.root .. ".old"), "the backup became the file again")
		local log = read(s.log) or ""
		local failed = log:match("the new one is at (%S+)%.\n")
		helpers.assert_true(failed ~= nil, log)
		helpers.assert_true((read(failed) or ""):find("new-image", 1, true) ~= nil, "the failed file is kept aside")
		helpers.assert_eq(runs(s), 2, "the new file, then the previous one in its place")
		cleanup(s)
	end)

	helpers.it("(appimage-restart-watch) the daemon relaunches $APPIMAGE under the watcher", function()
		local image = "/home/user/Apps/Ergoptia-x86_64.AppImage"
		local ran = {}
		local how = Restarter.restart({ wrapper = image, args = { "--tray" }, cgroup = "0::/user.slice/session-2.scope\n",
			successor = { root = image, log = "/tmp/watch.log" }, run = function(cmd) ran[#ran + 1] = cmd; return true end })
		helpers.assert_eq(how, "relay")
		helpers.assert_eq(#ran, 1, table.concat(ran, "\n"))
		helpers.assert_contains(ran[1], "update-watch relay", "the relaunch is watched")
		helpers.assert_contains(ran[1], image, "the relaunched file is the AppImage itself")
		helpers.assert_contains(ran[1], "ergopti-boot-ready", "the watcher hands the new file its boot token")
	end)

	helpers.it("(update-successor-watch) under systemd, stops the unit, restores and starts it again", function()
		local s = scenario({})
		local calls = s.dir .. "/systemctl.calls"
		assert(os.execute("mkdir -p " .. quote(s.dir .. "/bin")))
		write(s.dir .. "/bin/systemctl", "#!/bin/sh\necho \"$*\" >> " .. quote(calls) .. "\n")
		assert(os.execute("chmod +x " .. quote(s.dir .. "/bin/systemctl")))
		with_program("systemctl", s.dir .. "/bin/systemctl", function() watch("systemd", s, { Restarter.UNIT }) end)
		helpers.assert_eq(read(s.root .. "/marker"), "old")
		helpers.assert_eq(read(calls), "--user stop " .. Restarter.UNIT .. "\n"
			.. "--user unset-environment ERGOPTI_UPDATER_BOOT_READY\n"
			.. "--user start " .. Restarter.UNIT .. "\n")
		cleanup(s)
	end)

	helpers.it("(update-failed-name) hands systemd-run the watcher with every $ escaped", function()
		-- systemd turns `$$` into `$` in a unit's command line: unescaped, the
		-- script's `$root.failed-$$` named every rollback `<root>.failed-$`.
		local ran = {}
		local how = Restarter.restart({ wrapper = "/opt/ergopti/bin/ergopti", args = {}, cgroup = UNIT_CGROUP,
			successor = { root = "/opt/ergo$pti/lib", log = "/tmp/watch.log" },
			run = function(cmd) ran[#ran + 1] = cmd; return true end })
		helpers.assert_eq(how, "systemd")
		Restarter.cancel("systemd", { run = function() return true end })
		local prefix = "/usr/bin/systemd-run --user --collect --quiet --unit='"
		helpers.assert_eq(ran[2]:sub(1, #prefix), prefix)
		local handed = ran[2]:match("^/usr/bin/systemd%-run [^']+'[^']+' (.*)$")
		helpers.assert_true(handed ~= nil, ran[2])
		local token = ran[1]:match("ERGOPTI_UPDATER_BOOT_READY=(.-)'$")
		local expected = Restarter.watch_command("systemd",
			{ root = "/opt/ergo$pti/lib", token = token, log = "/tmp/watch.log" }, { Restarter.UNIT })
		helpers.assert_eq(handed:gsub("%$%$", "$"), expected, "systemd's unescaping must yield the script")
		helpers.assert_true(handed:find("failed-$$$$", 1, true) ~= nil, "the script's own $$ reaches the shell")
	end)

	helpers.it("(update-successor-watch) arms the watcher outside the unit and hands the token through the manager", function()
		local ran = {}
		local how = Restarter.restart({ wrapper = "/opt/ergopti/bin/ergopti", args = {}, cgroup = UNIT_CGROUP,
			successor = { root = "/opt/ergopti/lib", log = "/tmp/watch.log" },
			run = function(cmd) ran[#ran + 1] = cmd; return true end })
		helpers.assert_eq(how, "systemd")
		helpers.assert_eq(#ran, 3, table.concat(ran, "\n"))
		helpers.assert_contains(ran[1], "/usr/bin/systemctl --user set-environment 'ERGOPTI_UPDATER_BOOT_READY=")
		helpers.assert_contains(ran[2], "systemd-run --user --collect --quiet --unit='ergopti-update-watch-")
		helpers.assert_contains(ran[2], "update-watch systemd '/opt/ergopti/lib'")
		helpers.assert_eq(ran[3], Restarter.OWN_UNIT_JOB_PREFIX .. "/usr/bin/systemctl --user --no-block restart " .. Restarter.UNIT)
		-- A Quit replaces the restart: the watcher is stopped first, so it restores nothing.
		local cancelled = {}
		helpers.assert_eq(Restarter.cancel("systemd", { run = function(cmd) cancelled[#cancelled + 1] = cmd; return true end }), true)
		helpers.assert_contains(cancelled[1], "/usr/bin/systemctl --user stop 'ergopti-update-watch-")
		helpers.assert_eq(cancelled[#cancelled], Restarter.OWN_UNIT_JOB_PREFIX .. "/usr/bin/systemctl --user --no-block stop " .. Restarter.UNIT)
	end)

	helpers.it("(update-successor-watch) keeps the watcher when systemd TERMs the restart's own client", function()
		-- systemd stops this unit by TERMing its whole cgroup, the systemctl
		-- client that queued the restart included; the stand-in does just that.
		local s = scenario({})
		assert(os.execute("mkdir -p " .. quote(s.dir .. "/bin")))
		write(s.dir .. "/bin/systemctl", "#!/bin/sh\necho \"$*\" >> " .. quote(s.dir .. "/calls")
			.. "\ncase \"$*\" in *--no-block*) kill -TERM $$ ;; esac\nexit 0\n")
		assert(os.execute("chmod +x " .. quote(s.dir .. "/bin/systemctl")))
		local function run(cmd)
			if cmd:find("systemd-run", 1, true) then return true end
			local ok = os.execute(cmd)
			return ok == true or ok == 0
		end
		local how
		with_program("systemctl", s.dir .. "/bin/systemctl", function()
			how = Restarter.restart({ wrapper = "/opt/ergopti/bin/ergopti", args = {}, cgroup = UNIT_CGROUP,
				successor = { root = s.root, log = s.log }, run = run })
		end)
		helpers.assert_eq(how, "systemd", "a TERMed client still queued the restart")
		helpers.assert_true(not (read(s.dir .. "/calls") or ""):find("unset-environment", 1, true),
			"the watcher must stay armed")
		local stopped
		with_program("systemctl", s.dir .. "/bin/systemctl", function() stopped = Restarter.cancel("systemd", { run = run }) end)
		helpers.assert_eq(stopped, true, "a TERMed stop client still queued the stop")
		cleanup(s)
	end)

	helpers.it("(update-successor-watch) stops the watcher of a restart systemd refused", function()
		local ran = {}
		local how = Restarter.restart({ wrapper = "/opt/ergopti/bin/ergopti", args = {}, cgroup = UNIT_CGROUP,
			successor = { root = "/opt/ergopti/lib", log = "/tmp/watch.log" },
			run = function(cmd) ran[#ran + 1] = cmd; return not cmd:find("restart", 1, true) end })
		helpers.assert_nil(how)
		helpers.assert_contains(ran[4], "/usr/bin/systemctl --user stop 'ergopti-update-watch-")
		helpers.assert_eq(ran[5], "/usr/bin/systemctl --user unset-environment ERGOPTI_UPDATER_BOOT_READY")
	end)

	helpers.it("(update-successor-watch) a relay starts the launcher under the watcher only after an update", function()
		local plain = Restarter.relay_command(42, "/opt/ergopti/bin/ergopti", { "--tray" }, nil, "7")
		helpers.assert_true(plain:find("update-watch", 1, true) == nil, "an ordinary restart is not watched")
		local watched = Restarter.relay_command(42, "/opt/ergopti/bin/ergopti", { "--tray" }, nil, "7",
			{ root = "/opt/ergopti/lib", token = "/tmp/ergopti-boot-ready.abc/ready", log = "/tmp/watch.log" })
		helpers.assert_contains(watched, "update-watch relay")
	end)
end)
