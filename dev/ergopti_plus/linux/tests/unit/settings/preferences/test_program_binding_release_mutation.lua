--- tests/unit/settings/preferences/test_program_binding_release_mutation.lua

--- ==============================================================================
--- MODULE: Program Binding Transaction Release Details
--- DESCRIPTION:
--- What happens after the file was published: a refused seal or release takes
--- the edit back, a lease lost by a release that then refused is taken again
--- only while the file and the live maps are exactly as they were, and the
--- module entry point keeps the one owner that still owes something.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences.program_binding_fixture")

local SOURCE = '[gestures]\ntap_3 = "run_program"\n[gesture_parameters]\ntap_3__run_program = "prior"\n[other]\nkeep = 1\n'
local LOG_LINE = "error " .. Fixture.MODULE .. ": Parameterized action binding publication did not commit."

--- Asserts that the file and the live maps are as before the edit.
local function assert_prior(world)
	helpers.assert_eq(world.disk[Fixture.PATH], SOURCE)
	helpers.assert_eq(world.values, { tap_3__run_program = "prior" })
	helpers.assert_eq(world.actions, { tap_3 = "run_program", tap_4 = "none" })
	helpers.assert_eq(world.assignments, { slot_a = "run_program", slot_b = "none" })
end

--- Asserts the state of an owner.
local function assert_owner(world, owner, leased, pending)
	helpers.assert_eq({ world.leased(), owner.pending(), owner.claimed() }, { leased, pending, false })
end

--- Refuses a step until the returned call lifts it; `after` runs the step first.
local function refuse(world, name, after)
	local refusing = true
	world.on[name] = function(action, ...)
		if not refusing then return action(...) end
		if after then action(...) end
		return false
	end
	return function() refusing = false end
end

--- Registers the cases of "a published edit taken back" (part 1 of 2).
local function cases_a_published_edit_taken_back_1()
	helpers.it("reverts an edit whose click receipt was not sealed", function()
		Fixture.run({ source = SOURCE }, function(world)
			refuse(world, "seal click")
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			assert_prior(world)
			assert_owner(world, owner, false, false)
			helpers.assert_eq(world.click_committed, nil, "an unsealed receipt is never committed")
			helpers.assert_eq(world.take(), { "acquire parameters", "capture click", "stop programs", "back up", "apply parameters",
				"apply actions", "publish", "seal click", "apply parameters", "apply actions", "publish", "set paused",
				"release parameters" })
		end)
	end)

	for _, case in ipairs({ { "set paused", false }, { "release parameters", false }, { "release parameters", true } }) do
		helpers.it("reverts and keeps the debt while " .. case[1] .. (case[2] and " refuses after acting" or " refuses"), function()
			Fixture.run({ source = SOURCE }, function(world)
				local admit = refuse(world, case[1], case[2])
				local owner = world.create("tap_3")
				helpers.assert_eq(owner.apply(), false)
				assert_prior(world)
				helpers.assert_eq({ owner.pending(), owner.claimed(), world.click_committed }, { true, false })
				helpers.assert_eq(owner.retry_restore(), false)
				admit()
				helpers.assert_eq(owner.retry_restore(), true)
				assert_prior(world)
				assert_owner(world, owner, false, false)
				-- A backup is never overwritten: each edit needs its own free name.
				world.disk[Fixture.BACKUP] = nil
				helpers.assert_eq(owner.apply(), true)
			end)
		end)
	end

	helpers.it("refuses a pause getter that answers no Boolean", function()
		Fixture.run({ source = SOURCE }, function(world)
			local owner = world.create("tap_3")
			world.on["seal click"] = function(action, ...) world.paused = nil; return action(...) end
			helpers.assert_eq(owner.apply(), false)
			assert_prior(world)
			helpers.assert_eq(owner.pending(), true)
			for _, step in ipairs(world.take()) do helpers.assert_true(step ~= "set paused", "an unknown pause is not published") end
			world.paused = false
			helpers.assert_eq(owner.retry_restore(), true)
			assert_owner(world, owner, false, false)
		end)
	end)

	helpers.it("releases both leases in reverse and takes a lost one back", function()
		Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
			-- The first release succeeds, then the second one refuses.
			local admit = refuse(world, "release parameters")
			local owner = world.create("script__slot_a")
			helpers.assert_eq(owner.apply(), false)
			assert_prior(world)
			world.take()
			admit()
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(world.take(), { "acquire assignments", "set paused", "release assignments", "release parameters" })
			assert_owner(world, owner, false, false)
		end)
	end)
end

--- Registers the cases of "a published edit taken back" (part 2 of 2).
local function cases_a_published_edit_taken_back_2()
	helpers.it("retakes no lease that raises, refuses or answers other than true", function()
		for _, answer in ipairs({ function() error("no lease") end, function() return false end, function() return "yes" end }) do
			Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
				local admit = refuse(world, "release assignments", true)
				local owner = world.create("script__slot_a")
				local acquisitions = 0
				world.on["acquire assignments"] = function(action, ...)
					acquisitions = acquisitions + 1
					if acquisitions > 1 then return answer() end
					return action(...)
				end
				helpers.assert_eq(owner.apply(), false)
				helpers.assert_eq(world.assignments.slot_a, "run_program")
				helpers.assert_eq(owner.pending(), true)
				helpers.assert_eq(world.document().gesture_parameters.script__slot_a__run_program, "next",
					"without its lease the edit cannot be taken back yet")
				admit()
				helpers.assert_eq(owner.retry_restore(), false)
				world.on["acquire assignments"] = nil
				helpers.assert_eq(owner.retry_restore(), true)
				assert_prior(world)
				assert_owner(world, owner, false, false)
			end)
		end
	end)
end

helpers.describe("program binding release: a published edit taken back", function()
	cases_a_published_edit_taken_back_1()
	cases_a_published_edit_taken_back_2()
end)

--- Commits an edit whose release acted and then refused, before the inverse ran.
--- @param interfere function(world) Called between that release and the inverse.
--- @param check function(world, owner, admit)
local function lost_lease(interfere, check)
	Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
		local admit
		local refusing = true
		world.on["release assignments"] = function(action, ...)
			local answer = action(...)
			if not refusing then return answer end
			interfere(world)
			return false
		end
		admit = function() refusing = false end
		check(world, world.create("script__slot_a"), admit)
	end)
end

--- Registers the cases of "a changed world" (part 1 of 2).
local function cases_a_changed_world_1()
	helpers.it("takes no lease back over a file someone else changed", function()
		local foreign = "[foreign]\nkeep = 1\n"
		lost_lease(function(world) world.disk[Fixture.PATH] = foreign end, function(world, owner, admit)
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq(world.disk[Fixture.PATH], foreign)
			admit()
			world.take()
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(world.take(), {}, "a changed file is not worth a lease")
			helpers.assert_eq({ owner.pending(), world.disk[Fixture.PATH] }, { true, foreign })
		end)
	end)

	helpers.it("takes no edit back over a live map someone else changed", function()
		lost_lease(function(world) world.assignments.slot_b = "send_text" end, function(world, owner, admit)
			helpers.assert_eq(owner.apply(), false)
			admit()
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq({ owner.pending(), world.assignments.slot_b }, { true, "send_text" })
			world.assignments.slot_b = "none"
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
			assert_owner(world, owner, false, false)
		end)
	end)

	helpers.it("takes no edit back over a parameter map changed under a kept lease", function()
		lost_lease(function(world) world.values.tap_4__send_text = "foreign" end, function(world, owner, admit)
			helpers.assert_eq(owner.apply(), false)
			admit()
			helpers.assert_eq(owner.retry_restore(), false)
			world.values.tap_4__send_text = nil
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
		end)
	end)

	helpers.it("does not trust a live map that raises", function()
		lost_lease(function(world) world.on.values = function() error("no map") end end, function(world, owner, admit)
			helpers.assert_eq(owner.apply(), false)
			admit()
			helpers.assert_eq(owner.retry_restore(), false)
			world.on.values = nil
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
		end)
	end)

	helpers.it("releases nothing over a file changed right after its publication", function()
		local foreign = "[foreign]\nkeep = 1\n"
		Fixture.run({ source = SOURCE }, function(world)
			world.on["seal click"] = function(action, ...)
				world.disk[Fixture.PATH] = foreign
				return action(...)
			end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq({ world.disk[Fixture.PATH], owner.pending(), world.leased() }, { foreign, true, true })
			for _, step in ipairs(world.take()) do
				helpers.assert_true(step ~= "release parameters" and step ~= "set paused", "the lease outlives an unproven file: " .. step)
			end
		end)
	end)
end

--- Registers the cases of "a changed world" (part 2 of 2).
local function cases_a_changed_world_2()
	helpers.it("releases nothing over a file changed while the pause was published", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.on["set paused"] = function(action, paused)
				local answer = action(paused)
				world.disk[Fixture.PATH] = world.disk[Fixture.PATH] .. "# foreign\n"
				return answer
			end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq(world.leased(), true)
			for _, step in ipairs(world.take()) do helpers.assert_true(step ~= "release parameters") end
		end)
	end)

	helpers.it("keeps its lease while the file cannot be read", function()
		Fixture.run({ source = SOURCE }, function(world)
			local unreadable = false
			world.on.read = function(path)
				if unreadable and path == Fixture.PATH then return nil, "error", "denied" end
			end
			world.on["seal click"] = function(action, ...) unreadable = true; return action(...) end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			assert_owner(world, owner, true, true)
			helpers.assert_eq(owner.retry_restore(), false)
			unreadable = false
			world.on["seal click"] = nil
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
			assert_owner(world, owner, false, false)
		end)
	end)
end

helpers.describe("program binding release: a changed world", function()
	cases_a_changed_world_1()
	cases_a_changed_world_2()
end)

helpers.describe("program binding release: the module's one owner", function()
	helpers.it("commits under numbered backups beside config.toml", function()
		Fixture.run({ source = SOURCE }, function(world)
			local date = os.date
			local ok, failure = pcall(function()
				os.date = function(format, ...)
					if format == "%Y%m%d-%H%M%S" then return "20260102-030405" end
					return date(format, ...)
				end
				local Module = world.module
				local paused = function() return false end
				helpers.assert_eq({ Module.pending(), Module.owns(nil), Module.owns({}) }, { false, false, false })
				local seen
				world.on["acquire parameters"] = function(action, owner)
					seen = { Module.pending(), Module.owns(owner), Module.owns({}), Module.apply("tap_3", "nested", paused) }
					return action(owner)
				end
				helpers.assert_eq(Module.apply("tap_3", "next", paused), true)
				helpers.assert_eq(seen, { true, true, false, false })
				helpers.assert_eq(Module.apply("tap_3", "words", paused, "send_text"), true)
				helpers.assert_eq(Module.pending(), false)
				helpers.assert_eq(world.values, { tap_3__run_program = "next", tap_3__send_text = "words" })
				local stem = Fixture.PATH .. ".program-binding-20260102-030405-"
				helpers.assert_eq(world.disk[stem .. "1.bak"], SOURCE)
				helpers.assert_true(world.disk[stem .. "2.bak"]:find('"next"', 1, true) ~= nil)
				helpers.assert_eq(world.logger.lines[#world.logger.lines] == LOG_LINE, false)
			end)
			os.date = date
			if not ok then error(failure, 0) end
		end)
	end)

	helpers.it("logs a refused or impossible edit without its content", function()
		Fixture.run({ source = SOURCE }, function(world)
			local Module = world.module
			helpers.assert_eq(Module.apply("tap_3", "next", nil), false)
			helpers.assert_eq(world.logger.lines, {}, "without a pause getter nothing was attempted")
			helpers.assert_eq(Module.apply("unknown", "private", function() return false end), false)
			helpers.assert_eq(world.logger.lines, { LOG_LINE })
			helpers.assert_eq(Module.apply("tap_3", "private", function() return true end), false)
			helpers.assert_eq(world.logger.lines, { LOG_LINE, LOG_LINE })
			helpers.assert_eq(Module.pending(), false, "a failed construction does not stay in progress")
			helpers.assert_eq(Module.apply("tap_3", "next", function() return false end), true)
		end)
	end)

	helpers.it("settles the earlier owner's debt before a new edit", function()
		Fixture.run({ source = SOURCE }, function(world)
			local Module, token = world.module, nil
			world.on["acquire parameters"] = function(action, owner) token = owner; return action(owner) end
			local admit = refuse(world, "release parameters")
			local paused = function() return false end
			helpers.assert_eq(Module.apply("tap_3", "next", paused), false)
			helpers.assert_eq({ Module.pending(), Module.owns(token) }, { true, false }, "a debt is owed, but no step is running")
			world.take()
			helpers.assert_eq(Module.apply("tap_3", "later", paused), false)
			for _, step in ipairs(world.take()) do helpers.assert_true(step ~= "stop programs", "the new edit never started") end
			assert_prior(world)
			admit()
			local first = token
			helpers.assert_eq(Module.apply("tap_3", "later", paused), true)
			helpers.assert_eq({ world.values.tap_3__run_program, Module.pending(), rawequal(first, token) }, { "later", false, false })
		end)
	end)
end)
