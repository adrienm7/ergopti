--- tests/unit/ai/engine/local_servers/test_warmup_report_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Warmup Report Tests
--- DESCRIPTION:
--- Proves what the warmup chain writes to the log, with its level and tag, for
--- each way a chain starts, fails, retries and ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("ai.engine.ollama.local_model_policy")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.ai.engine.runtime.warmup_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")

local SUBJECT = "ai.engine.local_servers.warmup"
local BASE_MS = Timings.ms("llm", "warmup_retry_base_ms")

--- Runs one scenario over the warmup world and a tagged logger.
--- @param scenario function Receives (Warmup, world, lines).
local function run(scenario)
	World.run(function(_, world)
		local Warmup, lines = Tagged.reload(SUBJECT)
		scenario(Warmup, world, lines)
	end)
end

--- The lines logged since an index, as "level: text"; every tag is checked.
local function since(lines, first)
	local found = {}
	for index = first + 1, #lines do
		helpers.assert_eq(lines[index].tag, SUBJECT)
		found[#found + 1] = lines[index].level .. ": " .. lines[index].text
	end
	return found
end

--- A typed load failure as the transport publishes it.
local function failure(reason)
	return { reason = reason, model = "qwen:2b", base_url = World.ORIGIN }
end

helpers.describe("Warmup report: initialization", function()
	helpers.it("warmup-report: a binding is traced from start to success", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			helpers.assert_eq(since(lines, 0), { "start: Initializing…", "success: Initialized." })
			local first = #lines
			Warmup.init(world.ports)
			helpers.assert_eq(since(lines, first), { "start: Initializing…",
				"error: Warmup already initialized — a second owner was refused." })
		end)
	end)

	helpers.it("warmup-report: incomplete ports and an unbound schedule are reported", function()
		run(function(Warmup, _, lines)
			Warmup.init({})
			helpers.assert_eq(since(lines, 0), { "start: Initializing…",
				"error: Warmup initialization refused: incomplete ports." })
			local first = #lines
			Warmup.schedule("resume")
			helpers.assert_eq(since(lines, first),
				{ "debug: Warmup not initialized — 'resume' schedules nothing." })
		end)
	end)
end)

helpers.describe("Warmup report: chain", function()
	helpers.it("warmup-report: a scheduled chain and its loaded model are reported", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			local first = #lines
			Warmup.schedule("enable")
			helpers.assert_eq(since(lines, first), { "debug: Warmup scheduled (enable)." })
			world.fire()
			first = #lines
			world.requests[1].on_done(true)
			helpers.assert_eq(since(lines, first), { "info: Ollama model loaded — ready for predictions." })
		end)
	end)

	helpers.it("warmup-report: a target that cannot be read names its cause", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			world.target_raises = true
			local first = #lines
			Warmup.schedule("enable")
			local found = since(lines, first)
			helpers.assert_eq(#found, 1)
			helpers.assert_contains(found[1], "error: The warmup target could not be read: ")
			helpers.assert_contains(found[1], "target unavailable")
		end)
	end)

	helpers.it("warmup-report: a chain whose target vanished says why it ended", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.target = nil
			local first = #lines
			world.fire()
			helpers.assert_eq(since(lines, first), { "debug: Warmup ended: no Ollama model may be loaded now." })
		end)
	end)

	helpers.it("warmup-report: a timer refusal is an error", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			world.refuse_timer = false
			local first = #lines
			Warmup.schedule("enable")
			helpers.assert_eq(since(lines, first), { "debug: Warmup scheduled (enable).",
				"error: The warmup timer could not be armed — the model loads on the first prediction." })
		end)
	end)

	helpers.it("warmup-report: a chain deferred behind an unreleased timer is a warning", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.refuse_cancel = true
			world.target = { origin = World.ORIGIN, model = "other" }
			local first = #lines
			Warmup.schedule("switch")
			local found = since(lines, first)
			helpers.assert_eq(found[#found],
				"warn: Warmup for 'switch' deferred: the previous chain still owns its timer.")
		end)
	end)
end)

helpers.describe("Warmup report: failed attempts", function()
	for _, case in ipairs({ { "a transport reason", "connection refused", "connection refused" },
		{ "no reason", nil, "unclassified failure" },
		{ "a typed reason", { reason = "other" }, "unclassified failure" } }) do
		helpers.it("warmup-report: a failed attempt logs " .. case[1], function()
			run(function(Warmup, world, lines)
				World.begin(Warmup, world)
				local first = #lines
				world.requests[1].on_done(false, case[2])
				helpers.assert_eq(since(lines, first), { "info: Warmup attempt failed (" .. case[3]
					.. ") — next attempt in " .. (BASE_MS * 2) .. " ms." })
			end)
		end)

		helpers.it("warmup-report: a late failure beside a retry logs " .. case[1], function()
			run(function(Warmup, world, lines)
				world.build = function() return world.operation(false) end
				World.begin(Warmup, world)
				local first = #lines
				world.requests[1].on_done(false, case[2])
				helpers.assert_eq(since(lines, first), { "info: Warmup attempt failed (" .. case[3]
					.. ") — the pending retry timer is retained." })
			end)
		end)
	end

	helpers.it("warmup-report: a missing model ends the chain with its reason", function()
		run(function(Warmup, world, lines)
			World.begin(Warmup, world)
			local first = #lines
			world.requests[1].on_done(false, failure(Policy.MODEL_MISSING))
			helpers.assert_eq(since(lines, first),
				{ "info: Warmup ended: Ollama does not have the selected model." })
		end)
	end)
end)

helpers.describe("Warmup report: repair and refusal", function()
	helpers.it("warmup-report: an accepted repair pull is reported", function()
		run(function(Warmup, world, lines)
			world.ports.repair = function() return true end
			World.begin(Warmup, world)
			local first = #lines
			world.requests[1].on_done(false, failure(Policy.MODEL_LOAD_FAILED))
			helpers.assert_eq(since(lines, first),
				{ "info: Warmup ended: Ollama could not load the model, which is pulled once more." })
		end)
	end)

	helpers.it("warmup-report: a refused repair pull is an error naming the answer", function()
		run(function(Warmup, world, lines)
			world.ports.repair = function() return "busy" end
			World.begin(Warmup, world)
			local first = #lines
			world.requests[1].on_done(false, failure(Policy.MODEL_LOAD_FAILED))
			helpers.assert_eq(since(lines, first)[1],
				"error: The repair pull of a model Ollama could not load was refused: busy.")
		end)
	end)

	for _, case in ipairs({
		{ "a raising request", function() error("boom") end, "request raised" },
		{ "a refusal text", function() return "no transport" end, "no transport" },
		{ "a false answer", function() return false end, "request raised" },
	}) do
		helpers.it("warmup-report: " .. case[1] .. " is a warning naming it", function()
			run(function(Warmup, world, lines)
				world.build = case[2]
				Warmup.init(world.ports)
				Warmup.schedule("enable")
				local first = #lines
				world.fire()
				helpers.assert_eq(since(lines, first),
					{ "warn: The warmup request was refused before it was sent: " .. case[3] .. "." })
			end)
		end)
	end
end)

helpers.describe("Warmup report: teardown", function()
	helpers.it("warmup-report: a retained timer is an error and a teardown is reported", function()
		run(function(Warmup, world, lines)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.refuse_cancel = true
			local first = #lines
			helpers.assert_eq(Warmup.shutdown(), false)
			helpers.assert_eq(since(lines, first),
				{ "error: The warmup timer could not be cancelled — its ownership is retained." })
			world.refuse_cancel = false
			first = #lines
			helpers.assert_eq(Warmup.shutdown(), true)
			helpers.assert_eq(since(lines, first), { "info: Shut down." })
		end)
	end)
end)
