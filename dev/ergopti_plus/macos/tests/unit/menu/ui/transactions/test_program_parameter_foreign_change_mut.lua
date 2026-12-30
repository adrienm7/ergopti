--- tests/unit/menu/ui/transactions/test_program_parameter_foreign_change_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Foreign Changes
--- DESCRIPTION:
--- A compensation never overwrites a value another writer changed, whenever the
--- change happens, and still recognises every text the edit itself produced.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")
local Compensation = require("tests.support.menu.ui.program_compensation_world_mut")

local assert_compensated = Program.assert_compensated
local owed = Compensation.owed
local PENDING = Compensation.PENDING
local FENCED = Compensation.FENCED
local RECOVER = Compensation.RECOVER
local INVERSE = Compensation.INVERSE

helpers.describe("private program compensation ownership", function()
	helpers.it("never adopts a publication that is not the edit's own", function()
		--- Another writer's complete, consistent publication.
		local function foreign(world)
			world.publish("[foreign]\nkept = 1\n")
			world.live.receipt = { id = world.live.receipt.id + 1, source = Program.copy(world.live.disk) }
		end
		-- Before the edit's own save was attempted.
		local world = Program.build()
		world.script["parameter!tap__slot|run_program|/private/tool"] = { act = true, value = false,
			hook = function() foreign(world) end }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(#world.journal, 2)
		helpers.assert_eq({ world.logs[3], world.logs[4] }, { FENCED, PENDING })
		-- After the edit's own save was already adopted.
		world = owed()
		world.script["parameters-restore"] = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		foreign(world)
		Compensation.assert_fenced(world)
		helpers.assert_eq(world.live.disk.content, "[foreign]\nkept = 1\n")
	end)

	helpers.it("keeps recognising each text the edit itself produced", function()
		local world = owed()
		world.script["parameters-restore"] = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.publish(Program.ASSIGNED)
		helpers.assert_eq(world.owner.retry_restore(), true, "the assignment alone is still the edit's own text")
		assert_compensated(world)
		-- A created file is recognised as absent again once it is removed.
		world = Program.build({ absent = true, script = { assign = { act = true, value = false } } })
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq({ world.journal[4], world.journal[5], world.journal[6], world.journal[7] },
			{ "parameters-restore", "unassign:none", "remove", "replace-source" })
		assert_compensated(world)
	end)
end)

--- Hides the edited file, as a changed configuration folder does.
local function hide_path(_, world) world.current_path = "/other" end

--- Proves one foreign change made during each inverse, then before any of them.
local function assert_foreign_stops(name, change)
	for index, entry in ipairs(INVERSE) do
		local world = owed({ menu = true })
		world.script[entry] = { act = true, value = true, hook = function() change(world.live, world) end }
		helpers.assert_eq(world.owner.retry_restore(), false, name .. " during " .. entry)
		helpers.assert_eq(#world.journal, index + 1, name .. " during " .. entry)
		helpers.assert_eq(world.owner.pending(), true)
		-- The foreign value is never taken for the edit's own afterwards.
		Compensation.assert_fenced(world, name .. " after " .. entry)
	end
	local world = owed({ menu = true })
	change(world.live, world)
	Compensation.assert_fenced(world, name .. " before any inverse")
end

--- Runs one inverse whose readings an interruption changes, and proves that it
--- reached its end without retiring the debt.
local function assert_last_proof_refuses(kind, interrupt)
	local reference = owed({ menu = true })
	reference.readings = {}
	helpers.assert_eq(reference.owner.retry_restore(), true)
	local world = owed({ menu = true })
	world.readings = {}
	world.interrupt = interrupt(reference.readings, world)
	helpers.assert_eq(world.owner.retry_restore(), false, kind)
	helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE), kind)
	helpers.assert_eq(world.owner.pending(), true, kind)
end

helpers.describe("private program compensation beside another writer", function()
	helpers.it("stops at a foreign change made during each step", function()
		for name, change in pairs(Program.FOREIGN) do assert_foreign_stops(name, change) end
		assert_foreign_stops("path", hide_path)
	end)

	helpers.it("retires nothing when a value changes during the last proof", function()
		for _, kind in ipairs({ "action", "menu", "parameters", "disk", "receipt", "checkpoint" }) do
			assert_last_proof_refuses(kind, function(readings) return { kind, readings[kind], Program.FOREIGN[kind] } end)
		end
	end)

	helpers.it("proves the native values and the file again after its last guard", function()
		for _, kind in ipairs({ "action", "menu", "parameters", "disk" }) do
			-- The last snapshot belongs to that guard, which then reads the file.
			assert_last_proof_refuses(kind, function(readings, world)
				return { "loaded", readings.loaded, function() world.after_disk = Program.FOREIGN[kind] end }
			end)
		end
	end)
end)

return true
