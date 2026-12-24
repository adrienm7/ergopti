--- tests/unit/ai/engine/ollama/managed/test_local_model_probe_behaviour.lua

--- ==============================================================================
--- MODULE: Local Model Presence Probe Behaviour
--- DESCRIPTION:
--- Drives the model presence probe over a fake prediction engine and a fake HTTP
--- client: what it asks, what it answers, and that a runtime receipt withdrawn
--- at any step (before the request, in flight, while decoding) stops it silently.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "ai.engine.ollama.local_model_probe"
local ENGINE, HTTP = "ai.engine.prediction.engine", "core.network.adapters.http_client"
local POLICY = "ai.engine.ollama.local_model_policy"
local ORIGIN = "http://127.0.0.1:11435"

--- Runs body(world) with a probe over the fakes, then restores every module.
--- world.on_current(count) can revoke or replace the owner on its nth reading.
local function with_probe(body)
	local names = { MODULE, ENGINE, HTTP, POLICY }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local world = { admitted = true, readings = 0, captures = 0, requests = {}, answers = {}, dispatched = true, receipts = {} }
	world.engine = {
		capture_runtime_response = function() world.captures = world.captures + 1; return "captured" end,
		runtime_response_current = function(receipt, base_url)
			world.readings = world.readings + 1
			world.receipts[#world.receipts + 1] = { receipt, base_url }
			if world.on_current then world.on_current(world.readings) end
			return world.admitted
		end,
	}
	package.loaded[ENGINE] = world.engine
	package.loaded[HTTP] = { get = function(url, headers, options, done)
		world.requests[#world.requests + 1] = { url = url, headers = headers, options = options, done = done }
		return world.dispatched
	end }
	local ok, failure = pcall(function()
		world.probe = helpers.load_module(MODULE)
		function world.verify(model, receipt, base_url)
			return world.probe.verify(base_url or ORIGIN, model, "owner", function(...)
				world.answers[#world.answers + 1] = { count = select("#", ...), ... }
			end, receipt)
		end
		body(world)
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, failure)
end

--- A completed tags answer naming the given models.
local function listing(...)
	local rows = {}
	for _, name in ipairs({ ... }) do rows[#rows + 1] = '{"name":"' .. name .. '"}' end
	return { ok = true, status = 200, body = '{"models":[' .. table.concat(rows, ",") .. "]}" }
end

--- Every way the engine stops being the captured owner.
local REPLACEMENTS = {
	engine = function(world) package.loaded[ENGINE] = { capture_runtime_response = world.engine.capture_runtime_response,
		runtime_response_current = world.engine.runtime_response_current } end,
	capture = function(world) world.engine.capture_runtime_response = function() return "captured" end end,
	current = function(world) world.engine.runtime_response_current = function() return true end end,
}

helpers.describe("Local model presence probe", function()
	helpers.it("lists the origin's models under the caller's HTTP owner and the shared deadline", function()
		with_probe(function(world)
			helpers.assert_eq(world.verify("Qwen:2b", "receipt"), true)
			helpers.assert_eq(#world.requests, 1)
			local request = world.requests[1]
			helpers.assert_eq(request.url, ORIGIN .. "/api/tags")
			helpers.assert_eq(request.headers, {})
			helpers.assert_eq(request.options.owner, "owner")
			helpers.assert_eq(request.options.timeout_ms, 1500)
			helpers.assert_eq(request.options.authorized(), true)
			world.admitted = false
			helpers.assert_eq(request.options.authorized(), false)
			helpers.assert_eq(world.answers, {}, "nothing is answered before the listing")
			helpers.assert_eq(world.captures, 0, "the producer's own receipt is used")
			for _, seen in ipairs(world.receipts) do helpers.assert_eq(seen, { "receipt", ORIGIN }) end
		end)
	end)

	helpers.it("captures one receipt when the caller has none", function()
		with_probe(function(world)
			helpers.assert_eq(world.verify("qwen:2b"), true)
			world.requests[1].done(listing("qwen:2b"))
			helpers.assert_eq(world.captures, 1)
			for _, seen in ipairs(world.receipts) do helpers.assert_eq(seen, { "captured", ORIGIN }) end
		end)
	end)

	helpers.it("answers true or false for a listing, nil and the reason for a failed one", function()
		with_probe(function(world)
			world.verify("Qwen", "receipt")
			local done = world.requests[1].done
			done(listing("other:1b", "qwen:latest"))
			done(listing("qwen:2b"))
			done({ ok = false })
			helpers.assert_eq(world.answers, { { count = 1, true }, { count = 1, false },
				{ count = 2, nil, "model_list_unavailable" } })
		end)
	end)

	helpers.it("reports a dispatch only when the client accepted it", function()
		for _, answer in ipairs({ false, "queued" }) do
			with_probe(function(world)
				world.dispatched = answer
				helpers.assert_eq(world.verify("qwen:2b", "receipt"), false)
			end)
		end
	end)

	helpers.it("answers an invalid model or origin at once, without a request", function()
		for _, case in ipairs({ { "", ORIGIN }, { "qwen:2b", "file:///etc" } }) do
			with_probe(function(world)
				helpers.assert_eq(world.verify(case[1], "receipt", case[2]), false)
				helpers.assert_eq(world.requests, {})
				helpers.assert_eq(world.answers, { { count = 2, nil, "invalid local model or origin" } })
			end)
		end
	end)

	helpers.it("a receipt that is not exactly current neither asks nor answers", function()
		for _, admitted in ipairs({ false, "yes" }) do
			with_probe(function(world)
				world.admitted = admitted
				helpers.assert_eq(world.verify("", "receipt"), false)
				helpers.assert_eq(world.verify("qwen:2b", "receipt"), false)
				helpers.assert_eq(world.requests, {})
				helpers.assert_eq(world.answers, {})
				helpers.assert_eq(world.readings, 2, "a refused receipt is read once, before anything else")
			end)
		end
	end)
end)

helpers.describe("Local model presence probe: replaced engine", function()
	helpers.it("a replaced engine or engine entry is refused, whichever part changed", function()
		for label, replace in pairs(REPLACEMENTS) do
			with_probe(function(world)
				replace(world)
				helpers.assert_eq(world.verify("qwen:2b", "receipt"), false, label)
				helpers.assert_eq(world.readings, 0, label .. ": the stale owner is not even asked")
				helpers.assert_eq(world.requests, {}, label)
			end)
			-- The owner's own answer can replace it: the admission is read back.
			with_probe(function(world)
				world.on_current = function() replace(world) end
				helpers.assert_eq(world.verify("", "receipt"), false, label)
				helpers.assert_eq(world.readings, 1, label)
				helpers.assert_eq(world.answers, {}, label)
			end)
		end
	end)

	helpers.it("a receipt withdrawn between two steps stops the probe silently", function()
		-- Readings 1 and 2 frame the request, 3 and 4 frame the decoding.
		with_probe(function(world)
			world.on_current = function(count) world.admitted = count < 2 end
			helpers.assert_eq(world.verify("", "receipt"), false)
			helpers.assert_eq(world.answers, {})
			helpers.assert_eq(world.requests, {})
		end)
		for last = 2, 3 do
			with_probe(function(world)
				world.on_current = function(count) world.admitted = count <= last end
				helpers.assert_eq(world.verify("qwen:2b", "receipt"), true)
				world.requests[1].done(listing("qwen:2b"))
				helpers.assert_eq(world.answers, {}, "admitted " .. last .. " times")
				helpers.assert_eq(world.readings, last + 1, "the refusal ends the probe")
			end)
		end
	end)

	helpers.it("refuses to load over an engine without the receipt owner", function()
		for _, missing in ipairs({ "capture_runtime_response", "runtime_response_current" }) do
			with_probe(function(world)
				world.engine[missing] = nil
				local ok, failure = pcall(helpers.load_module, MODULE)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(failure), "original runtime response owner unavailable")
			end)
		end
	end)
end)

return true
