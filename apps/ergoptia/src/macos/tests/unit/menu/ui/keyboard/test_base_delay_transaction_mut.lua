--- tests/unit/menu/ui/keyboard/test_base_delay_transaction_mut.lua

--- ==============================================================================
--- MODULE: Baseline Delay Owner Transitions
--- DESCRIPTION:
--- Drives the baseline delay owner over journaling ports. The integration tests
--- prove the real disk path; these pin each refusal, its exact inverse and the
--- order in which the runtime, the state and the disk are touched.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local BaseDelay, logs = World.load("menu.ui.keyboard.base_delay_transaction")

local ENTER = "admit:Baseline delay preference"
local RECOVER = "admit:Baseline delay recovery"
local REFUSED = "warn|menu.base_delay_transaction|Baseline delay runtime mutation was not acknowledged."
local UNRELATED = "warn|menu.base_delay_transaction|Baseline delay recovery refused an unrelated runtime value."

--- Builds one owner over journaling ports; `world` fields script the replies.
local function build(world)
	world = world or {}
	world.state = world.state or { expansion_delay = 0.2 }
	World.bind(world, logs, function(state) return state.expansion_delay end)
	world.runtime = 0.1
	world.keymap = {
		get_base_delay = function() return World.read(world) end,
		set_base_delay = function(value)
			return World.write(world, "set:" .. tostring(value), function() world.runtime = value end)
		end,
	}
	world.options.keymap = world.keymap
	world.owner = BaseDelay.new(world.options)
	return world
end

--- Builds an owner that retained its inverse after a disk refusal.
local function retained()
	local world = build()
	return World.retain(world, function() return world.owner.set(0.5) end)
end

helpers.describe("baseline delay owner transitions", function()
	helpers.it("requires its state and each port by name", function()
		World.assert_ports_required(BaseDelay.new, "baseline delay")
	end)

	helpers.it("publishes natively, then in state, then on disk", function()
		local world = build()
		helpers.assert_eq(world.owner.set(0.5), true)
		helpers.assert_eq(world.journal,
			{ ENTER, "paused", "get", "paused", "set:0.5", "get", "save:0.5" })
		helpers.assert_eq({ world.runtime, world.state.expansion_delay }, { 0.5, 0.5 })
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(logs, {})
	end)

	helpers.it("accepts zero and refuses every malformed delay before admission", function()
		local world = build()
		helpers.assert_eq(world.owner.set(0), true)
		helpers.assert_eq(world.runtime, 0)
		World.take(world.journal)
		for _, value in ipairs({ -0.001, math.huge, "0.5", false }) do
			helpers.assert_eq(world.owner.set(value), false)
		end
		helpers.assert_eq(world.owner.set(0 / 0), false)
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("refuses a pause seen before or during the capture", function()
		local world = build({ pauses = { true } })
		helpers.assert_eq(world.owner.set(0.5), false)
		helpers.assert_eq(world.journal, { ENTER, "paused" })
		world = build({ pauses = { false, true } })
		helpers.assert_eq(world.owner.set(0.5), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("refuses an absent keymap, port or saved delay before reading the runtime", function()
		for _, break_world in ipairs({
			function(world) world.options.keymap = 12 end,
			function(world) world.keymap.set_base_delay = nil end,
			function(world) world.keymap.get_base_delay = nil end,
			function(world) world.state.expansion_delay = "0.2" end,
		}) do
			local world = build()
			break_world(world)
			helpers.assert_eq(world.owner.set(0.5), false)
			helpers.assert_eq(world.journal, { ENTER, "paused" })
		end
	end)

	helpers.it("refuses a raising or malformed runtime reading before mutating", function()
		for _, get in ipairs({ function() error("getter raised", 0) end, function() error(0.1) end, function() return "0.1" end }) do
			local world = build({ get = get })
			helpers.assert_eq(world.owner.set(0.5), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get" })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)
end)

helpers.describe("baseline delay compensation", function()
	helpers.it("undoes a native refusal, a raise and an unapplied acknowledgement", function()
		for _, reply in ipairs(World.REFUSED_WRITES) do
			local world = build({ replies = { reply } })
			helpers.assert_eq(world.owner.set(0.5), false)
			local expected = { ENTER, "paused", "get", "paused", "set:0.5" }
			if reply == "ignored" then expected[#expected + 1] = "get" end
			for _, entry in ipairs({ "get", "set:0.1", "get" }) do expected[#expected + 1] = entry end
			helpers.assert_eq(world.journal, expected)
			helpers.assert_eq(world.state, { expansion_delay = 0.2 })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, { REFUSED })
		end
	end)

	helpers.it("undoes a refused, truthy or raising save", function()
		for _, save in ipairs(World.REFUSED_SAVES) do
			local world = build({ save = save })
			helpers.assert_eq(world.owner.set(0.5), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:0.5", "get",
				"save:0.5", "get", "set:0.1", "get" })
			helpers.assert_eq({ world.runtime, world.state.expansion_delay }, { 0.1, 0.2 })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, {})
		end
	end)
end)

helpers.describe("baseline delay retained inverse", function()
	helpers.it("settles the retained inverse before a new delay", function()
		local world = retained()
		world.replies = { { value = false } }
		helpers.assert_eq(world.owner.set(0.7), false, "a refused inverse admits no new delay")
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:0.1" })
		helpers.assert_eq(world.owner.pending(), true)
		World.take(world.journal)
		helpers.assert_eq(world.owner.set(0.7), true)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:0.1", "get", "get", "paused",
			"set:0.7", "get", "save:0.7" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("keeps the debt through restore_runtime and retires it through retry_restore", function()
		local world = retained()
		World.assert_debt_retires(world, RECOVER, { "get", "set:0.1", "get" })
		helpers.assert_eq({ world.runtime, world.state.expansion_delay }, { 0.1, 0.2 })
	end)

	helpers.it("restores the saved delay yet refuses an unrelated runtime value", function()
		local world = retained()
		world.runtime, world.state.expansion_delay = 0.9, 0.9
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "get" })
		helpers.assert_eq({ world.runtime, world.state.expansion_delay }, { 0.9, 0.2 })
		helpers.assert_eq(logs, { UNRELATED })
		helpers.assert_eq(world.claims[1].pending(), true)
	end)

	helpers.it("never calls a keymap or a port it did not capture", function()
		for _, replace in ipairs({
			function(world)
				world.options.keymap = { get_base_delay = world.keymap.get_base_delay,
					set_base_delay = world.keymap.set_base_delay }
			end,
			function(world) world.keymap.set_base_delay = function() return true end end,
			function(world) world.keymap.get_base_delay = function() return 0.5 end end,
		}) do
			local world = retained()
			replace(world)
			helpers.assert_eq(world.owner.restore_runtime(), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.owner.pending(), true)
		end
	end)

	helpers.it("settles in place when the runtime already holds the previous delay", function()
		local world = retained()
		world.runtime = 0.1
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.owner.pending(), false)
	end)
end)

return true
