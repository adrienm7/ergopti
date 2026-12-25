--- tests/unit/menu/ui/transactions/test_program_parameter_moved_path_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Moved Path
--- DESCRIPTION:
--- A receipt or a publication seen while the preference path pointed elsewhere
--- is never taken as proof, an unreadable preimage admits no mutation, and a
--- saved document without the assignment is not a committed edit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")
local Compensation = require("tests.support.menu.ui.program_compensation_world_mut")

local RECOVER = Compensation.RECOVER

--- Moves the preference path away once the named call has acted.
local function move_after(world, entry)
	world.script[entry] = { act = true, value = true, hook = function() world.current_path = "/other" end }
end

--- Builds an owed world whose inverse publication returns a finished native receipt.
local function with_native()
	local world = Compensation.owed({ files = {} })
	world.native = Program.receipt(world, "native")
	world.files.publication_receipt_view = function() return { published = true } end
	return world
end

helpers.describe("private program compensation on a moved path", function()
	helpers.it("does not remember a removal seen while another path was current", function()
		local world = Compensation.owed({ absent = true })
		move_after(world, "remove")
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.current_path = nil
		world.clear()
		world.removal_control.matches = false
		helpers.assert_eq(world.owner.retry_restore(), false, "a receipt that stopped matching proves nothing")
		helpers.assert_eq(world.journal, { RECOVER })
		helpers.assert_eq(world.owner.pending(), true)
	end)

	helpers.it("does not remember a publication seen while another path was current", function()
		local world = with_native()
		move_after(world, "publish")
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.current_path = nil
		world.clear()
		world.native_control.matches = false
		helpers.assert_eq(world.owner.retry_restore(), false, "a receipt that stopped matching proves nothing")
		helpers.assert_eq(world.journal, { RECOVER })
		helpers.assert_eq(world.owner.pending(), true)
	end)

	helpers.it("adopts a save seen elsewhere only if it is still intact", function()
		local world = Compensation.owed()
		world.live.disk = { status = "ok", content = Program.ASSIGNED }
		world.live.loaded = { status = "ok", content = Program.ASSIGNED }
		Compensation.assert_fenced(world)
	end)
end)

helpers.describe("private program preimage readings", function()
	helpers.it("mutates nothing when a preimage cannot be read", function()
		for name, spoil in pairs({
			action = function(world) world.mutation.read = function() return 12 end end,
			revision = function(world) world.checkpoint.capture = function() return { revision = "seven" } end end,
		}) do
			local world = Program.build()
			spoil(world)
			helpers.assert_eq(world.apply(), false, name)
			helpers.assert_eq(world.journal, { "admit:Private program parameter edit" }, name)
			helpers.assert_eq(world.owner.pending(), false, name)
		end
	end)
end)

helpers.describe("private program durable assignment", function()
	helpers.it("refuses a saved document that lost the assignment", function()
		local world = Program.build()
		world.saved = Program.document("none", { { "tap__slot__run_program", Program.VALUE } })
		helpers.assert_eq(world.apply(), false)
		helpers.assert_contains(table.concat(world.logs, "\n"), "did not commit (durable-value)")
	end)
end)

return true
