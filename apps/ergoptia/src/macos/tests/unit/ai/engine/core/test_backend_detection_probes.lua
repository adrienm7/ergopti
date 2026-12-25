--- tests/unit/ai/engine/core/test_backend_detection_probes.lua

--- ==============================================================================
--- MODULE: Automatic backend detection
--- DESCRIPTION:
--- Detection asks both local servers at once and publishes one verdict. These
--- cases hold each HTTP answer, so they can order them, supersede a run, move a
--- server while it is asked, and make the client itself raise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

local OLLAMA_PROBE = "http://ollama.test/api/version"
local MLX_PROBE = "http://mlx.test/v1/models"
local OLLAMA_UP = { 200, '{"version":"0.9.0"}' }
local MLX_UP = { 200, '{"object":"list","data":[]}' }
local DOWN = { 0, "" }

--- Starts one detection and hands back its two held requests.
--- @param core table
--- @param world table
--- @return table run { ollama, mlx, results, returned }
local function detect(core, world)
	local first = #world.http + 1
	local run = { results = {} }
	run.returned = core.auto_detect_backend(function(backend) run.results[#run.results + 1] = backend end)
	run.ollama, run.mlx = world.http[first], world.http[first + 1]
	run.requests = #world.http - first + 1
	return run
end

--- Answers both probes of a run.
local function answer(run, ollama, mlx)
	run.ollama.answer(ollama[1], ollama[2])
	run.mlx.answer(mlx[1], mlx[2])
end





-- ==========================
-- ==========================
-- ======= 1/ Verdict =======
-- ==========================
-- ==========================

helpers.describe("Backend detection verdict", function()
	helpers.it("asks both configured servers before either answers", function()
		Fixture.with_core(nil, function(core, world)
			local run = detect(core, world)
			helpers.assert_eq(run.requests, 2)
			helpers.assert_eq(run.ollama.url, OLLAMA_PROBE)
			helpers.assert_eq(run.mlx.url, MLX_PROBE)
			helpers.assert_eq(run.ollama.headers, {})
			helpers.assert_eq(run.mlx.headers, {})
			helpers.assert_nil(run.returned, "no verdict exists yet")
			helpers.assert_eq(#run.results, 0)
		end)
	end)

	helpers.it("waits for the second answer, whichever server is slower", function()
		for _, order in ipairs({ { "ollama", "mlx" }, { "mlx", "ollama" } }) do
			Fixture.with_core(nil, function(core, world)
				local run = detect(core, world)
				local answers = { ollama = DOWN, mlx = MLX_UP }
				run[order[1]].answer(table.unpack(answers[order[1]]))
				helpers.assert_eq(#run.results, 0, "one answer decides nothing")
				helpers.assert_eq(core.get_backend(), "ollama")
				run[order[2]].answer(table.unpack(answers[order[2]]))
				helpers.assert_eq(run.results, { "mlx" })
				helpers.assert_eq(core.get_backend(), "mlx")
			end)
		end
	end)

	helpers.it("prefers Ollama, then MLX, then reports no backend", function()
		for _, case in ipairs({
			{ OLLAMA_UP, MLX_UP, "ollama" }, { OLLAMA_UP, DOWN, "ollama" },
			{ DOWN, MLX_UP, "mlx" }, { DOWN, DOWN, "inconnu" },
			{ { 500, OLLAMA_UP[2] }, DOWN, "inconnu" }, { { 200, "a web page" }, DOWN, "inconnu" },
			{ DOWN, { 500, MLX_UP[2] }, "inconnu" }, { DOWN, { 200, '{"models":[]}' }, "inconnu" },
			{ DOWN, { 200, nil }, "inconnu" },
		}) do
			Fixture.with_core(nil, function(core, world)
				local run = detect(core, world)
				answer(run, case[1], case[2])
				helpers.assert_eq(run.results, { case[3] })
				helpers.assert_eq(core.get_backend(), case[3])
			end)
		end
	end)

	helpers.it("runs without a callback", function()
		Fixture.with_core(nil, function(core, world)
			core.auto_detect_backend()
			world.http[1].answer(table.unpack(DOWN))
			world.http[2].answer(table.unpack(MLX_UP))
			helpers.assert_eq(core.get_backend(), "mlx")
			helpers.assert_eq(core.auto_detect_backend(), "mlx", "the cached verdict needs no callback either")
		end)
	end)

	helpers.it("invalidates streaming admission only when the backend changes", function()
		Fixture.with_core(nil, function(core, world)
			local before = core.streaming_snapshot().generation
			answer(detect(core, world), OLLAMA_UP, DOWN)
			helpers.assert_eq(core.streaming_snapshot().generation, before)
			world.now = world.now + 60
			answer(detect(core, world), DOWN, MLX_UP)
			helpers.assert_eq(core.streaming_snapshot().generation, before + 1)
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Reuse =======
-- ========================
-- ========================

helpers.describe("Backend detection reuse", function()
	--- Publishes MLX at world.now, then runs body.
	local function with_verdict(body)
		Fixture.with_core(nil, function(core, world)
			answer(detect(core, world), DOWN, MLX_UP)
			body(core, world)
		end)
	end

	helpers.it("answers from the last verdict for under ten seconds", function()
		with_verdict(function(core, world)
			world.now = world.now + 9.9
			local cached = detect(core, world)
			helpers.assert_eq(cached.requests, 0)
			helpers.assert_eq(cached.returned, "mlx")
			helpers.assert_eq(cached.results, { "mlx" })
			helpers.assert_eq(Fixture.logged(world, "callback"),
				"Backend auto-detect completion\nCached backend auto-detect result",
				"a failing callback is reported under the call that ran it")
			world.now = world.now + 0.1
			helpers.assert_eq(detect(core, world).requests, 2, "ten seconds later the servers are asked again")
		end)
	end)

	helpers.it("asks again at once when either server address changed", function()
		for _, server in ipairs({ "ollama", "mlx" }) do
			with_verdict(function(core, world)
				world.answers[server .. ".get_base_url"] = "http://moved.test"
				helpers.assert_eq(detect(core, world).requests, 2, server)
			end)
		end
	end)

	helpers.it("asks again while an earlier warmup timer still refuses to stop", function()
		with_verdict(function(core, world)
			core.set_runtime_llm_enabled(true)
			helpers.assert_true(core.set_active_profile("basic"))
			world.cancel_mode = "refuse"
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(detect(core, world).requests, 2)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Superseded Runs =======
-- ==================================
-- ==================================

helpers.describe("Superseded backend detection", function()
	helpers.it("drops the older of two overlapping runs", function()
		Fixture.with_core(nil, function(core, world)
			local older, newer = detect(core, world), detect(core, world)
			answer(older, DOWN, MLX_UP)
			helpers.assert_eq(older.results, {})
			helpers.assert_contains(Fixture.logged(world, "debug"), "stale detection result")
			helpers.assert_eq(core.get_backend(), "ollama")
			answer(newer, DOWN, DOWN)
			helpers.assert_eq(newer.results, { "inconnu" })
		end)
	end)

	helpers.it("never overwrites a backend the user picked, before or during the run", function()
		Fixture.with_core(nil, function(core, world)
			local during = detect(core, world)
			helpers.assert_true(core.set_backend("api"))
			answer(during, DOWN, MLX_UP)
			local after = detect(core, world)
			helpers.assert_eq(after.requests, 2)
			answer(after, DOWN, MLX_UP)
			helpers.assert_eq(core.get_backend(), "api")
			helpers.assert_eq(during.results, {})
			helpers.assert_eq(after.results, {})
			helpers.assert_contains(Fixture.logged(world, "debug"), "manual backend override")
		end)
	end)

	helpers.it("drops a run older than a restored configuration that allows detection again", function()
		Fixture.with_core(nil, function(core, world)
			local older = detect(core, world)
			local configuration = core.configuration_snapshot()
			helpers.assert_eq(configuration.user_override_backend, false)
			helpers.assert_true(core.apply_configuration(configuration))
			local newer = detect(core, world)
			answer(older, DOWN, MLX_UP)
			helpers.assert_eq(older.results, {})
			helpers.assert_eq(core.get_backend(), "ollama")
			answer(newer, DOWN, DOWN)
			helpers.assert_eq(newer.results, { "inconnu" })
		end)
	end)
end)

helpers.describe("Backend detection verdict that cannot be published", function()
	helpers.it("discards a verdict about a server that moved, and does not reuse the previous one", function()
		for _, server in ipairs({ "ollama", "mlx" }) do
			Fixture.with_core(nil, function(core, world)
				local key = server .. ".get_base_url"
				local home = world.answers[key]
				answer(detect(core, world), OLLAMA_UP, DOWN)
				world.answers[key] = "http://moved.test"
				local moved = detect(core, world)
				world.answers[key] = home
				answer(moved, DOWN, MLX_UP)
				helpers.assert_eq(moved.results, {}, server)
				helpers.assert_contains(Fixture.logged(world, "debug"), "endpoint changed while probing")
				helpers.assert_eq(core.get_backend(), "ollama", server)
				helpers.assert_eq(detect(core, world).requests, 2, "a moved server clears the cached verdict")
			end)
		end
	end)

	helpers.it("forgets the earlier verdict when a pending warmup timer blocked the new one", function()
		Fixture.with_core(nil, function(core, world)
			answer(detect(core, world), OLLAMA_UP, DOWN)
			core.set_runtime_llm_enabled(true)
			helpers.assert_true(core.set_active_profile("basic"))
			world.cancel_mode = "refuse"
			helpers.assert_eq(core.pause_deferred_profile_warmup(), false)
			answer(detect(core, world), DOWN, MLX_UP)
			helpers.assert_eq(core.get_backend(), "ollama")
			world.cancel_mode = nil
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true)
			helpers.assert_eq(detect(core, world).requests, 2, "the servers just answered otherwise")
		end)
	end)

	helpers.it("publishes nothing until a pending warmup timer stops, then succeeds on retry", function()
		Fixture.with_core(nil, function(core, world)
			core.set_runtime_llm_enabled(true)
			helpers.assert_true(core.set_active_profile("basic"))
			world.cancel_mode = "refuse"
			local blocked = detect(core, world)
			answer(blocked, DOWN, MLX_UP)
			helpers.assert_eq(blocked.results, {})
			helpers.assert_eq(core.get_backend(), "ollama")
			helpers.assert_contains(Fixture.logged(world, "error"), "remains owned after backend replacement")
			helpers.assert_contains(Fixture.logged(world, "error"), "cancellation for automatic backend replacement")
			world.cancel_mode = nil
			local retry = detect(core, world)
			helpers.assert_eq(retry.requests, 2)
			answer(retry, DOWN, MLX_UP)
			helpers.assert_eq(retry.results, { "mlx" })
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Ollama Startup =======
-- =================================
-- =================================

helpers.describe("Ollama startup after detection", function()
	--- @param setup function(core, world)
	--- @return table result { starts, refusal, results }
	local function detect_ollama(setup)
		local result
		Fixture.with_core(nil, function(core, world)
			setup(core, world)
			local run = detect(core, world)
			answer(run, OLLAMA_UP, DOWN)
			result = { starts = #Fixture.calls(world, "ollama.ensure_running"), results = run.results,
				refusal = Fixture.logged(world, "debug"):match("daemon not started: ([^\n]*)") }
		end)
		return result
	end

	helpers.it("starts the installed native daemon once while the AI is on", function()
		local result = detect_ollama(function(core, world)
			core.set_runtime_llm_enabled(true)
			Fixture.install_ollama(world)
		end)
		helpers.assert_eq(result.starts, 1)
		helpers.assert_nil(result.refusal)
	end)

	helpers.it("still reports Ollama when its start raises", function()
		local result = detect_ollama(function(core, world)
			core.set_runtime_llm_enabled(true)
			Fixture.install_ollama(world)
			world.answers["ollama.ensure_running"] = function() error("spawn refused") end
		end)
		helpers.assert_eq(result.results, { "ollama" })
	end)

	helpers.it("starts nothing and says why otherwise", function()
		local off = detect_ollama(function(_, world) Fixture.install_ollama(world) end)
		helpers.assert_eq(off.starts, 0)
		helpers.assert_eq(off.refusal, "the AI is off.")
		local absent = detect_ollama(function(core) core.set_runtime_llm_enabled(true) end)
		helpers.assert_eq(absent.starts, 0)
		helpers.assert_eq(absent.refusal, "Ollama is not installed.")
		local external = detect_ollama(function(core, world)
			core.set_runtime_llm_enabled(true)
			world.binary = { path = "/Applications/Ollama.app/ollama", kind = world.SOURCE_APP }
		end)
		helpers.assert_eq(external.starts, 0)
		helpers.assert_contains(external.refusal, "The selected Ollama service is managed outside ")
	end)

	helpers.it("never starts Ollama for another verdict", function()
		Fixture.with_core(nil, function(core, world)
			core.set_runtime_llm_enabled(true)
			Fixture.install_ollama(world)
			answer(detect(core, world), DOWN, MLX_UP)
			helpers.assert_eq(#Fixture.calls(world, "ollama.ensure_running"), 0)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 5/ Raising Client =======
-- =================================
-- =================================

helpers.describe("Backend detection over a raising HTTP client", function()
	--- Makes the client raise for one URL, or for every URL.
	local function raise_for(world, url, before)
		world.on_get = function(request)
			if url == nil or request.url == url then
				if before then before(request) end
				error("malformed URL")
			end
		end
	end

	helpers.it("counts the raising server as absent and still uses the other", function()
		Fixture.with_core(nil, function(core, world)
			raise_for(world, OLLAMA_PROBE)
			local run = detect(core, world)
			run.mlx.answer(table.unpack(MLX_UP))
			helpers.assert_eq(run.results, { "mlx" })
			helpers.assert_contains(Fixture.logged(world, "error"), "threw synchronously for the Ollama probe")
		end)
		Fixture.with_core(nil, function(core, world)
			raise_for(world, MLX_PROBE)
			local run = detect(core, world)
			run.ollama.answer(table.unpack(OLLAMA_UP))
			helpers.assert_eq(run.results, { "ollama" })
			helpers.assert_contains(Fixture.logged(world, "error"), "threw synchronously for the MLX probe")
		end)
	end)

	helpers.it("concludes at once when both raise", function()
		Fixture.with_core(nil, function(core, world)
			raise_for(world, nil)
			helpers.assert_eq(detect(core, world).results, { "inconnu" })
		end)
	end)

	helpers.it("trusts no answer delivered by a call that then raised", function()
		for url, up in pairs({ [OLLAMA_PROBE] = OLLAMA_UP, [MLX_PROBE] = MLX_UP }) do
			Fixture.with_core(nil, function(core, world)
				raise_for(world, url, function(request) request.answer(table.unpack(up)) end)
				local run = detect(core, world)
				local other = url == OLLAMA_PROBE and run.mlx or run.ollama
				other.answer(table.unpack(DOWN))
				helpers.assert_eq(core.get_backend(), "inconnu", url)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 6/ Connection Warmup =======
-- ====================================
-- ====================================

helpers.describe("Connection warmup", function()
	helpers.it("pings both configured servers and ignores what they answer", function()
		Fixture.with_core(nil, function(core, world)
			core.warm_up_connections()
			helpers.assert_eq(#world.http, 2)
			helpers.assert_eq(world.http[1].url, OLLAMA_PROBE)
			helpers.assert_eq(world.http[2].url, MLX_PROBE)
			for _, request in ipairs(world.http) do
				helpers.assert_eq(request.headers, {})
				request.answer(200, '{"object":"list","version":"1"}')
			end
			helpers.assert_eq(core.get_backend(), "ollama", "a ping is no detection")
		end)
	end)

	helpers.it("survives a client that raises", function()
		Fixture.with_core(nil, function(core, world)
			world.on_get = function() error("client gone") end
			core.warm_up_connections()
			helpers.assert_eq(#world.http, 1, "the raise ends this best-effort ping")
		end)
	end)
end)

helpers.describe("Backend dispatch", function()
	helpers.it("asks readiness of the selected backend only", function()
		for backend, port in pairs({ mlx = "mlx", api = "remote", ollama = "ollama" }) do
			Fixture.with_core(nil, function(core, world)
				helpers.assert_true(core.set_backend(backend))
				world.answers[port .. ".is_ready"] = true
				helpers.assert_eq(core.is_backend_ready(), true, backend)
				for _, other in ipairs({ "mlx", "remote", "ollama" }) do
					helpers.assert_eq(#Fixture.calls(world, other .. ".is_ready"), other == port and 1 or 0, other)
				end
			end)
		end
	end)
end)
