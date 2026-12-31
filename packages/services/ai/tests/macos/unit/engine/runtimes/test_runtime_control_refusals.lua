--- tests/unit/ai/engine/runtimes/test_runtime_control_refusals.lua

--- ==============================================================================
--- MODULE: Local Runtime Control Behavior (macOS)
--- DESCRIPTION:
--- runtimes/control over a fake host: model resolution, which runtimes this
--- Mac runs and why not, the MLX and Ollama starts with their refusals, the
--- live collaborators used without injected ones, and stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")
local Json = require("core.text.engine.json")

local OLLAMA = "http://127.0.0.1:11435"
local TAGS = OLLAMA .. "/api/tags"

local CATALOGUE = Json.encode({
	{ name = "no families" },
	{ families = { { name = "no models" }, { models = { {
		name = "Full", urls = {
			mlx = "https://huggingface.co/org/full-mlx/", mtplx = "https://huggingface.co/org/full.mtp_1",
			ollama = "https://ollama.com/library/full:4b",
		},
	}, {
		name = "Bare",
	}, {
		name = "Elsewhere", urls = { mlx = "https://example.com/org/model", mtplx = "http://huggingface.co/org/m" },
	} } } } },
})

--- Injects the world's collaborators into the control.
local function inject(world, mlx)
	world.mlx = mlx or { true, "/venv/bin/python" }
	world.Control.set_deps({
		host = world.host,
		mlx_runtime = function() return world.mlx[1], world.mlx[2] end,
		ollama_base_url = function() return OLLAMA end,
	})
end

--- Runs start and records every outcome.
local function start(world, request)
	local outcomes = {}
	local started = world.Control.start(request, function(ok, reason, session)
		outcomes[#outcomes + 1] = { ok = ok, reason = reason, session = session }
	end)
	return outcomes, started
end

helpers.describe("runtime control model resolution", function()
	helpers.it("resolves a catalogue entry to each runtime's repository", function()
		Fixture.with(function(world)
			world.host.contents["ai/data/models.json"] = CATALOGUE
			inject(world)
			local resolve = world.Control.resolve_model
			helpers.assert_eq(resolve("mlx", "Full"), "org/full-mlx")
			helpers.assert_eq(resolve("mtplx", "Full"), "org/full.mtp_1")
			helpers.assert_nil(resolve("mlx", "Bare"))
			helpers.assert_nil(resolve("mlx", "Elsewhere"))
			helpers.assert_nil(resolve("mtplx", "Elsewhere"), "only a Hugging Face https page names a repository")
		end)
	end)

	helpers.it("takes a native id as given when it has the runtime's shape", function()
		Fixture.with(function(world)
			inject(world)
			local resolve = world.Control.resolve_model
			helpers.assert_eq(resolve("ollama", "hf.co/org/m:q4_K-M"), "hf.co/org/m:q4_K-M")
			helpers.assert_nil(resolve("ollama", "bad tag"))
			helpers.assert_eq(resolve("mlx", "org/model"), "org/model")
			helpers.assert_nil(resolve("mlx", "model:4b"))
			helpers.assert_nil(resolve("mlx", ""))
			helpers.assert_nil(resolve("mlx", 4))
		end)
	end)

	helpers.it("still takes native ids when the catalogue cannot be read", function()
		for _, content in ipairs({ false, "{ broken", "4" }) do
			Fixture.with(function(world)
				world.host.contents["ai/data/models.json"] = content
				inject(world)
				helpers.assert_eq(world.Control.resolve_model("mlx", "org/model"), "org/model")
				helpers.assert_eq(#world.Control.runtimes_of("Full"), 0)
			end)
		end
	end)

	helpers.it("lists no runtime for a model the catalogue does not hold", function()
		Fixture.with(function(world)
			world.host.contents["ai/data/models.json"] = CATALOGUE
			inject(world)
			helpers.assert_eq(#world.Control.runtimes_of("Unknown"), 0)
			helpers.assert_eq(world.Control.runtimes_of("Full")[1].backend, "mtplx")
		end)
	end)
end)

helpers.describe("runtime control availability", function()
	local function by_id(list)
		local out = {}
		for index, entry in ipairs(list) do out[entry.id], out[index] = entry, entry.id end
		return out
	end

	helpers.it("lists the runtimes in order, each with why it cannot run", function()
		Fixture.with(function(world)
			inject(world)
			local list = by_id(world.Control.available_runtimes())
			helpers.assert_eq(table.concat(list, ","), "mtplx,mlx,ollama")
			helpers.assert_eq(list.mtplx.available, false)
			helpers.assert_eq(list.mtplx.reason, world.Control.REASON_RUNTIME_MISSING)
			helpers.assert_eq(list.mlx.available, true)
			helpers.assert_nil(list.mlx.reason)
			helpers.assert_eq(list.ollama.available, true)
			world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
			world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
			list = by_id(world.Control.available_runtimes())
			helpers.assert_eq(list.mtplx.available, true)
			helpers.assert_nil(list.mtplx.reason)
		end)
	end)

	helpers.it("names the Intel reason over a missing runtime, and MLX needs both arm64 and its venv", function()
		Fixture.with(function(world)
			inject(world)
			world.host.arch_value = "x86_64"
			local list = by_id(world.Control.available_runtimes())
			helpers.assert_eq(list.mtplx.available, false)
			helpers.assert_eq(list.mtplx.reason, "model_browser.reason_mtplx_intel")
			helpers.assert_eq(list.mlx.available, false)
			helpers.assert_eq(list.mlx.reason, world.Control.REASON_RUNTIME_MISSING)
			world.host.arch_value = "arm64"
			world.mlx = { "yes" }
			helpers.assert_eq(by_id(world.Control.available_runtimes()).mlx.available, false)
		end)
	end)
end)

helpers.describe("runtime control start refusals", function()
	helpers.it("requires a callback and a known runtime", function()
		Fixture.with(function(world)
			inject(world)
			local ok, err = pcall(world.Control.start, { runtime = "mlx", model = "org/m" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("on_ready must be a function", 1, true) ~= nil)
			local outcomes, started = start(world, nil)
			helpers.assert_eq(started, false)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].reason, world.Control.REASON_UNKNOWN_RUNTIME)
		end)
	end)

	helpers.it("refuses a model the runtime cannot load", function()
		Fixture.with(function(world)
			inject(world)
			local outcomes, started = start(world, { runtime = "mlx", model = "not a repo" })
			helpers.assert_eq(started, false)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].reason, world.Control.REASON_MODEL_MISSING)
		end)
	end)

	helpers.it("refuses MLX on Intel, without its interpreter, or with every port taken", function()
		for _, case in ipairs({
			{ setup = function(world) world.host.arch_value = "x86_64" end, reason = "REASON_UNSUPPORTED" },
			{ setup = function(world) world.mlx = { true } end, reason = "REASON_RUNTIME_MISSING" },
			{ setup = function(world) world.mlx = { "yes", "/venv/bin/python" } end, reason = "REASON_RUNTIME_MISSING" },
			{ setup = function(world)
				for port = 3470, 3479 do
					world.host.answers["http://127.0.0.1:" .. port .. "/v1/models"] = { 200, "{}" }
				end
			end, reason = "REASON_NO_FREE_PORT" },
		}) do
			Fixture.with(function(world)
				inject(world)
				case.setup(world)
				local outcomes, started = start(world, { runtime = "mlx", model = "org/m" })
				helpers.assert_eq(started, true)
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].reason, world.Control[case.reason])
				helpers.assert_eq(#world.host.spawned, 0)
				helpers.assert_true(LogFixture.find(world.logs, "error", "mlx did not start for org/m: ") ~= nil)
			end)
		end
	end)
end)

helpers.describe("runtime control MLX server", function()
	helpers.it("serves the repository offline on a free port and stops it", function()
		Fixture.with(function(world)
			inject(world)
			world.host.answers["http://127.0.0.1:3470/v1/models"] = { 200, "{}" }
			local outcomes = start(world, { runtime = "mlx", model = "org/m" })
			local child = world.host.spawned[1]
			helpers.assert_eq(child.spec.command, "/venv/bin/python")
			helpers.assert_eq(table.concat(child.spec.arguments, " "),
				"-m mlx_lm.server --model org/m --host 127.0.0.1 --port 3471")
			helpers.assert_eq(child.spec.environment.HF_HUB_OFFLINE, "1")
			helpers.assert_eq(child.spec.label, "MLX benchmark server org/m")
			helpers.assert_eq(#outcomes, 0)
			local config = world.Mtplx.config()
			helpers.assert_eq(world.host.timers[1].seconds, config.ready_timeout_sec)
			helpers.assert_eq(world.host.timers[2].seconds, config.ready_poll_interval_sec)
			world.host.answers["http://127.0.0.1:3471/v1/models"] = { 200, "{}" }
			world.host.timers[2].fn()
			local session = outcomes[1].session
			helpers.assert_eq(outcomes[1].ok, true)
			helpers.assert_eq(session.runtime, "mlx")
			helpers.assert_eq(session.model, "org/m")
			helpers.assert_eq(session.model_id, "org/m")
			helpers.assert_eq(session.port, 3471)
			helpers.assert_eq(session.base_url, "http://127.0.0.1:3471")
			helpers.assert_eq(session.openai_base_url, "http://127.0.0.1:3471/v1")
			helpers.assert_true(LogFixture.find(world.logs, "success",
				"mlx answers for org/m at http://127.0.0.1:3471/v1.") ~= nil)
			local stopped = false
			world.Control.stop(session, function() stopped = true end)
			helpers.assert_eq(child.signals[1], "TERM")
			helpers.assert_eq(world.host.timers[#world.host.timers].seconds, config.stop_grace_sec)
			child.on_exit(0)
			helpers.assert_eq(stopped, true)
			helpers.assert_true(LogFixture.find(world.logs, "info", "Stopping mlx for org/m") ~= nil)
		end)
	end)

	helpers.it("reports a server that exits while loading", function()
		Fixture.with(function(world)
			inject(world)
			local outcomes = start(world, { runtime = "mlx", model = "org/m" })
			world.host.spawned[1].on_exit(1)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].reason, "exited")
		end)
	end)
end)

helpers.describe("runtime control Ollama load", function()
	helpers.it("needs the daemon and the pulled tag", function()
		for _, case in ipairs({
			{ answer = { 500, '{"models":[{"name":"m:1b"}]}' }, reason = "REASON_RUNTIME_MISSING" },
			{ answer = { 200, '{"models":[{"name":"other"},4]}' }, reason = "REASON_MODEL_MISSING" },
			{ answer = { 200, "garbage" }, reason = "REASON_MODEL_MISSING" },
			{ answer = { 200, nil }, reason = "REASON_MODEL_MISSING" },
		}) do
			Fixture.with(function(world)
				inject(world)
				world.host.answers[TAGS] = case.answer
				local outcomes = start(world, { runtime = "ollama", model = "m:1b" })
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].reason, world.Control[case.reason])
				helpers.assert_eq(#world.host.posts, 0)
			end)
		end
	end)

	helpers.it("loads a tag listed under model, keeps it, and unloads it on stop", function()
		Fixture.with(function(world)
			inject(world)
			world.host.answers[TAGS] = { 200, '{"models":[{"model":"m:1b"}]}' }
			local outcomes = start(world, { runtime = "ollama", model = "m:1b" })
			local load = Json.decode(world.host.posts[1].body)
			helpers.assert_eq(world.host.posts[1].url, OLLAMA .. "/api/generate")
			helpers.assert_eq(load.model, "m:1b")
			helpers.assert_eq(load.keep_alive, "30m")
			helpers.assert_eq(load.stream, false)
			helpers.assert_eq(load.prompt, "")
			local session = outcomes[1].session
			helpers.assert_eq(session.model_id, "m:1b")
			helpers.assert_eq(session.base_url, OLLAMA)
			session.stop()
			local unloaded = 0
			session.stop(function() unloaded = unloaded + 1 end)
			helpers.assert_eq(unloaded, 1)
			local unload = Json.decode(world.host.posts[2].body)
			helpers.assert_eq(unload.model, "m:1b")
			helpers.assert_eq(unload.keep_alive, 0)
		end)
	end)

	helpers.it("reports a load the daemon refused", function()
		Fixture.with(function(world)
			inject(world)
			world.host.answers[TAGS] = { 200, '{"models":[{"name":"m:1b"}]}' }
			world.host.post_status = 500
			local outcomes = start(world, { runtime = "ollama", model = "m:1b" })
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].reason, "exited")
		end)
	end)
end)

helpers.describe("runtime control settlement and stop", function()
	helpers.it("settles a start once", function()
		Fixture.with(function(world)
			inject(world)
			world.host.probe = function(_, on_result)
				on_result(500, nil)
				on_result(500, nil)
			end
			local outcomes = start(world, { runtime = "ollama", model = "m:1b" })
			helpers.assert_eq(#outcomes, 1)
		end)
	end)

	helpers.it("answers a stop of nothing at once", function()
		Fixture.with(function(world)
			local calls = 0
			local function done() calls = calls + 1 end
			world.Control.stop(nil, done)
			world.Control.stop({ runtime = "mlx" }, done)
			world.Control.stop(nil)
			helpers.assert_eq(calls, 2)
		end)
	end)
end)

helpers.describe("runtime control live collaborators", function()
	--- Puts the live collaborators' modules in place of the real ones.
	local function live(world)
		world.preludes = {}
		package.loaded["ai.adapters.runtime_host"] = world.host
		package.loaded["ai.engine.local_servers.mlx_deps_checker"] = {
			runtime_installed = function() return true, "/live/python" end,
		}
		package.loaded["ai.engine.api.ollama"] = { get_base_url = function() return "http://live:1" end }
		package.loaded["ai.engine.api.network_env"] = {
			prelude = function(label) world.preludes[#world.preludes + 1] = label return "export LIVE=1" end,
		}
		world.Control.set_deps(nil)
		world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
		world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
		world.host.files["/Users/me/Library/Application Support/"
			.. require("core.fs._generated.app_dirs").macos.folder_name
			.. "/mtplx-models/org--m/.mtplx-source.json"] = "file"
	end

	helpers.it("uses the driver's MLX interpreter and Ollama address", function()
		Fixture.with(function(world)
			live(world)
			start(world, { runtime = "mlx", model = "org/m" })
			helpers.assert_eq(world.host.spawned[1].spec.command, "/live/python")
			start(world, { runtime = "ollama", model = "m:1b" })
			helpers.assert_eq(world.host.probed[#world.host.probed], "http://live:1/api/tags")
		end)
	end)

	helpers.it("starts MTPLX with the network prelude of the user's proxy", function()
		Fixture.with(function(world)
			live(world)
			start(world, { runtime = "mtplx", model = "org/m" })
			helpers.assert_eq(world.preludes[1], "MTPLX-SERVE")
			helpers.assert_eq(world.host.spawned[1].spec.prelude, "export LIVE=1")
		end)
	end)

	helpers.it("starts MTPLX without a prelude over injected collaborators", function()
		Fixture.with(function(world)
			live(world)
			inject(world)
			start(world, { runtime = "mtplx", model = "org/m" })
			helpers.assert_eq(#world.preludes, 0)
			helpers.assert_nil(world.host.spawned[1].spec.prelude)
		end)
	end)
end)
