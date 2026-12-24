--- tests/unit/menu/ui/transactions/test_script_action_transaction_mut.lua

--- ==============================================================================
--- MODULE: Script Action Owner Transitions
--- DESCRIPTION:
--- Drives the script chord assignment owner over journaling ports: each guard,
--- its exact inverse, the retained debt and the protected rollback projection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local ScriptAction, logs = World.load("menu.ui.transactions.script_action_transaction")

local ENTER = "admit:Script chord action"
local PENDING = "error|menu.script_action_transaction|Script action rollback remains pending."
local SLOT = "script_altgr_enter"

--- Builds one owner over journaling ports; `world` fields script the replies.
local function build(world)
	world = world or {}
	world.state = { script_control_shortcuts = { [SLOT] = "old_state", other = "kept" } }
	World.bind(world, logs, function(state) return state.script_control_shortcuts[SLOT] end)
	world.runtime = { [SLOT] = "old_runtime" }
	world.facade = {
		marker = "native",
		get_shortcut_actions = function() return World.read(world) end,
		set_shortcut_action = function(slot, value)
			return World.write(world, "set:" .. tostring(slot) .. "=" .. tostring(value), function()
				world.runtime[slot] = value
			end)
		end,
	}
	world.options.script_control = world.facade
	world.owner = ScriptAction.new(world.options)
	return world
end

--- Builds an owner that retained its inverse after a disk refusal, and said so.
local function retained()
	local world = build()
	return World.retain(world, function()
		local assigned = world.owner.assign(SLOT, "new")
		helpers.assert_eq(logs, { PENDING })
		return assigned
	end)
end

local FORWARD = { ENTER, "paused", "get", "set:script_altgr_enter=new", "get", "paused", "save:new" }
local INVERSE = { "get", "set:script_altgr_enter=old_runtime", "get" }

-- Every way a captured route can be replaced under the owner, each keeping the
-- replacement's readings valid so only its identity differs.
local REPLACED_ROUTES = {
	function(world)
		world.options.script_control = { get_shortcut_actions = world.facade.get_shortcut_actions,
			set_shortcut_action = world.facade.set_shortcut_action }
	end,
	function(world) world.facade.set_shortcut_action = function() return true end end,
	function(world)
		local runtime = world.runtime
		world.facade.get_shortcut_actions = function() return runtime end
	end,
	function(world)
		world.state.script_control_shortcuts = { [SLOT] = world.state.script_control_shortcuts[SLOT] }
	end,
}

--- Lists the replaced routes, then changes made to the live values.
local function replacements(...)
	return World.sequence(REPLACED_ROUTES, { ... })
end

helpers.describe("script action owner transitions", function()
	helpers.it("requires its state and each port by name", function()
		World.assert_ports_required(ScriptAction.new, "script action")
	end)

	helpers.it("assigns natively, then in state, then on disk, paused or not", function()
		for _, paused in ipairs({ false, true }) do
			local world = build({ pauses = { paused, paused } })
			helpers.assert_eq(world.owner.assign(SLOT, "new"), true)
			helpers.assert_eq(world.journal, World.sequence(FORWARD, { "get" }))
			helpers.assert_eq(world.runtime, { [SLOT] = "new" })
			helpers.assert_eq(world.state.script_control_shortcuts, { [SLOT] = "new", other = "kept" })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, {})
		end
	end)

	helpers.it("reads an unassigned slot as « none » and restores that spelling", function()
		local world = build({ save = { value = false } })
		world.runtime[SLOT], world.state.script_control_shortcuts[SLOT] = nil, nil
		helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
		helpers.assert_eq(world.runtime, { [SLOT] = "none" })
		helpers.assert_eq(world.state.script_control_shortcuts, { other = "kept" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("refuses a malformed slot or action before admission", function()
		local world = build()
		helpers.assert_eq(world.owner.assign(12, "new"), false)
		helpers.assert_eq(world.owner.assign(SLOT, false), false)
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("refuses an unreadable pause, facade, port or table before mutating", function()
		local world = build({ pauses = { 1 } })
		helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
		helpers.assert_eq(world.journal, { ENTER, "paused" })
		for _, break_world in ipairs({
			function(live) live.options.script_control = 12 end,
			function(live) live.facade.set_shortcut_action = nil end,
			function(live) live.facade.get_shortcut_actions = nil end,
			function(live) live.state.script_control_shortcuts = false end,
		}) do
			world = build()
			break_world(world)
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			helpers.assert_eq(world.journal, { ENTER, "paused" })
		end
	end)

	helpers.it("refuses a raising or malformed action table before mutating", function()
		for _, get in ipairs({ function() error("getter raised", 0) end,
			function() error({ [SLOT] = "raised" }) end, function() return 12 end,
			function() return { [SLOT] = 12 } end }) do
			local world = build({ get = get })
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get" })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, {})
		end
	end)
end)

helpers.describe("script action compensation", function()
	helpers.it("undoes a native refusal, a raise and an unapplied acknowledgement", function()
		for _, reply in ipairs(World.REFUSED_WRITES) do
			local world = build({ replies = { reply } })
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			local expected = { ENTER, "paused", "get", "set:script_altgr_enter=new" }
			if reply == "ignored" then expected[#expected + 1] = "get" end
			helpers.assert_eq(world.journal, World.sequence(expected, INVERSE))
			helpers.assert_eq(world.runtime, { [SLOT] = "old_runtime" })
			helpers.assert_eq(world.state.script_control_shortcuts[SLOT], "old_state")
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, {})
		end
	end)

	helpers.it("undoes a pause that became unreadable during the mutation", function()
		local world = build({ pauses = { false, 1 } })
		helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
		helpers.assert_eq(world.journal, World.sequence({ ENTER, "paused", "get", "set:script_altgr_enter=new",
			"get", "paused" }, INVERSE))
		helpers.assert_eq(world.runtime, { [SLOT] = "old_runtime" })
	end)

	-- A route replaced under the mutation cannot be restored through it, so the
	-- inverse waits and says so.
	helpers.it("retains the inverse when the mutation replaces a captured owner", function()
		for index, replace in ipairs(replacements(
			function(world) world.state.script_control_shortcuts[SLOT] = "foreign" end
		)) do
			local world = build()
			world.on_set = function() replace(world) end
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			helpers.assert_eq(world.owner.pending(), true, "case " .. index)
			helpers.assert_eq(world.runtime, { [SLOT] = "new" })
			helpers.assert_eq(logs, { PENDING })
			for _, entry in ipairs(world.journal) do
				helpers.assert_true(entry:find("save", 1, true) == nil, "nothing reaches the disk")
			end
		end
	end)
end)

helpers.describe("script action publication", function()
	helpers.it("undoes a refused, truthy or raising save", function()
		for _, save in ipairs(World.REFUSED_SAVES) do
			local world = build({ save = save })
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			helpers.assert_eq(world.journal, World.sequence(FORWARD, INVERSE))
			helpers.assert_eq(world.runtime, { [SLOT] = "old_runtime" })
			helpers.assert_eq(world.state.script_control_shortcuts[SLOT], "old_state")
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, {})
		end
	end)

	helpers.it("keeps the debt when the save itself replaces a captured owner", function()
		for index, replace in ipairs(replacements(
			function(world) world.state.script_control_shortcuts[SLOT] = "foreign" end,
			function(world) world.runtime[SLOT] = "foreign" end
		)) do
			local world = build()
			world.on_save = function() replace(world) end
			helpers.assert_eq(world.owner.assign(SLOT, "new"), false)
			helpers.assert_eq(world.owner.pending(), true, "case " .. index)
			helpers.assert_eq(world.claims[1].pending(), true)
			helpers.assert_eq(logs, {})
		end
	end)

	helpers.it("settles the retained inverse before a new assignment", function()
		local world = retained()
		world.replies = { { value = false } }
		helpers.assert_eq(world.owner.assign(SLOT, "next"), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:script_altgr_enter=old_runtime" })
		World.take(world.journal)
		helpers.assert_eq(world.owner.assign("other", "next"), true)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:script_altgr_enter=old_runtime", "get",
			"get", "set:other=next", "get", "paused", "save:old_state", "get" })
		helpers.assert_eq(world.state.script_control_shortcuts, { [SLOT] = "old_state", other = "next" })
	end)

	helpers.it("retires the settled inverse even when the new assignment is refused", function()
		local world, readings = retained(), 0
		world.get = function()
			readings = readings + 1
			if readings == 3 then return 12 end
			return world.runtime
		end
		helpers.assert_eq(world.owner.assign(SLOT, "next"), false)
		helpers.assert_eq(world.runtime, { [SLOT] = "old_runtime" })
		helpers.assert_eq(world.owner.pending(), false)
	end)
end)

helpers.describe("script action retained inverse", function()
	helpers.it("keeps the debt through restore_runtime and retires it through the claim", function()
		local world = retained()
		helpers.assert_eq(world.owner.restore_runtime(), true)
		helpers.assert_eq(world.journal, INVERSE)
		helpers.assert_eq(world.state.script_control_shortcuts[SLOT], "old_state")
		helpers.assert_eq(world.owner.pending(), true, "the ordinary rollback has not returned yet")
		helpers.assert_eq(world.claims[1].retry_restore(), true, "an already restored slot is still owned")
		helpers.assert_eq(world.owner.pending(), false)
		World.take(world.journal)
		helpers.assert_eq(world.claims[1].retry_restore(), true, "nothing left to restore is a settled state")
		helpers.assert_eq(world.owner.restore_runtime(), true)
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("refuses to overwrite a foreign runtime or state value", function()
		local world = retained()
		world.runtime[SLOT] = "foreign"
		helpers.assert_eq(world.owner.restore_runtime(), false)
		helpers.assert_eq(world.journal, { "get" })
		world = retained()
		world.state.script_control_shortcuts[SLOT] = "foreign"
		helpers.assert_eq(world.owner.restore_runtime(), false)
		helpers.assert_eq(world.journal, { "get" })
		helpers.assert_eq(world.runtime[SLOT], "new")
	end)

	helpers.it("never calls a route it did not capture", function()
		for _, replace in ipairs(REPLACED_ROUTES) do
			local world = retained()
			replace(world)
			helpers.assert_eq(world.owner.restore_runtime(), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.owner.pending(), true)
		end
	end)

	helpers.it("proves the inverse after it ran before touching the state", function()
		for _, reply in ipairs({ "raise true", "ignored" }) do
			local world = retained()
			world.replies = { reply }
			helpers.assert_eq(world.owner.restore_runtime(), false)
			helpers.assert_eq(world.state.script_control_shortcuts[SLOT], "new")
			helpers.assert_eq(world.owner.pending(), true)
		end
		local world = retained()
		local former = world.state.script_control_shortcuts
		world.on_set = function() world.state.script_control_shortcuts = { [SLOT] = "new" } end
		helpers.assert_eq(world.owner.restore_runtime(), false)
		helpers.assert_eq(former[SLOT], "new")
		helpers.assert_eq(world.state.script_control_shortcuts[SLOT], "new")
		-- A setter that re-enters the claim settles the same debt first.
		world = retained()
		world.on_set = function()
			world.on_set = nil
			helpers.assert_eq(world.claims[1].retry_restore(), true)
		end
		helpers.assert_eq(world.owner.restore_runtime(), false, "the outer inverse no longer owns the debt")
		helpers.assert_eq(world.owner.pending(), false)
	end)
end)

helpers.describe("script action rollback projection", function()
	helpers.it("projects a rollback that keeps the owned slot under its inverse", function()
		local world = build()
		local modules = { shortcuts_mod = world.facade }
		helpers.assert_true(rawequal(world.owner.rollback_modules(modules), modules), "no debt needs no projection")
		world = retained()
		local projected = World.project_rollback(world.owner, world.facade)
		helpers.assert_eq(projected.set_shortcut_action("other", "checkpoint"), true)
		helpers.assert_eq(world.journal, { "set:other=checkpoint" }, "another slot reaches the native setter")
		World.take(world.journal)
		helpers.assert_eq(projected.set_shortcut_action(SLOT, "checkpoint"), true)
		helpers.assert_eq(world.journal, INVERSE)
		helpers.assert_eq(world.owner.pending(), true)
		-- Once the debt is retired the projection forwards the owned slot too.
		helpers.assert_eq(world.claims[1].retry_restore(), true)
		World.take(world.journal)
		helpers.assert_eq(projected.set_shortcut_action(SLOT, "checkpoint"), true)
		helpers.assert_eq(world.journal, { "set:script_altgr_enter=checkpoint" })
	end)
end)

return true
