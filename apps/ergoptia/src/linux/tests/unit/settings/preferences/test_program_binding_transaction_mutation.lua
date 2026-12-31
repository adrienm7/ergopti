--- tests/unit/settings/preferences/test_program_binding_transaction_mutation.lua

--- ==============================================================================
--- MODULE: Program Binding Transaction Details
--- DESCRIPTION:
--- Which bindings the transaction admits, the exact order of its native steps
--- and publication, and what each refused step leaves in the file, in the live
--- maps and in the leases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences.program_binding_fixture")
local Doubles = require("tests.support.settings.module_doubles")

local SOURCE = '[gestures]\ntap_3 = "run_program"\n[gesture_parameters]\ntap_3__run_program = "prior"\n[other]\nkeep = 1\n'
local GESTURE_STEPS = { "acquire parameters", "capture click", "stop programs", "back up", "apply parameters", "apply actions",
	"publish", "seal click", "set paused", "release parameters", "commit click" }
local PROVIDER_STEPS = { "acquire parameters", "acquire assignments", "stop programs", "back up", "apply parameters",
	"apply assignments", "publish", "set paused", "release assignments", "release parameters" }
local FAMILIES = {
	{ prefix = "keyboard__", section = "keyboard" },
	{ prefix = "tap_key__", section = "tap_keys" },
	{ prefix = "script__", section = "script_control" },
}

--- Asserts that nothing of a refused or reverted edit remains.
local function assert_prior(world, message)
	helpers.assert_eq(world.disk[Fixture.PATH], SOURCE, message)
	helpers.assert_eq(world.values, { tap_3__run_program = "prior" }, message)
	helpers.assert_eq(world.actions, { tap_3 = "run_program", tap_4 = "none" }, message)
	helpers.assert_eq(world.assignments, { slot_a = "run_program", slot_b = "none" }, message)
end

--- Asserts a settled owner: no lease, no debt.
local function assert_settled(world, owner)
	helpers.assert_eq({ world.leased(), owner.pending(), owner.claimed() }, { false, false, false })
end

helpers.describe("program binding details: admission", function()
	helpers.it("needs a live pause getter", function()
		Fixture.run({}, function(world)
			local message = "program binding requires live pause ownership"
			helpers.assert_eq(Doubles.refusal(world.module.new), message)
			helpers.assert_eq(Doubles.refusal(world.module.new, { is_paused = false }), message)
		end)
	end)

	helpers.it("refuses a binding, an action or a scalar outside the declared model", function()
		Fixture.run({ prefix = "tap_key__" }, function(world)
			local message = "parameterized binding model is invalid"
			for _, binding in ipairs({ "unknown", "tap_key__missing", "tap_key_slot", 42 }) do
				helpers.assert_eq(Doubles.refusal(world.create, binding), message, tostring(binding))
			end
			helpers.assert_eq(Doubles.refusal(world.create, nil), message)
			helpers.assert_eq(Doubles.refusal(world.create, "tap_3", { action = 7 }), message)
			helpers.assert_eq(Doubles.refusal(world.create, "tap_3", { action = "none" }), message)
			helpers.assert_eq(Doubles.refusal(world.create, "tap_3", { scalar = "" }), message)
			world.parameters.validate_action_parameter = function() return "yes" end
			helpers.assert_eq(Doubles.refusal(world.create, "tap_3"), message, "only a literal true validates")
			helpers.assert_eq(world.take(), {}, "an invalid model takes no lease")
		end)
	end)

	helpers.it("leaves physical keyboard slots to their own owner", function()
		Fixture.run({ prefix = "keyboard__" }, function(world)
			helpers.assert_eq(Doubles.refusal(world.create, "keyboard__physical_none_KeyJ"),
				"physical assignments require their physical publication owner")
		end)
		Fixture.run({ prefix = "tap_key__" }, function(world)
			helpers.assert_eq(world.create("tap_key__physical_a").pending(), false, "the prefix means nothing to another family")
		end)
	end)

	helpers.it("refuses an update that is not the exact row asked for", function()
		local exact = { section = "gesture_parameters", key = "tap_3__run_program", value = "next" }
		Fixture.run({}, function(world)
			local answers = { false }
			for field in pairs(exact) do
				local changed = {}
				for name, value in pairs(exact) do changed[name] = value end
				changed[field] = "else"
				answers[#answers + 1] = changed
			end
			for _, answer in ipairs(answers) do
				world.parameters.action_parameter_update = function() return answer end
				helpers.assert_eq(Doubles.refusal(world.create, "tap_3"), "parameterized binding update is invalid")
			end
		end)
	end)
end)

helpers.describe("program binding details: publication", function()
	helpers.it("commits a gesture's parameter and assignment in one file write", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.actions.tap_3 = "none"
			local owner = world.create("tap_3", { action = "send_text" })
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(world.take(), GESTURE_STEPS)
			helpers.assert_eq(world.document(), { gestures = { tap_3 = "send_text" },
				gesture_parameters = { tap_3__run_program = "prior", tap_3__send_text = "next" }, other = { keep = 1 } })
			helpers.assert_eq(world.disk[Fixture.BACKUP], SOURCE)
			helpers.assert_eq(world.values, { tap_3__run_program = "prior", tap_3__send_text = "next" })
			helpers.assert_eq(world.actions, { tap_3 = "send_text", tap_4 = "none" })
			helpers.assert_eq({ world.click.slot, world.click_committed, world.published_pause }, { "tap_3", true, false })
			assert_settled(world, owner)
		end)
	end)

	for _, family in ipairs(FAMILIES) do
		helpers.it("commits a " .. family.section .. " slot through its own provider", function()
			for _, explicit in ipairs({ true, false }) do
				Fixture.run({ prefix = family.prefix, explicit = explicit }, function(world)
					world.assignments.slot_a = "none"
					local owner = world.create(family.prefix .. "slot_a")
					helpers.assert_eq(owner.apply(), true)
					local expected = {}
					-- An absent file has nothing to back up.
					for _, step in ipairs(PROVIDER_STEPS) do if step ~= "back up" then expected[#expected + 1] = step end end
					helpers.assert_eq(world.take(), expected)
					helpers.assert_eq(world.document(), { shortcuts = { [family.section] = { slot_a = "run_program" } },
						gesture_parameters = { [family.prefix .. "slot_a__run_program"] = "next" } })
					helpers.assert_eq(world.assignments, { slot_a = "run_program", slot_b = "none" })
					if explicit then helpers.assert_eq(world.explicit, { slot_a = "run_program", slot_b = "none" })
					else helpers.assert_eq(world.explicit, nil) end
					helpers.assert_eq(world.actions, { tap_3 = "run_program", tap_4 = "none" }, "no gesture changes")
					assert_settled(world, owner)
				end)
			end
		end)
	end

	helpers.it("uses the gesture manager and the driver's files by default", function()
		Fixture.run({ source = SOURCE, no_clicks = true }, function(world)
			local owner = world.module.new({ path = Fixture.PATH, backup_path = Fixture.BACKUP, binding = "tap_3", scalar = "next",
				is_paused = function() return false end })
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(world.document().gesture_parameters, { tap_3__run_program = "next" })
			helpers.assert_eq(world.take()[2], "stop programs", "a manager without click receipts is asked for none")
		end)
	end)

	helpers.it("holds its claim only while it runs and refuses to be re-entered", function()
		Fixture.run({ source = SOURCE }, function(world)
			local owner, seen = nil, nil
			world.on["stop programs"] = function(action)
				seen = { owner.pending(), owner.claimed(), owner.apply(), owner.retry_restore() }
				return action()
			end
			owner = world.create("tap_3")
			helpers.assert_eq({ owner.pending(), owner.claimed() }, { false, false })
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(seen, { true, true, false, false })
			helpers.assert_eq(world.take(), GESTURE_STEPS, "a refused re-entry runs nothing")
			assert_settled(world, owner)
		end)
	end)
end)

local function register_lease_cases()
	helpers.it("takes nothing while paused", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.paused = true
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq(world.take(), {})
			assert_settled(world, owner)
		end)
	end)

	for name, refusal in pairs({ ["refuses"] = function() return false end, ["raises"] = function() error("no lease") end,
		["answers something else than true"] = function() return "yes" end }) do
		helpers.it("releases the first lease when the second acquisition " .. name, function()
			Fixture.run({ source = SOURCE, prefix = "script__" }, function(world)
				world.on["acquire assignments"] = refusal
				local owner = world.create("script__slot_a")
				helpers.assert_eq(owner.apply(), false)
				helpers.assert_eq(world.take(), { "acquire parameters", "acquire assignments", "set paused", "release parameters" })
				assert_prior(world)
				assert_settled(world, owner)
			end)
		end)
	end

	helpers.it("needs a click receipt before it stops the programs", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.on["capture click"] = function() return nil end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq(world.take(), { "acquire parameters", "capture click", "set paused", "release parameters" })
			assert_settled(world, owner)
		end)
	end)

	helpers.it("keeps its lease until the running programs stopped", function()
		Fixture.run({ source = SOURCE }, function(world)
			local answer = false
			world.on["stop programs"] = function() return answer end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq({ world.leased(), owner.pending(), owner.claimed() }, { true, true, false })
			helpers.assert_eq({ owner.apply(), owner.retry_restore() }, { false, false })
			helpers.assert_eq(world.take(), { "acquire parameters", "capture click", "stop programs", "stop programs" })
			answer = true
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(world.take(), { "stop programs", "set paused", "release parameters" })
			assert_prior(world)
			assert_settled(world, owner)
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(world.take(), {}, "a settled owner asks nothing again")
		end)
	end)

	helpers.it("gives a pause that arrives during the edit back untouched", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.on["back up"] = function(action) world.paused = true; return action() end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			assert_prior(world)
			helpers.assert_eq(world.published_pause, true, "the programs follow the pause that arrived")
			assert_settled(world, owner)
		end)
	end)
end

local function register_settled_owner_cases()
	helpers.it("gives its lease back after an earlier commit whose file changed since", function()
		Fixture.run({ source = SOURCE, prefix = "tap_key__" }, function(world)
			local owner = world.create("tap_key__slot_a")
			helpers.assert_eq(owner.apply(), true)
			-- Another writer edits the file, then the second acquisition of the next edit refuses.
			world.disk[Fixture.PATH] = world.disk[Fixture.PATH] .. "[later]\nedit = 1\n"
			world.on["acquire assignments"] = function() return false end
			helpers.assert_eq(owner.apply(), false)
			assert_settled(world, owner)
			helpers.assert_eq(world.document().later, { edit = 1 }, "the other writer's edit stays")
		end)
	end)

	helpers.it("owes nothing before its edit and after it, even when the file cannot be read", function()
		Fixture.run({ source = SOURCE }, function(world)
			local owner = world.create("tap_3")
			local function retry_unreadable()
				world.on.read = function() return nil, "error", "locked" end
				local settled = owner.retry_restore()
				world.on.read = nil
				return settled
			end
			helpers.assert_eq(retry_unreadable(), true, "before the edit")
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(retry_unreadable(), true, "after the edit")
		end)
	end)
end

local function register_refused_map_cases()
	helpers.it("refuses an edit whose live maps cannot be read", function()
		for _, port in ipairs({ "values", "actions" }) do
			for _, readable in ipairs({ 0, 1 }) do
				Fixture.run({ source = SOURCE }, function(world)
					local reads = 0
					local live = port == "values" and world.values or world.actions
					world.on[port] = function()
						reads = reads + 1
						-- The capture and the application each read once; the release reads after them.
						if reads == readable + 1 then return "unreadable" end
						local copy = {}
						for key, value in pairs(live) do copy[key] = value end
						return copy
					end
					local owner = world.create("tap_3")
					helpers.assert_eq(owner.apply(), false, port .. " " .. readable)
					world.on[port] = nil
					assert_prior(world, port .. " " .. readable)
					assert_settled(world, owner)
				end)
			end
		end
	end)

	for _, refused in ipairs({ "apply parameters", "apply actions" }) do
		helpers.it("puts the live maps back when " .. refused .. " refuses", function()
			Fixture.run({ source = SOURCE }, function(world)
				local calls = 0
				world.on[refused] = function(action, ...)
					calls = calls + 1
					local answer = action(...)
					return calls > 1 and answer
				end
				local owner = world.create("tap_3")
				helpers.assert_eq(owner.apply(), false)
				assert_prior(world)
				assert_settled(world, owner)
			end)
		end)
	end

	helpers.it("owes a refused inverse and admits nothing until it is given back", function()
		for _, refused in ipairs({ "apply parameters", "apply actions", "apply assignments" }) do
			local provided = refused == "apply assignments"
			Fixture.run({ source = SOURCE, prefix = "tap_key__" }, function(world)
				local refusing = true
				world.on.publish = function() return false, "disk full" end
				world.on[refused] = function(action, owner, state)
					local restoring = state.tap_3__run_program == "prior" and state.tap_key__slot_a__run_program == nil
						or state.tap_3 == "run_program" or (state.assignments or {}).slot_a == "run_program"
					if refusing and restoring then return false end
					return action(owner, state)
				end
				world.actions.tap_3 = "run_program"
				local owner = world.create(provided and "tap_key__slot_a" or "tap_3", { action = "send_text" })
				if refused == "apply parameters" then
					-- The candidate keeps the earlier parameter, so tell them apart by the new one.
					world.on[refused] = function(action, token, state)
						if refusing and state.tap_3__send_text == nil then return false end
						return action(token, state)
					end
				end
				helpers.assert_eq(owner.apply(), false, refused)
				helpers.assert_eq({ world.leased(), owner.pending(), owner.claimed() }, { true, true, false })
				helpers.assert_eq({ owner.apply(), owner.retry_restore() }, { false, false })
				refusing = false
				helpers.assert_eq(owner.retry_restore(), true)
				assert_prior(world, refused)
				assert_settled(world, owner)
				world.on.publish = nil
				-- A backup is never overwritten: each edit needs its own free name.
				world.disk[Fixture.BACKUP] = nil
				helpers.assert_eq(owner.apply(), true, "a settled owner publishes again")
			end)
		end
	end)
end

helpers.describe("program binding details: refused before publication", function()
	register_lease_cases()
	register_settled_owner_cases()
	register_refused_map_cases()
end)
