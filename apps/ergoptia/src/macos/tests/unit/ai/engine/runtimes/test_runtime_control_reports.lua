--- tests/unit/ai/engine/runtimes/test_runtime_control_reports.lua

--- ==============================================================================
--- MODULE: Local Runtime Control Reports (macOS)
--- DESCRIPTION:
--- What runtimes/control tells its callers and the log: each refusal reason is
--- the one the benchmark report names, a session says which runtime answers,
--- and a model without a name is never matched against the catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")
local Json = require("core.text.engine.json")

local OLLAMA = "http://127.0.0.1:11435"

--- Injects the fake host.
local function inject(world)
	world.Control.set_deps({
		host = world.host,
		mlx_runtime = function() return true, "/venv/bin/python" end,
		ollama_base_url = function() return OLLAMA end,
	})
end

helpers.describe("runtime control reports", function()
	helpers.it("names its refusals as the benchmark report does", function()
		Fixture.with(function(world)
			local reasons = require("ai.engine.benchmark_core").SKIP_REASON
			for _, name in ipairs({ "unknown_runtime", "unsupported", "runtime_missing", "model_missing",
				"no_free_port" }) do
				helpers.assert_type(reasons[name], "string")
				helpers.assert_eq(world.Control["REASON_" .. name:upper()], reasons[name])
			end
		end)
	end)

	helpers.it("announces the start and says which runtime answers", function()
		Fixture.with(function(world)
			inject(world)
			world.host.answers[OLLAMA .. "/api/tags"] = { 200, Json.encode({ models = { { name = "m:1b" } } }) }
			local session
			world.Control.start({ runtime = "ollama", model = "m:1b" }, function(_, _, value) session = value end)
			helpers.assert_eq(session.runtime, "ollama")
			local line = LogFixture.find(world.logs, "start", "Starting ollama for m:1b (m:1b)")
			helpers.assert_eq(line and line.tag, "ai.engine.runtimes.control")
		end)
	end)

	helpers.it("blames the caller for a missing callback", function()
		Fixture.with(function(world)
			local function careless() world.Control.start({ runtime = "mlx", model = "org/m" }) end
			local _, err = pcall(careless)
			local here = debug.getinfo(careless, "S")
			helpers.assert_contains(tostring(err), here.short_src .. ":" .. here.linedefined .. ":")
		end)
	end)
end)

helpers.describe("runtime control and a model without a name", function()
	helpers.it("resolves none, even when a catalogue entry has no name either", function()
		Fixture.with(function(world)
			world.host.contents["ai/data/models.json"] = Json.encode({ { families = { { models = {
				{ name = "", urls = { mlx = "https://huggingface.co/org/unnamed" } },
			} } } } })
			inject(world)
			helpers.assert_nil(world.Control.resolve_model("mlx", ""))
			helpers.assert_nil(world.Control.resolve_model("ollama", nil))
			helpers.assert_nil(world.Control.resolve_model("ollama", 4))
		end)
	end)

	helpers.it("still takes a native id when the shared tree cannot be resolved", function()
		Fixture.with(function(world)
			local asked = {}
			world.host.shared_path = function() return nil end
			world.host.read_file = function(path) asked[#asked + 1] = path end
			inject(world)
			helpers.assert_eq(world.Control.resolve_model("mlx", "org/m"), "org/m")
			helpers.assert_eq(asked, { "" })
		end)
	end)
end)
