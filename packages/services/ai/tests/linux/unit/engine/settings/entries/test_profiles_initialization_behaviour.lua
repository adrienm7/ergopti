--- tests/unit/ai/engine/settings/entries/test_profiles_initialization_behaviour.lua

--- ==============================================================================
--- MODULE: LLM Profiles Initialization Behavior
--- DESCRIPTION:
--- What an initialization reads, refuses and publishes, and what a failed one
--- leaves of the previous state.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.profiles_world")
local Bridge = require("ai.engine.bridge")
local Keys = require("settings._generated.keys").KEY

local case = World.case
local EMPTY_MODEL = "the configured Ollama model must be nonempty"
local OWNED = "http://" .. Bridge.OLLAMA_DEFAULT_HOST .. ":" .. Bridge.OLLAMA_OWNED_PORT

helpers.describe("profiles: before any initialization", function()
	case("answers empty projections and owes no cleanup", {}, function(world)
		local profiles = world.load()
		helpers.assert_eq({ profiles.get_models(), profiles.get_cached_models(), profiles.refresh_models(),
			profiles.refresh_models_after_mutation() }, { {}, {}, {}, {} })
		local models, known = profiles.get_cached_models_status()
		helpers.assert_eq({ models, known }, { {}, false })
		helpers.assert_eq(profiles.cancel_model_inventory(), true)
		helpers.assert_eq(profiles.model_inventory_pending(), false)
		helpers.assert_nil(profiles.get_base_url())
		helpers.assert_nil(profiles.get_current_model())
		helpers.assert_eq(profiles.is_enabled(), false)
	end)

	for _, missing in ipairs({ "capture_runtime_response", "runtime_response_current" }) do
		case("refuses to load without the engine's " .. missing, {}, function(world)
			world.engine[missing] = nil
			local loaded, problem = pcall(world.load)
			helpers.assert_eq({ loaded, tostring(problem):match("original runtime response owner .*$") },
				{ false, "original runtime response owner unavailable" })
		end)
	end
end)

helpers.describe("profiles: a published initialization", function()
	case("publishes the stored model and consent over the owned address", {}, function(world)
		local profiles, inventory = world.open()
		helpers.assert_eq(profiles.get_base_url(), OWNED)
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
		helpers.assert_eq(profiles.is_enabled(), true)
		local context = inventory.context
		helpers.assert_true(rawequal(context.engine, world.engine))
		helpers.assert_true(rawequal(context.capture, world.engine.capture_runtime_response))
		helpers.assert_true(rawequal(context.current, world.engine.runtime_response_current))
		helpers.assert_eq(context.origin, OWNED)
		helpers.assert_nil(context.changed)
		helpers.assert_eq(world.logged("info", "base_url=" .. OWNED .. ", model=stored-model, enabled=true"), 1)
	end)

	case("takes the port, the model and the listener it is given", {}, function(world)
		local function listener() end
		local profiles, inventory = world.open({ port = 12345, model = "given-model", on_models_changed = listener })
		helpers.assert_eq(profiles.get_base_url(), "http://" .. Bridge.OLLAMA_DEFAULT_HOST .. ":12345")
		helpers.assert_eq(profiles.get_current_model(), "given-model")
		helpers.assert_true(rawequal(inventory.context.changed, listener))
	end)

	case("ignores options of another type", {}, function(world)
		local profiles, inventory = world.open({ port = "12345", on_models_changed = "listener" })
		helpers.assert_eq(profiles.get_base_url(), OWNED)
		helpers.assert_nil(inventory.context.changed)
		local again = world.open("options")
		helpers.assert_eq(again.get_base_url(), OWNED)
	end)

	case("has no address without the bridge", { [World.BRIDGE] = false }, function(world)
		local profiles = world.open()
		helpers.assert_nil(profiles.get_base_url())
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
		helpers.assert_eq(world.logged("info", "base_url=(unavailable)"), 1)
	end)
end)

helpers.describe("profiles: who the inventory still belongs to", function()
	case("belongs to nobody while it is being constructed", {}, function(world)
		local during
		world.on_construct = function(context) during = context.retained() end
		local _, inventory = world.open()
		helpers.assert_eq(during, false)
		helpers.assert_eq(inventory.context.retained(), true)
	end)

	case("is released by a later initialization on the same address", {}, function(world)
		local profiles, first = world.open()
		helpers.assert_eq(profiles.init(), true)
		helpers.assert_eq(first.calls, { "cancel" })
		helpers.assert_eq(first.context.retained(), false)
		helpers.assert_eq(world.inventories[2].context.retained(), true)
	end)

	case("is released when another profiles module takes the name", {}, function(world)
		local profiles, inventory = world.open()
		package.loaded[World.NAME] = {}
		helpers.assert_eq(inventory.context.retained(), false)
		package.loaded[World.NAME] = profiles
		helpers.assert_eq(inventory.context.retained(), true)
	end)
end)

helpers.describe("profiles: a refused initialization", function()
	case("refuses the port of the user's own Ollama and says why", {}, function(world)
		local profiles = world.load()
		helpers.assert_eq(profiles.init({ port = Bridge.OLLAMA_STOCK_PORT }), false)
		helpers.assert_nil(profiles.get_base_url())
		helpers.assert_eq(#world.inventories, 0)
		helpers.assert_eq(world.logged("error", "refused Ollama port " .. Bridge.OLLAMA_STOCK_PORT), 1)
		helpers.assert_eq(profiles.init(), true, "a refusal does not block the next initialization")
	end)

	for label, change in pairs({
		["an empty model"] = { key = Keys.LLM_MODELS_OLLAMA, value = "", reason = EMPTY_MODEL },
		["a model that is not a text"] = { key = Keys.LLM_MODELS_OLLAMA, value = 3, reason = EMPTY_MODEL },
		["a consent that is not a boolean"] = { key = Keys.LLM_ENABLED, value = "true", reason = "AI consent must be boolean" },
	}) do
		case("raises for " .. label .. " and keeps the previous state", {}, function(world)
			local profiles = world.open()
			local valid = world.stored[change.key]
			world.stored[change.key] = change.value
			local called, problem = pcall(profiles.init, { port = 12345 })
			-- The interpreter may name where the check failed, once.
			helpers.assert_eq({ called, (tostring(problem):gsub("^[^:]*:%d+: ", "")) }, { false, change.reason })
			helpers.assert_eq(profiles.get_base_url(), OWNED)
			helpers.assert_eq(profiles.configuration_snapshot(), { model = "stored-model", enabled = true })
			helpers.assert_eq(#world.inventories, 1)
			world.stored[change.key] = valid
			helpers.assert_eq(profiles.init(), true)
		end)
	end

	case("refuses while the previous inventory owes its cleanup", {}, function(world)
		local profiles, inventory = world.open()
		inventory.cancel_answer = "later"
		helpers.assert_eq(profiles.init({ port = 12345 }), false)
		helpers.assert_eq(profiles.get_base_url(), OWNED)
		helpers.assert_eq(#world.inventories, 1)
		inventory.cancel_answer = true
		helpers.assert_eq(profiles.init({ port = 12345 }), true)
		helpers.assert_eq(#world.inventories, 2)
	end)

	case("refuses an initialization started by its own reads", {}, function(world)
		local profiles, nested = world.load(), {}
		world.on_read = function()
			world.on_read = nil
			nested[1] = profiles.init({ port = 12345 })
		end
		helpers.assert_eq(profiles.init(), true)
		helpers.assert_eq(nested, { false })
		helpers.assert_eq(#world.inventories, 1)
		helpers.assert_eq(profiles.get_base_url(), OWNED)
	end)
end)
