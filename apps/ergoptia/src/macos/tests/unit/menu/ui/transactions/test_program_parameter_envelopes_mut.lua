--- tests/unit/menu/ui/transactions/test_program_parameter_envelopes_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter Publication Envelopes
--- DESCRIPTION:
--- The publications a participant reports while it assigns: which envelope the
--- debt accepts, when it is adopted, and how its release holds the inverse back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")
local Compensation = require("tests.support.menu.ui.program_compensation_world_mut")

local assert_compensated = Program.assert_compensated
local refused = Compensation.refused
local PENDING = Compensation.PENDING

--- Builds one publication envelope as the preference owner issues it.
local function envelope(world, fields)
	local event = {
		path = Program.PATH,
		expected = { status = "ok", content = Program.INITIAL },
		source = { status = "ok", content = Program.ASSIGNED },
		acknowledged = false,
		adopt = function() world.adoptions = (world.adoptions or 0) + 1; return world.adopts ~= false end,
		native = Program.receipt(world, "event"),
	}
	for key, value in pairs(fields or {}) do event[key] = value end
	return event
end

--- Runs one edit whose assignment reports an envelope, then refuses.
local function reported(world, fields, spoil)
	world = Program.build(world)
	world.script.assign = { act = true, value = false, hook = function()
		local event = envelope(world, fields)
		if spoil then spoil(event, world) end
		world.accepted = world.accept(event)
	end }
	helpers.assert_eq(world.apply(), false)
	return world
end

helpers.describe("private program publication envelope", function()
	helpers.it("accepts an envelope only for its own debt, path and source", function()
		local idle = Program.build()
		helpers.assert_eq(idle.apply(), true)
		helpers.assert_eq(idle.accept(envelope(idle)), false, "no debt owns the publication")
		for index, spoil in ipairs({
			function(event) event.path = "/other" end,
			function(event) event.expected = { status = "ok", content = "x" } end,
			function(event) event.source = 12 end, function(event) event.adopt = nil end,
			function(event) event.native = 12 end, function(event) event.native.matches_source = nil end,
			function(event) event.native.retry = nil end, function(event) event.native.is_settled = nil end,
		}) do
			local world = reported(nil, nil, spoil)
			helpers.assert_eq(world.accepted, false, "case " .. index)
			helpers.assert_eq(world.adoptions, nil)
		end
		local world = Program.build()
		world.script.assign = { act = true, value = false, hook = function() world.accepted = world.accept(12) end }
		world.apply()
		helpers.assert_eq(world.accepted, false)
	end)

	helpers.it("admits the source an accepted envelope published", function()
		local world = Program.build()
		world.script.assign = { act = true, value = true, hook = function()
			world.accepted = world.accept(envelope(world, { acknowledged = true,
				source = { status = "ok", content = Program.ASSIGNED .. "# kept\n" } }))
			world.publish(Program.ASSIGNED .. "# kept\n")
		end }
		helpers.assert_eq(world.apply(), true)
		helpers.assert_eq({ world.accepted, world.adoptions }, { true, nil })
	end)

	helpers.it("keeps the edit's own texts beside a reported one", function()
		local world = Program.build()
		world.script.assign = { act = true, value = true, hook = function()
			world.accept(envelope(world, { source = { status = "ok", content = "reported" }, acknowledged = true }))
		end }
		world.script.save = { act = true, value = false }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.journal[4], "save", "the assigned text is still recognised")
		assert_compensated(world, "the first text is still recognised")
		helpers.assert_eq(world.adoptions, nil, "a settled publication needs no adoption")
	end)

	helpers.it("adopts every reported envelope", function()
		local world = Program.build()
		world.script.assign = { act = true, value = false, hook = function()
			world.accept(envelope(world))
			world.accept(envelope(world))
		end }
		helpers.assert_eq(world.apply(), false)
		helpers.assert_eq(world.adoptions, 2)
	end)
end)

helpers.describe("private program publication envelope release", function()
	helpers.it("adopts and releases an envelope that was not settled", function()
		for _, case in ipairs({ { false, false }, { true, false }, { 1, true } }) do
			local world = reported(nil, { acknowledged = case[1] }, function(_, live) live.event_control.settled = case[2] end)
			helpers.assert_eq(world.accepted, true)
			helpers.assert_eq(world.adoptions, 1)
			local released = {}
			for _, entry in ipairs(world.journal) do if entry == "event-release" then released[#released + 1] = entry end end
			helpers.assert_eq(#released, case[2] and 0 or 1)
			assert_compensated(world)
		end
	end)

	helpers.it("retains the debt until an envelope is released", function()
		for _, case in ipairs({
			{ function(world) world.event_control.matches = 1 end, false },
			{ function(world) world.event_control.sticky = true end, false },
			{ function(world) world.script["event-release"] = { value = false } end, true },
			{ function(world) world.script["event-release"] = { act = true, value = true,
				hook = function() world.live.receipt.id = 90 end } end, false },
		}) do
			local world = reported(nil, nil, function(_, live)
				live.event_control.settled = false
				case[1](live)
			end)
			helpers.assert_eq(world.owner.pending(), true)
			helpers.assert_eq(world.logs[3], case[2] and refused("native publication release") or PENDING)
			for _, entry in ipairs(world.journal) do
				helpers.assert_true(entry ~= "parameters-restore", "no inverse runs before the release")
			end
			world.event_control.matches, world.event_control.sticky, world.live.receipt.id = true, false, 4
			helpers.assert_eq(world.owner.retry_restore(), true)
			helpers.assert_eq(world.adoptions, 1, "an adopted envelope is not adopted twice")
			assert_compensated(world)
		end
	end)

	helpers.it("adopts again an envelope whose adoption was refused", function()
		local world = reported({ adopts = false }, nil, function(_, live)
			live.event_control.settled, live.event_control.matches = false, false
		end)
		helpers.assert_eq(world.adoptions, 1)
		world.adopts, world.event_control.matches = true, true
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.adoptions, 2)
	end)

	helpers.it("reports an envelope held again by a retried step as pending", function()
		local world = reported(nil, nil, function(_, live) live.script["unassign:none"] = { value = false } end)
		world.script["unassign:none"] = { act = true, value = true, hook = function() world.event_control.settled = false end }
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.owner.pending(), true)
	end)

	helpers.it("never retires an envelope held again by the last step", function()
		local world = reported(nil, nil, function(_, live)
			live.script["unassign:none"] = { act = true, value = true, hook = function() live.event_control.settled = false end }
		end)
		helpers.assert_eq(world.owner.pending(), true)
		helpers.assert_eq(world.journal[#world.journal], "unassign:none")
		helpers.assert_eq(world.owner.retry_restore(), true)
		assert_compensated(world)
	end)
end)

return true
