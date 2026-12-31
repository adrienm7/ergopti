--- tests/unit/ai/engine/settings/choices/test_agent_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Settings, What A Choice Says (Linux)
--- DESCRIPTION:
--- Every kept and every refused agent setting is named in the log with its cause,
--- and a damaged agent.json says which of its rules is broken.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_outcome_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")
local Json = require("core.text.engine.json")
local Keys = require("settings._generated.keys").KEY

local NAME = World.NAME

local SOURCE = (function()
	local file = assert(io.open(require("core.fs.engine.paths").shared("ai/data/agent.json"), "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return text
end)()

local WRITES = {
	{ "a kept backend", function(agent) return agent.set_spec("system1", "jev") end, true,
		"info", "Agent system1 backend: jev." },
	{ "a system switched off", function(agent) return agent.set_spec("system2", "") end, true,
		"info", "Agent system2 backend: off." },
	{ "a malformed backend", function(agent) return agent.set_spec("system1", "Bad Spec") end, false,
		"error", "set_spec(): 'Bad Spec' is not a backend for system1 — refused." },
	{ "a backend of the wrong use", function(agent) return agent.set_spec("system2", "jev") end, false,
		"error", "set_spec(): 'jev' cannot serve system2 — refused." },
	{ "a kept mode", function(agent) return agent.set_mode("auto") end, true, "info", "Agent mode: auto." },
	{ "an unknown mode", function(agent) return agent.set_mode("always") end, false,
		"error", "set_mode(): unknown mode 'always' — refused." },
	{ "the kept exclusions", function(agent) return agent.set_disabled_apps({ "Kitty", "kitty", "code" }) end, true,
		"info", "Agent: 2 excluded application(s)." },
	{ "an unusable application", function(agent) return agent.set_disabled_apps({ "" }) end, false,
		"error", "set_disabled_apps(): an application identifier was refused." },
	{ "a backend the storage did not keep", function(agent, world)
		world.accept = false
		return agent.set_spec("system1", "local")
	end, false, "error", "The system1 backend was not persisted." },
	{ "a mode the storage did not keep", function(agent, world)
		world.accept = false
		return agent.set_mode("auto")
	end, false, "error", "The agent mode was not persisted." },
	{ "exclusions the storage did not keep", function(agent, world)
		world.accept = false
		return agent.set_disabled_apps({ "code" })
	end, false, "error", "The agent's excluded applications were not persisted." },
}

helpers.describe("agent settings log", function()
	for _, case in ipairs(WRITES) do
		helpers.it("names " .. case[1], function()
			World.with(function(_, world)
				local agent, lines = Tagged.reload(NAME)
				helpers.assert_eq(case[2](agent, world), case[3])
				helpers.assert_eq(lines, { { level = case[4], tag = NAME, text = case[5] } })
			end)
		end)
	end

	helpers.it("says why the agent is unavailable", function()
		World.with(function()
			package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
			local agent, lines = Tagged.reload(NAME)
			helpers.assert_nil(agent.config())
			helpers.assert_eq(lines, { { level = "error", tag = NAME,
				text = "AI agent unavailable: agent.json is missing or not JSON." } })
		end)
	end)
end)

helpers.describe("agent settings: a replaced exclusion list", function()
	helpers.it("is let go", function()
		World.with(function(agent, world)
			world.stored[Keys.LLM_AGENT_DISABLED_APPS] = { "one" }
			local identity, held = require("ai.engine.policy.app_identity"), setmetatable({}, { __mode = "v" })
			local original = identity.exclusion_index
			identity.exclusion_index = function(apps) held[1] = apps; return original({ "one" }) end
			local ok, err = pcall(function()
				helpers.assert_eq(agent.is_app_disabled("one"), true)
				helpers.assert_true(held[1] ~= nil, "fixture: the list is indexed")
				agent._reset_for_test()
				world.stored = {}
				collectgarbage(); collectgarbage()
				helpers.assert_nil(held[1])
			end)
			identity.exclusion_index = original
			if not ok then error(err, 0) end
		end)
	end)
end)

--- Path of the damaged value, the value, and what parse_config answers.
local DAMAGE = {
	{ { "intents" }, {}, "agent.json has no intents" },
	{ { "default_models" }, 1, "agent.json has no default_models" },
	{ { "system1", "prompt" }, "", "agent.json system1 is invalid" },
	{ { "system1", "jev", "question_id" }, "", "agent.json system1 Jev question is invalid" },
	{ { "system1", "jev", "criteria", "mail" }, "", "agent.json system1 Jev criteria are invalid" },
	{ { "system2", "tag" }, "", "agent.json system2 is invalid" },
	{ { "actions" }, 1, "agent.json has no actions" },
	{ { "source_kinds" }, 1, "agent.json has no source_kinds" },
	{ { "learning" }, 1, "agent.json has no learning" },
	{ { "ics" }, 1, "agent.json has no ics" },
	{ { "source_kinds", "typing" }, "", "agent.json source label is invalid" },
	{ { "actions", "mail" }, 1, "agent.json action schema is invalid" },
	{ { "actions", "other" }, 1, "agent.json action schema is invalid" },
	{ { "actions", "mail", "body" }, 1, "agent.json action field is invalid" },
	{ { "actions", "calendar", "start" }, nil, "agent.json calendar start rule is invalid" },
	{ { "learning", "step" }, 2, "agent.json learning is invalid" },
	{ { "max_tools" }, -1, "agent.json default_duration_minutes or max_tools is invalid" },
	{ { "ics", "prodid" }, "", "agent.json has no ics.prodid" },
}

helpers.describe("agent.json: the broken rule is named", function()
	for index, case in ipairs(DAMAGE) do
		helpers.it("names damage " .. index .. " at " .. table.concat(case[1], "."), function()
			World.with(function(agent)
				local document = assert(Json.decode(SOURCE))
				local node, path = document, case[1]
				for depth = 1, #path - 1 do node = node[path[depth]] end
				node[path[#path]] = case[2]
				local config, reason = agent.parse_config(Json.encode(document))
				helpers.assert_nil(config)
				helpers.assert_eq(reason, case[3])
			end)
		end)
	end
end)

--- The zone a host names only through its /etc/localtime link.
local function linked_zone(agent, target)
	local getenv, open = os.getenv, io.open
	package.loaded["core.process.adapters.shell_runner"] = { exec_line = function() return target end }
	os.getenv = function(name) if name ~= "TZ" then return getenv(name) end end
	io.open = function(path, mode) if path ~= "/etc/timezone" then return open(path, mode) end end
	local ok, zone = pcall(agent.timezone)
	os.getenv, io.open = getenv, open
	assert(ok, zone)
	return zone
end

helpers.describe("agent settings: what the host decides alone", function()
	helpers.it("offers its modes in menu order, each of them storable", function()
		World.with(function(agent)
			helpers.assert_eq(agent.MODES, { "off", "action", "auto" })
			for _, mode in ipairs(agent.MODES) do
				helpers.assert_eq(agent.set_mode(mode), true, mode)
				helpers.assert_eq(agent.get_mode(), mode)
			end
		end)
	end)

	helpers.it("keeps the local server usable without a provider catalogue", function()
		World.with(function(agent, world)
			world.remote.provider = function() error("no catalogue") end
			helpers.assert_eq(agent.set_spec("system1", "local|m"), true)
			helpers.assert_eq(world.sets[1][2], "local|m")
		end)
	end)

	helpers.it("names any zone file the link points at, one word or not", function()
		World.with(function(agent)
			for _, zone in ipairs({ "Japan", "Europe/Lisbon", "mutated" }) do
				helpers.assert_eq(linked_zone(agent, "/usr/share/zoneinfo/" .. zone), zone)
			end
			helpers.assert_nil(linked_zone(agent, "/usr/share/zoneinfo/"))
		end)
	end)
end)
