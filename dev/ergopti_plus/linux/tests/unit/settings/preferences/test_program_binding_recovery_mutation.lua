--- tests/unit/settings/preferences/test_program_binding_recovery_mutation.lua

--- ==============================================================================
--- MODULE: Program Binding Transaction Recovery Details
--- DESCRIPTION:
--- The order of an owed recovery: what may be read, which lease may be taken
--- again, and what a second attempt finds when the first one stopped half-way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences.program_binding_fixture")

local SOURCE = '[gestures]\ntap_3 = "run_program"\n[gesture_parameters]\ntap_3__run_program = "prior"\n[other]\nkeep = 1\n'
local BINDING, ROW = "script__slot_a", "script__slot_a__run_program"

--- Whether a journal holds a step.
local function ran(journal, step)
	for _, name in ipairs(journal) do if name == step then return true end end
	return false
end

--- Asserts that the file and the live maps are as before the edit.
local function assert_prior(world)
	helpers.assert_eq(world.disk[Fixture.PATH], SOURCE)
	helpers.assert_eq(world.values, { tap_3__run_program = "prior" })
	helpers.assert_eq(world.actions, { tap_3 = "run_program", tap_4 = "none" })
	helpers.assert_eq(world.assignments, { slot_a = "run_program", slot_b = "none" })
end

--- Commits an edit whose assignment lease was given up by a release that then
--- refused, and stops before any recovery succeeds.
--- @param body function(world, owner) Runs with that debt owed, releases admitted.
local function with_lost_lease(body)
	Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
		local lost = false
		world.on["release assignments"] = function(action, ...)
			local answer = action(...)
			if lost then return answer end
			lost = true
			return false
		end
		-- The recovery inside apply() cannot take the lease back yet.
		world.on["acquire assignments"] = function(action, ...)
			if lost then return false end
			return action(...)
		end
		local owner = world.create(BINDING)
		helpers.assert_eq(owner.apply(), false)
		helpers.assert_eq({ owner.pending(), world.document().gesture_parameters[ROW] }, { true, "next" })
		world.on["acquire assignments"] = nil
		world.take()
		body(world, owner)
	end)
end

helpers.describe("program binding recovery: releasing", function()
	helpers.it("releases an edit refused over an absent file", function()
		Fixture.run({}, function(world)
			world.on["capture click"] = function() return nil end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
		end)
	end)

	helpers.it("keeps the first lease when the file cannot be read, and says it is pending", function()
		Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
			world.on["acquire assignments"] = function() return false end
			world.on.read = function() return nil, "error", "denied" end
			local owner = world.create(BINDING)
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq({ world.leased(), owner.pending() }, { true, true })
			helpers.assert_eq(world.take(), { "acquire parameters", "acquire assignments" })
			world.on.read = nil
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
		end)
	end)

	for name, answer in pairs({ ["raises"] = function() error("no map") end, ["is not a table"] = function() return "unreadable" end }) do
		for _, port in ipairs({ "values", "actions", "assignments" }) do
			helpers.it("releases nothing while the live " .. port .. " " .. name, function()
				Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
					local owner = world.create(BINDING)
					world.on.publish = function(action)
						world.on.publish, world.on[port] = nil, answer
						return action()
					end
					helpers.assert_eq(owner.apply(), false)
					helpers.assert_eq({ world.leased(), owner.pending(), owner.claimed() }, { true, true, false })
					local journal = world.take()
					helpers.assert_eq({ ran(journal, "set paused"), ran(journal, "release assignments") }, { false, false })
					world.on[port] = nil
					helpers.assert_eq(owner.retry_restore(), true)
					assert_prior(world)
					helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
				end)
			end)
		end
	end

	helpers.it("is pending from its first step, before any lease", function()
		Fixture.run({ source = SOURCE }, function(world)
			local owner, seen = nil, nil
			world.on["acquire parameters"] = function(action, ...) seen = owner.pending(); return action(...) end
			owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(seen, true)
		end)
	end)

	helpers.it("never takes a finished edit back", function()
		Fixture.run({ source = SOURCE }, function(world)
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), true)
			local committed = world.disk[Fixture.PATH]
			world.take()
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq({ world.disk[Fixture.PATH], world.values.tap_3__run_program }, { committed, "next" })
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

helpers.describe("program binding recovery: the live maps come first", function()
	helpers.it("restores them while the file cannot be read, on a first and a later use", function()
		for _, earlier in ipairs({ false, true }) do
			Fixture.run({ source = SOURCE }, function(world)
				local owner = world.create("tap_3", { action = "send_text" })
				local restored = { tap_3__run_program = "prior" }
				if earlier then
					helpers.assert_eq(owner.apply(), true)
					world.disk[Fixture.BACKUP] = nil
					world.values = { tap_3__run_program = "prior" }
				end
				world.on.publish = function() return false, "disk full" end
				world.on["apply parameters"] = function(action, token, state)
					if state.tap_3__send_text == nil then return false end
					return action(token, state)
				end
				helpers.assert_eq(owner.apply(), false)
				helpers.assert_eq(world.values.tap_3__send_text, "next")
				world.on["apply parameters"] = nil
				world.on.read = function() return nil, "error", "denied" end
				helpers.assert_eq(owner.retry_restore(), false, "the lease waits for a readable file")
				helpers.assert_eq(world.values, restored, "the live map does not")
				world.on.read = nil
				helpers.assert_eq(owner.retry_restore(), true)
				helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
			end)
		end
	end)
end)

helpers.describe("program binding recovery: a lost lease", function()
	helpers.it("takes it back, then the edit, then releases both", function()
		with_lost_lease(function(world, owner)
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
			helpers.assert_eq(world.take(), { "acquire assignments", "apply parameters", "apply assignments", "publish", "set paused",
				"release assignments", "release parameters" })
			helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
		end)
	end)

	helpers.it("asks for no lease when the live map raises without a reason", function()
		with_lost_lease(function(world, owner)
			world.on.assignments = function() error() end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(world.take(), {})
			world.on.assignments = nil
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
		end)
	end)

	helpers.it("asks for no lease when the file changes while the live map is read", function()
		with_lost_lease(function(world, owner)
			world.on.assignments = function() world.disk[Fixture.PATH] = "[foreign]\nkeep = 1\n"; return nil end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(world.values[ROW], "next")
		end)
	end)

	helpers.it("takes nothing back when the file changes while the lease is taken", function()
		with_lost_lease(function(world, owner)
			world.on["acquire assignments"] = function(action, ...)
				world.disk[Fixture.PATH] = "[foreign]\nkeep = 1\n"
				return action(...)
			end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(world.take(), { "acquire assignments" })
			helpers.assert_eq({ world.values[ROW], world.disk[Fixture.PATH] }, { "next", "[foreign]\nkeep = 1\n" })
		end)
	end)

	helpers.it("does not trust a lease that was taken but not acknowledged", function()
		with_lost_lease(function(world, owner)
			world.on["acquire assignments"] = function(action, ...) action(...); return "yes" end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(world.take(), { "acquire assignments" })
			helpers.assert_eq(owner.retry_restore(), true, "the next attempt finds the lease held")
			assert_prior(world)
		end)
	end)

	helpers.it("goes on from an inverse that stopped half-way", function()
		with_lost_lease(function(world, owner)
			world.on["apply assignments"] = function() return false end
			helpers.assert_eq(owner.retry_restore(), false, "a refused inverse is no recovery")
			helpers.assert_eq({ world.values[ROW] or "restored", owner.pending() }, { "restored", true })
			world.on["apply assignments"] = nil
			helpers.assert_eq(owner.retry_restore(), true)
			assert_prior(world)
			helpers.assert_eq({ world.leased(), owner.pending() }, { false, false })
		end)
	end)
end)
