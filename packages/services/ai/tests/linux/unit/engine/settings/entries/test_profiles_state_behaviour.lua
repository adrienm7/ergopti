--- tests/unit/ai/engine/settings/entries/test_profiles_state_behaviour.lua

--- ==============================================================================
--- MODULE: LLM Profiles State Behavior
--- DESCRIPTION:
--- The model and the consent change only once the preference store accepted them,
--- and every inventory question reaches the inventory of the last initialization.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.profiles_world")
local Keys = require("settings._generated.keys").KEY

local case = World.case
local MODEL, ENABLED = Keys.LLM_MODELS_OLLAMA, Keys.LLM_ENABLED

helpers.describe("profiles: the inventory projections", function()
	case("each question reaches its own inventory operation", {}, function(world)
		local profiles, inventory = world.open()
		helpers.assert_eq(profiles.get_models(), { "get" })
		helpers.assert_eq(profiles.get_cached_models(), { "peek" })
		helpers.assert_eq(profiles.refresh_models(), { "refresh" })
		helpers.assert_eq(profiles.refresh_models_after_mutation(), { "refresh_after_mutation" })
		local models, known, identity = profiles.get_cached_models_status()
		helpers.assert_eq({ models, known }, { { "peek_status" }, true })
		helpers.assert_true(rawequal(identity, inventory))
	end)

	case("reports the inventory's own cleanup debt", {}, function(world)
		local profiles, inventory = world.open()
		helpers.assert_eq(profiles.model_inventory_pending(), false)
		inventory.pending_answer = true
		helpers.assert_eq(profiles.model_inventory_pending(), true)
		helpers.assert_eq(profiles.cancel_model_inventory(), true)
		inventory.cancel_answer = false
		helpers.assert_eq(profiles.cancel_model_inventory(), false)
	end)

	case("asks for the models only when no model is selected", {}, function(world)
		local profiles, inventory = world.open()
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
		helpers.assert_eq(inventory.calls, {})
		helpers.assert_eq(profiles.restore_configuration({ enabled = true }), true)
		helpers.assert_nil(profiles.get_current_model())
		helpers.assert_eq(inventory.calls, { "refresh" })
	end)
end)

helpers.describe("profiles: choosing a model", function()
	case("stores the choice, then uses it", {}, function(world)
		local profiles = world.open()
		helpers.assert_eq(profiles.set_model("other"), true)
		helpers.assert_eq(world.writes, { { key = MODEL, value = "other" } })
		helpers.assert_eq(world.guarded, {})
		helpers.assert_eq(profiles.get_current_model(), "other")
		helpers.assert_eq(world.logged("info", "Model set to: other"), 1)
	end)

	case("refuses an empty name and a name that is not a text", {}, function(world)
		local profiles = world.open()
		helpers.assert_eq(profiles.set_model(""), false)
		helpers.assert_eq(profiles.set_model(3), false)
		helpers.assert_eq(profiles.set_model(nil), false)
		helpers.assert_eq(world.writes, {})
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
	end)

	case("hands the source and the admission to the guarded writer", {}, function(world)
		local profiles = world.open()
		local source, asked = {}, 0
		local function admission() asked = asked + 1; return true end
		helpers.assert_eq(profiles.set_model("other", source, admission), true)
		helpers.assert_eq(world.writes, {})
		helpers.assert_eq(world.guarded[1].values, { [MODEL] = "other" })
		helpers.assert_true(rawequal(world.guarded[1].source, source))
		helpers.assert_true(rawequal(world.guarded[1].admission, admission))
		helpers.assert_eq(asked, 1, "the admission is asked again after the write")
		helpers.assert_eq(profiles.get_current_model(), "other")
	end)

	case("keeps the model when the admission is withdrawn after the write", {}, function(world)
		local profiles = world.open()
		helpers.assert_eq(profiles.set_model("other", {}, function() return "maybe" end), false)
		helpers.assert_eq(#world.guarded, 1)
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
	end)
end)

helpers.describe("profiles: a write the store does not accept", function()
	for _, answer in ipairs({ false, "accepted" }) do
		case("changes nothing when the store answers " .. tostring(answer), {}, function(world)
			local profiles = world.open()
			world.accept = answer
			helpers.assert_eq(profiles.set_model("other"), false)
			helpers.assert_eq(profiles.disable(), false)
			helpers.assert_eq(profiles.disable({}), false)
			helpers.assert_eq(profiles.configuration_snapshot(), { model = "stored-model", enabled = true })
			helpers.assert_eq(world.logged("error", "Could not persist '" .. MODEL .. "'"), 1)
			helpers.assert_eq(world.logged("error", "Could not persist '" .. ENABLED .. "'"), 2)
		end)
	end

	case("refuses an admission that names no source", {}, function(world)
		local profiles = world.open()
		helpers.assert_eq(profiles.set_model("other", nil, function() return true end), false)
		helpers.assert_eq({ world.writes, world.guarded }, { {}, {} })
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
	end)

	for label, storage in pairs({ absent = false, malformed = {} }) do
		case("changes nothing over " .. label .. " storage", {}, function(world)
			local profiles = world.open()
			world.install(World.PREFERENCES, storage)
			helpers.assert_eq(profiles.disable(), false)
			helpers.assert_eq(profiles.is_enabled(), true)
			helpers.assert_eq(world.logged("error", "No storage adapter — '" .. ENABLED .. "'"), 1)
		end)
	end
end)

helpers.describe("profiles: the consent", function()
	case("toggles through the store", {}, function(world)
		local profiles = world.open()
		helpers.assert_eq(profiles.toggle(), true)
		helpers.assert_eq(profiles.is_enabled(), false)
		helpers.assert_eq(profiles.toggle(), true)
		helpers.assert_eq(profiles.is_enabled(), true)
		helpers.assert_eq(world.writes, { { key = ENABLED, value = false }, { key = ENABLED, value = true } })
		helpers.assert_eq({ world.logged("info", "LLM disabled."), world.logged("info", "LLM enabled.") }, { 1, 1 })
	end)

	for operation, value in pairs({ enable = true, disable = false }) do
		case(operation .. " passes its guard on and follows the store", {}, function(world)
			local profiles = world.open()
			profiles.restore_configuration({ model = "m", enabled = not value })
			local source = {}
			local function admission() return true end
			world.accept = false
			helpers.assert_eq(profiles[operation](source, admission), false)
			helpers.assert_eq(profiles.is_enabled(), not value)
			world.accept = true
			helpers.assert_eq(profiles[operation](source, admission), true)
			helpers.assert_eq(profiles.is_enabled(), value)
			helpers.assert_eq(world.guarded[2].values, { [ENABLED] = value })
			helpers.assert_true(rawequal(world.guarded[2].source, source))
			helpers.assert_true(rawequal(world.guarded[2].admission, admission))
		end)
	end
end)

helpers.describe("profiles: the configuration owner", function()
	case("marks the model and the consent as read", {}, function(world)
		local profiles, document = world.load(), {}
		local function mark() end
		profiles.mark_config_reads(document, mark)
		helpers.assert_eq({ world.marks[1].path, world.marks[2].path, #world.marks }, { MODEL, ENABLED, 2 })
		for _, read in ipairs(world.marks) do
			helpers.assert_true(rawequal(read.document, document) and rawequal(read.mark, mark))
		end
	end)

	case("restores a snapshot, and refuses one without a consent", {}, function(world)
		local profiles = world.load()
		helpers.assert_eq(profiles.restore_configuration({ model = "saved", enabled = true }), true)
		helpers.assert_eq(profiles.configuration_snapshot(), { model = "saved", enabled = true })
		helpers.assert_eq(profiles.restore_configuration({ model = "other" }), false)
		helpers.assert_eq(profiles.configuration_snapshot(), { model = "saved", enabled = true })
	end)

	case("reloads the stored values without an inventory", {}, function(world)
		local profiles = world.load()
		helpers.assert_eq(profiles.reload_configuration(), true)
		helpers.assert_eq(profiles.configuration_snapshot(), { model = "stored-model", enabled = true })
		helpers.assert_eq(#world.inventories, 0)
		for _, model in ipairs({ "", 3 }) do
			world.stored[MODEL], world.stored[ENABLED] = model, false
			helpers.assert_eq(profiles.reload_configuration(), false)
			helpers.assert_eq(profiles.configuration_snapshot(), { model = "stored-model", enabled = true })
		end
		world.stored[MODEL] = "next"
		helpers.assert_eq(profiles.reload_configuration(), true)
		helpers.assert_eq(profiles.configuration_snapshot(), { model = "next", enabled = false })
	end)
end)
