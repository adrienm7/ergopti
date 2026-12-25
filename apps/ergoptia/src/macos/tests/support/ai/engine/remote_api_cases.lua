--- tests/support/ai/engine/remote_api_cases.lua

--- ==============================================================================
--- MODULE: Remote API Test Cases
--- DESCRIPTION:
--- The entries, catalogues, recorded resolutions and interrupted warmups the
--- remote backend's unit files share, over remote_api_world.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local M = {}

--- A complete provider descriptor, changed by the given fields.
function M.provider(changes)
	local descriptor = { label = "Alpha", base_url = "https://alpha.example/v1", default_model = "alpha-1", format = "openai" }
	for key, value in pairs(changes or {}) do
		if value == "ABSENT" then descriptor[key] = nil else descriptor[key] = value end
	end
	return descriptor
end

--- A complete catalogue, changed by the given top-level fields.
function M.catalogue(changes)
	local root = {
		provider_order = { "alpha" },
		providers = { alpha = M.provider() },
		model_prices = { ["alpha-1"] = { ["in"] = 2, out = 6 } },
		test_request = { system_prompt = "Probe", user_text = "ping", temperature = 0, max_tokens = 16 },
		decisions_test = { state = "state", questions = { ok = { type = "text" } } },
	}
	for key, value in pairs(changes or {}) do
		if value == "ABSENT" then root[key] = nil else root[key] = value end
	end
	return require("core.text.engine.json").encode(root)
end

--- An OpenAI entry, changed by the given fields.
function M.entry(id, token, changes)
	local made = { id = id, provider = "openai", token = token or "plain", model = "gpt-4o-mini" }
	for key, value in pairs(changes or {}) do made[key] = value end
	return made
end

--- A callback that records its arguments.
function M.recorder()
	local calls = {}
	return function(...) calls[#calls + 1] = table.pack(...) end, calls
end

--- Starts one resolution; its answers accumulate in the returned table.
function M.resolve(world)
	local waiter = { answers = {} }
	waiter.lease = world.remote.resolve_active_entry(function(ok, resolved, reason)
		waiter.answers[#waiter.answers + 1] = { ok = ok, token = resolved and resolved.token, entry = resolved, reason = reason }
	end)
	return waiter
end

--- Asserts the one refusal a waiter received.
function M.assert_refused(waiter, reason)
	helpers.assert_eq(#waiter.answers, 1, "one terminal answer")
	helpers.assert_eq(waiter.answers[1].ok, false)
	helpers.assert_nil(waiter.answers[1].entry)
	helpers.assert_eq(waiter.answers[1].reason, reason)
end

--- Runs a callback over a world whose warmup a pause interrupted.
--- @param token string|nil The entry's stored key.
--- @param callback function Receives (world, remote, timers added, probes added).
function M.interrupted(token, callback)
	World.with(nil, function(world)
		world.select({ id = "a", provider = "openai", token = token or "plain", model = "m" })
		helpers.assert_eq(world.remote.warmup("m", "p"), true)
		helpers.assert_eq(world.remote.pause_warmup(), true)
		world.logs = {}
		local first_probe = #world.requests
		callback(world, world.remote, function() return #world.timers end, function() return #world.requests - first_probe end)
	end)
end

--- Stages the resume while the script is still paused, then lifts the pause.
function M.stage(world)
	world.paused = true
	local staged = world.remote.resume_warmup()
	world.paused = false
	return staged, world.timers[#world.timers]
end

return M
