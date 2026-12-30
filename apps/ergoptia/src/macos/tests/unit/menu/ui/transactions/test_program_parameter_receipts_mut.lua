--- tests/unit/menu/ui/transactions/test_program_parameter_receipts_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Inverse Receipts
--- DESCRIPTION:
--- The native receipts the physical inverse returns, for a removal and for a
--- publication: what admits one, when it is released, and what retains the debt.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")
local Compensation = require("tests.support.menu.ui.program_compensation_world_mut")

local assert_compensated = Program.assert_compensated
local owed = Compensation.owed
local refused = Compensation.refused
local PENDING = Compensation.PENDING
local RECOVER = Compensation.RECOVER
local INVERSE = Compensation.INVERSE

local RESUMED = { RECOVER, "replace-source", "checkpoint-restore" }

-- What makes a removal receipt incomplete, whenever it happens.
local SPOILED_RECEIPTS = {
	function(receipt) receipt.removed = 1 end,
	function(receipt) receipt.path = "/other" end,
	function(receipt) receipt.retry = nil end,
	function(receipt) receipt.is_settled = nil end,
	function(receipt) receipt.matches_source = nil end,
}

--- Builds an owed world whose created file is removed through a known receipt.
local function with_removal(settled)
	local world = owed({ absent = true })
	world.removal = Program.receipt(world, "removal", { removed = true, path = Program.PATH,
		expected = { status = "ok", content = Program.UNASSIGNED } })
	world.removal_control.settled = settled
	return world
end

--- Runs one retry and asserts that it stops at the given call.
local function assert_stops_at(world, entry)
	helpers.assert_eq(world.owner.retry_restore(), false)
	helpers.assert_eq(world.journal[#world.journal], entry)
	helpers.assert_eq(world.owner.pending(), true)
end

--- Builds an owed world whose inverse publication returns a native receipt.
local function with_native(published, settled)
	local world = owed({ files = {} })
	world.native = Program.receipt(world, "native")
	world.native_control.settled = settled
	world.files.publication_receipt_view = function(native, path, expected, content, reporter)
		world.viewed = { rawequal(native, world.native), path, expected.content, content, type(reporter) }
		if published == nil then return nil end
		return { published = published }
	end
	return world
end

--- Lets the next reading of the publication receipt find a foreign one, and the
--- readings after it the edit's own again.
local function flash_receipt(world)
	local own = world.live.receipt.id
	world.interrupt = { "receipt", (world.readings.receipt or 0) + 1, function(live)
		Program.FOREIGN.receipt(live)
		world.interrupt = { "checkpoint", world.readings.checkpoint + 1, function() live.receipt.id = own end }
	end }
end

helpers.describe("private program removal receipt", function()
	helpers.it("requires a complete receipt of this exact removal", function()
		for _, spoil in ipairs(World.sequence(SPOILED_RECEIPTS, {
			function(receipt) receipt.expected = { status = "ok", content = "x" } end,
		})) do
			local world = with_removal(true)
			local complete = Program.copy(world.removal)
			spoil(world.removal)
			assert_stops_at(world, "remove")
			-- A receipt refused once is never adopted, even completed afterwards.
			for key, value in pairs(complete) do world.removal[key] = value end
			Compensation.assert_fenced(world)
		end
		local world = owed({ absent = true })
		world.removal = 12
		assert_stops_at(world, "remove")
	end)

	helpers.it("adopts no removal whose receipt changed since", function()
		for _, spoil in ipairs(SPOILED_RECEIPTS) do
			local world = with_removal(true)
			world.removal_control.matches = false
			assert_stops_at(world, "remove")
			world.removal_control.matches = true
			spoil(world.removal)
			Compensation.assert_fenced(world)
		end
	end)

	helpers.it("adopts a removal once its path proves absent", function()
		local world = owed({ absent = true })
		world.script.remove = { act = true, value = true, hook = function() world.live.disk = { status = "ok", content = "new" } end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		world.live.disk = { status = "absent" }
		world.removal_control.matches = false
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER })
		world.removal_control.matches = true
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, RECOVER, "replace-source", "checkpoint-restore" })
		assert_compensated(world)
	end)

	helpers.it("resumes a refused removal that had removed the file", function()
		local world = owed({ absent = true })
		world.script.remove = { act = true, value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, RESUMED)
	end)
end)

helpers.describe("private program removal release", function()
	helpers.it("releases the removal before its cache is replaced", function()
		local world = with_removal(false)
		world.script["removal-release"] = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.logs, { refused("physical inverse release"), PENDING })
		world.clear()
		world.removal_control.sticky = true
		helpers.assert_eq(world.owner.retry_restore(), false, "an unsettled release is not proved by its receipt")
		helpers.assert_eq({ world.journal, world.logs }, { { RECOVER, "removal-release" }, { PENDING } })
		world.removal_control.sticky = false
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "removal-release", "replace-source", "checkpoint-restore" })
	end)

	helpers.it("stops at a refused release that settled, then resumes", function()
		local world = with_removal(false)
		world.script["removal-release"] = { act = true, value = false }
		assert_stops_at(world, "removal-release")
		helpers.assert_eq(world.owner.retry_restore(), true)
		assert_compensated(world)
	end)

	helpers.it("replaces no cache after a foreign change during the release", function()
		local world = with_removal(false)
		world.script["removal-release"] = { act = true, value = true,
			hook = function() Program.FOREIGN.receipt(world.live) end }
		assert_stops_at(world, "removal-release")
	end)
end)

helpers.describe("private program inverse publication receipt", function()
	helpers.it("releases a published inverse before replacing the cache", function()
		local world = with_native(true, false)
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.viewed, { true, Program.PATH, Program.UNASSIGNED, Program.INITIAL, "function" })
		helpers.assert_eq(world.journal, { RECOVER, "parameters-restore", "unassign:none", "publish", "native-release",
			"replace-source", "checkpoint-restore" })
		assert_compensated(world)
		world = with_native(true, true)
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE), "a settled receipt is not released again")
	end)

	helpers.it("releases nothing after a foreign change during the inverse publication", function()
		local world = with_native(true, false)
		world.script.publish = { act = true, value = true, hook = function() world.live.receipt.id = 90 end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal[#world.journal], "publish")
	end)

	helpers.it("replaces no cache after a foreign change during the native release", function()
		local world = with_native(true, false)
		world.script["native-release"] = { act = true, value = true, hook = function() world.live.receipt.id = 90 end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal[#world.journal], "native-release")
	end)

	helpers.it("publishes the inverse again when the file returned to the edit's text", function()
		local world = with_native(true, true)
		world.script.publish = { act = true, value = true, hook = function() world.live.disk.content = "new" end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		world.live.disk.content = Program.UNASSIGNED
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "publish", "replace-source", "checkpoint-restore" })
		assert_compensated(world)
	end)

	helpers.it("ignores a receipt the file owner does not recognise", function()
		for _, spoil in ipairs({ function(world) world.files.publication_receipt_view = nil end,
			function(world) world.files.publication_receipt_view = function() return nil end end,
			function(world) world.native = "receipt" end }) do
			local world = with_native(true, false)
			spoil(world)
			helpers.assert_eq(world.owner.retry_restore(), true)
			helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE))
		end
	end)
end)

helpers.describe("private program inverse publication release", function()
	helpers.it("retains a published inverse whose release is refused or unproved", function()
		for _, case in ipairs({
			{ function(world) world.native_control.matches = 1 end, 0 },
			{ function(world) world.script["native-release"] = { value = false } end, 1 },
			{ function(world) world.native_control.sticky = true end, 1 },
		}) do
			local world = with_native(true, false)
			world.script.publish = { act = true, value = true }
			local matches = world.native.matches_source
			world.native.matches_source = function()
				-- The publication is adopted; only its release is refused.
				if world.adopted then return matches() end
				world.adopted = true
				return true
			end
			case[1](world)
			helpers.assert_eq(world.owner.retry_restore(), false)
			helpers.assert_eq(#world.journal, 4 + case[2])
			helpers.assert_eq(world.owner.pending(), true)
		end
	end)

	helpers.it("names a refused release by what it releases", function()
		local world = with_native(true, false)
		world.script["native-release"] = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.logs, { refused("native inverse publication release"), PENDING })
		world.clear()
		world.script["native-release"] = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.logs, { refused("native inverse release"), PENDING })
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "native-release", "replace-source", "checkpoint-restore" })
	end)
end)

helpers.describe("private program inverse publication adoption", function()
	helpers.it("adopts a published inverse only while the file holds it", function()
		local world = with_native(true, true)
		world.native_control.matches = false
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal[#world.journal], "publish")
		world.clear()
		world.native_control.matches = true
		helpers.assert_eq(world.owner.retry_restore(), true, "the finished publication is adopted later")
		helpers.assert_eq(world.journal, RESUMED)
		world = with_native(true, true)
		world.script.publish = { act = true, value = true, hook = function() world.live.disk.content = "new" end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER })
	end)

	helpers.it("resumes a published inverse whose receipt was refused", function()
		local world = with_native(true, true)
		world.script.publish = { act = true, value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, RESUMED)
	end)

	helpers.it("releases an unpublished attempt before publishing again", function()
		local world = with_native(false, false)
		world.script.publish = { value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		world.clear()
		world.native_control.matches = 1
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER })
		world.native_control.matches, world.native_control.sticky = true, true
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, RECOVER, "native-release" })
		world.native_control.sticky = false
		world.clear()
		world.script["native-release"] = { act = true, value = true, hook = function() world.live.receipt.id = 90 end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "native-release" }, "a foreign change during the release stops it")
		world.live.receipt.id = 5
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "publish", "replace-source", "checkpoint-restore" })
	end)

	helpers.it("stops at a foreign change the first reading after a release finds, even one that is undone", function()
		for _, published in ipairs({ false, true }) do
			local world = with_native(published, false)
			world.script.publish = { act = published, value = published }
			if not published then
				helpers.assert_eq(world.owner.retry_restore(), false)
				world.clear()
			end
			world.script["native-release"] = { act = true, value = true, hook = function() flash_receipt(world) end }
			helpers.assert_eq(world.owner.retry_restore(), false)
			helpers.assert_eq(world.journal[#world.journal], "native-release")
			helpers.assert_eq(world.owner.pending(), true)
		end
	end)

	helpers.it("never retires an unpublished native attempt that is still held", function()
		local world = with_native(1, false)
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE))
		helpers.assert_eq(world.owner.pending(), true)
	end)
end)

return true
