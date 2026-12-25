--- tests/unit/updater/engine/install/test_restarter_edges.lua

--- ==============================================================================
--- MODULE: Restart Identity And Watcher Edges
--- DESCRIPTION:
--- A restart acts only on an identity read whole from the kernel, keeps its
--- token where the user's temporary folder is, and the watcher owes nothing to
--- the environment it inherits: a daemon that did not start is really stopped
--- before the previous installation takes its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Restarter = require("updater.engine.restarter")
local Watch = require("tests.support.updater.watch_scenario")

local quote, read, write = Watch.quote, Watch.read, Watch.write
local scenario, launcher, watch, cleanup = Watch.scenario, Watch.launcher, Watch.watch, Watch.cleanup

local STAT = "4242 (luajit) S 1 4242 4242 0 -1 4194560 812 0 0 0 3 1 0 0 20 0 1 0 1337\n"
local BOOT_ID = "01234567-89ab-cdef-0123-456789abcdef"

--- Runs fn while io.open answers path with handle (false: it cannot be opened).
local function with_file(path, handle, fn)
	local real = io.open
	io.open = function(asked, ...)
		if asked ~= path then return real(asked, ...) end
		return handle or nil
	end
	local ok, detail = pcall(fn)
	io.open = real
	if not ok then error(detail, 0) end
end

local function text_file(text, closed)
	return { read = function() return text end, close = function() return closed end }
end

helpers.describe("restart identity", function()
	helpers.it("(restart-identity) only a whole positive process id has a start time", function()
		helpers.assert_eq(Restarter.process_start_time(1, STAT), "1337")
		for _, pid in ipairs({ 0, -1, 1.5, "4242" }) do
			helpers.assert_nil(Restarter.process_start_time(pid, STAT), tostring(pid))
		end
		helpers.assert_nil(Restarter.process_start_time(1, 7))
		helpers.assert_nil(Restarter.process_start_time(1, "no command name"))
		helpers.assert_nil(Restarter.process_start_time(1, (STAT:gsub("1337", "13x7"))))
	end)

	helpers.it("(restart-identity) a boot id is the kernel's whole form", function()
		helpers.assert_eq(Restarter.boot_id(BOOT_ID:upper() .. "\n"), BOOT_ID)
		for _, text in ipairs({ 7, "ab", BOOT_ID .. "0", "-" .. BOOT_ID }) do
			helpers.assert_nil(Restarter.boot_id(text), tostring(text))
		end
	end)

	helpers.it("(restart-identity) a cgroup is read from the kernel, whole or not at all", function()
		local unit = "0::/user.slice/" .. Restarter.UNIT .. "\n"
		with_file("/proc/self/cgroup", text_file(unit, true), function()
			helpers.assert_eq({ Restarter.under_unit() }, { true, Restarter.UNIT })
		end)
		for _, handle in ipairs({ text_file(unit, false), text_file(nil, true), false }) do
			with_file("/proc/self/cgroup", handle, function()
				helpers.assert_nil(Restarter.under_unit())
			end)
		end
		helpers.assert_nil(Restarter.under_unit("\n" .. unit))
		helpers.assert_nil(Restarter.under_unit(unit .. "\n" .. unit))
	end)

	helpers.it("(restart-token) the token folder is in the user's temporary folder", function()
		local real = os.getenv
		local function token(tmpdir, answer)
			local asked
			os.getenv = function(name) if name == "TMPDIR" then return tmpdir end return real(name) end
			local ok, path = pcall(Restarter.allocate_token, function(template)
				asked = template
				if answer == "raise" then error("no space") end
				if answer == nil then return "/made" end
				return answer
			end)
			os.getenv = real
			helpers.assert_true(ok, tostring(path))
			return path, asked and asked:match("^(.*)/[^/]*boot%-ready%.XXXXXX$")
		end
		helpers.assert_eq({ token("/var/x//") }, { "/made/ready", "/var/x" })
		for _, tmpdir in ipairs({ "/", "" }) do
			helpers.assert_eq({ token(tmpdir) }, { "/made/ready", "/tmp" }, "TMPDIR " .. tmpdir)
		end
		helpers.assert_eq({ token(nil) }, { "/made/ready", "/tmp" })
		for _, answer in ipairs({ "", 7, false, "raise" }) do
			helpers.assert_nil((token("/t", answer)), tostring(answer))
		end
	end)

	helpers.it("(restart-relay) a relay is only built for a process whose start is known", function()
		for _, tick in ipairs({ "x", 7, "" }) do
			local ok, reason = pcall(Restarter.relay_command, 4242, "/x", {}, nil, tick)
			helpers.assert_eq(ok, false, tostring(tick))
			helpers.assert_contains(reason, "relay needs the original process start tick")
		end
		local plain = Restarter.relay_command(4242, "/x", {}, nil, "1")
		helpers.assert_nil(plain:find(helpers.program("rm"), 1, true), "no marker, nothing to remove")
	end)
end)

--- Waits until path exists, at most two seconds.
local function appears(path)
	for _ = 1, 40 do
		if read(path) then return true end
		os.execute("sleep 0.05")
	end
	return false
end

local function alive(pid)
	local ok = os.execute("kill -0 " .. pid .. " >/dev/null 2>&1")
	return ok == true or ok == 0
end

--- A launcher whose first run never reports, with a TERM handler of the test's.
local function stubborn(s, on_term)
	local path = s.dir .. "/launcher"
	write(path, table.concat({ "#!/bin/sh", "echo run >> " .. quote(s.runs),
		'[ -n "$ERGOPTI_UPDATER_BOOT_READY" ] || exit 0',
		"echo $$ > " .. quote(s.dir .. "/daemon.pid"),
		"trap " .. quote(on_term) .. " TERM",
		"n=0; while [ $n -lt 200 ]; do sleep 0.05; n=$((n + 1)); done", "" }, "\n"))
	assert(os.execute("chmod +x " .. quote(path)))
	return path
end

helpers.describe("updated daemon that does not start", function()
	helpers.it("(update-stop) it is asked to stop and given time to finish", function()
		local s = scenario({})
		local done = s.dir .. "/cleaned"
		watch("relay", s, { stubborn(s, "sleep 0.5; echo ok > " .. quote(done) .. "; exit 0") })
		helpers.assert_eq(read(done), "ok\n", read(s.log))
		helpers.assert_eq(read(s.root .. "/marker"), "old")
		cleanup(s)
	end)

	helpers.it("(update-stop) one that ignores the request is killed", function()
		local s = scenario({})
		watch("relay", s, { stubborn(s, "") })
		local pid = assert(read(s.dir .. "/daemon.pid")):match("%d+")
		os.execute("sleep 0.2")
		helpers.assert_true(not alive(pid), "the daemon that did not start still runs")
		cleanup(s)
	end)

end)

helpers.describe("update watcher inputs", function()
	helpers.it("(update-environment) inherited variables neither fail a healthy start nor name victims", function()
		local setenv = "failure=inherited ready_ticks=600 successor=1 launched=1 "
		local s = scenario({})
		local command = Restarter.watch_command("relay", { root = s.root, token = s.token, log = s.log },
			{ launcher(s, "self") })
		os.execute(setenv .. command .. " >/dev/null 2>&1")
		helpers.assert_eq(read(s.root .. "/marker"), "new", read(s.log))
		helpers.assert_contains(read(s.log) or "", "reported a healthy start")
		cleanup(s)
	end)

	helpers.it("(update-environment) a rollback under systemd signals no inherited pid", function()
		local s = scenario({})
		assert(os.execute("mkdir -p " .. quote(s.dir .. "/bin")))
		write(s.dir .. "/bin/systemctl", "#!/bin/sh\n")
		assert(os.execute("chmod +x " .. quote(s.dir .. "/bin/systemctl")))
		local victim = s.dir .. "/victim.pid"
		os.execute("sleep 20 >/dev/null 2>&1 & echo $! > " .. quote(victim))
		local pid = assert(read(victim)):match("%d+")
		Watch.with_program("systemctl", s.dir .. "/bin/systemctl", function()
			local original = Restarter.WATCH_SCRIPT
			Restarter.WATCH_SCRIPT = original:gsub('%-gt %d+ %]; then failure', "-gt 5 ]; then failure")
			local command = Restarter.watch_command("systemd", { root = s.root, token = s.token, log = s.log },
				{ Restarter.UNIT })
			Restarter.WATCH_SCRIPT = original
			os.execute("successor=" .. pid .. " launched=" .. pid .. " " .. command .. " >/dev/null 2>&1")
		end)
		helpers.assert_eq(read(s.root .. "/marker"), "old")
		helpers.assert_true(alive(pid), "a process the watcher never started was signalled")
		os.execute("kill " .. pid)
		cleanup(s)
	end)

	helpers.it("(update-no-backup) without a previous installation the new one stays and is started", function()
		local s = scenario({})
		assert(os.execute("rm -rf " .. quote(s.root .. ".old")))
		watch("relay", s, { launcher(s, nil) })
		helpers.assert_eq(read(s.root .. "/marker"), "new")
		helpers.assert_eq(Watch.runs(s), 2, "the watched start, then the plain one")
		helpers.assert_contains(read(s.log) or "", "could not be moved aside; the previous installation stays at "
			.. s.root .. ".old.")
		helpers.assert_true((read(s.log) or ""):match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ ") ~= nil, "each line is dated")
		cleanup(s)
	end)

	helpers.it("(update-launch) a relay passes the daemon's arguments to the watched and the restored start", function()
		local s = scenario({})
		local path = s.dir .. "/launcher"
		write(path, "#!/bin/sh\necho \"$*\" >> " .. quote(s.runs) .. "\n")
		assert(os.execute("chmod +x " .. quote(path)))
		local original = Restarter.WATCH_SCRIPT
		Restarter.WATCH_SCRIPT = original:gsub('%-gt %d+ %]; then failure', "-gt 5 ]; then failure")
		local command = Restarter.relay_command(999999999, path, { "--tray", "two words" }, nil, "1",
			{ root = s.root, token = s.token, log = s.log })
		Restarter.WATCH_SCRIPT = original
		os.execute(command)
		for _ = 1, 100 do
			if select(2, (read(s.runs) or ""):gsub("\n", "")) >= 2 then break end
			os.execute("sleep 0.05")
		end
		helpers.assert_eq(read(s.runs), "--tray two words\n--tray two words\n", read(s.log))
		cleanup(s)
	end)
end)

helpers.describe("Flatpak restart patience", function()
	helpers.it("(restart-flatpak) waits a hundred ticks for the portal before it gives up", function()
		local s = scenario({})
		assert(os.execute("mkdir -p " .. quote(s.dir .. "/bin")))
		local slept = s.dir .. "/slept"
		write(s.dir .. "/bin/sleep", "#!/bin/sh\necho . >> " .. quote(slept) .. "\n")
		write(s.dir .. "/bin/flatpak-spawn", "#!/bin/sh\n")
		assert(os.execute("chmod +x " .. quote(s.dir .. "/bin/sleep") .. " " .. quote(s.dir .. "/bin/flatpak-spawn")))
		local command, ok
		Watch.with_program("sleep", s.dir .. "/bin/sleep", function()
			Watch.with_program("flatpak-spawn", s.dir .. "/bin/flatpak-spawn", function()
				command = Restarter.flatpak_relay_command(s.dir .. "/gate", "/x", {}, s.dir .. "/cancel")
			end)
		end)
		ok = os.execute(command)
		helpers.assert_true(ok ~= true and ok ~= 0, "a portal that starts nothing is a refusal")
		helpers.assert_eq(select(2, read(slept):gsub("%.\n", "")), 100)
		helpers.assert_true(appears(s.dir .. "/cancel"), "the late instance is told not to start")
		cleanup(s)
	end)
end)
