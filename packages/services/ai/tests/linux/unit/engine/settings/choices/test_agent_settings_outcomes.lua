--- tests/unit/ai/engine/settings/choices/test_agent_settings_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Settings Outcomes (Linux)
--- DESCRIPTION:
--- The four agent settings and where each system's request goes, over recording
--- preference, provider and key doubles.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_outcome_world")
local Keys = require("settings._generated.keys").KEY

local S1, S2 = Keys.LLM_AGENT_SYSTEM1, Keys.LLM_AGENT_SYSTEM2
local MODE, APPS = Keys.LLM_AGENT_MODE, Keys.LLM_AGENT_DISABLED_APPS

local function it(name, body)
	helpers.it(name, function() World.with(body) end)
end

helpers.describe("agent settings: stored values", function()
	it("reads the neutral defaults and caches them", function(agent, world)
		helpers.assert_eq(agent.get_spec("system1"), "")
		helpers.assert_eq(agent.get_spec("system2"), "")
		helpers.assert_eq(agent.get_mode(), "off")
		helpers.assert_eq(agent.get_disabled_apps(), {})
		local gets = world.gets
		agent.get_spec("system1"); agent.get_mode(); agent.get_disabled_apps()
		helpers.assert_eq(world.gets, gets)
		helpers.assert_eq(#world.reports, 0)
	end)

	it("keeps the two systems apart", function(agent, world)
		world.stored[S1], world.stored[S2] = "local", "chatter|m"
		helpers.assert_eq(agent.get_spec("system1"), "local")
		helpers.assert_eq(agent.get_spec("system2"), "chatter|m")
	end)

	it("reads invalid values as off and reports each under its path", function(agent, world)
		world.stored[S1], world.stored[MODE], world.stored[APPS] = "Bad Spec", "always", "firefox"
		helpers.assert_eq(agent.get_spec("system1"), "")
		helpers.assert_eq(agent.get_mode(), "off")
		helpers.assert_eq(agent.get_disabled_apps(), {})
		helpers.assert_eq(agent.is_app_disabled("firefox"), false)
		helpers.assert_eq(world.reports, { { S1, "refused" }, { MODE, "refused" }, { APPS, "refused" }, { APPS, "refused" } })
	end)

	it("returns a known stored mode", function(agent, world)
		world.stored[MODE] = "auto"
		helpers.assert_eq(agent.get_mode(), "auto")
	end)

	it("knows which specs are valid", function(agent)
		helpers.assert_eq(agent.is_valid_spec(""), true)
		helpers.assert_eq(agent.is_valid_spec("local|qwen2.5:7b"), true)
		helpers.assert_eq(agent.is_valid_spec("local|"), false)
		helpers.assert_eq(agent.is_valid_spec(nil), false)
	end)

	it("stores and publishes a backend the system can use", function(agent, world)
		agent.get_spec("system1")
		helpers.assert_eq(agent.set_spec("system1", "jev"), true)
		helpers.assert_eq(agent.set_spec("system2", "local|m"), true)
		helpers.assert_eq(agent.set_spec("system2", "unknown_provider"), true, "named by chat_target instead")
		helpers.assert_eq(agent.set_spec("system2", ""), true)
		helpers.assert_eq(world.sets, { { S1, "jev" }, { S2, "local|m" }, { S2, "unknown_provider" }, { S2, "" } })
		helpers.assert_eq(agent.get_spec("system1"), "jev")
	end)

	it("refuses a backend the system cannot use, a malformed one and an unsaved one", function(agent, world)
		helpers.assert_eq(agent.set_spec("system2", "jev"), false)
		helpers.assert_eq(agent.set_spec("system1", "Bad Spec"), false)
		helpers.assert_eq(#world.sets, 0)
		world.accept = "yes"
		helpers.assert_eq(agent.set_spec("system1", "local"), false)
		helpers.assert_eq(agent.get_spec("system1"), "")
	end)

	it("raises on an unknown system", function(agent)
		for _, call in ipairs({ function() agent.get_spec("system3") end,
			function() agent.set_spec("system3", "") end, function() agent.backend_choices("system3") end }) do
			local ok, err = pcall(call)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("unknown system system3", 1, true) ~= nil, tostring(err))
			helpers.assert_true(tostring(err):find("_outcomes.lua", 1, true) ~= nil, "blames the caller: " .. tostring(err))
		end
	end)
end)

helpers.describe("agent settings: stored values (2)", function()
	it("stores a known mode only", function(agent, world)
		helpers.assert_eq(agent.set_mode("action"), true)
		helpers.assert_eq(agent.get_mode(), "action")
		helpers.assert_eq(agent.set_mode("always"), false)
		world.accept = false
		helpers.assert_eq(agent.set_mode("auto"), false)
		helpers.assert_eq(agent.get_mode(), "action")
		helpers.assert_eq(world.sets, { { MODE, "action" }, { MODE, "auto" } })
	end)

	it("merges excluded applications by identity, keeping their first spelling", function(agent, world)
		helpers.assert_eq(agent.set_disabled_apps({ "Firefox.exe", "firefox", "Kitty" }), true)
		helpers.assert_eq(world.sets[1], { APPS, { "Firefox.exe", "Kitty" } })
		helpers.assert_eq(agent.get_disabled_apps(), { "Firefox.exe", "Kitty" })
		helpers.assert_eq(agent.is_app_disabled("kitty"), true)
		helpers.assert_eq(agent.is_app_disabled("code"), false)
		helpers.assert_eq(agent.is_app_disabled(nil), false)
	end)

	it("lists a hand-edited list without duplicates or unusable entries", function(agent, world)
		world.stored[APPS] = { "Kitty", "", "kitty", "code" }
		helpers.assert_eq(agent.get_disabled_apps(), { "Kitty", "code" })
	end)

	it("refuses a list with holes, foreign keys or unusable entries", function(agent, world)
		local holed = { nil, "two" }
		local balanced = { nil, "two" }
		balanced.extra = "one"
		local fraction = { nil, "two" }
		fraction[1.5] = "one"
		local zero = { nil, "two" }
		zero[0] = "one"
		local far = { nil, "two" }
		far[5] = "one"
		for _, apps in ipairs({ holed, balanced, fraction, zero, far, { "" }, { 3 } }) do
			helpers.assert_eq(agent.set_disabled_apps(apps), false)
		end
		helpers.assert_eq(#world.sets, 0)
		local ok, err = pcall(function() agent.set_disabled_apps("firefox") end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("a list is required", 1, true) ~= nil, tostring(err))
		helpers.assert_true(tostring(err):find("_outcomes.lua", 1, true) ~= nil, "blames the caller: " .. tostring(err))
		world.accept = false
		helpers.assert_eq(agent.set_disabled_apps({ "code" }), false)
		helpers.assert_eq(agent.get_disabled_apps(), {})
	end)

	it("indexes one excluded list once", function(agent)
		local identity = require("ai.engine.policy.app_identity")
		local original, builds = identity.exclusion_index, 0
		identity.exclusion_index = function(apps) builds = builds + 1; return original(apps) end
		local ok, err = pcall(function()
			agent.set_disabled_apps({ "code" })
			helpers.assert_eq(agent.is_app_disabled("code"), true)
			agent.is_app_disabled("kitty")
			helpers.assert_eq(builds, 1, "a keystroke does not rebuild the index")
			agent.set_disabled_apps({ "kitty" })
			helpers.assert_eq(agent.is_app_disabled("kitty"), true)
			helpers.assert_eq(builds, 2)
		end)
		identity.exclusion_index = original
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("agent settings: stored values (3)", function()
	it("restores the captured cache and reloads through its rules", function(agent, world)
		world.stored[MODE] = "auto"
		agent.get_mode()
		local snapshot = agent.configuration_snapshot()
		world.stored[MODE] = "action"
		helpers.assert_eq(agent.reload_configuration(), true)
		helpers.assert_eq(agent.get_mode(), "action")
		helpers.assert_eq(agent.restore_configuration(snapshot), true)
		helpers.assert_eq(agent.get_mode(), "auto")
		agent._reset_for_test()
		helpers.assert_eq(agent.get_mode(), "action")
	end)

	it("refuses a reload holding any invalid value", function(agent, world)
		for _, case in ipairs({ { S1, "Bad Spec" }, { S2, "Bad Spec" }, { MODE, "always" }, { APPS, "code" } }) do
			world.stored = { [case[1]] = case[2] }
			helpers.assert_eq(agent.reload_configuration(), false, case[1])
		end
	end)

	it("marks what its readers accept", function(agent)
		local function marked(document)
			local out = {}
			agent.mark_config_reads(document, function(path) out[path] = true end)
			return out
		end
		helpers.assert_eq(marked({ [S1] = "jev", [S2] = "jev", [MODE] = "auto", [APPS] = { "code" } }),
			{ [S1] = true, [MODE] = true, [APPS] = true })
		helpers.assert_eq(marked({ [S1] = "Bad Spec", [S2] = "", [MODE] = "always" }), { [S2] = true })
	end)
end)

local function configured(agent, world, system, spec)
	world.stored[system == "system1" and S1 or S2] = spec
	agent._reset_for_test()
end

helpers.describe("agent backends", function()
	it("resolves off, the local default, a provider default and a named model", function(agent, world)
		local resolved, reason = agent.resolve("system1")
		helpers.assert_nil(resolved)
		helpers.assert_eq(reason, "off")
		configured(agent, world, "system1", "local")
		helpers.assert_eq(agent.resolve("system1"), { backend = "local", model = "qwen2.5:7b", spec = "local" })
		configured(agent, world, "system2", "chatter")
		helpers.assert_eq(agent.resolve("system2"), { backend = "chatter", model = "chat-default", spec = "chatter" })
		configured(agent, world, "system2", "chatter|m:1")
		helpers.assert_eq(agent.resolve("system2").model, "m:1")
	end)

	it("names why a backend cannot be resolved", function(agent, world)
		configured(agent, world, "system2", "bare")
		local resolved, reason = agent.resolve("system2")
		helpers.assert_nil(resolved)
		helpers.assert_eq(reason, "no_model")
		configured(agent, world, "system2", "jev")
		resolved, reason = agent.resolve("system2")
		helpers.assert_nil(resolved)
		helpers.assert_eq(reason, "wrong_use")
		helpers.assert_eq(world.reports, { { S2, "refused" } })
	end)

	it("is off without its configuration file", function(agent, world)
		configured(agent, world, "system1", "local")
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		local resolved, reason = agent.resolve("system1")
		helpers.assert_nil(resolved)
		helpers.assert_eq(reason, "off")
	end)

	it("sends a local system to the configured or resolved Ollama address", function(agent, world)
		configured(agent, world, "system1", "local")
		world.base_url, world.fallback_url = "http://one", "http://two"
		local chat = agent.chat_target("system1")
		helpers.assert_true(chat.module == world.ollama)
		helpers.assert_eq({ chat.target, chat.model, chat.kind, chat.backend, chat.decision },
			{ "http://one", "qwen2.5:7b", "ollama", "local", false })
		world.base_url = nil
		helpers.assert_eq(agent.chat_target("system1").target, "http://two")
		for _, url in ipairs({ "", false }) do
			world.fallback_url = url
			local none, reason = agent.chat_target("system1")
			helpers.assert_nil(none)
			helpers.assert_eq(reason, "no Ollama address")
		end
	end)

	it("sends a remote system with the stored key and the system's model", function(agent, world)
		local entry = { provider = "jev", model = "stored-model", key = "secret" }
		world.entries.jev = entry
		configured(agent, world, "system1", "jev|typed")
		local chat = agent.chat_target("system1")
		helpers.assert_true(chat.module == world.remote)
		helpers.assert_eq(chat.target, { provider = "jev", model = "typed", key = "secret" })
		helpers.assert_eq({ chat.model, chat.kind, chat.backend, chat.decision }, { "typed", "api", "jev", true })
		helpers.assert_eq(entry.model, "stored-model", "the stored entry is not edited")
		world.entries.chatter = { provider = "chatter" }
		configured(agent, world, "system1", "chatter")
		helpers.assert_eq(agent.chat_target("system1").decision, false)
		world.entries.jev2 = nil
		world.remote.is_decision_entry = function() return true end
		configured(agent, world, "system2", "chatter")
		helpers.assert_eq(agent.chat_target("system2").decision, false, "System 2 always chats")
	end)
end)

helpers.describe("agent backends (2)", function()
	it("says why a remote system cannot answer", function(agent, world)
		configured(agent, world, "system2", "nobody|m")
		local chat, reason = agent.chat_target("system2")
		helpers.assert_nil(chat)
		helpers.assert_eq(reason, "unknown provider nobody")
		configured(agent, world, "system2", "chatter")
		chat, reason = agent.chat_target("system2")
		helpers.assert_nil(chat)
		helpers.assert_eq(reason, "no API key is stored for chatter")
		configured(agent, world, "system2", "")
		chat, reason = agent.chat_target("system2")
		helpers.assert_nil(chat)
		helpers.assert_eq(reason, "off")
	end)

	it("offers the backends of each system with their default models", function(agent, world)
		helpers.assert_eq(agent.backend_choices("system1"), {
			{ value = "local", defaultModel = "qwen2.5:7b" }, { value = "chatter", defaultModel = "chat-default" },
			{ value = "jev", defaultModel = "jev-default" }, { value = "bare", defaultModel = "" },
		})
		helpers.assert_eq(world.choice_use, "system1")
		helpers.assert_eq(#agent.backend_choices("system2"), 3)
		helpers.assert_eq(world.choice_use, "chat")
		agent._reset_for_test()
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		helpers.assert_eq(agent.backend_choices("system2")[1].defaultModel, "")
	end)
end)
