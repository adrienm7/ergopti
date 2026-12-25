--- tests/unit/menu/ui/transactions/test_program_parameter_compensation_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Compensation
--- DESCRIPTION:
--- The inverse half of the program parameter transaction: the exact order of its
--- steps, the point each refusal stops it at, and where its next retry resumes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")
local Compensation = require("tests.support.menu.ui.program_compensation_world_mut")

local assert_compensated = Program.assert_compensated
local owed = Compensation.owed
local refused = Compensation.refused
local PENDING = Compensation.PENDING
local FENCED = Compensation.FENCED
local RECOVER = Compensation.RECOVER
local INVERSE = Compensation.INVERSE

helpers.describe("private program compensation order", function()
	helpers.it("undoes the parameters, the assignment, the file, its cache, then the checkpoint", function()
		for _, menu in ipairs({ false, true }) do
			local world = owed({ menu = menu })
			helpers.assert_eq(world.owner.retry_restore(), true)
			helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE))
			helpers.assert_eq(world.logs, {})
			helpers.assert_eq(world.published, { content = Program.INITIAL,
				expected = { status = "ok", content = Program.UNASSIGNED } })
			helpers.assert_eq(world.replaced, { path = Program.PATH,
				expected = { status = "ok", content = Program.UNASSIGNED },
				replacement = { status = "ok", content = Program.INITIAL } })
			helpers.assert_eq(world.checkpoint_call, { { revision = 8, state = { a = 10 }, preferences = { b = 20 } },
				{ revision = 7, state = { a = 1 }, preferences = { b = 2 } } })
			helpers.assert_eq(world.live.checkpoint.revision, 9)
			helpers.assert_true(rawequal(world.restore_ports[1], world.reporter), "the inverse reports to the same owner")
			helpers.assert_true(rawequal(world.restore_ports[2], world.accept), "the inverse is observed like the edit")
			assert_compensated(world)
			helpers.assert_true(rawequal(world.claims[1], world.claims[2]), "both entries present the same claim")
			world.clear()
			helpers.assert_eq(world.owner.retry_restore(), true, "nothing left to restore is a settled state")
			helpers.assert_eq(world.journal, { RECOVER })
		end
	end)

	helpers.it("undoes only what ran before the refusal", function()
		local world = Program.build({ script = { assign = { act = true, value = false } } })
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq({ world.journal[4], world.journal[5], world.journal[6] }, { "parameters-restore", "unassign:none" })
		assert_compensated(world)
		world = Program.build()
		world.script["parameter!tap__slot|run_program|/private/tool"] = { act = true, value = false }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq({ world.journal[3], world.journal[4] }, { "parameters-restore" })
		assert_compensated(world)
	end)

	helpers.it("removes a file the edit created, under a conditional policy", function()
		local world = owed({ absent = true })
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "parameters-restore", "unassign:none", "remove", "replace-source",
			"checkpoint-restore" })
		helpers.assert_eq(world.removal_policy.require_conditional, true)
		helpers.assert_eq(world.live.disk, { status = "absent" })
		world.removal_policy.on_error("private detail")
		helpers.assert_eq(world.logs, { "error|menu.program_parameter_transaction|Private program publication was refused." })
		assert_compensated(world)
	end)
end)

helpers.describe("private program compensation refusals", function()
	helpers.it("stops at each refused step and resumes there", function()
		for _, case in ipairs({
			{ 1, "parameter compensation" }, { 2, "assignment compensation" }, { 3 }, { 4, "source compensation" },
			{ 5, "checkpoint compensation" },
		}) do
			for _, reply in ipairs({ { value = false }, { value = 1 }, { raise = Program.VALUE }, { raise = true } }) do
				local world = owed()
				world.script[INVERSE[case[1]]] = { value = reply.value, raise = reply.raise }
				helpers.assert_eq(world.owner.retry_restore(), false)
				local done, rest = { RECOVER }, { RECOVER }
				for index, entry in ipairs(INVERSE) do
					if index <= case[1] then done[#done + 1] = entry end
					if index >= case[1] then rest[#rest + 1] = entry end
				end
				helpers.assert_eq(world.journal, done)
				helpers.assert_eq(world.logs, case[2] and { refused(case[2]), PENDING } or { PENDING })
				helpers.assert_eq(world.owner.pending(), true)
				world.clear()
				helpers.assert_eq(world.owner.retry_restore(), true)
				helpers.assert_eq(world.journal, rest)
				assert_compensated(world)
			end
		end
	end)

	helpers.it("refuses a step that acknowledged without acting", function()
		for index, entry in ipairs(INVERSE) do
			local world = owed()
			world.script[entry] = { value = true }
			helpers.assert_eq(world.owner.retry_restore(), false, entry)
			-- The cache is proved by the final check, after the checkpoint returned.
			local last = entry == "replace-source" and index + 1 or index
			helpers.assert_eq(#world.journal, last + 1, "nothing runs after " .. entry)
			helpers.assert_eq(world.logs[#world.logs], PENDING)
			helpers.assert_eq(world.owner.pending(), true)
			-- An unproved step is run again; a file that was never written stays fenced.
			world.clear()
			helpers.assert_eq(world.owner.retry_restore(), entry ~= "publish", entry)
			helpers.assert_eq(world.journal[2], entry ~= "publish" and entry or nil)
		end
		local world = owed({ menu = true })
		world.script["unassign:none"] = { act = true, value = true, hook = function() world.live.menu = "run_program" end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "parameters-restore", "unassign:none" })
		world.clear()
		world.live.menu = "none"
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, World.sequence(RECOVER, "unassign:none", "publish", "replace-source", "checkpoint-restore"))
	end)

	helpers.it("stops at a refused step even when it acted, then runs it again", function()
		for index = 1, 2 do
			local world = owed()
			world.script[INVERSE[index]] = { act = true, value = false }
			helpers.assert_eq(world.owner.retry_restore(), false)
			helpers.assert_eq(#world.journal, index + 1)
			world.clear()
			helpers.assert_eq(world.owner.retry_restore(), true)
			helpers.assert_eq(world.journal[2], INVERSE[index])
			assert_compensated(world)
		end
	end)
end)

helpers.describe("private program compensation guards", function()
	helpers.it("refuses to proceed once a compensated value is reinstated", function()
		for _, change in ipairs({
			function(live) live.parameters.tap__slot__run_program = Program.VALUE end,
			function(live) live.action = "run_program" end,
			function(live) live.menu = "run_program" end,
			function(live) live.disk = { status = "ok", content = Program.SAVED } end,
		}) do
			local world = owed({ menu = true })
			world.script["replace-source"] = { value = false }
			helpers.assert_eq(world.owner.retry_restore(), false)
			change(world.live)
			Compensation.assert_fenced(world)
		end
	end)

	helpers.it("refuses an assignment that ran ahead of its own attempt", function()
		for _, field in ipairs({ "action", "menu" }) do
			local world = Program.build({ menu = true })
			world.script["parameter!tap__slot|run_program|/private/tool"] = { act = true, value = false,
				hook = function() world.live[field] = "run_program" end }
			helpers.assert_eq(world.apply(), false)
			helpers.assert_eq(#world.journal, 2)
			helpers.assert_eq(world.owner.pending(), true)
			world.live[field] = "none"
			helpers.assert_eq(world.owner.retry_restore(), true)
			assert_compensated(world)
		end
	end)

	helpers.it("refuses a changed parameter contract of a validated action", function()
		for _, spoil in ipairs({ function(world) world.spec = "text" end, function(world) world.valid = 1 end }) do
			local world = Program.build({ saved = Program.document("open_url", { { "tap__slot__open_url", Program.VALUE } }) })
			world.script.save = { value = false, hook = function() spoil(world) end }
			helpers.assert_eq(world.apply("open_url"), false)
			helpers.assert_eq(#world.journal, 4)
			helpers.assert_eq(world.logs[3], FENCED)
			world.spec, world.valid = nil, nil
			helpers.assert_eq(world.owner.retry_restore(), true)
			assert_compensated(world)
		end
	end)
end)

helpers.describe("private program compensation completion", function()
	helpers.it("refuses an assignment inverse it cannot prepare", function()
		local world = owed()
		world.refuse_prepare = true
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "parameters-restore" })
	end)

	helpers.it("keeps the checkpoint it observed after a refused restore that acted", function()
		local world = owed()
		world.script["checkpoint-restore"] = { act = true, value = false }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.live.checkpoint.revision, 9)
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER, "checkpoint-restore" })
		helpers.assert_eq(world.live.checkpoint.revision, 10)
	end)

	helpers.it("retires a participant's own recovery last", function()
		local calls, answer = 0, false
		local world = owed()
		world.mutation.recovery_settled = function() calls = calls + 1; return answer end
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, World.sequence(RECOVER, INVERSE))
		helpers.assert_eq(world.logs, { refused("assignment recovery completion"), PENDING })
		answer = true
		world.clear()
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.journal, { RECOVER }, "no settled inverse runs again")
		helpers.assert_eq(calls, 2)
		world = owed()
		world.mutation.recovery_settled = 12
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.logs, { PENDING })
		-- A participant that settles the same debt itself leaves nothing to retire.
		world = owed()
		world.mutation.recovery_settled = function()
			world.mutation.recovery_settled = nil
			helpers.assert_eq(world.claims[1].retry_restore(), true)
			return true
		end
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.owner.pending(), false)
	end)
end)

return true
