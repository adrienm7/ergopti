--- tests/unit/keyboard/test_pair_settings_read.lua

--- ==============================================================================
--- MODULE: Reading the Pair Settings of config.toml (Linux)
--- DESCRIPTION:
--- What the pair settings owner makes of a document: a value it cannot run is
--- said and read as « none » on a load, and refused when a write is checked.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, REVERSE = Fixture.PAIR, Fixture.REVERSE
local SCOPE = Fixture.OWNER

--- A document with the two ordered slots of the pairs.
local function slots(taps, holds)
	return { shortcuts = { key_combination_taps = taps, key_combination_holds = holds } }
end

helpers.describe("the pair settings owner refuses to start without its ports", function()
	helpers.it("needs the keys, the pause question and the change callback", function()
		Fixture.with({ build = false }, function(state)
			Fixture.assert_raises(function() state.module.new(nil) end, "assertion failed", "no options")
			for _, case in ipairs({ { "keys", "none" }, { "is_paused", true }, { "changed", true } }) do
				Fixture.assert_raises(function() state.new({ [case[1]] = case[2] }) end, "assertion failed", case[1])
			end
		end)
	end)
	helpers.it("needs a named key with its physical code and a boolean pair membership", function()
		Fixture.with({ build = false }, function(state)
			local cases = {
				{ { { id = 5, key = "tab" } }, "Linux physical catalogue required" },
				{ { { id = "tab" } }, "Linux physical catalogue required" },
				{ { { id = "tab", key = "tab", combinations = "no" } }, "pair membership must be a boolean" },
			}
			for _, case in ipairs(cases) do
				Fixture.assert_raises(function() state.new({ keys = case[1] }) end, case[2])
			end
		end)
	end)
	helpers.it("keeps a key the catalogue leaves out of the pairs out of every pair", function()
		Fixture.with({ build = false }, function(state)
			local owner = state.new({ keys = { { id = "caps_lock", key = "caps_lock", combinations = true },
				{ id = "menu", key = "menu", combinations = false }, { id = "tab", key = "tab" } } })
			helpers.assert_eq(owner.configuration_entries(), {
				{ id = PAIR, first = "caps_lock", second = "tab" }, { id = REVERSE, first = "tab", second = "caps_lock" },
			})
			helpers.assert_eq(owner.validate_slot("tap", "caps_lock_then_menu", "copy"), false)
		end)
	end)
	helpers.it("asks the gesture catalogue which actions exist when none is given", function()
		Fixture.with({ build = false, prepare = function()
			package.loaded["gestures.engine.manager"] = { is_assignable = function(action) return action == "from_gestures" end }
		end }, function(state)
			local options = state.options()
			options.actions = nil
			local owner = state.module.new(options)
			helpers.assert_eq(owner.validate_slot("tap", PAIR, "from_gestures"), true)
			helpers.assert_eq(owner.validate_slot("tap", PAIR, "copy"), false)
		end)
	end)
end)

helpers.describe("a pair document is read slot by slot", function()
	helpers.it("reads what is stored, and nothing where nothing is stored, without a word", function()
		Fixture.with(nil, function(state)
			local read = state.owner.configuration_candidate(slots({ [PAIR] = "copy" }, { [PAIR] = "ctrl+shift", [REVERSE] = "nav" }), false)
			helpers.assert_eq(read.taps, { [PAIR] = "copy", [REVERSE] = "none", caps_lock_then_space = "none",
				space_then_caps_lock = "none", tab_then_space = "none", space_then_tab = "none" })
			helpers.assert_eq(read.holds, { [PAIR] = "ctrl+shift", [REVERSE] = "nav", caps_lock_then_space = "none",
				space_then_caps_lock = "none", tab_then_space = "none", space_then_tab = "none" })
			helpers.assert_eq(read.enabled, true, "the pairs are on unless the file says otherwise")
			helpers.assert_eq(state.warnings, {})
			helpers.assert_eq(state.errors, {})
		end)
	end)
	helpers.it("reads the feature switch, and only a boolean one", function()
		Fixture.with(nil, function(state)
			local read = state.owner.configuration_candidate
			helpers.assert_eq(read({ category_enabled = { key_combinations = false } }, true).enabled, false)
			helpers.assert_eq(read({ category_enabled = { key_combinations = true } }, true).enabled, true)
			helpers.assert_eq(read({ category_enabled = {} }, true).enabled, true)
			Fixture.assert_raises(function() read({ category_enabled = "off" }, false) end, "category config shape refused")
			Fixture.assert_raises(function() read({ category_enabled = { key_combinations = "off" } }, false) end,
				"pair feature state must be boolean")
			Fixture.assert_raises(function() read("text", false) end, "decoded canonical config required")
		end)
	end)
	helpers.it("refuses a section that is not a table", function()
		Fixture.with(nil, function(state)
			for _, document in ipairs({ { shortcuts = "x" }, slots("x", nil), slots(nil, "x") }) do
				Fixture.assert_raises(function() state.owner.configuration_candidate(document, true) end, "pair namespace shape refused")
			end
		end)
	end)
	helpers.it("refuses a list where the file must hold a table", function()
		for _, text in ipairs({ "shortcuts = []\n", '[shortcuts]\nkey_combination_taps = ["copy"]\n',
			'[shortcuts]\nkey_combination_holds = ["shift"]\n' }) do
			Fixture.with({ text = text }, function(state)
				helpers.assert_eq(#state.errors, 1, text)
				helpers.assert_true(Fixture.said(state.errors, SCOPE, "source refused"), text)
				helpers.assert_nil(state.owner.capture_edit_source(), "a refused file is never edited: " .. text)
			end)
		end
	end)
	helpers.it("(kcl-invalid-pair-slot-logged) names each slot it cannot run on a load", function()
		Fixture.with(nil, function(state)
			for _, case in ipairs({ { "mission_control", "hyper" }, { 5, 5 }, { 7, true } }) do
				state.warnings = {}
				local read = state.owner.configuration_candidate(slots({ [PAIR] = case[1] }, { [REVERSE] = case[2] }), false)
				helpers.assert_eq(read.taps[PAIR], "none")
				helpers.assert_eq(read.holds[REVERSE], "none")
				helpers.assert_eq(#state.warnings, 2, "one line a slot")
				helpers.assert_true(Fixture.said(state.warnings, SCOPE, PAIR, "tap action '" .. tostring(case[1]) .. "'"))
				helpers.assert_true(Fixture.said(state.warnings, SCOPE, REVERSE, "hold '" .. tostring(case[2]) .. "'"))
			end
		end)
	end)
	helpers.it("refuses the same slots when a write is checked", function()
		Fixture.with(nil, function(state)
			for _, document in ipairs({ slots({ [PAIR] = "mission_control" }), slots(nil, { [PAIR] = "hyper" }), slots({ [PAIR] = 5 }) }) do
				Fixture.assert_raises(function() state.owner.configuration_candidate(document, true) end, "invalid known pair slot")
			end
			helpers.assert_eq(state.warnings, {})
		end)
	end)
	helpers.it("says a pair on a key this keyboard lacks on a load only", function()
		Fixture.with(nil, function(state)
			local document = slots({ [PAIR] = "copy", f13_then_tab = "copy" }, { tab_then_f14 = "shift" })
			state.owner.configuration_candidate(document, true)
			helpers.assert_eq(state.warnings, {}, "a checked write says nothing")
			state.owner.configuration_candidate(document, false)
			helpers.assert_eq(#state.warnings, 2)
			helpers.assert_true(Fixture.said(state.warnings, SCOPE, "'f13_then_tab'"))
			helpers.assert_true(Fixture.said(state.warnings, SCOPE, "'tab_then_f14'"))
		end)
	end)
end)

helpers.describe("the canonical file is read from one absolute path", function()
	for _, case in ipairs({ { "a relative path", "config.toml" }, { "a path with a NUL", "/controlled/\0config.toml" }, { "no path", false } }) do
		helpers.it("reads nothing from " .. case[1], function()
			Fixture.with(nil, function(state)
				state.route, state.calls.read = case[2], 0
				helpers.assert_nil(state.owner.capture_edit_source())
				helpers.assert_eq(state.calls.read, 0, "the file is not opened")
			end)
		end)
	end
	helpers.it("starts empty on an unreadable file, says it once, and says it again after a recovery", function()
		Fixture.with({ status = "error" }, function(state)
			helpers.assert_eq(state.owner.get_action(PAIR), "none")
			helpers.assert_eq(state.owner.is_enabled(), true)
			helpers.assert_eq(#state.errors, 1)
			helpers.assert_nil(state.owner.capture_edit_source())
			helpers.assert_eq(#state.errors, 1, "the same failure is not repeated")
			state.bytes, state.status = nil, "absent"
			helpers.assert_true(state.owner.capture_edit_source() ~= nil, "no file at all is an empty configuration")
			state.status = "error"
			helpers.assert_nil(state.owner.capture_edit_source())
			helpers.assert_eq(#state.errors, 2)
			helpers.assert_true(Fixture.said(state.errors, SCOPE, "native admission is disabled"))
		end)
	end)
	helpers.it("ignores what a reader returns beside an absent file", function()
		Fixture.with({ status = "absent" }, function(state)
			helpers.assert_eq(state.owner.get_action(PAIR), "none")
			helpers.assert_eq(state.errors, {})
		end)
	end)
	helpers.it("uses the real config.toml of the user when no route is given", function()
		local asked
		Fixture.with({ build = false, prepare = function()
			package.loaded["settings.engine.paths"] = { config = function(name) asked = name; return "/home/controlled/" .. name end }
			package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path) return Fixture.TEXT, path == "/home/controlled/config.toml" and "ok" or "error" end }
		end }, function(state)
			local options = state.options()
			options.files, options.route = nil, nil
			helpers.assert_eq(state.module.new(options).get_action(PAIR), "copy")
			helpers.assert_eq(asked, "config.toml")
		end)
	end)
end)
