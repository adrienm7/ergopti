--- tests/unit/keyboard/test_pair_settings_receipts.lua

--- ==============================================================================
--- MODULE: Receipts of the Pair Settings (Linux)
--- DESCRIPTION:
--- The edit, run and collision receipts stay true only while the file, its
--- route, the pause and the configuration are the ones they were taken from,
--- whichever callback changes them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, BINDING, TEXT = Fixture.PAIR, Fixture.BINDING, Fixture.TEXT
local EXPLICIT = "[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = false\n"

--- Every way to take a receipt; `runs` says the receipt lets something run.
--- The chord receipt is the run receipt with the pair's chord checked besides.
local RECEIPTS = {
	{ name = "edit", take = function(owner) local frame = owner.capture_edit_source(); return frame and frame.guard end },
	{ name = "runtime", runs = true, take = function(owner) return owner.capture_runtime() end },
	{ name = "tap action", runs = true, take = function(owner) return owner.capture_action(BINDING, "copy") end },
	{ name = "chord action", runs = true, take = function(owner) return owner.capture_chord(BINDING, "paste") end },
	{ name = "collision", take = function(owner) local frame = owner.capture_collision_inventory(); return frame and frame.current end },
}

--- Runs one case for every receipt, over an installed owner.
local function each_receipt(options, body)
	for _, receipt in ipairs(RECEIPTS) do
		Fixture.with(options, function(state)
			helpers.assert_eq(state.module.set_instance(state.owner), true)
			body(state, receipt, function() return receipt.take(state.owner) end)
		end)
	end
end

--- A complete configuration change and its end: no lease stays, one happened.
local function reconfigure(state)
	local token = {}
	helpers.assert_eq(state.owner.acquire_configuration(token), true)
	helpers.assert_eq(state.owner.release_configuration(token), true)
end

helpers.describe("a receipt of the pair settings", function()
	helpers.it("is taken and stays true while nothing changes", function()
		each_receipt(nil, function(_, receipt, take)
			local guard = take()
			helpers.assert_eq(type(guard), "function", receipt.name)
			helpers.assert_eq(guard(), true, receipt.name)
			helpers.assert_eq(guard(), true, receipt.name .. " asked twice")
		end)
	end)
	helpers.it("ends with any change of the file, even one that sets no pair", function()
		each_receipt(nil, function(state, receipt, take)
			local guard = take()
			state.bytes = TEXT .. "# note\n"
			helpers.assert_eq(guard(), false, receipt.name)
			state.bytes = TEXT
			helpers.assert_eq(guard(), true, receipt.name .. " with the same bytes back")
			for _, status in ipairs({ "error", "absent" }) do
				state.status = status
				helpers.assert_eq(guard(), false, receipt.name .. " " .. status)
			end
		end)
	end)
	helpers.it("ends with another route or a configuration change", function()
		each_receipt(nil, function(state, receipt, take)
			local guard = take()
			state.route = "/other/config.toml"
			Fixture.assert_unread(state, guard, receipt.name .. " rerouted")
			state.route = Fixture.PATH
			helpers.assert_eq(guard(), true, receipt.name)
			reconfigure(state)
			Fixture.assert_unread(state, guard, receipt.name .. " after a configuration change")
			helpers.assert_eq(take()(), true, receipt.name .. " taken again")
		end)
	end)
	helpers.it("lets nothing run while paused, and still lets the settings be edited", function()
		each_receipt(nil, function(state, receipt, take)
			local guard = take()
			for _, paused in ipairs({ true, "unknown" }) do
				state.paused = paused
				helpers.assert_eq(guard(), not receipt.runs, receipt.name)
				if receipt.runs then Fixture.assert_unread(state, guard, receipt.name .. " paused") end
				helpers.assert_eq(take() ~= nil, not receipt.runs, receipt.name .. " taken while paused")
			end
		end)
	end)
end)

helpers.describe("a receipt checked while a port acts", function()
	helpers.it("is false when a port fails while it is checked", function()
		each_receipt(nil, function(state, receipt, take)
			local guard = take()
			for port, count in pairs(Fixture.questions(state, guard)) do
				for nth = 1, count do
					-- The first pause question of a run receipt is not protected: an
					-- error there reaches the engine, which refuses the pair itself.
					if port ~= "pause" or nth > 1 then
						Fixture.during(state, port, nth, function() error("port lost", 0) end)
						helpers.assert_eq(guard(), false, receipt.name .. " " .. port .. " " .. nth)
					end
				end
			end
		end)
	end)
	helpers.it("is false when a port changes the configuration while it is checked", function()
		each_receipt(nil, function(state, receipt, take)
			local counts = Fixture.questions(state, take())
			for port, count in pairs(counts) do
				for nth = 1, count do
					local guard = take()
					Fixture.during(state, port, nth, function() reconfigure(state) end)
					helpers.assert_eq(guard(), false, receipt.name .. " " .. port .. " " .. nth)
				end
			end
		end)
	end)
	helpers.it("sees a change made between its first and its last question", function()
		each_receipt(nil, function(state, receipt, take)
			local guard = take()
			local label = receipt.name .. ": "
			Fixture.during(state, "read", 1, function() state.route = "/other/config.toml" end)
			helpers.assert_eq(guard(), false, label .. "rerouted during the read")
			state.route = Fixture.PATH
			Fixture.during(state, "read", 1, function() state.bytes = "" end)
			helpers.assert_eq(guard(), false, label .. "rewritten during the read")
			state.bytes = TEXT
			Fixture.during(state, "read", 1, function() state.paused = true end)
			helpers.assert_eq(guard(), not receipt.runs, label .. "paused during the read")
		end)
	end)
end)

helpers.describe("a receipt is not taken from another configuration than the loaded one", function()
	local TAPS = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
	local changes = {
		{ "a tap", TEXT:gsub('"copy"', '"run_program"') },
		{ "a hold", TEXT:gsub('"shift"', '"ctrl"') },
		{ "a chord", TEXT:gsub('"paste"', '"run_program"') },
		{ "the pairs' switch", "[category_enabled]\nkey_combinations = false\n" .. TEXT },
		{ "the chords' switch", "[mod_combos]\nenabled = false\n" .. TEXT },
		{ "the chord delay", "[mod_combos]\nsimultaneous_threshold_ms = 150\n" .. TEXT },
		{ "the chord symmetry", "[mod_combos]\nsymmetric = true\n" .. TEXT },
		{ "chords that became unreadable", TAPS .. '[shortcuts.key_combination_holds]\ncaps_lock_then_tab = "shift"\n[mod_combos]\nconfig = []\n' },
		{ "an unreadable file", "[[[" },
	}
	for _, change in ipairs(changes) do
		helpers.it("refuses after a change of " .. change[1], function()
			each_receipt(nil, function(state, receipt, take)
				state.bytes = change[2]
				helpers.assert_nil(take(), receipt.name)
				state.bytes = "# note\n" .. TEXT
				helpers.assert_true(take() ~= nil, receipt.name .. ": a comment changes no pair")
			end)
		end)
	end
	helpers.it("refuses chords that appeared on a build that had read none", function()
		Fixture.with({ undeclared = true, text = TAPS }, function(state)
			helpers.assert_true(state.owner.capture_runtime() ~= nil)
			state.bytes = TAPS .. EXPLICIT .. '[mod_combos.config.caps_lock_then_tab]\ncombo = "paste"\n'
			helpers.assert_nil(state.owner.capture_runtime())
			helpers.assert_nil(state.owner.capture_edit_source())
			helpers.assert_true(state.new().capture_runtime() ~= nil, "explicit chords equal themselves")
		end)
	end)
	helpers.it("lets nothing run from an absent file, which can still be edited", function()
		Fixture.with({ status = "absent", text = "stale bytes" }, function(state)
			local frame = state.owner.capture_edit_source()
			helpers.assert_eq({ frame.path, frame.status, frame.content }, { Fixture.PATH, "absent", nil })
			state.bytes = nil
			helpers.assert_eq(frame.guard(), true, "an absent file has no bytes to compare")
			helpers.assert_nil(state.owner.capture_runtime())
			helpers.assert_nil(state.owner.capture_action(BINDING, "none"), "not even an unset tap")
		end)
		Fixture.with(nil, function(state)
			state.status = "absent"
			state.bytes = nil
			helpers.assert_nil(state.owner.capture_action(BINDING, "copy"))
		end)
	end)
	helpers.it("carries the exact bytes to edit", function()
		Fixture.with(nil, function(state)
			local frame = state.owner.capture_edit_source()
			helpers.assert_eq({ frame.path, frame.status, frame.content }, { Fixture.PATH, "ok", TEXT })
		end)
	end)
	helpers.it("is refused when its own proof fails while it is taken", function()
		Fixture.with(nil, function(state)
			helpers.assert_eq(state.module.set_instance(state.owner), true)
			Fixture.during(state, "read", 2, function() state.bytes = "" end)
			helpers.assert_nil(state.owner.capture_edit_source())
			state.bytes = TEXT
			-- The third read is the inventory's own proof of its claims.
			Fixture.during(state, "read", 3, function() state.bytes = "" end)
			helpers.assert_nil(state.owner.capture_collision_inventory())
		end)
	end)
end)

helpers.describe("a receipt for one action", function()
	helpers.it("needs the pair's own action", function()
		Fixture.with(nil, function(state)
			local owner = state.owner
			helpers.assert_nil(owner.capture_action(BINDING, "paste"), "the chord's action is not the tap's")
			helpers.assert_nil(owner.capture_chord(BINDING, "copy"), "nor the tap's the chord's")
			for _, binding in ipairs({ PAIR, "combination__tab_then_f13", 5 }) do
				helpers.assert_nil(owner.capture_action(binding, "copy"), tostring(binding))
				helpers.assert_nil(owner.capture_action(binding, nil), tostring(binding))
				helpers.assert_nil(owner.capture_chord(binding, "paste"), tostring(binding))
				helpers.assert_nil(owner.capture_chord(binding, nil), tostring(binding))
			end
		end)
	end)
	helpers.it("runs nothing with the pairs switched off, and no chord with the chords off", function()
		Fixture.with({ text = "[category_enabled]\nkey_combinations = false\n" .. TEXT }, function(state)
			helpers.assert_nil(state.owner.capture_runtime())
			helpers.assert_nil(state.owner.capture_action(BINDING, "copy"))
			helpers.assert_nil(state.owner.capture_chord(BINDING, "paste"))
		end)
		Fixture.with({ text = "[mod_combos]\nenabled = false\n" .. TEXT }, function(state)
			helpers.assert_nil(state.owner.capture_chord(BINDING, "paste"))
			helpers.assert_eq(state.owner.capture_action(BINDING, "copy")(), true)
		end)
	end)
end)
