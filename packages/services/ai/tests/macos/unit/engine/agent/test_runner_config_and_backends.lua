--- tests/unit/ai/engine/agent/test_runner_config_and_backends.lua

--- ==============================================================================
--- MODULE: AI Agent Configuration, Notices and Backend Resolution
--- DESCRIPTION:
--- The runner's foundations: agent.json is checked field by field and read
--- once, settings start at the manifest defaults and are never shared by
--- reference, an unshown notice and a missing module are reported, and a System
--- setting resolves to the place its requests go or to the reason it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local with_world = Fixture.with_world

local SECTIONS = { "system1", "system2", "actions", "source_kinds", "default_models", "learning" }

--- A copy of the shipped agent.json a case may damage.
local function config_copy() return json.decode(json.encode(World.CONFIG)) end

--- Serves `raw` as the next agent.json and forgets the one already read.
--- @return table reads The paths the runner asked for.
local function serve(runner, raw)
	local FileSystem = require("core.fs.adapters.file_system")
	local reads, real = {}, FileSystem.read
	FileSystem.read = function(path, ...)
		if not tostring(path):find("agent.json", 1, true) then return real(path, ...) end
		reads[#reads + 1] = path
		return raw
	end
	runner.reset()
	return reads
end

helpers.describe("AI agent configuration", function()
	helpers.it("reads agent.json once and again only after a reset", function()
		with_world(nil, function(_, runner)
			local reads = serve(runner, json.encode(config_copy()))
			local first = runner.config()
			helpers.assert_eq(runner.config(), first, "the same decoded table")
			helpers.assert_eq(#reads, 1)
			helpers.assert_true(reads[1]:find("ai/data/agent.json", 1, true) ~= nil, reads[1])
			runner.reset()
			runner.config()
			helpers.assert_eq(#reads, 2)
		end)
	end)

	helpers.it("accepts a configuration that lists no tool", function()
		with_world(nil, function(_, runner)
			local config = config_copy()
			config.max_tools = 0
			serve(runner, json.encode(config))
			helpers.assert_eq(runner.config().max_tools, 0)
		end)
	end)

	--- @param raw string|nil The file served.
	--- @param expected string What the raised error says.
	local function refused(raw, expected)
		with_world(nil, function(_, runner)
			serve(runner, raw)
			local ok, err = pcall(runner.config)
			helpers.assert_eq(ok, false, "a broken install raises")
			helpers.assert_true(tostring(err):find(expected, 1, true) ~= nil, tostring(err))
			helpers.assert_eq(pcall(runner.config), false, "the broken file is never cached")
		end)
	end

	helpers.it("raises on an unreadable file", function() refused(nil, "agent.json is unreadable") end)

	helpers.it("raises on a file that is not a JSON object", function()
		refused("{ broken", "agent.json is not valid JSON")
		refused("12", "agent.json is not valid JSON")
	end)

	helpers.it("names each required table that is missing", function()
		for _, key in ipairs(SECTIONS) do
			local config = config_copy()
			config[key] = "text"
			refused(json.encode(config), "field '" .. key .. "' must be a table")
		end
	end)

	helpers.it("requires a tool count that is a number, zero or more", function()
		for _, bad in ipairs({ "12", -1 }) do
			local config = config_copy()
			config.max_tools = bad
			refused(json.encode(config), "field 'max_tools' must be a number")
		end
	end)
end)

helpers.describe("AI agent settings state", function()
	helpers.it("starts each setting at its manifest default", function()
		with_world(nil, function(_, runner)
			local Manifest = require("menu.engine.manifest_reader")
			local Keys = require("settings._generated.keys")
			runner.reset()
			for key, path in pairs({
				llm_agent_system1 = Keys.KEY.LLM_AGENT_SYSTEM1, llm_agent_system2 = Keys.KEY.LLM_AGENT_SYSTEM2,
				llm_agent_mode = Keys.KEY.LLM_AGENT_MODE, llm_agent_disabled_apps = Keys.KEY.LLM_AGENT_DISABLED_APPS,
			}) do
				local found, value = runner.get_runtime_setting(key)
				helpers.assert_eq(found, true, key)
				helpers.assert_eq(json.encode(value), json.encode(Manifest.default_for(path)), key)
			end
			local found, value = runner.get_runtime_setting("llm_agent_nothing")
			helpers.assert_eq(found, false)
			helpers.assert_nil(value)
		end)
	end)

	helpers.it("hands out copies of the excluded applications, never its own entries", function()
		with_world(nil, function(_, runner)
			helpers.assert_eq(runner.set_disabled_apps({ { name = "Slack", bundleID = "s" }, { name = "Mail" } }), true)
			local _, first = runner.get_runtime_setting("llm_agent_disabled_apps")
			helpers.assert_eq(#first, 2)
			helpers.assert_eq(first[1].bundleID, "s")
			helpers.assert_eq(first[2].name, "Mail")
			first[1].name = "changed"
			first[2] = nil
			local _, second = runner.get_runtime_setting("llm_agent_disabled_apps")
			helpers.assert_eq(second[1].name, "Slack")
			helpers.assert_eq(second[2].name, "Mail")
		end)
	end)
end)

helpers.describe("AI agent notices and dependencies", function()
	--- Shows the "no System 1" notice over a replaced tooltip.
	--- @param tooltip any The module the runner finds.
	--- @return table world
	local function notice_over(tooltip, check)
		with_world({ system1 = "" }, function(world, runner)
			package.loaded["core.ui.ui.tooltip"] = tooltip
			helpers.assert_eq(runner.toggle_auto(), false)
			check(world)
		end)
	end

	helpers.it("shows a notice as forced plain text and stays quiet once it is shown", function()
		local calls = {}
		notice_over({ show = Fixture.recorder(calls, true) }, function(world)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(calls[1].n, 3)
			helpers.assert_eq(calls[1][1], world.i18n.get("llm.agent.no_system1"))
			helpers.assert_eq(calls[1][2], true)
			helpers.assert_eq(calls[1][3], true)
			helpers.assert_eq(Fixture.count(world, "warn", "was not shown"), 0)
		end)
	end)

	helpers.it("warns about a notice the tooltip refused, raised on or cannot show", function()
		for label, tooltip in pairs({
			refused = { show = function() return false end },
			truthy = { show = function() return "yes" end },
			raised = { show = function() error("canvas gone") end },
			mute = {},
			absent = "no tooltip",
		}) do
			notice_over(tooltip, function(world)
				local line = Fixture.line(world, "warn", "Agent notice 'llm.agent.no_system1' was not shown")
				helpers.assert_true(line ~= nil, label)
				if label == "raised" then helpers.assert_true(line:find("canvas gone", 1, true) ~= nil, line) end
			end)
		end
	end)

	helpers.it("refuses an action whose module is missing, lacks its function or cannot load", function()
		local name = "shortcuts.engine.actions.text"
		for label, module in pairs({ lacking = {}, scalar = "text", raising = false }) do
			with_world(nil, function(world, runner)
				local preload = package.preload[name]
				if module == false then
					package.loaded[name] = nil
					package.preload[name] = function() error("no text module") end
				else
					package.loaded[name] = module
				end
				local ok, started = pcall(runner.run_selection)
				package.preload[name] = preload
				helpers.assert_true(ok, tostring(started))
				helpers.assert_eq(started, false, label)
				local line = Fixture.line(world, "error", "'" .. name .. ".read_copied_selection' is unavailable")
				helpers.assert_true(line ~= nil, label)
				if label == "raising" then helpers.assert_true(line:find("no text module", 1, true) ~= nil, line) end
				helpers.assert_eq(#world.posts, 0)
			end)
		end
	end)

	helpers.it("counts the script as paused only on an explicit true", function()
		for _, control in ipairs({ true, {}, { is_paused = true }, { is_paused = function() return "yes" end },
			{ is_paused = function() return false end } }) do
			with_world(nil, function(world, runner)
				package.loaded["shortcuts.engine.script_control"] = control
				helpers.assert_eq(runner.run_selection(), true)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)
end)

helpers.describe("AI agent backend resolution", function()
	helpers.it("reports an empty setting as off and a malformed one as invalid", function()
		with_world(nil, function(_, runner)
			for label, case in pairs({ empty = { "", "off" }, absent = { nil, "off" },
				malformed = { "Not A Backend", "invalid" }, ["no model"] = { "nowhere", "no_model" } }) do
				local backend, reason = runner.resolve_backend(case[1])
				helpers.assert_nil(backend, label)
				helpers.assert_eq(reason, case[2], label)
			end
		end)
	end)

	helpers.it("sends the local backend to Ollama with the named or default model", function()
		with_world(nil, function(_, runner)
			for value, model in pairs({ ["local"] = World.CONFIG.default_models["local"], ["local|qwen3:14b"] = "qwen3:14b" }) do
				local backend, reason = runner.resolve_backend(value)
				helpers.assert_nil(reason)
				helpers.assert_eq(backend.kind, "local")
				helpers.assert_eq(backend.format, "ollama")
				helpers.assert_eq(backend.backend, "local")
				helpers.assert_eq(backend.model, model)
				helpers.assert_nil(backend.provider)
			end
		end)
	end)

	helpers.it("describes a ready provider by its id, format and model", function()
		with_world(nil, function(_, runner)
			local backend = runner.resolve_backend("cerebras|llama-x")
			helpers.assert_eq(backend.kind, "remote")
			helpers.assert_eq(backend.provider, "cerebras")
			helpers.assert_eq(backend.backend, "cerebras")
			helpers.assert_eq(backend.format, "openai")
			helpers.assert_eq(backend.model, "llama-x")
		end)
	end)

	helpers.it("passes on why a provider cannot be used, asking for System 2 unless told otherwise", function()
		with_world(nil, function(_, runner)
			local api = require("ai.engine").api_remote
			api.set_entries({
				{ id = "jev", provider = "typesafe", token = "k", model = "jev-latest" },
				{ id = "open", provider = "openai", token = "", model = "gpt-4o-mini" },
			})
			for value, expected in pairs({ typesafe = "unsupported", openai = "missing_token", cerebras = "no_entry",
				["nowhere|m"] = "unknown_provider" }) do
				local backend, reason = runner.resolve_backend(value)
				helpers.assert_nil(backend, value)
				helpers.assert_eq(reason, expected, value)
			end
			local triage = runner.resolve_backend("typesafe", "system1")
			helpers.assert_eq(triage.format, "decisions")
			helpers.assert_eq(triage.provider, "typesafe")
		end)
	end)
end)

helpers.describe("AI agent configured settings", function()
	helpers.it("counts a setting as configured only when it names a backend with a model", function()
		with_world(nil, function(_, runner)
			for _, value in ipairs({ "", "Not A Backend", "nowhere" }) do
				helpers.assert_eq(runner.is_configured(value), false, value)
			end
			helpers.assert_eq(runner.is_configured(nil), false)
			-- A provider with no API entry is configured: only the request refuses it
			for _, value in ipairs({ "local", "cerebras", "openai", "nowhere|m" }) do
				helpers.assert_eq(runner.is_configured(value), true, value)
			end
		end)
	end)

	helpers.it("asks Jev's questions only of a decisions provider or a typesafe/ model on Backboard", function()
		with_world(nil, function(_, runner)
			local cases = {
				{ { format = "decisions", model = "jev-latest" }, true },
				{ { format = "backboard", model = "typesafe/jev-1.13" }, true },
				{ { format = "backboard", model = "typesafe" }, false },
				{ { format = "backboard", model = "openai/typesafe/x" }, false },
				{ { format = "backboard" }, false },
				{ { format = "openai", model = "typesafe/jev-1.13" }, false },
			}
			for index, case in ipairs(cases) do
				helpers.assert_eq(runner.is_jev_backend(case[1]), case[2], "case " .. index)
			end
			helpers.assert_eq(runner.is_jev_backend(nil), false)
			helpers.assert_eq(runner.is_jev_backend("decisions"), false)
		end)
	end)
end)
