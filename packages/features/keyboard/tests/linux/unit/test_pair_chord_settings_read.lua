--- tests/unit/keyboard/test_pair_chord_settings_read.lua

--- ==============================================================================
--- MODULE: Reading the Chords of the Pairs (Linux)
--- DESCRIPTION:
--- The chord slot of each pair, its switch, its delay and its symmetry: what a
--- load repairs and says, what a checked write refuses, and what a build
--- without the declared chord settings reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, REVERSE, SCOPE = Fixture.PAIR, Fixture.REVERSE, Fixture.OWNER
local REFUSED = "invalid known chord source"
local DECLARED = { simultaneous_threshold_ms = 100, combo_symmetric = false }

--- A document whose first pair has a chord, with other chord settings.
local function chords(action, settings)
	local combos = { config = { [PAIR] = { combo = action } } }
	for name, value in pairs(settings or {}) do combos[name] = value end
	return { mod_combos = combos }
end

helpers.describe("the chords of a build that declares their settings", function()
	helpers.it("reads each pair's chord with the declared delay and symmetry", function()
		Fixture.with(nil, function(state)
			local read = state.owner.configuration_candidate(chords("copy"), true)
			helpers.assert_eq(read.chords, { [PAIR] = "copy", [REVERSE] = "none", caps_lock_then_space = "none",
				space_then_caps_lock = "none", tab_then_space = "none", space_then_tab = "none" })
			helpers.assert_eq(read.chord_settings, DECLARED)
			helpers.assert_eq(read.chord_defaults, DECLARED)
			helpers.assert_eq(read.chord_enabled, true)
			local empty = state.owner.configuration_candidate({}, true)
			helpers.assert_eq(empty.chords[PAIR], "none", "no chord section is no chord, not an unknown state")
			helpers.assert_eq(empty.chord_settings, DECLARED)
		end)
	end)
	helpers.it("keeps the stored delay, symmetry and switch over the declared ones", function()
		Fixture.with(nil, function(state)
			for _, strict in ipairs({ true, false }) do
				local read = state.owner.configuration_candidate(chords("copy",
					{ simultaneous_threshold_ms = 250, symmetric = true, enabled = false }), strict)
				helpers.assert_eq(read.chord_settings, { simultaneous_threshold_ms = 250, combo_symmetric = true })
				helpers.assert_eq(read.chord_defaults, DECLARED)
				helpers.assert_eq(read.chord_enabled, false)
			end
			helpers.assert_eq(state.warnings, {}, "a valid setting is not reported")
			helpers.assert_eq(state.owner.configuration_candidate(chords("copy", { enabled = true }), true).chord_enabled, true)
		end)
	end)
	helpers.it("(kcd-3) says a stored delay out of range and applies the declared one", function()
		Fixture.with(nil, function(state)
			local reports = {}
			package.loaded["settings.engine.migration.outdated"] = { report = function(key, detail) reports[#reports + 1] = { key, detail } end }
			local read = state.owner.configuration_candidate(chords("copy", { simultaneous_threshold_ms = 0 }), false)
			helpers.assert_eq(read.chord_settings, DECLARED)
			helpers.assert_eq(read.chords[PAIR], "copy", "the chord itself stays")
			local ValueCheck = require("settings.engine.value_check")
			local entry = ValueCheck.declaration("mod_combos.simultaneous_threshold_ms")
			helpers.assert_eq(reports, { { "mod_combos.simultaneous_threshold_ms",
				"0 is refused (below_minimum, " .. entry.min .. ".." .. entry.max .. " ms); the declared 100 ms applies until it is fixed" } })
		end)
	end)
	helpers.it("refuses a wrong chord setting when a write is checked", function()
		Fixture.with(nil, function(state)
			for _, settings in ipairs({ { simultaneous_threshold_ms = 0 }, { symmetric = "yes" }, { enabled = "yes" }, { config = "x" },
				{ config = { [PAIR] = "copy" } } }) do
				Fixture.assert_raises(function() state.owner.configuration_candidate(chords("copy", settings), true) end, REFUSED)
			end
			for _, action in ipairs({ "mission_control", "one_shot_shift", 5, "vague" }) do
				Fixture.assert_raises(function() state.owner.configuration_candidate(chords(action), true) end, REFUSED, tostring(action))
			end
			Fixture.assert_raises(function() state.owner.configuration_candidate({ mod_combos = "x" }, true) end, REFUSED)
			helpers.assert_eq(state.warnings, {}, "a refused write is not also reported as a load")
		end)
	end)
end)

helpers.describe("a chord setting this build cannot use", function()
	helpers.it("(tcl-003-foreign-chord-action) drops one chord it cannot run, and says so", function()
		Fixture.with(nil, function(state)
			for _, action in ipairs({ "mission_control", "one_shot_shift", 5, "vague" }) do
				state.warnings = {}
				local document = chords(action)
				document.mod_combos.config[REVERSE] = { combo = "copy" }
				local read = state.owner.configuration_candidate(document, false)
				helpers.assert_eq(read.chords[PAIR], "none", tostring(action))
				helpers.assert_eq(read.chords[REVERSE], "copy", "the other chord stays")
				helpers.assert_eq(#state.warnings, 1)
				helpers.assert_true(Fixture.said(state.warnings, SCOPE, PAIR, "'" .. tostring(action) .. "'"))
			end
		end)
	end)
	helpers.it("(kcd-3) says a chord switch that is not a boolean and keeps the chords on", function()
		Fixture.with(nil, function(state)
			local read = state.owner.configuration_candidate(chords("copy", { enabled = "off" }), false)
			helpers.assert_eq(read.chord_enabled, true)
			helpers.assert_eq(read.chords[PAIR], "copy")
			helpers.assert_eq(#state.warnings, 1)
			helpers.assert_true(Fixture.said(state.warnings, SCOPE, "enabled = off is not a boolean"))
		end)
	end)
	helpers.it("reads no chord at all from a section of the wrong shape", function()
		for _, text in ipairs({ 'mod_combos = "x"\n', "mod_combos = []\n", "[mod_combos]\nconfig = []\n",
			'[mod_combos]\nsymmetric = "yes"\n', "[mod_combos.config]\ncaps_lock_then_tab = []\n" }) do
			Fixture.with({ text = text }, function(state)
				helpers.assert_nil(state.owner.chord_settings(), text)
				helpers.assert_eq(state.owner.get_chord(PAIR), "none")
				helpers.assert_true(state.owner.capture_edit_source() ~= nil, "the taps and holds stay editable: " .. text)
			end)
		end
	end)
end)

helpers.describe("the chords of a build without the declared settings", function()
	local EXPLICIT = { simultaneous_threshold_ms = 200, symmetric = true }
	helpers.it("reads them only from a complete explicit section", function()
		Fixture.with({ undeclared = true }, function(state)
			local read = state.owner.configuration_candidate(chords("copy", EXPLICIT), false)
			helpers.assert_eq(read.chords[PAIR], "copy")
			helpers.assert_eq(read.chord_settings, { simultaneous_threshold_ms = 200, combo_symmetric = true })
			helpers.assert_nil(read.chord_defaults)
			for _, document in ipairs({ {}, { mod_combos = "x" }, { mod_combos = {} }, chords("copy", { symmetric = true }),
				chords("copy", { simultaneous_threshold_ms = 200 }), chords("copy", { simultaneous_threshold_ms = 0, symmetric = true }),
				chords(nil, EXPLICIT), { mod_combos = EXPLICIT } }) do
				helpers.assert_nil(state.owner.configuration_candidate(document, false).chords)
			end
		end)
	end)
	helpers.it("refuses an incomplete chord table when a write is checked, not another chord setting", function()
		Fixture.with({ undeclared = true }, function(state)
			for _, document in ipairs({ {}, { mod_combos = "x" }, { mod_combos = { enabled = true } } }) do
				helpers.assert_nil(state.owner.configuration_candidate(document, true).chords)
			end
			Fixture.assert_raises(function() state.owner.configuration_candidate(chords("copy"), true) end, REFUSED)
			helpers.assert_eq(state.owner.configuration_candidate(chords("copy", EXPLICIT), true).chords[PAIR], "copy")
		end)
	end)
	helpers.it("admits no chord to a pair", function()
		Fixture.with({ undeclared = true }, function(state)
			helpers.assert_eq(state.owner.validate_slot("combo", PAIR, "copy"), false)
			helpers.assert_eq(state.owner.validate_slot("combo", PAIR, "none"), false)
			helpers.assert_eq(state.owner.validate_slot("tap", PAIR, "copy"), true)
		end)
	end)
end)

local DELAY, SYMMETRIC = "mod_combos.simultaneous_threshold_ms", "mod_combos.symmetric"

--- A declaration reader whose entries and defaults the test may change.
--- @return table features, table entries, table defaults
local function declarations()
	local entries = { [DELAY] = { type = "number", default = 120 }, [SYMMETRIC] = { type = "boolean", default = true } }
	local defaults = { [DELAY] = 120, [SYMMETRIC] = true }
	return {
		find_entry_by_path = function(path) return entries[path] end,
		default_for = function(path) return defaults[path] end,
	}, entries, defaults
end

--- Whether the owner still takes a chord and still reads the declared settings.
local function takes_chords(state)
	local slot = state.owner.validate_slot("combo", PAIR, "copy")
	local read = state.owner.configuration_candidate(chords("copy"), false).chords ~= nil
	helpers.assert_eq(slot, read, "the picker and the read agree")
	return slot
end

helpers.describe("the declared chord settings captured at load are the only ones trusted", function()
	helpers.it("takes the declared delay and symmetry", function()
		local features = declarations()
		Fixture.with({ features = features }, function(state)
			helpers.assert_eq(takes_chords(state), true)
			helpers.assert_eq(state.owner.chord_settings(), { simultaneous_threshold_ms = 120, combo_symmetric = true })
		end)
	end)
	local changes = {
		["another default getter"] = function(features) local original = features.default_for; features.default_for = function(path) return original(path) end end,
		["another entry getter"] = function(features) local original = features.find_entry_by_path; features.find_entry_by_path = function(path) return original(path) end end,
		["another entry of the same value"] = function(_, entries) entries[DELAY] = { type = "number", default = 120 } end,
		["another type"] = function(_, entries) entries[DELAY].type = "text" end,
		["another default"] = function(_, entries) entries[SYMMETRIC].default = false end,
		["a getter that disagrees with the declaration"] = function(_, _, defaults) defaults[DELAY] = 130 end,
		["a default getter replaced during the read"] = function(features, _, defaults)
			setmetatable(defaults, { __index = function(_, path)
				features.default_for = function() return nil end
				return path == DELAY and 120 or nil
			end })
			defaults[DELAY] = nil
		end,
		["an entry getter replaced during the read"] = function(features, _, defaults)
			setmetatable(defaults, { __index = function(_, path)
				features.find_entry_by_path = function() return nil end
				return path == DELAY and 120 or nil
			end })
			defaults[DELAY] = nil
		end,
	}
	for name, change in pairs(changes) do
		helpers.it("takes no chord after " .. name, function()
			local features, entries, defaults = declarations()
			Fixture.with({ features = features }, function(state)
				change(features, entries, defaults)
				helpers.assert_eq(takes_chords(state), false)
				-- A write without a chord section stays possible.
				helpers.assert_nil(state.owner.configuration_candidate({}, true).chords)
				Fixture.assert_raises(function() state.owner.configuration_candidate({ mod_combos = {} }, true) end, REFUSED)
			end)
		end)
	end
	helpers.it("takes no chord from a getter replaced, then put back during the read", function()
		for _, name in ipairs({ "default_for", "find_entry_by_path" }) do
			local features, _, defaults = declarations()
			Fixture.with({ features = features }, function(state)
				local original = features[name]
				features[name] = function() return nil end
				setmetatable(defaults, { __index = function() features[name] = original; return 120 end })
				defaults[DELAY] = nil
				helpers.assert_eq(state.owner.validate_slot("combo", PAIR, "copy"), false, name)
			end)
		end
	end)
	helpers.it("takes no chord from a declaration of another type or with one setting missing", function()
		for _, case in ipairs({ { DELAY, { type = "integer", default = 120 } }, { SYMMETRIC, { type = "text", default = true } },
			{ DELAY, nil }, { SYMMETRIC, nil }, { SYMMETRIC, "boolean" } }) do
			local features, entries = declarations()
			entries[case[1]] = case[2]
			Fixture.with({ features = features }, function(state) helpers.assert_eq(takes_chords(state), false) end)
		end
	end)
	helpers.it("loads without a chord when the declarations cannot be read", function()
		local features = declarations()
		features.find_entry_by_path = function() error("unreadable manifest", 0) end
		Fixture.with({ features = features }, function(state)
			helpers.assert_eq(takes_chords(state), false)
			helpers.assert_eq(state.owner.get_action(PAIR), "copy", "the taps still work")
		end)
	end)
end)
