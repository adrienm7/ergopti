--- tests/unit/ai/engine/runtimes/test_mtplx_runtime.lua

--- ==============================================================================
--- MODULE: MTPLX runtime and runtime control — fake-server lifecycle tests
--- DESCRIPTION:
--- Drives the shared server lifecycle, the MTPLX owner and the programmatic
--- runtime control through a fake host: no process, no network, no model.
---
--- FEATURES & RATIONALE:
--- 1. Ready means answering: start settles only once the fake /v1/models lists
---    an MTPLX-owned model, and the session carries its id and OpenAI base URL.
--- 2. Fail fast: a server exiting while it loads, a readiness deadline, an
---    unsupported Mac and a missing pack each settle with their own reason.
--- 3. Stop terminates, then kills after the grace period, and reports the exit.
--- 4. Free port: a port that answers is skipped, never shared.
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local APP_FOLDER = require("core.fs._generated.app_dirs").macos.folder_name
local helpers = require("tests.helpers")

for _, name in ipairs({ "ai.engine.runtimes.server_lifecycle", "ai.engine.runtimes.mtplx",
	"ai.engine.runtimes.control" }) do
	package.loaded[name] = nil
end
local Lifecycle = require("ai.engine.runtimes.server_lifecycle")
local Mtplx = require("ai.engine.runtimes.mtplx")
local Control = require("ai.engine.runtimes.control")

local REPO = "Youssofal/Qwen3.5-9B-MTPLX-Optimized-Speed"
local LISTING = '{"object":"list","data":[{"id":"mtplx-qwen35-9b-optimized-speed","owned_by":"mtplx","capability":"chat"}]}'





-- ============================
-- ============================
-- ======= 1/ Fake Host =======
-- ============================
-- ============================

--- A fake macOS host: files, processes, loopback answers and manual timers.
--- @param overrides table|nil Fields replacing the defaults.
--- @return table host
local function fake_host(overrides)
	local real_paths = require("core.fs.engine.paths")
	local host = {
		arch_value = "arm64", major = 15, files = {}, spawned = {}, answers = {}, timers = {}, posts = {},
	}
	function host.arch() return host.arch_value end
	function host.os_major() return host.major end
	function host.pid() return 4242 end
	function host.getenv(name) if name == "HOME" then return "/Users/me" end return nil end
	function host.driver_root() return "/drv" end
	function host.shared_path(relative) return real_paths.shared(relative) end
	function host.read_file(path)
		local handle = io.open(path, "rb")
		if not handle then return nil end
		local content = handle:read("*a")
		handle:close()
		return content
	end
	function host.mode(path) return host.files[path] end
	function host.spawn(spec, on_exit, on_line)
		local child = { spec = spec, on_exit = on_exit, on_line = on_line, signals = {} }
		host.spawned[#host.spawned + 1] = child
		return {
			terminate = function() child.signals[#child.signals + 1] = "TERM" return true end,
			kill = function() child.signals[#child.signals + 1] = "KILL" return true end,
		}
	end
	function host.probe(url, on_result)
		local answer = host.answers[url]
		if type(answer) == "function" then answer = answer() end
		answer = answer or { 0, nil }
		on_result(answer[1], answer[2])
	end
	function host.post(url, body, on_result)
		host.posts[#host.posts + 1] = { url = url, body = body }
		on_result(200, "{}")
	end
	function host.after(seconds, fn)
		local timer = { seconds = seconds, fn = fn, cancelled = false }
		host.timers[#host.timers + 1] = timer
		return function() timer.cancelled = true end
	end
	--- Fires every live timer of at most `horizon` seconds (default 30), once:
	--- a poll or a grace period elapses, a readiness deadline does not.
	function host.tick(horizon)
		horizon = horizon or 30
		local due, kept = {}, {}
		for _, timer in ipairs(host.timers) do
			if timer.seconds <= horizon then due[#due + 1] = timer else kept[#kept + 1] = timer end
		end
		host.timers = kept
		for _, timer in ipairs(due) do
			if not timer.cancelled then timer.fn() end
		end
	end
	for key, value in pairs(overrides or {}) do host[key] = value end
	return host
end

--- Marks the MTPLX venv and one pack as installed on the fake host.
local function install_runtime_and_pack(host)
	host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
	host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
	host.files["/Users/me/Library/Application Support/" .. APP_FOLDER .. "/mtplx-models/Youssofal--Qwen3.5-9B-MTPLX-Optimized-Speed/.mtplx-source.json"] = "file"
end





-- ==========================================
-- ==========================================
-- ======= 2/ Shared Server Lifecycle =======
-- ==========================================
-- ==========================================

helpers.describe("server_lifecycle — start, ready, stop", function()
	local function new_server(host, check)
		return Lifecycle.new({
			spawn = host.spawn, probe = host.probe, after = host.after,
		}, {
			command = "/bin/fake", arguments = {}, base_url = "http://127.0.0.1:3470", ready_path = "/v1/models",
			ready_timeout_sec = 60, poll_interval_sec = 1, stop_grace_sec = 5, ready_check = check,
		})
	end

	helpers.it("becomes ready only once the readiness path answers 200", function()
		local host = fake_host()
		local server = new_server(host)
		local outcome
		server.start(function(ok, reason) outcome = { ok, reason } end)
		helpers.assert_eq(outcome, nil, "nothing answered yet")
		host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "{}" }
		host.tick()
		helpers.assert_eq(outcome[1], true)
		helpers.assert_eq(server.state(), Lifecycle.STATE_READY)
	end)

	helpers.it("fails at once when the process exits while starting", function()
		local host = fake_host()
		local server = new_server(host)
		local outcome
		server.start(function(ok, reason, detail) outcome = { ok, reason, detail } end)
		host.spawned[1].on_exit(1)
		helpers.assert_eq(outcome[1], false)
		helpers.assert_eq(outcome[2], Lifecycle.FAILURE_EXITED)
		helpers.assert_eq(outcome[3], 1)
	end)

	helpers.it("fails with timeout and terminates the process at the deadline", function()
		local host = fake_host()
		local server = new_server(host)
		local outcome
		server.start(function(ok, reason) outcome = { ok, reason } end)
		-- The deadline timer is the first one armed.
		local deadline = host.timers[1]
		deadline.fn()
		helpers.assert_eq(outcome[2], Lifecycle.FAILURE_TIMEOUT)
		helpers.assert_eq(host.spawned[1].signals[1], "TERM")
	end)

	helpers.it("rejects a body the ready check refuses", function()
		local host = fake_host()
		local server = new_server(host, function(_, body) return body == "yes" end)
		local outcome
		server.start(function(ok) outcome = ok end)
		host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "no" }
		host.tick()
		helpers.assert_eq(outcome, nil, "a 200 the check refuses is not ready")
		host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "yes" }
		host.tick()
		helpers.assert_eq(outcome, true)
	end)

	helpers.it("stops with TERM, kills after the grace period, and reports the exit", function()
		local host = fake_host()
		host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "{}" }
		local server = new_server(host)
		server.start(function() end)
		local stopped = false
		server.stop(function() stopped = true end)
		helpers.assert_eq(host.spawned[1].signals[1], "TERM")
		host.tick()
		helpers.assert_eq(host.spawned[1].signals[2], "KILL", "the grace period ended")
		helpers.assert_eq(stopped, false, "not stopped before the exit")
		host.spawned[1].on_exit(137)
		helpers.assert_eq(stopped, true)
		helpers.assert_eq(server.state(), Lifecycle.STATE_STOPPED)
	end)

	helpers.it("a stop while starting settles the start as stopped", function()
		local host = fake_host()
		local server = new_server(host)
		local outcome
		server.start(function(ok, reason) outcome = { ok, reason } end)
		server.stop()
		helpers.assert_eq(outcome[2], Lifecycle.FAILURE_STOPPED)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ MTPLX Owner =======
-- ==============================
-- ==============================

helpers.describe("mtplx runtime — support, packs and servers", function()
	helpers.it("names the reason of an Intel Mac and of macOS 13", function()
		Mtplx.set_host(fake_host({ arch_value = "x86_64" }))
		local ok, reason = Mtplx.support()
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "model_browser.reason_mtplx_intel")
		Mtplx.set_host(fake_host({ major = 13 }))
		ok, reason = Mtplx.support()
		helpers.assert_eq(reason, "model_browser.reason_mtplx_macos_too_old")
		Mtplx.set_host(fake_host())
		helpers.assert_eq((Mtplx.support()), true)
	end)

	helpers.it("treats a pack with a transfer marker as not installed", function()
		local host = fake_host()
		Mtplx.set_host(host)
		install_runtime_and_pack(host)
		helpers.assert_eq(Mtplx.model_installed(REPO), true)
		host.files["/Users/me/Library/Application Support/" .. APP_FOLDER .. "/mtplx-models/Youssofal--Qwen3.5-9B-MTPLX-Optimized-Speed/.mtplx-transfer.json"] = "file"
		helpers.assert_eq(Mtplx.model_installed(REPO), false)
	end)

	helpers.it("reads the pull percentage from --progress-json lines", function()
		Mtplx.set_host(fake_host())
		helpers.assert_eq(Mtplx.parse_progress('{"event":"progress","size_bytes":50,"total_bytes":200}'), 25)
		local percent, event = Mtplx.parse_progress('{"event":"failed","message":"x"}')
		helpers.assert_eq(percent, nil)
		helpers.assert_eq(event, "failed")
		helpers.assert_eq((Mtplx.parse_progress("plain text")), nil)
	end)

	helpers.it("serves on the first free port of its range with the pinned flags", function()
		local host = fake_host()
		Mtplx.set_host(host)
		install_runtime_and_pack(host)
		-- Something already answers on 3470: the server takes 3471.
		host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "{}" }
		local outcome
		Mtplx.start(REPO, function(ok, reason, session) outcome = { ok, reason, session } end)
		local child = host.spawned[1]
		helpers.assert_true(child ~= nil, "the server was spawned")
		local argv = table.concat(child.spec.arguments, " ")
		helpers.assert_true(argv:find("serve --yes --no-auth --host 127.0.0.1 --port 3471 --model " .. REPO, 1, true) ~= nil, argv)
		helpers.assert_true(argv:find("--cache-dir /Users/me/Library/Application Support/" .. APP_FOLDER .. "/mtplx-models", 1, true) ~= nil, argv)
		helpers.assert_eq(child.spec.environment.MTPLX_APP_PARENT_PID, "4242")
		helpers.assert_eq(outcome, nil, "not ready before the model is listed")
		host.answers["http://127.0.0.1:3471/v1/models"] = { 200, LISTING }
		host.tick()
		helpers.assert_eq(outcome[1], true)
		helpers.assert_eq(outcome[3].model_id, "mtplx-qwen35-9b-optimized-speed")
		helpers.assert_eq(outcome[3].openai_base_url, "http://127.0.0.1:3471/v1")
		helpers.assert_eq(#Mtplx.servers(), 1)
		Mtplx.stop_all()
		helpers.assert_eq(child.signals[1], "TERM", "stop_all terminates every server")
	end)

	helpers.it("refuses a pack that is not pulled without spawning", function()
		local host = fake_host()
		Mtplx.set_host(host)
		host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
		host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
		local reason
		Mtplx.start(REPO, function(_, why) reason = why end)
		helpers.assert_eq(reason, "model_missing")
		helpers.assert_eq(#host.spawned, 0)
	end)

	helpers.it("reports uv_missing when the install script exits 3", function()
		local host = fake_host()
		Mtplx.set_host(host)
		local outcome
		Mtplx.install(function(ok, cause) outcome = { ok, cause } end)
		helpers.assert_true(host.spawned[1].spec.arguments[1]:find("ensure%-mtplx%-deps%.sh$") ~= nil)
		host.spawned[1].on_exit(3)
		helpers.assert_eq(outcome[1], false)
		helpers.assert_eq(outcome[2], "uv_missing")
		helpers.assert_eq(Mtplx.is_installing(), false)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Runtime Control =======
-- ==================================
-- ==================================

helpers.describe("runtimes.control — start a (runtime, model) pair", function()
	helpers.it("resolves a catalogue name to each runtime's own id", function()
		Control.set_deps({ host = fake_host(), mlx_runtime = function() return false end,
			ollama_base_url = function() return "http://127.0.0.1:11435" end })
		helpers.assert_eq(Control.resolve_model("mtplx", "Qwen3.5-9B"), REPO)
		helpers.assert_eq(Control.resolve_model("mlx", "Qwen3.5-9B"), "mlx-community/Qwen3.5-9B-MLX-4bit")
		helpers.assert_eq(Control.resolve_model("ollama", "Qwen3.5-9B"), "qwen3.5:9b")
		local runtimes = {}
		for _, entry in ipairs(Control.runtimes_of("Qwen3.5-9B")) do runtimes[#runtimes + 1] = entry.backend end
		helpers.assert_eq(table.concat(runtimes, ","), "mtplx,mlx,ollama")
		Control.set_deps(nil)
	end)

	helpers.it("starts MTPLX for a catalogue name and stops it", function()
		local host = fake_host()
		install_runtime_and_pack(host)
		Control.set_deps({ host = host, mlx_runtime = function() return false end,
			ollama_base_url = function() return "http://127.0.0.1:11435" end })
		local session
		Control.start({ runtime = "mtplx", model = "Qwen3.5-9B" }, function(ok, _, s) if ok then session = s end end)
		host.answers["http://127.0.0.1:3470/v1/models"] = function()
			return #host.spawned > 0 and { 200, LISTING } or { 0, nil }
		end
		host.tick()
		helpers.assert_true(session ~= nil, "the session was delivered")
		helpers.assert_eq(session.runtime, "mtplx")
		local stopped = false
		Control.stop(session, function() stopped = true end)
		host.spawned[1].on_exit(0)
		helpers.assert_eq(stopped, true)
		Control.set_deps(nil)
	end)

	helpers.it("refuses an unknown runtime and an MLX runtime that is not installed", function()
		local host = fake_host()
		Control.set_deps({ host = host, mlx_runtime = function() return false end,
			ollama_base_url = function() return "http://127.0.0.1:11435" end })
		local reason
		Control.start({ runtime = "vllm", model = "Qwen3.5-9B" }, function(_, why) reason = why end)
		helpers.assert_eq(reason, Control.REASON_UNKNOWN_RUNTIME)
		Control.start({ runtime = "mlx", model = "Qwen3.5-9B" }, function(_, why) reason = why end)
		helpers.assert_eq(reason, Control.REASON_RUNTIME_MISSING)
		Control.set_deps(nil)
	end)

	helpers.it("loads a pulled Ollama model and unloads it on stop", function()
		local host = fake_host()
		host.answers["http://127.0.0.1:11435/api/tags"] = { 200, '{"models":[{"name":"qwen3.5:9b"}]}' }
		Control.set_deps({ host = host, mlx_runtime = function() return false end,
			ollama_base_url = function() return "http://127.0.0.1:11435" end })
		local session
		Control.start({ runtime = "ollama", model = "Qwen3.5-9B" }, function(ok, _, s) if ok then session = s end end)
		helpers.assert_eq(session.openai_base_url, "http://127.0.0.1:11435/v1")
		Control.stop(session)
		helpers.assert_true(host.posts[#host.posts].body:find('"keep_alive":0', 1, true) ~= nil)
		Control.set_deps(nil)
	end)
end)
