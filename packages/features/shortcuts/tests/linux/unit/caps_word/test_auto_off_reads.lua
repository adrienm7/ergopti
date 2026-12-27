--- tests/unit/shortcuts/caps_word/test_auto_off_reads.lua

--- ==============================================================================
--- MODULE: What CapsWord Reads From config.toml
--- DESCRIPTION:
--- Each stored value of [shortcuts.caps_word] is used, or named in the log and
--- read as its default. An unreadable file changes nothing, and the config
--- cleanup is offered exactly the entries nobody reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Config = require("tests.unit.shortcuts.caps_word.auto_off_config")
local Codec = require("core.text.engine.toml_codec")

local DEFAULT_TERMINATORS = { "space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period" }
local DEFAULT_KEY_KINDS = { navigation = true, shortcut = true, tap_action = true, other_key = true, deletion = false }
local DEFAULT_POINTER = { gesture = true, pointer_motion = true, left_click = true, right_click = true,
	middle_click = true, other_buttons = true }

--- The entries the log names as outdated, with the reason given.
local function outdated(case)
	local found = {}
	for _, line in ipairs(case.warn) do
		local path, reason = line[2]:match("^Outdated configuration entry '(.-)' ignored %((.*)%); ")
		if path then found[path] = reason end
	end
	return found
end

helpers.describe("CapsWord settings read from the configuration", function()
	helpers.it("uses every stored value, and the defaults of the others", function()
		Config.with({ source = '[shortcuts.caps_word]\nidle_timeout_seconds = 2.5\nterminators = ["tab", "minus"]\n'
			.. "[shortcuts.caps_word.pointer]\nleft_click = false\n[shortcuts.caps_word.keys]\nshortcut = false\ndeletion = true\n" },
		function(case)
			local settings = case.auto_off.settings()
			helpers.assert_eq(settings.idle_timeout_seconds, 2.5)
			helpers.assert_eq(settings.terminators, { "tab", "minus" })
			helpers.assert_eq(settings.pointer, { gesture = true, pointer_motion = true, left_click = false, right_click = true,
				middle_click = true, other_buttons = true })
			helpers.assert_eq(settings.key_kinds, { navigation = true, shortcut = false, tap_action = true, other_key = true, deletion = true })
			helpers.assert_eq(#case.warn + #case.error, 0)
			local policy = case.auto_off.policy()
			helpers.assert_eq({ policy.idle_ms, policy.keys, policy.pointer.left_click, policy.key_kinds.deletion },
				{ 2500, { tab = true, minus = true }, false, true }, "the running session gets the same values")
		end)
		Config.with(nil, function(case)
			helpers.assert_eq(case.auto_off.settings(), { idle_timeout_seconds = 10, terminators = DEFAULT_TERMINATORS,
				pointer = DEFAULT_POINTER, key_kinds = DEFAULT_KEY_KINDS })
		end)
	end)
	helpers.it("names each value it cannot use and keeps the others", function()
		Config.with({ source = '[shortcuts.caps_word]\nidle_timeout_seconds = -2\nterminators = ["comma", "odd", 4, "comma", "tab"]\n'
			.. "[shortcuts.caps_word.pointer]\nleft_click = 3\nwheel = true\nright_click = false\n"
			.. '[shortcuts.caps_word.keys]\nshortcut = "false"\nletters = false\ndeletion = true\n' }, function(case)
			local settings = case.auto_off.settings()
			helpers.assert_eq(settings.idle_timeout_seconds, 10)
			helpers.assert_eq(settings.terminators, { "comma", "tab" })
			helpers.assert_eq({ settings.pointer.left_click, settings.pointer.right_click, settings.pointer.wheel == nil }, { true, false, true })
			helpers.assert_eq({ settings.key_kinds.shortcut, settings.key_kinds.deletion, settings.key_kinds.letters == nil }, { true, true, true })
			helpers.assert_eq(outdated(case), {
				["shortcuts.caps_word.idle_timeout_seconds"] = "the value is not a number of seconds in the declared range (0 = never)",
				["shortcuts.caps_word.terminators.odd"] = "no hotstring delimiter has this key",
				["shortcuts.caps_word.terminators.4"] = "no hotstring delimiter has this key",
				["shortcuts.caps_word.pointer.left_click"] = "the value is not a boolean",
				["shortcuts.caps_word.pointer.wheel"] = "no CapsWord kind has this name",
				["shortcuts.caps_word.keys.shortcut"] = "the value is not a boolean",
				["shortcuts.caps_word.keys.letters"] = "no CapsWord kind has this name",
			})
		end)
	end)
	helpers.it("reads a value of another shape as its default", function()
		local list = "a list of delimiter keys is expected"
		local settings_table = "a table of settings is expected here"
		for source, expected in pairs({
			['[shortcuts.caps_word]\nterminators = "space"\n'] = { ["shortcuts.caps_word.terminators"] = list },
			['[shortcuts.caps_word.terminators]\nspace = true\n'] = { ["shortcuts.caps_word.terminators"] = list },
			["shortcuts = 1\n"] = { shortcuts = settings_table },
			["[shortcuts]\ncaps_word = 1\n"] = { ["shortcuts.caps_word"] = settings_table },
			["[shortcuts.caps_word]\npointer = 1\nkeys = 2\n"] = { ["shortcuts.caps_word.pointer"] = settings_table,
				["shortcuts.caps_word.keys"] = settings_table },
		}) do
			Config.with({ source = source }, function(case)
				helpers.assert_eq(case.auto_off.settings(), { idle_timeout_seconds = 10, terminators = DEFAULT_TERMINATORS,
					pointer = DEFAULT_POINTER, key_kinds = DEFAULT_KEY_KINDS }, source)
				helpers.assert_eq(outdated(case), expected, source)
			end)
		end
	end)
end)




helpers.describe("CapsWord settings at their limits", function()
	helpers.it("accepts an empty list of delimiters and a delay of zero", function()
		Config.with({ source = "[shortcuts.caps_word]\nidle_timeout_seconds = 0\nterminators = []\n" }, function(case)
			local settings = case.auto_off.settings()
			helpers.assert_eq({ settings.idle_timeout_seconds, settings.terminators }, { 0, {} })
			helpers.assert_eq(case.auto_off.policy().idle_ms, nil, "CapsWord never switches off on its own")
			helpers.assert_eq(#case.warn, 0)
		end)
	end)
	helpers.it("marks for the cleanup exactly the values it reads", function()
		Config.with(nil, function(case)
			local marked = {}
			case.auto_off.mark_config_reads(Codec.decode('[shortcuts.caps_word]\nidle_timeout_seconds = 3\nterminators = ["tab"]\n'
				.. "[shortcuts.caps_word.pointer]\nleft_click = false\nwheel = true\n[shortcuts.caps_word.keys]\nshortcut = true\n"),
				function(...) marked[table.concat({ ... }, ".")] = true end)
			helpers.assert_eq(marked, { ["shortcuts.caps_word.idle_timeout_seconds"] = true, ["shortcuts.caps_word.terminators"] = true,
				["shortcuts.caps_word.pointer.left_click"] = true, ["shortcuts.caps_word.keys.shortcut"] = true })
			marked = {}
			case.auto_off.mark_config_reads(Codec.decode('[shortcuts.caps_word]\nidle_timeout_seconds = -3\nterminators = "tab"\n'),
				function(...) marked[table.concat({ ... }, ".")] = true end)
			helpers.assert_eq(marked, {}, "a value nobody reads is left to the cleanup")
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 10, "marking changes no setting in force")
		end)
	end)
end)




helpers.describe("CapsWord settings kept in memory", function()
	helpers.it("reads the file once, then only when asked", function()
		Config.with({ source = "[shortcuts.caps_word]\nidle_timeout_seconds = 3\n" }, function(case)
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 3)
			case.rewrite("[shortcuts.caps_word]\nidle_timeout_seconds = 4\n")
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 3, "a keystroke never reads the disk")
			helpers.assert_eq(case.auto_off.policy().idle_ms, 3000)
			helpers.assert_eq(case.auto_off.refresh(), true)
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 4)
			helpers.assert_eq(case.auto_off.policy().idle_ms, 4000)
		end)
	end)
	helpers.it("hands out copies a caller can change without effect", function()
		Config.with(nil, function(case)
			local settings = case.auto_off.settings()
			settings.terminators[1], settings.pointer.left_click, settings.key_kinds.shortcut = "odd", false, false
			settings.idle_timeout_seconds = 1
			local kinds = case.auto_off.pointer_kinds()
			kinds[1] = "odd"
			helpers.assert_eq(case.auto_off.settings(), { idle_timeout_seconds = 10, terminators = DEFAULT_TERMINATORS,
				pointer = DEFAULT_POINTER, key_kinds = DEFAULT_KEY_KINDS })
			helpers.assert_eq(case.auto_off.pointer_kinds()[1], "gesture")
		end)
	end)
	helpers.it("compiles the policy at its first use and keeps the same one", function()
		Config.with(nil, function(case)
			local policy = case.auto_off.policy()
			helpers.assert_eq({ policy.idle_ms, policy.keys.space, policy.keys.minus }, { 10000, true, nil })
			helpers.assert_true(case.auto_off.policy() == policy)
			case.auto_off.reset_for_tests()
			helpers.assert_true(case.auto_off.policy() ~= policy, "a new session compiles its own")
		end)
	end)
	helpers.it("keeps the values in force when the file becomes unreadable", function()
		Config.with({ source = "[shortcuts.caps_word]\nidle_timeout_seconds = 3\n" }, function(case)
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 3)
			case.rewrite("[broken")
			helpers.assert_eq(case.auto_off.refresh(), false)
			helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 3)
			helpers.assert_eq(#case.error, 1)
			helpers.assert_eq(case.error[1][1], Config.LOG)
			helpers.assert_true(case.error[1][2]:find("^CapsWord auto%-off configuration refresh refused: .*CapsWord configuration is malformed%.$") ~= nil,
				case.error[1][2])
		end)
	end)
	helpers.it("falls back to the defaults, once and with a reason, when it starts on an unreadable file", function()
		Config.with(nil, function(case)
			assert(os.execute("mkdir '" .. case.path .. "'"))
			helpers.assert_eq(case.auto_off.settings().terminators, DEFAULT_TERMINATORS)
			helpers.assert_eq(case.auto_off.policy().idle_ms, 10000)
			helpers.assert_eq(#case.error, 2, "asked once, the unreadable file is not read again")
			helpers.assert_true(case.error[1][2]:find("CapsWord configuration is unreadable: ", 1, true) ~= nil, case.error[1][2])
			helpers.assert_eq(case.error[2], { Config.LOG,
				"CapsWord auto-off configuration is unreadable; the defaults apply until a refresh succeeds." })
			assert(os.execute("rmdir '" .. case.path .. "'"))
			helpers.assert_eq(case.auto_off.refresh(), true, "an absent file is read as the defaults")
			helpers.assert_eq(#case.error, 2)
		end)
	end)
	helpers.it("counts the ticked rows of its submenu", function()
		Config.with({ source = '[shortcuts.caps_word]\nterminators = ["tab", "comma", "minus"]\n[shortcuts.caps_word.pointer]\n'
			.. "left_click = false\nright_click = false\n[shortcuts.caps_word.keys]\nnavigation = false\nshortcut = false\ntap_action = false\n" },
		function(case)
			helpers.assert_eq(case.auto_off.enabled_count(), 3 + 1 + 4, "three delimiters, one key kind, four pointer kinds")
		end)
	end)
end)
