--- tests/unit/keyboard/engine/lifecycle_resources/test_registrations.lua

--- ==============================================================================
--- MODULE: Sources The Boot Registers
--- DESCRIPTION:
--- The boot hands the bridge three sources each deploy reads, and the presenter
--- of the Login Items steps. Only a function is taken, only the first one is
--- kept, and what it answers reaches the generated configuration or the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

-- Each source: its setter, how a refusal names it, the state field a deploy
-- fills from it and one valid answer.
local SOURCES = {
	{ setter = "set_script_chords_source", names = "script chords' source", field = "script_chords",
		answer = { normal = { copy = true }, paused = {} } },
	{ setter = "set_game_apps_source", names = "listed games' source", field = "game_apps", answer = { "com.example.game" } },
	{ setter = "set_caps_lock_level_source", names = "Caps Lock level's source", field = "caps_lock_level", answer = true },
}

--- Whether refusing a value blames the caller by the setter's own name.
--- @param engine table
--- @param setter string
--- @param value any
local function assert_blames_caller(engine, setter, value)
	local ok, failure = pcall(function() engine[setter](value) end)
	helpers.assert_eq(ok, false, setter)
	helpers.assert_true(failure:find("test_registrations.lua:", 1, true) ~= nil, "the error must point at the caller")
	helpers.assert_true(failure:find("platform.remap." .. setter .. "()", 1, true) ~= nil, failure)
end





-- ==============================
-- ==============================
-- ======= 1/ The Sources =======
-- ==============================
-- ==============================

helpers.describe("a source the boot registers", function()
	helpers.it("is read by each deploy, and the first registered one is kept", function()
		for _, source in ipairs(SOURCES) do
			fixture.with_running(nil, function(engine, world)
				helpers.assert_eq(engine[source.setter](function() return source.answer end), true, source.setter)
				helpers.assert_eq(engine[source.setter](function() error("the second source", 0) end), false)
				helpers.assert_eq(world.logged("error", source.names, "already registered"), 1, source.setter)
				fixture.activate(engine, world)
				helpers.assert_eq(world.last("generator.build_karabiner_json")[1][source.field], source.answer)
			end)
		end
	end)

	helpers.it("must be a function", function()
		fixture.with_bridge(nil, function(engine, world)
			for _, source in ipairs(SOURCES) do
				for _, value in ipairs({ false, "source", {} }) do
					assert_blames_caller(engine, source.setter, value)
				end
				assert_blames_caller(engine, source.setter, nil)
				helpers.assert_eq(engine[source.setter](function() return source.answer end), true,
					"a refused value takes no place")
			end
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("is optional", function()
		fixture.with_running(nil, function(engine, world)
			fixture.activate(engine, world)
			for _, source in ipairs(SOURCES) do
				helpers.assert_eq(world.last("generator.build_karabiner_json")[1][source.field], nil, source.field)
			end
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The Presenter =======
-- ================================
-- ================================

--- Lets the guardian answer that it awaits its approval.
--- @param engine table
--- @param world table
local function await_approval(engine, world)
	world.on["lease.probe_guardian_status"] = function(on_done) on_done("requires_approval"); return {} end
	fixture.wait_for_guardian(engine, world)
end

helpers.describe("the presenter of the Login Items steps", function()
	helpers.it("must be a function, and the first one is kept", function()
		fixture.with_running(nil, function(engine, world)
			for _, value in ipairs({ false, "steps" }) do assert_blames_caller(engine, "set_approval_presenter", value) end
			helpers.assert_eq(engine.set_approval_presenter(world.port("steps.first")), true)
			helpers.assert_eq(engine.set_approval_presenter(world.port("steps.second")), false)
			helpers.assert_eq(world.logged("error", "approval presenter is already registered"), 1)
			await_approval(engine, world)
			helpers.assert_eq({ world.count("steps.first"), world.count("steps.second") }, { 1, 0 })
			helpers.assert_eq(world.count("notifications.notify"), 0, "the steps replace the notice")
		end)
	end)

	helpers.it("leaves the notice to the user when it is absent, shows nothing or raises", function()
		local presenters = { { "absent" }, { "false", function() return false end }, { "one", function() return 1 end },
			{ "raises", function() error("no-window", 0) end } }
		for _, presenter in ipairs(presenters) do
			fixture.with_running(nil, function(engine, world)
				if presenter[2] then engine.set_approval_presenter(presenter[2]) end
				await_approval(engine, world)
				helpers.assert_eq(world.count("notifications.notify"), 1, presenter[1])
				local raised = presenter[1] == "raises"
				helpers.assert_eq(world.logged("error", "Login Items steps raised", raised and "no-window" or ""),
					raised and 1 or 0, presenter[1])
			end)
		end
	end)
end)
