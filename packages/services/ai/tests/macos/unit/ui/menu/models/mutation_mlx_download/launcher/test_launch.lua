--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_launch.lua

--- ==============================================================================
--- MODULE: MLX Download Launch
--- DESCRIPTION:
--- Drives one model download from the request to its live log tail and compares
--- every effect in order: files, session, window, icon, tasks and timers. Each
--- launcher failure names its step, its cause and its output to the user log.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq

--- Ends the launcher with one code and compares what the user is told.
local function failure(plan, code, stdout, stderr, prepare)
	local journal
	run(plan, function(world)
		world.pull()
		if prepare then prepare(world) end
		world.take()
		eq(world.task("launcher").finish(code, stdout, stderr), false)
		journal = world.take()
		eq(world.slots(), "download=free tail=free")
	end)
	return table.concat(journal, "\n")
end

--- Ends the launcher with the admission's refusal code and one report kind.
local function refused_by_network(kind, check)
	run({}, function(world)
		local pushed = {}
		world.pull()
		world.on["admission push"] = function(stderr) pushed[#pushed + 1] = stderr end
		world.on["admission finish"] = function(_, code) return { code = code } end
		world.on["admission report {code=78} | {}"] = function()
			return { kind = kind, message_key = "network." .. kind }
		end
		world.task("launcher").emit("out", "refused")
		world.task("launcher").emit("out", nil)
		world.take()
		eq(world.task("launcher").finish(78, "", "final"), false)
		eq(table.concat(pushed, "|"), "refused||final", "the admission receives the error stream only")
		check(world)
	end)
end





-- =================================
-- =================================
-- ======= 1/ Nominal Launch =======
-- =================================
-- =================================

helpers.describe("MLX download launch", function()
	helpers.it("prepares both scripts, publishes the session, then starts the launcher", function()
		run({}, function(world)
			eq(world.pull(), true)
			world.expect({
				events.SCRIPTS_WRITTEN,
				events.SESSION_PUBLISHED,
				events.LAUNCHER_STARTED,
			})
			eq(world.slots(), "download=launcher tail=free")
			eq(world.armed(), "", "no timer runs before the download PID is known")
			eq(world.files[world_support.SESSION], '{"model":"Model B","log_path":"/tmp/hs_mlx_dl_4321.log",'
				.. '"exit_path":"/tmp/hs_mlx_dl_4321.log.exit","script_path":"/tmp/hs_mlx_dl_4321.py",'
				.. '"repo":"org/model-b"}')
		end)
	end)

	helpers.it("hands the detached process over to a live log tail", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.task("launcher").emit("Python\n__DLPID__:4242\n", ""), true)
			world.expect({
				events.PID_RECORDED,
				"window update 0 | 0 | 1000000000 | Python\n | nil",
			})
			helpers.assert_contains(world.files[world_support.SESSION], '"pid":4242')
			eq(world.task("launcher").finish(0, "", ""), true)
			world.expect({
				events.TAIL_STARTED,
				events.MONITOR_ARMED,
			})
			eq(world.slots(), "download=free tail=tail")
			eq(world.armed(), "3 30")
		end)
	end)
end)

helpers.describe("MLX download launch, part 2", function()
	helpers.it("guards every boundary of a nominal launch under its own label", function()
		run({}, function(world)
			world.pull()
			world.detach()
			local seen, ordered = {}, {}
			for _, label in ipairs(world.labels) do
				if not seen[label] then
					seen[label] = true
					ordered[#ordered + 1] = label
				end
			end
			world.journal = ordered
			world.expect({
				"MLX download freshness check",
				"MLX Python downloader open",
				"MLX Python downloader write",
				"MLX Python downloader close",
				"MLX launcher script open",
				"MLX launcher script write",
				"MLX launcher script close",
				"MLX launcher chmod",
				"MLX download session candidate open",
				"MLX download session candidate write",
				"MLX download session candidate close",
				"MLX download session publication",
				"MLX progress presentation show",
				"MLX download initial icon",
				"MLX detached launcher construction transaction",
				"MLX detached launcher start transaction",
				"MLX detached download launcher post-start running-state probe",
				"MLX detached launcher stream callback",
				"MLX download session open",
				"MLX download session PID read",
				"MLX download session PID close",
				"MLX download session PID decode",
				"MLX download session PID encode",
				"MLX download session PID candidate open",
				"MLX download session PID candidate write",
				"MLX download session PID candidate close",
				"MLX download session PID publication",
				"MLX detached launcher completion callback",
				"MLX download tail construction transaction",
				"MLX download tail start transaction",
				"MLX download log tail post-start running-state probe",
				"MLX download poll timer acquisition",
				"MLX download timeout timer acquisition",
			})
		end)
	end)

	helpers.it("adopts the PID that only the final output of the launcher carries", function()
		for _, stream in ipairs({ "stdout", "stderr" }) do
			run({}, function(world)
				world.pull()
				world.take()
				eq(world.task("launcher").finish(0, stream == "stdout" and "__DLPID__:77\n" or nil,
					stream == "stderr" and "__DLPID__:77\n" or nil), true)
				world.expect({
					events.PID_RECORDED,
					"log info: MLX download PID arrived with the launcher's final output; adopted.",
					events.TAIL_STARTED,
					events.MONITOR_ARMED,
				})
				helpers.assert_contains(world.files[world_support.SESSION], '"pid":77')
			end)
		end
	end)
end)

helpers.describe("MLX download launch, part 3", function()
	helpers.it("ignores a second PID line and an output without one", function()
		run({}, function(world)
			world.pull()
			local launcher = world.task("launcher")
			eq(launcher.emit("__DLPID__:x\n", ""), true)
			eq(launcher.emit(nil, "__DLPID__:5\n"), true)
			world.take()
			eq(launcher.emit("__DLPID__:6\n", ""), true)
			world.expect({})
			helpers.assert_contains(world.files[world_support.SESSION], '"pid":5')
		end)
	end)

	helpers.it("runs without the shared task table and without a progress window", function()
		run({ active_tasks = false, window = false }, function(world)
			eq(world.pull(), true)
			eq(world.detach(), true)
			world.expect({
				events.SCRIPTS_WRITTEN,
				events.SESSION_PUBLISHED,
				"icon 📥 0%",
				"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
				"task start launcher | MLX detached download launcher",
				events.PID_RECORDED,
				events.TAIL_STARTED,
				events.MONITOR_ARMED,
			})
			world.files[world_support.EXIT] = "0"
			world.fire(3)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 30",
				"task terminate tail",
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
				"icon reset",
				"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
				events.SERVER_STARTED,
			})
		end)
	end)

	helpers.it("gives a second download its own files and generation once the first ended", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").finish(1, "", "")
			world.take()
			eq(world.pull(), true)
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "/tmp/hs_mlx_dl_4322.sh")
			eq(journal:find("4321", 1, true), nil)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Launcher Failure =======
-- ===================================
-- ===================================

helpers.describe("MLX download launcher failure", function()
	helpers.it("ends the download, frees the slots and removes the session", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.task("launcher").finish(1, "one\n", "two\n"), false)
			world.expect({
				"log error: MLX download launcher failed (exit=1, step=unknown, cause=exit, pid=missing, sentinel in final output=no): one | two.",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 1> | error",
				"icon reset",
				"cancelled launcher_failed",
				events.SESSION_REMOVED,
			})
			eq(world.slots(), "download=free tail=free")
			eq(world.files[world_support.SESSION], nil)
		end)
	end)

	helpers.it("names the launcher step of each exit code", function()
		local steps = {
			[0] = "exit=0, step=pid_not_reported", [10] = "exit=10, step=interpreter_missing",
			[11] = "exit=11, step=download_imports_failed", [78] = "exit=78, step=network_admission_refused",
			[9] = "exit=9, step=unknown", [12] = "exit=12, step=unknown",
		}
		for code, step in pairs(steps) do
			helpers.assert_contains(failure({}, code, "", ""),
				"MLX download launcher failed (" .. step .. ", cause=")
		end
		run({}, function(world)
			world.pull()
			world.take()
			package.loaded["ai.engine.api.opaque_network_admission"].refusal_exit_code = nil
			world.task("launcher").finish(nil, "", "")
			helpers.assert_contains(table.concat(world.take(), "\n"), "(exit=nil, step=unknown,",
				"a missing code is no admission refusal")
		end)
	end)

	helpers.it("names the cause found in the streamed and the final output", function()
		local text = failure({}, 11, "tail out\n", "ModuleNotFoundError: No module named 'truststore'\n",
			function(world) world.task("launcher").emit("first line\n", "warned\n") end)
		helpers.assert_contains(text, "log error: MLX download launcher failed (exit=11, "
			.. "step=download_imports_failed, cause=import_failed, pid=missing, sentinel in final output=no): "
			.. "first line | warned | tail out | ModuleNotFoundError: No module named 'truststore'.")
		helpers.assert_contains(failure({}, 1, "", ""), "output=no): no output.")
	end)

	helpers.it("keeps the last sixteen lines of the output", function()
		local lines = {}
		for index = 1, 17 do lines[index] = "l" .. index end
		local text = failure({}, 1, table.concat(lines, "\n") .. "\n", "")
		helpers.assert_contains(text, "): l2 | l3 |")
		helpers.assert_contains(text, "| l17.")
	end)
end)

helpers.describe("MLX download launcher failure, part 2", function()
	helpers.it("tells a received PID from one that only the final output named", function()
		helpers.assert_contains(failure({}, 1, "__DLPID__:9\n", nil), "pid=missing, sentinel in final output=yes)")
		helpers.assert_contains(failure({}, 1, nil, "__DLPID__:9\n"), "pid=missing, sentinel in final output=yes)")
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:9\n", "")
			world.take()
			eq(world.task("launcher").finish(3, "", ""), false)
			world.expect({
				"log error: MLX download launcher failed (exit=3, step=unknown, cause=exit, pid=received, sentinel in final output=no): __DLPID__:9.",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 3> | error",
				"icon reset",
				"cancelled launcher_failed",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"signal TERM pid=9 script='/tmp/hs_mlx_dl_4321.py'",
				"timer arm 0.25",
			})
			eq(world.armed(), "0.25", "the reported process keeps its cleanup poll")
		end)
	end)

	helpers.it("words a verified proxy refusal from its report, as an error", function()
		refused_by_network("proxy", function(world)
			world.expect({
				"admission report {code=78} | {}",
				"log error: MLX download launcher failed (exit=78, step=network_admission_refused, cause=exit, pid=missing, sentinel in final output=no): outout | refusedfinal.",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <network.proxy> | error",
				"icon reset",
				"cancelled launcher_failed",
				events.SESSION_REMOVED,
			})
		end)
	end)

	helpers.it("reports an offline Mac as information, never as a fault", function()
		refused_by_network("offline", function(world)
			world.expect({
				"admission report {code=78} | {}",
				"log info: MLX download launcher failed (exit=78, step=network_admission_refused, cause=offline, pid=missing, sentinel in final output=no): outout | refusedfinal.",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <network.offline> | info",
				"icon reset",
				"cancelled launcher_failed",
				events.SESSION_REMOVED,
			})
		end)
	end)

	helpers.it("keeps the generic wording when the network report itself fails", function()
		run({}, function(world)
			world.pull()
			world.on["admission finish"] = function() return { stage = "x" } end
			world.on["admission report {stage=x} | {}"] = "raise"
			world.take()
			world.task("launcher").finish(78, "", nil)
			world.expect({
				"admission report {stage=x} | {}",
				"log error: Callback 'MLX owned network admission report' raised.",
				"log error: MLX download launcher failed (exit=78, step=network_admission_refused, cause=exit, pid=missing, sentinel in final output=no): no output.",
				"icon reset",
				"window complete false | Model B",
				"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 78> | error",
				"icon reset",
				"cancelled launcher_failed",
				events.SESSION_REMOVED,
			})
		end)
	end)
end)
