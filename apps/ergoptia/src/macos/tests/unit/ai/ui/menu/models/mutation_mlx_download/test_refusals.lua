--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_refusals.lua

--- ==============================================================================
--- MODULE: MLX Download Refusals
--- DESCRIPTION:
--- Refuses one step of the launch at a time (network policy, script files,
--- session, tasks, timers, PID record) and checks the reason the caller receives,
--- the notice, and that nothing started before stays behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.mlx_download_world")
local events = require("tests.support.ai.models_mutation.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local SESSION = world_support.SESSION
local PY = world_support.PY
local SH = world_support.SH

--- Requests a download whose given event is refused, and checks the outcome.
--- @param hook string Event to refuse.
--- @param refusal string|function Refusal.
--- @param reason string Reason the caller receives.
--- @return string journal
local function refused(hook, refusal, reason)
	local journal
	run({}, function(world)
		world.on[hook] = refusal
		local label = hook .. " " .. tostring(refusal)
		eq(world.pull(), false, label)
		journal = table.concat(world.take(), "\n")
		local cancels = {}
		for found in journal:gmatch("cancelled ([^\n]*)") do cancels[#cancels + 1] = found end
		eq(table.concat(cancels, ","), reason, label)
		eq(world.slots(), "download=free tail=free", label)
		eq(world.armed(), "", label)
		world.on[hook] = nil
		eq(world.pull(), true, label .. ": the slot is free again")
	end)
	return journal
end





-- ======================================
-- ======================================
-- ======= 1/ Before the Launcher =======
-- ======================================
-- ======================================

helpers.describe("MLX download preparation refusals", function()
	helpers.it("starts nothing without a network policy", function()
		for _, case in ipairs({
			{ prelude = function() return nil, "policy missing" end },
			{ transport = function() return nil, "override unreadable" end },
			{ prelude = function() return nil, nil end },
		}) do
			run({}, function(world)
				for hook, answer in pairs(case) do world.on[hook] = answer end
				eq(world.pull(), false)
				local journal = world.take()
				eq(journal[1], "log error: The MLX model download cannot start: "
					.. (case.transport and "override unreadable"
						or select(2, case.prelude()) or "MLX native network directory quotation refused") .. ".")
				eq(table.concat(journal, "\n", 2), "icon reset\ncancelled network_policy_missing")
			end)
		end
	end)

	helpers.it("asks the network policy for the MLX wrapper", function()
		run({}, function(world)
			world.pull()
			helpers.assert_contains(world.files[SH], "\necho prelude MLX\n")
		end)
	end)

	helpers.it("says when the Python script cannot be opened or written", function()
		run({}, function(world)
			world.on["open " .. PY .. " w"] = "nil"
			world.pull()
			world.expect({
				"open /tmp/hs_mlx_dl_4321.py w",
				"log error: MLX Python downloader open was refused: nil.",
				"notify <mlx.write_py_failed> | nil | error",
				"icon reset",
				"cancelled python_file_open_failed",
			})
		end)
		for _, refusal in ipairs({ "false", "raise" }) do
			refused("open " .. PY .. " w", refusal, "python_file_open_failed")
		end
		for _, step in ipairs({ "write " .. PY, "close " .. PY .. " w" }) do
			for _, refusal in ipairs({ "nil", "false", "raise" }) do
				local journal = refused(step, refusal, "python_file_write_failed")
				helpers.assert_contains(journal, "\nnotify <mlx.write_py_failed> | nil | error\n")
				eq(journal:find(SH, 1, true), nil, "no launcher is written after it")
			end
		end
	end)

	helpers.it("says when the launcher script cannot be opened or written", function()
		run({}, function(world)
			world.on["open " .. SH .. " w"] = "nil"
			world.pull()
			world.expect({
				"open /tmp/hs_mlx_dl_4321.py w",
				"open /tmp/hs_mlx_dl_4321.sh w",
				"log error: MLX launcher script open was refused: nil.",
				"notify <mlx.write_sh_failed> | nil | error",
				"icon reset",
				"cancelled launcher_file_open_failed",
			})
		end)
		for _, step in ipairs({ "write " .. SH, "close " .. SH .. " w" }) do
			for _, refusal in ipairs({ "nil", "false", "raise" }) do
				local journal = refused(step, refusal, "launcher_file_write_failed")
				helpers.assert_contains(journal, "\nnotify <mlx.write_sh_failed> | nil | error\n")
				eq(journal:find("chmod", 1, true), nil, "no refused launcher becomes executable")
			end
		end
	end)
end)

helpers.describe("MLX download preparation refusals, part 2", function()
	helpers.it("logs a refused write once, then stops writing", function()
		run({}, function(world)
			local writes, closes = 0, 0
			world.on["write " .. PY] = function(handle)
				writes = writes + 1
				if writes == 2 then return nil end
				return handle
			end
			world.on["close " .. PY .. " w"] = function()
				closes = closes + 1
				return true
			end
			world.pull()
			eq(writes, 2)
			eq(closes, 1, "the refused file is still closed")
			world.expect({
				"open /tmp/hs_mlx_dl_4321.py w",
				"log error: MLX Python downloader write was refused: nil.",
				"notify <mlx.write_py_failed> | nil | error",
				"icon reset",
				"cancelled python_file_write_failed",
			})
		end)
		run({}, function(world)
			world.on["close " .. PY .. " w"] = "raise"
			world.pull()
			world.expect({
				"open /tmp/hs_mlx_dl_4321.py w",
				"log error: Callback 'MLX Python downloader close' raised.",
				"log error: MLX Python downloader close was refused: injected refusal at close /tmp/hs_mlx_dl_4321.py w.",
				"notify <mlx.write_py_failed> | nil | error",
				"icon reset",
				"cancelled python_file_write_failed",
			})
		end)
	end)

	helpers.it("needs an executable launcher", function()
		for _, refusal in ipairs({ "nil", "false", "raise", function() return 1 end }) do
			refused("exec chmod +x " .. SH, refusal, "launcher_chmod_failed")
		end
		run({}, function(world)
			world.on["exec chmod +x " .. SH] = function() return 0 end
			eq(world.pull(), true, "an older shell answers zero")
		end)
	end)

	helpers.it("publishes the session whole or not at all", function()
		local candidate = SESSION .. ".candidate"
		for _, step in ipairs({ "write " .. candidate, "close " .. candidate .. " w", "open " .. candidate .. " w",
			"rename " .. candidate .. " -> " .. SESSION }) do
			for _, refusal in ipairs({ "nil", "false", "raise" }) do
				local journal = refused(step, refusal, "session_write_failed")
				helpers.assert_contains(journal, "\nremove " .. candidate .. "\nicon reset\n")
				eq(journal:find("window show", 1, true), nil)
			end
		end
	end)

	helpers.it("names each boundary of a refused session", function()
		run({}, function(world)
			world.on["write " .. SESSION .. ".candidate"] = "raise"
			world.pull()
			eq(world.labels[#world.labels - 4], "MLX download session candidate write")
			helpers.assert_contains(table.concat(world.labels, "\n"), "\nMLX download session candidate cleanup\n")
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: MLX download session candidate write was refused: "
				.. "injected refusal at write " .. SESSION .. ".candidate.")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Launcher Task =======
-- ================================
-- ================================

helpers.describe("MLX download launcher task refusals", function()
	helpers.it("reports a launcher that cannot be constructed", function()
		local hook = "task new MLX detached download launcher | " .. SH
		run({}, function(world)
			world.on[hook] = "nil"
			eq(world.pull(), false)
			local journal = world.take()
			eq(table.concat(journal, "\n", 8), table.concat({
				"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error",
				"icon reset",
				"cancelled launcher_construction_failed",
				"open /tmp/hs_mlx_active_download.json r",
				"remove /tmp/hs_mlx_active_download.json",
			}, "\n"))
		end)
		refused(hook, "raise", "launcher_construction_failed")
	end)

	helpers.it("reports a launcher that did not start", function()
		run({}, function(world)
			world.on["task start launcher | MLX detached download launcher"] = function()
				world.task("launcher").running = false
				return false
			end
			world.on["task terminate launcher"] = function()
				world.task("launcher").running = false
				return true
			end
			eq(world.pull(), false)
			local journal = world.take()
			eq(table.concat(journal, "\n", 9), table.concat({
				"task start launcher | MLX detached download launcher",
				"task terminate launcher",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error",
				"icon reset",
				"cancelled launcher_start_refused",
				"open /tmp/hs_mlx_active_download.json r",
				"remove /tmp/hs_mlx_active_download.json",
			}, "\n"))
			eq(world.slots(), "download=free tail=free")
			eq(world.pull(), false, "the slot was released, the second start is refused too")
			helpers.assert_contains(table.concat(world.take(), "\n"), "cancelled launcher_start_refused")
		end)
	end)

	helpers.it("needs a launcher that runs after its start", function()
		run({}, function(world)
			world.on["running launcher"] = function() return false end
			eq(world.pull(), false)
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("terminate", 1, true), nil, "a stopped task needs no signal")
			helpers.assert_contains(journal, "cancelled launcher_start_refused")
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.on["running launcher"] = "raise"
			eq(world.pull(), false)
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "log error: MLX detached download launcher post-start "
				.. "running-state probe was inconclusive: injected refusal at running launcher.\n"
				.. "task terminate launcher\n")
			helpers.assert_contains(journal, "cancelled launcher_start_refused")
			eq(world.slots(), "download=launcher tail=free", "an unproven stop keeps the slot")
			world.task("launcher").finish(15, "", "")
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)

helpers.describe("MLX download launcher task refusals, part 2", function()
	helpers.it("keeps the output of a launcher that ends while it is being started", function()
		run({}, function(world)
			world.on["task start launcher | MLX detached download launcher"] = function()
				local launcher = world.task("launcher")
				eq(launcher.emit("one\n__DLPID__:4242\n", ""), true)
				eq(launcher.emit("two\n", ""), true)
				eq(launcher.finish(0, "", ""), true)
				eq(launcher.finish(9, "", ""), true, "a second completion is ignored")
				eq(launcher.emit("three\n", ""), false, "no output follows the end")
				world.event("start returns")
				return true
			end
			eq(world.pull(), true)
			local journal = table.concat(world.take(), "\n")
			eq(journal:sub((journal:find("start returns", 1, true))), table.concat({
				"start returns",
				"window update 0 | 0 | 1000000000 | one\n | nil",
				"window update 0 | 0 | 1000000000 | two\n | nil",
				"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
				"task start tail | MLX download log tail",
				"timer arm 3",
				"timer arm 30",
			}, "\n"))
			eq(world.slots(), "download=free tail=tail")
		end)
	end)

	helpers.it("reports a launcher that failed while it was being started", function()
		run({}, function(world)
			world.on["task start launcher | MLX detached download launcher"] = function()
				world.task("launcher").finish(10, "no python\n", "")
				return true
			end
			eq(world.pull(), false)
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"(exit=10, step=interpreter_missing, cause=exit, pid=missing, sentinel in final output=no): no python.")
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.on["task start launcher | MLX detached download launcher"] = function()
				world.task("launcher").finish(0, "", "")
				return false
			end
			eq(world.pull(), false, "a refused start stays refused after an early end")
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("terminate", 1, true), nil, "an ended task needs no signal")
			helpers.assert_contains(journal, "cancelled launcher_start_refused")
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("ends the download when buffered output finds a stale request", function()
		run({}, function(world)
			world.on["task start launcher | MLX detached download launcher"] = function()
				world.task("launcher").emit("one\n", "")
				world.task("launcher").emit("two\n", "")
				return true
			end
			world.on["window update 0 | 0 | 1000000000 | one\n | nil"] = function() world.current = false end
			eq(world.pull(), false)
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "cancelled stale")
			eq(journal:find("two", 1, true), nil)
		end)
	end)

	helpers.it("ignores the output of a launcher whose start was refused", function()
		run({}, function(world)
			world.on["running launcher"] = "raise"
			world.pull()
			world.take()
			eq(world.task("launcher").emit("late\n", ""), false)
			world.expect({})
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ PID Record =======
-- =============================
-- =============================

helpers.describe("MLX download PID record", function()
	helpers.it("ends the download when the PID cannot be recorded", function()
		local candidate = SESSION .. ".candidate"
		local cases = {
			{ "open " .. SESSION .. " r", { "nil", "raise" } },
			{ "content " .. SESSION .. " *a", { "nil", "raise" } },
			{ "close " .. SESSION .. " r", { "nil", "false", "raise" } },
			{ "decode", { "nil", "raise", function(value) return value, "partial" end, function() return 7 end,
				function(value)
					value.log_path = "/tmp/hs_mlx_dl_9999.log"
					return value
				end } },
			{ "encode", { "nil", "raise" } },
			{ "write " .. candidate, { "nil" } },
			{ "rename " .. candidate .. " -> " .. SESSION, { "nil" } },
		}
		for _, case in ipairs(cases) do
			for _, refusal in ipairs(case[2]) do
				run({}, function(world)
					world.pull()
					world.take()
					world.once(case[1], refusal)
					local label = case[1] .. " " .. tostring(refusal)
					eq(world.task("launcher").emit("__DLPID__:4242\n", ""), false, label)
					local journal = table.concat(world.take(), "\n")
					helpers.assert_contains(journal, "cancelled session_pid_write_failed\n", label)
					helpers.assert_contains(journal, "signal TERM pid=4242", label)
				end)
			end
		end
	end)

	helpers.it("ends the download when only the final output names an unrecordable PID", function()
		run({}, function(world)
			world.pull()
			world.once("encode", "nil")
			world.take()
			eq(world.task("launcher").finish(0, "__DLPID__:4242\n", ""), false)
			world.expect({
				"open /tmp/hs_mlx_active_download.json r",
				"icon reset",
				"cancelled session_pid_write_failed",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("arms the cleanup of a PID it can no longer record", function()
		run({}, function(world)
			world.pull()
			world.window.on_cancel()
			world.once("encode", "nil")
			world.take()
			eq(world.task("launcher").emit("__DLPID__:4242\n", ""), false)
			world.expect({
				"open /tmp/hs_mlx_active_download.json r",
				"timer arm 0.25",
			})
		end)
	end)
end)
