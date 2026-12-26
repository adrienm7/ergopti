--- tests/unit/keyboard/test_pair_settings_lease.lua

--- ==============================================================================
--- MODULE: Changing the Pair Settings Under One Lease (Linux)
--- DESCRIPTION:
--- A change of the pair settings belongs to one token from its lease to its
--- release: another token, a second change inside the first or a refused
--- installation changes nothing and lets nothing run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, BINDING, TEXT = Fixture.PAIR, Fixture.BINDING, Fixture.TEXT

--- The settings of a write: one tap, one hold and one chord.
local function selection(tap, chord)
	return { taps = { [PAIR] = tap }, holds = { [PAIR] = "nav" }, enabled = true, chords = { [PAIR] = chord }, chord_enabled = true,
		chord_settings = { simultaneous_threshold_ms = 150, combo_symmetric = true } }
end

--- Asserts that no receipt is taken, and that none of the refusals reads the file.
local function assert_no_receipt(state, label)
	local owner = state.owner
	Fixture.assert_unread(state, function() return owner.capture_edit_source() end, label .. ": edit")
	Fixture.assert_unread(state, function() return owner.capture_runtime() end, label .. ": run")
	Fixture.assert_unread(state, function() return owner.capture_action(BINDING, "copy") end, label .. ": tap")
	Fixture.assert_unread(state, function() return owner.capture_chord(BINDING, "paste") end, label .. ": chord")
end

--- What the owner refuses while a change is being installed.
local function assert_closed(state, token, label)
	local owner = state.owner
	assert_no_receipt(state, label)
	Fixture.assert_unread(state, function() return owner.configuration_source(token) end, label .. ": source")
	Fixture.assert_unread(state, function()
		return owner.configuration_source_matches(token, { path = Fixture.PATH, status = "ok", content = TEXT })
	end, label .. ": match")
	helpers.assert_eq(owner.acquire_configuration(token), false, label .. ": lease")
	helpers.assert_eq(owner.release_configuration(token), false, label .. ": release")
	helpers.assert_eq(owner.apply_configuration(token, selection("copy", "copy")), false, label .. ": apply")
	helpers.assert_eq(owner.acquire_delivery_fence(token), false, label .. ": fence")
end

helpers.describe("the lease of a pair settings change", function()
	helpers.it("belongs to one table token", function()
		Fixture.with(nil, function(state)
			local owner, token, other = state.owner, {}, {}
			for _, wrong in ipairs({ "token", 5, false }) do helpers.assert_eq(owner.acquire_configuration(wrong), false) end
			helpers.assert_eq(owner.acquire_configuration(nil), false)
			helpers.assert_eq(owner.configuration_pending(), false)
			helpers.assert_eq(owner.owns_configuration(nil), false, "no lease belongs to nobody")
			helpers.assert_eq(owner.acquire_configuration(token), true)
			helpers.assert_eq({ owner.configuration_pending(), owner.owns_configuration(token), owner.owns_configuration(other) }, { true, true, false })
			helpers.assert_eq(owner.acquire_configuration(other), false)
			helpers.assert_eq(owner.acquire_configuration(token), true, "its own owner may take it again")
			helpers.assert_eq(owner.release_configuration(other), false)
			helpers.assert_eq(owner.release_configuration(token), true)
			helpers.assert_eq(owner.configuration_pending(), false)
			helpers.assert_eq(owner.release_configuration(token), false, "released once")
		end)
	end)
	helpers.it("closes every receipt while it is held", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			helpers.assert_eq(state.module.set_instance(owner), true)
			local inventory = owner.capture_collision_inventory()
			helpers.assert_eq(inventory.sealed(), true)
			owner.acquire_configuration(token)
			helpers.assert_eq(inventory.sealed(), false)
			assert_no_receipt(state, "leased")
			Fixture.assert_unread(state, function() return owner.capture_edit_source(token) end, "its own token")
			helpers.assert_nil(owner.capture_collision_inventory())
			helpers.assert_eq(owner.release_configuration(token), true)
			helpers.assert_true(owner.capture_runtime() ~= nil)
		end)
	end)
	for _, phase in ipairs({ "acquire", "apply", "release" }) do
		helpers.it("refuses any other step inside the callback of its " .. phase, function()
			Fixture.with(nil, function(state)
				local owner, token, inside = state.owner, {}, 0
				if phase ~= "acquire" then owner.acquire_configuration(token) end
				state.changed = function()
					inside = inside + 1
					assert_closed(state, token, phase)
					return true
				end
				local call = { acquire = owner.acquire_configuration, release = owner.release_configuration,
					apply = function(own) return owner.apply_configuration(own, selection("copy", "copy")) end }
				helpers.assert_eq(call[phase](token), true)
				helpers.assert_eq(inside, 1)
			end)
		end)
	end
	helpers.it("keeps the lease when the installation is refused or fails", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			for _, refusal in ipairs({ function() return false end, function() return "yes" end, function() error("device lost", 0) end }) do
				state.changed = refusal
				helpers.assert_eq(owner.acquire_configuration(token), false)
				helpers.assert_eq(owner.owns_configuration(token), true)
				helpers.assert_eq(owner.apply_configuration(token, selection("copy", "copy")), false)
				helpers.assert_eq(owner.release_configuration(token), false)
				helpers.assert_eq(owner.owns_configuration(token), true, "a refused release stays pending")
			end
			state.changed = function() return true end
			helpers.assert_eq(owner.release_configuration(token), true)
		end)
	end)
end)

helpers.describe("the delivery fence", function()
	helpers.it("is taken by the lease's owner and outlives the lease", function()
		Fixture.with(nil, function(state)
			local owner, token, other = state.owner, {}, {}
			helpers.assert_eq(owner.acquire_delivery_fence(token), false, "a fence needs the lease")
			helpers.assert_eq(owner.acquire_delivery_fence(nil), false)
			helpers.assert_eq(owner.owns_delivery_fence(nil), false)
			helpers.assert_eq(owner.release_delivery_fence(nil), false)
			owner.acquire_configuration(token)
			helpers.assert_eq(owner.acquire_delivery_fence(other), false)
			helpers.assert_eq(owner.acquire_delivery_fence(token), true)
			helpers.assert_eq(owner.acquire_delivery_fence(token), true, "its owner may ask again")
			helpers.assert_eq({ owner.owns_delivery_fence(token), owner.owns_delivery_fence(other) }, { true, false })
			helpers.assert_eq(owner.release_delivery_fence(token), false, "not while the lease is held")
			helpers.assert_eq(owner.release_configuration(token), true)
			helpers.assert_eq(owner.release_delivery_fence(other), false)
			helpers.assert_eq(owner.release_delivery_fence(token), true)
			helpers.assert_eq(owner.owns_delivery_fence(token), false)
			helpers.assert_eq(owner.release_delivery_fence(token), false)
		end)
	end)
	helpers.it("closes delivery to everyone, and the settings to everyone but its owner", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			owner.acquire_configuration(token)
			owner.acquire_delivery_fence(token)
			owner.release_configuration(token)
			assert_no_receipt(state, "fenced")
			Fixture.assert_unread(state, function() return owner.capture_edit_source({}) end, "another token")
			helpers.assert_eq(owner.acquire_configuration({}), false, "nobody else changes the settings")
			local frame = owner.capture_edit_source(token)
			helpers.assert_eq(frame.guard(), true)
			helpers.assert_eq(owner.release_delivery_fence(token), true)
			helpers.assert_eq(frame.guard(), true, "opening delivery changes no setting")
			helpers.assert_true(owner.capture_runtime() ~= nil)
		end)
	end)
	helpers.it("is taken again with the lease by its own owner only", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			owner.acquire_configuration(token)
			owner.acquire_delivery_fence(token)
			owner.release_configuration(token)
			local inside
			state.changed = function()
				inside = owner.release_delivery_fence(token)
				return true
			end
			helpers.assert_eq(owner.acquire_configuration(token), true)
			helpers.assert_eq(owner.release_configuration(token), true)
			helpers.assert_eq(inside, false, "delivery does not open inside the release")
			helpers.assert_eq(owner.owns_delivery_fence(token), true)
		end)
	end)
end)

helpers.describe("a pair settings change", function()
	helpers.it("installs the chosen settings and gives a snapshot of them", function()
		Fixture.with(nil, function(state)
			local owner, token, seen = state.owner, {}, nil
			owner.acquire_configuration(token)
			state.changed = function() seen = owner.get_action(PAIR); return true end
			helpers.assert_eq(owner.apply_configuration(token, selection("run_program", "copy")), true)
			helpers.assert_eq(seen, "run_program", "the callback installs the new settings")
			local snapshot = owner.configuration_snapshot(token)
			helpers.assert_eq({ snapshot.taps[PAIR], snapshot.holds[PAIR], snapshot.chords[PAIR] }, { "run_program", "nav", "copy" })
			helpers.assert_eq({ snapshot.enabled, snapshot.chord_enabled }, { true, true })
			helpers.assert_eq(snapshot.chord_settings, { simultaneous_threshold_ms = 150, combo_symmetric = true })
			snapshot.taps[PAIR], snapshot.holds[PAIR], snapshot.chords[PAIR] = "x", "x", "x"
			snapshot.chord_settings.simultaneous_threshold_ms = 1
			local again = owner.configuration_snapshot(token)
			helpers.assert_eq({ again.taps[PAIR], again.holds[PAIR], again.chords[PAIR], again.chord_settings.simultaneous_threshold_ms },
				{ "run_program", "nav", "copy", 150 }, "a snapshot is a copy")
			helpers.assert_nil(owner.configuration_snapshot({}))
		end)
	end)
	helpers.it("switches the pairs and the chords off, and goes back to a snapshot", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			owner.acquire_configuration(token)
			local before, off = owner.configuration_snapshot(token), selection("copy", "copy")
			off.enabled, off.chord_enabled = false, false
			helpers.assert_eq(owner.apply_configuration(token, off), true)
			helpers.assert_eq({ owner.is_enabled(), owner.configuration_snapshot(token).chord_enabled }, { false, false })
			helpers.assert_eq(owner.apply_configuration(token, before), true)
			helpers.assert_eq(owner.configuration_snapshot(token), before)
		end)
	end)
	helpers.it("is refused without the lease or a selection, and on an unknown action", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			helpers.assert_eq(owner.apply_configuration(token, selection("copy", "copy")), false)
			owner.acquire_configuration(token)
			helpers.assert_eq(owner.apply_configuration({}, selection("copy", "copy")), false)
			helpers.assert_eq(owner.apply_configuration(token, "copy"), false)
			Fixture.assert_raises(function() owner.apply_configuration(token, selection("mission_control", "copy")) end, "invalid known pair slot")
			Fixture.assert_raises(function() owner.apply_configuration(token, selection("copy", "mission_control")) end, "invalid known chord source")
			helpers.assert_eq({ owner.get_action(PAIR), owner.get_chord(PAIR) }, { "copy", "paste" }, "the old settings stay")
			helpers.assert_eq(owner.release_configuration(token), true)
		end)
	end)
	helpers.it("needs no chord on a build that has none", function()
		Fixture.with({ undeclared = true, text = "" }, function(state)
			local owner, token = state.owner, {}
			owner.acquire_configuration(token)
			local snapshot = owner.configuration_snapshot(token)
			helpers.assert_nil(snapshot.chords)
			snapshot.taps[PAIR] = "copy"
			helpers.assert_eq(owner.apply_configuration(token, snapshot), true)
			helpers.assert_eq(owner.get_action(PAIR), "copy")
		end)
	end)
end)

helpers.describe("the source of a pair settings change", function()
	helpers.it("is the file as the lease's owner finds it", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			helpers.assert_nil(owner.configuration_source(token), "no lease")
			owner.acquire_configuration(token)
			helpers.assert_nil(owner.configuration_source({}))
			helpers.assert_eq(owner.configuration_source(token), { path = Fixture.PATH, status = "ok", content = TEXT })
			state.bytes = TEXT:gsub('"copy"', '"run_program"')
			helpers.assert_nil(owner.configuration_source(token), "another tap")
			state.bytes = TEXT:gsub('"shift"', '"ctrl"')
			helpers.assert_nil(owner.configuration_source(token), "another hold")
			state.bytes = TEXT:gsub('"paste"', '"copy"')
			helpers.assert_nil(owner.configuration_source(token), "another chord")
			state.bytes = "[category_enabled]\nkey_combinations = false\n" .. TEXT
			helpers.assert_nil(owner.configuration_source(token), "another switch")
			state.bytes, state.status = TEXT, "error"
			helpers.assert_nil(owner.configuration_source(token), "an unreadable file")
			state.route = nil
			helpers.assert_nil(owner.configuration_source(token), "no route at all")
		end)
		Fixture.with({ text = "stale bytes", status = "absent" }, function(state)
			local token = {}
			state.owner.acquire_configuration(token)
			helpers.assert_eq(state.owner.configuration_source(token), { path = Fixture.PATH, status = "absent" })
		end)
	end)
	helpers.it("matches only the same path, status and bytes", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			local source = { path = Fixture.PATH, status = "ok", content = TEXT }
			helpers.assert_eq(owner.configuration_source_matches(token, source), false, "no lease")
			owner.acquire_configuration(token)
			helpers.assert_eq(owner.configuration_source_matches(token, source), true)
			helpers.assert_eq(owner.configuration_source_matches({}, source), false)
			helpers.assert_eq(owner.configuration_source_matches(token, nil), false)
			helpers.assert_eq(owner.configuration_source_matches(token, "text"), false)
			helpers.assert_eq(owner.configuration_source_matches(token, { path = "/other", status = "ok", content = TEXT }), false)
			helpers.assert_eq(owner.configuration_source_matches(token, { path = Fixture.PATH, status = "absent", content = TEXT }), false)
			helpers.assert_eq(owner.configuration_source_matches(token, { path = Fixture.PATH, status = "ok", content = "" }), false)
			state.bytes = TEXT:gsub('"copy"', '"run_program"')
			helpers.assert_eq(owner.configuration_source_matches(token, { path = Fixture.PATH, status = "ok", content = state.bytes }), true,
				"the unpublished settings may differ from the running ones")
			state.status = "error"
			helpers.assert_eq(owner.configuration_source_matches(token, source), false)
			state.bytes, state.status = "stale bytes", "absent"
			helpers.assert_eq(owner.configuration_source_matches(token, { path = Fixture.PATH, status = "absent" }), true)
		end)
	end)
	helpers.it("is refused when a port changes something while it is read", function()
		Fixture.with(nil, function(state)
			local owner, token = nil, {}
			local source = { path = Fixture.PATH, status = "ok", content = TEXT }
			local reads = { source = function() return owner.configuration_source(token) end,
				matches = function() return owner.configuration_source_matches(token, source) or nil end }
			-- The first route question opens the file, the second confirms its path.
			local acts = {
				{ "another route", "read", 1, function() state.route = "/other/config.toml" end },
				{ "a lost route", "route", 2, function() error("route lost", 0) end },
				{ "a new lease", "route", 2, function() owner.release_configuration(token); owner.acquire_configuration({}) end },
				{ "a released lease", "route", 2, function() owner.release_configuration(token) end },
				{ "the same lease taken again", "route", 2, function() owner.acquire_configuration(token) end },
				{ "other settings", "route", 2, function() owner.apply_configuration(token, owner.configuration_snapshot(token)) end },
			}
			for _, case in ipairs(acts) do
				for step, read in pairs(reads) do
					state.route, owner = Fixture.PATH, state.new()
					owner.acquire_configuration(token)
					Fixture.during(state, case[2], case[3], case[4])
					helpers.assert_nil(read(), step .. " during " .. case[1])
				end
			end
		end)
	end)
end)
