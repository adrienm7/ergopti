--- tests/unit/menu/ui/transactions/test_script_chords_transaction_mut.lua

--- ==============================================================================
--- MODULE: Script Chord Gate Owner Transitions
--- DESCRIPTION:
--- Drives the logical chord gate owner over journaling ports: admission while
--- paused, each refusal with its exact inverse, the retained debt and the
--- rollback projection that keeps the checkpoint from overwriting the inverse.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local ScriptChords, logs = World.load("menu.ui.transactions.script_chords_transaction")

local ENTER = "admit:Script chord preference"
local RECOVER = "admit:Script chord recovery"
local REFUSED = "warn|menu.script_chords_transaction|Script chord logical gate was not acknowledged."

--- Builds one owner over journaling ports; `world` fields script the replies.
local function build(world)
	world = world or {}
	world.state = world.state or { script_control_enabled = true }
	World.bind(world, logs, function(state) return state.script_control_enabled end)
	world.runtime = true
	world.facade = {
		marker = "native",
		script_chords_enabled = function() return World.read(world) end,
		set_script_chords_enabled = function(value)
			return World.write(world, "set:" .. tostring(value), function() world.runtime = value end)
		end,
	}
	world.options.script_control = world.facade
	world.owner = ScriptChords.new(world.options)
	return world
end

--- Builds an owner that retained its inverse after a disk refusal.
local function retained()
	local world = build()
	return World.retain(world, function() return world.owner.toggle() end)
end

helpers.describe("script chord gate owner transitions", function()
	helpers.it("requires its state and each port by name", function()
		World.assert_ports_required(ScriptChords.new, "script chord")
	end)

	helpers.it("toggles the observed gate natively, then in state, then on disk", function()
		local world = build()
		helpers.assert_eq(world.owner.toggle(), true)
		helpers.assert_eq(world.journal,
			{ ENTER, "paused", "get", "paused", "set:false", "get", "paused", "save:false" })
		helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { false, false })
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(logs, {})
		world.state.script_control_enabled = false
		helpers.assert_eq(world.owner.toggle(), true)
		helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { true, true })
	end)

	helpers.it("admits a paused session and refuses an unreadable pause at each reading", function()
		local world = build({ pauses = { true, true, true } })
		helpers.assert_eq(world.owner.toggle(), true)
		for _, pause in ipairs({ "raise", 1 }) do
			world = build({ pauses = { pause } })
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused" })
			world = build({ pauses = { false, pause } })
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused" })
			helpers.assert_eq(world.owner.pending(), false)
			world = build({ pauses = { false, false, pause } })
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:false", "get", "paused",
				"get", "set:true", "get" })
			helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { true, true })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)

	helpers.it("refuses an absent facade, port or malformed preference before reading the gate", function()
		for _, break_world in ipairs({
			function(world) world.options.script_control = 12 end,
			function(world) world.facade.set_script_chords_enabled = nil end,
			function(world) world.facade.script_chords_enabled = nil end,
			function(world) world.state.script_control_enabled = "true" end,
		}) do
			local world = build()
			break_world(world)
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused" })
		end
	end)

	helpers.it("refuses a raising or malformed gate reading before mutating", function()
		for _, get in ipairs({ function() error("getter raised", 0) end, function() error(true) end,
			function() return "true" end }) do
			local world = build({ get = get })
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get" })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)
end)

helpers.describe("script chord gate compensation", function()
	helpers.it("undoes a native refusal, a raise and an unapplied acknowledgement", function()
		for _, reply in ipairs(World.REFUSED_WRITES) do
			local world = build({ replies = { reply } })
			helpers.assert_eq(world.owner.toggle(), false)
			local expected = { ENTER, "paused", "get", "paused", "set:false" }
			if reply == "ignored" then expected[#expected + 1] = "get" end
			for _, entry in ipairs({ "get", "set:true", "get" }) do expected[#expected + 1] = entry end
			helpers.assert_eq(world.journal, expected)
			helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { true, true })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, { REFUSED })
		end
	end)

	helpers.it("retains the gate when the facade changes during its own mutation", function()
		local world = build()
		world.on_set = function() world.options.script_control = {} end
		helpers.assert_eq(world.owner.toggle(), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:false", "get" })
		helpers.assert_eq(world.state.script_control_enabled, true)
		helpers.assert_eq(world.owner.pending(), true)
		world.on_set, world.options.script_control = nil, world.facade
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.runtime, true)
	end)

	helpers.it("never reaches the disk when the native inverse is refused too", function()
		local world = build({ replies = { { value = false }, { value = false } } })
		helpers.assert_eq(world.owner.toggle(), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:false", "get", "set:true" })
		helpers.assert_eq(world.state.script_control_enabled, true)
		helpers.assert_eq(world.owner.pending(), true)
	end)

	helpers.it("refuses a toggle whose debt was settled during its own observation", function()
		local world, readings = build(), 0
		world.get = function()
			readings = readings + 1
			if readings ~= 2 then return true end
			helpers.assert_eq(world.claims[1].retry_restore(), true)
			return false
		end
		helpers.assert_eq(world.owner.toggle(), false)
		helpers.assert_eq(world.runtime, true)
		helpers.assert_eq(world.state.script_control_enabled, true)
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("undoes a refused, truthy or raising save", function()
		for _, save in ipairs(World.REFUSED_SAVES) do
			local world = build({ save = save })
			helpers.assert_eq(world.owner.toggle(), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:false", "get", "paused",
				"save:false", "get", "set:true", "get" })
			helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { true, true })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)
end)

helpers.describe("script chord gate retained inverse", function()
	helpers.it("settles the retained inverse before a new toggle", function()
		local world = retained()
		world.replies = { { value = false } }
		helpers.assert_eq(world.owner.toggle(), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:true" })
		helpers.assert_eq(world.state.script_control_enabled, true)
		World.take(world.journal)
		helpers.assert_eq(world.owner.toggle(), true)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:true", "get", "get", "paused",
			"set:false", "get", "paused", "save:false" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("keeps the debt through restore_runtime and retires it through retry_restore", function()
		local world = retained()
		World.assert_debt_retires(world, RECOVER, { "get", "set:true", "get" })
		helpers.assert_eq({ world.runtime, world.state.script_control_enabled }, { true, true })
	end)

	helpers.it("refuses an unreadable gate and never calls a port it did not capture", function()
		local world = retained()
		world.get = function() error("getter raised", 0) end
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "get" })
		helpers.assert_eq(world.owner.pending(), true)
		for _, replace in ipairs({
			function(live)
				live.options.script_control = { script_chords_enabled = live.facade.script_chords_enabled,
					set_script_chords_enabled = live.facade.set_script_chords_enabled }
			end,
			function(live) live.facade.set_script_chords_enabled = function() return true end end,
			function(live) live.facade.script_chords_enabled = function() return true end end,
		}) do
			world = retained()
			world.state.script_control_enabled = false
			replace(world)
			helpers.assert_eq(world.owner.restore_runtime(), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.state.script_control_enabled, true, "the preference returns even while the gate waits")
			helpers.assert_eq(world.owner.pending(), true)
			helpers.assert_eq(world.owner.rollback_modules({ shortcuts_mod = world.facade }), nil)
		end
	end)

	helpers.it("projects a rollback whose gate setter only runs the owned inverse", function()
		local world = build()
		local modules = { shortcuts_mod = world.facade }
		helpers.assert_true(rawequal(world.owner.rollback_modules(modules), modules), "no debt needs no projection")
		world = retained()
		local projected = World.project_rollback(world.owner, world.facade)
		helpers.assert_eq(projected.set_script_chords_enabled(false), true)
		helpers.assert_eq(world.runtime, true, "the checkpoint's value never reaches the gate")
		helpers.assert_eq(world.journal, { "get", "set:true", "get" })
		helpers.assert_eq(world.owner.pending(), true)
	end)
end)

return true
