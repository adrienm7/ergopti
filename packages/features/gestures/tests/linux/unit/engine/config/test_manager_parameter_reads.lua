--- tests/unit/gestures/engine/config/test_manager_parameter_reads.lua

--- ==============================================================================
--- MODULE: Gesture Parameter Reads And Texts
--- DESCRIPTION:
--- How a binding's parameter is read and asked for when its binding, its owner
--- or a vocabulary is unusual, and which program or chord owner may run it.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local URL = "https://example.org"
local PROGRAM = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
local KEYBOARD = "shortcuts.engine.keyboard_shortcuts"
local COMBINATIONS = "shortcuts.engine.key_combinations"
local PROGRAM_OWNER = "gestures.engine.program_owner"
local I18N = "core.i18n.engine.i18n"

local function program_stub()
	return {
		available = function() return true end,
		new = function(capture) return { run = capture, stop = function() return true end } end,
	}
end

helpers.describe("gestures: reading a parameter for an unusual binding", function()
	helpers.it("reads nothing for no binding", function()
		Fixture.with_manager({}, function(manager)
			helpers.assert_eq(manager.get_action_parameter(nil, "open_url"), "")
		end)
	end)

	helpers.it("returns a value a transaction restored for a slot since retired", function()
		Fixture.with_manager({}, function(manager)
			local owner = {}
			assert(manager.acquire_parameter_configuration(owner))
			assert(manager.apply_parameter_configuration(owner, { swipe_9_left__open_url = URL }))
			helpers.assert_eq(manager.get_action_parameter("swipe_9_left", "open_url"), URL)
		end)
	end)

	helpers.it("builds no row for no binding", function()
		Fixture.with_manager({}, function(manager)
			helpers.assert_nil(manager.action_parameter_update(nil, "open_url", URL))
		end)
	end)

	helpers.it("ignores a document value outside the recognized bindings", function()
		Fixture.with_manager({}, function(manager)
			assert(manager.set_action_parameter("tap_3", "open_url", URL))
			local document = { gesture_parameters = { tap_3__open_url = URL, tap_4__open_url = URL } }
			helpers.assert_eq(manager.parameter_configuration_matches(nil, document,
				function(binding) return binding == "tap_3" end), true)
		end)
	end)
end)

helpers.describe("gestures: a binding whose owner cannot answer runs no program", function()
	for name, provider in pairs({ ["has no reader"] = {}, ["is not a module"] = true }) do
		helpers.it("starts nothing when the owner " .. name, function()
			Fixture.with_config("", function(path)
				Fixture.with_manager({ stubs = { [KEYBOARD] = provider, [PROGRAM_OWNER] = program_stub() },
					init = { persist = true, config_path = path } }, function(manager)
					local ok, scalar = pcall(manager.run_program, "keyboard__ctrl_k")
					helpers.assert_true(ok, tostring(scalar))
					helpers.assert_nil(scalar)
				end)
			end)
		end)
	end

	for _, chorded in ipairs({ true, false }) do
		helpers.it("guards a pair by the owner of its " .. (chorded and "chord" or "tap"), function()
			local asked = {}
			local function guard(kind)
				return function(_, _)
					asked[#asked + 1] = kind
					return function() return true end
				end
			end
			local combinations = {
				get_action = function() return (not chorded) and "run_program" or "none" end,
				get_chord = function() return chorded and "run_program" or nil end,
				capture_action = guard("tap"), capture_chord = guard("chord"),
			}
			local stored = chorded and '[mod_combos.config.pair]\ncombo = "run_program"\n'
				or '[shortcuts.key_combination_taps]\npair = "run_program"\n'
			Fixture.with_config(stored, function(path)
				Fixture.with_manager({ stubs = { [COMBINATIONS] = combinations, [PROGRAM_OWNER] = program_stub() },
					init = { persist = true, config_path = path } }, function(manager)
					assert(manager.set_action_parameter("combination__pair", "run_program", PROGRAM))
					local scalar = manager.run_program("combination__pair")
					helpers.assert_eq(scalar, PROGRAM)
					helpers.assert_eq(asked, { chorded and "chord" or "tap" })
				end)
			end)
		end)
	end
end)

helpers.describe("gestures: parameter texts over unusual vocabularies", function()
	--- A translator answering one text for every key.
	local function says(text)
		return { get = function() return text end }
	end

	helpers.it("keeps a template that opens with its placeholder", function()
		Fixture.with_manager({ stubs = { [I18N] = says("{1} characters"),
			["shortcuts.engine.manager"] = {
				resolve_wrap_pair = function() return nil end,
				send_vocabulary = function() return { text_max_code_points = 42 } end,
				get_wrap_pair_list = function() return {} end,
			},
			["keyboard.engine.wrap_pair"] = { describe = function() return "(a)" end } } }, function(manager)
			helpers.assert_eq(manager.get_action_parameter_prompt("send_text"), "42 characters")
			helpers.assert_eq(manager.get_action_parameter_prompt("wrap_selection"), "(a) characters")
		end)
	end)

	helpers.it("lists the pairs its owner holds", function()
		Fixture.with_manager({ stubs = { [I18N] = says("Pairs: {1}"),
			["shortcuts.engine.manager"] = {
				resolve_wrap_pair = function() return nil end,
				get_wrap_pair_list = function() return { "pair one" } end,
			},
			["keyboard.engine.wrap_pair"] = { describe = function(list) return tostring(list[1]) end } } },
			function(manager)
				helpers.assert_eq(manager.get_action_parameter_prompt("wrap_selection"), "Pairs: pair one")
			end)
	end)

	helpers.it("refuses a pair, without raising, when the shortcuts owner is not a module", function()
		Fixture.with_manager({ stubs = { ["shortcuts.engine.manager"] = true } }, function(manager, logs)
			local ok, valid = pcall(manager.validate_action_parameter, "wrap_selection", "()")
			helpers.assert_true(ok, tostring(valid))
			helpers.assert_eq(valid, false)
			helpers.assert_true(Fixture.logged(logs, "error", "The wrap-pair catalogue is unavailable"))
		end)
	end)

	helpers.it("names a parameter kind it cannot validate", function()
		Fixture.with_manager({}, function(manager)
			manager.ACTION_PARAMETER_SPECS.made_up_action = "made_up_kind"
			local ok, failure = pcall(manager.validate_action_parameter, "made_up_action", URL)
			manager.ACTION_PARAMETER_SPECS.made_up_action = nil
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("no validator for parameter kind 'made_up_kind'", 1, true)
				~= nil, tostring(failure))
		end)
	end)
end)
