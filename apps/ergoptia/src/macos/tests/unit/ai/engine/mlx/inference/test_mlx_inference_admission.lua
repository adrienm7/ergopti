--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_admission.lua

--- ==============================================================================
--- MODULE: MLX request engine — injected state and request admission
--- DESCRIPTION:
--- Pins what M.init() refuses, that no request leaves before it, what a request
--- that cannot be prepared reports, and which HTTP client sends it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")





-- ==================================
-- ==================================
-- ======= 1/ Injected State ========
-- ==================================
-- ==================================

helpers.describe("MLX request engine initialisation", function()
	for _, case in ipairs({
		{ name = "no context", ctx = nil,
			error = "ApiMlxInference.init(): ctx must be a table — module non-functional." },
		{ name = "a context without its stream", ctx = { cancel_streaming = function() end },
			error = "ApiMlxInference.init(): ctx.stream must be the shared streaming-state table." },
		{ name = "a context without its teardown", ctx = { stream = { generation = 0 } },
			error = "ApiMlxInference.init(): ctx.cancel_streaming must be a function." },
	}) do
		helpers.it("refuses " .. case.name .. " and sends nothing", function()
			World.inference(function(world, engine)
				engine.init(case.ctx)
				helpers.assert_eq(world.lines, { { level = "error", channel = World.CHANNEL, text = case.error } })
				world.post()
				helpers.assert_eq({ world.failures, #world.posts, #world.timers }, { 1, 0, 0 })
				world.stream()
				helpers.assert_eq({ world.failures, #world.tasks, #world.paths }, { 2, 0, 0 })
				for _, name in ipairs({ "post_and_parse", "post_and_parse_streaming" }) do
					helpers.assert_true(world.logged_exactly("error", "'" .. name
						.. "' called before ApiMlxInference.init() — controller state not injected."), name)
				end
			end, { uninitialised = true })
		end)
	end

	helpers.it("announces a complete context", function()
		World.inference(function(world, engine)
			engine.init(world.ctx)
			helpers.assert_eq(world.lines,
				{ { level = "debug", channel = World.CHANNEL, text = "ApiMlxInference initialized." } })
			helpers.assert_eq(world.post().url, World.COMPLETIONS_URL)
			helpers.assert_eq(world.failures, 0)
		end, { uninitialised = true })
	end)

	helpers.it("keeps the state it has when a later context is refused", function()
		World.inference(function(world, engine)
			engine.init({ stream = {} })
			helpers.assert_eq(world.post().url, World.COMPLETIONS_URL)
		end)
	end)

	helpers.it("exposes the shared deduplication default", function()
		World.inference(function(_, engine)
			local common = require("ai.engine.api.common")
			helpers.assert_eq(engine.DEDUPLICATION_ENABLED, true)
			helpers.assert_eq(engine.DEDUPLICATION_ENABLED, common.DEFAULT_DEDUPLICATION_ENABLED)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Refused Requests =========
-- =====================================
-- =====================================

helpers.describe("MLX request that cannot be prepared", function()
	helpers.it("fails a request whose payload does not encode", function()
		World.inference(function(world)
			world.encode_outcomes = { "fail" }
			world.post()
			helpers.assert_eq({ world.failures, #world.posts, #world.timers }, { 1, 0, 0 })
			helpers.assert_true(world.logged_exactly("error", "Failed to encode MLX payload — SCRIPTED_ENCODE"))
		end)
	end)

	helpers.it("fails a stream whose payload does not encode", function()
		World.inference(function(world)
			world.encode_outcomes = { "fail" }
			world.stream()
			helpers.assert_eq({ world.failures, #world.tasks, #world.paths }, { 1, 0, 0 })
			helpers.assert_true(world.logged_exactly("error",
				"Failed to encode MLX streaming payload — SCRIPTED_ENCODE"))
		end)
	end)

	for _, case in ipairs({
		{ name = "no path", allocation = { nil, "FULL", { dev = 1, ino = 2 } } },
		{ name = "an empty path", allocation = { "", "FULL", { dev = 1, ino = 2 } } },
		{ name = "no identity", allocation = { "/fixture/none", "FULL", nil } },
		{ name = "no device", allocation = { "/fixture/none", "FULL", { ino = 2 } } },
		{ name = "a fractional device", allocation = { "/fixture/none", "FULL", { dev = 1.5, ino = 2 } } },
		{ name = "a textual device", allocation = { "/fixture/none", "FULL", { dev = "1", ino = 2 } } },
		{ name = "a textual inode", allocation = { "/fixture/none", "FULL", { dev = 1, ino = "2" } } },
		{ name = "no inode", allocation = { "/fixture/none", "FULL", { dev = 1 } } },
		{ name = "a fractional inode", allocation = { "/fixture/none", "FULL", { dev = 1, ino = 2.5 } } },
	}) do
		helpers.it("fails a stream allocated with " .. case.name, function()
			World.inference(function(world)
				world.allocation = case.allocation
				world.stream()
				helpers.assert_eq({ world.failures, #world.tasks }, { 1, 0 })
				helpers.assert_true(world.logged_exactly("error",
					"Failed to allocate a private MLX streaming payload: FULL."))
			end)
		end)
	end

	helpers.it("fails a stream whose payload file cannot be written", function()
		World.inference(function(world)
			local path = "/fixture-absent-folder/payload"
			world.allocation = { path, nil, { dev = 1, ino = 2 } }
			world.stream()
			helpers.assert_eq({ world.failures, #world.tasks }, { 1, 0 })
			helpers.assert_eq(world.logged("error",
				"Failed to write temp file '" .. path .. "' for MLX streaming payload: "), 1)
		end)
	end)

	helpers.it("tolerates a caller without a failure callback", function()
		World.inference(function(world)
			world.encode_outcomes = { "fail", "fail" }
			world.post({ on_fail = false })
			world.stream({ on_fail = false })
			helpers.assert_eq(world.logged("error", "SCRIPTED_ENCODE"), 2)
			helpers.assert_eq(world.logged("error", "raised"), 0)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ HTTP Client ==========
-- =================================
-- =================================

helpers.describe("MLX inference client", function()
	helpers.it("sends through the client handed in", function()
		World.inference(function(world, engine)
			helpers.assert_eq(world.post().owner, "own")
			engine.set_inference_client(World.http_client(world, "injected"))
			helpers.assert_eq(world.post().owner, "injected")
		end)
	end)

	helpers.it("refuses a client without cancel and keeps its own", function()
		World.inference(function(world, engine)
			local ok, detail = pcall(engine.set_inference_client, { post = function() end })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "HttpClient lacks: cancel")
			helpers.assert_eq(world.post().owner, "own")
		end)
	end)
end)
