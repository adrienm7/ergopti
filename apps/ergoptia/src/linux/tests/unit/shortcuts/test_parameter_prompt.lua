--- tests/unit/shortcuts/test_parameter_prompt.lua

--- ==============================================================================
--- MODULE: Action Parameter Prompt (Linux)
--- DESCRIPTION:
--- Asks for the value of a workflow step: a typed line starts from the step's
--- own value, a refused one is shown and gives nothing, and a kind with its own
--- picker never falls back to a typed line.
---
--- ROOT CAUSE ENCODED:
--- The two binding menus each held their own copy of the choice between the
--- pickers and the typed line, and a workflow step had none.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs a body over a recording typed line.
--- @param body function fn(Prompt, world, gestures)
local function with_prompt(body)
	local names = { "shortcuts.ui.user_action_editor", "core.ui.ui.text_prompt", "apps.ui.chooser" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local world = { typed = {}, answer = nil }
	package.loaded["core.ui.ui.text_prompt"] = {
		run = function(fn) return true, fn() end,
		await = function(title, prompt, prior)
			world.typed[#world.typed + 1] = { title = title, prompt = prompt, prior = prior }
			return world.answer
		end,
	}
	package.loaded["apps.ui.chooser"] = { pick = function() return "org.gnome.Nautilus" end }
	local gestures = {
		get_action_label = function(action) return "100% " .. action end,
		get_action_parameter_spec = function(action) return action == "open_app" and "app" or "url" end,
		get_action_parameter_prompt = function() return "A <page>" end,
		get_action_parameter_error = function() return "refused <value>" end,
		validate_action_parameter = function(_, value) return value ~= "bad" end,
	}
	local ok, err = pcall(function() body(require("shortcuts.ui.user_action_editor"), world, gestures) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("action parameter prompt (workflow-parameters)", function()
	helpers.it("a typed value starts from the step's own and is handed over once valid", function()
		with_prompt(function(Prompt, world, gestures)
			local given, shown = {}, {}
			local function ask(answer)
				world.answer = answer
				Prompt.ask_step(gestures, "open_url", "https://a.invalid", function(text) shown[#shown + 1] = text end,
					function(value) given[#given + 1] = value end)
			end
			ask("https://b.invalid")
			helpers.assert_eq(world.typed[1].prior, "https://a.invalid")
			helpers.assert_true(world.typed[1].title:find("100% open_url", 1, true) ~= nil, world.typed[1].title)
			helpers.assert_eq(world.typed[1].prompt, "A &lt;page&gt;")
			helpers.assert_eq(given, { "https://b.invalid" })
			ask("bad")
			helpers.assert_eq(shown, { "refused &lt;value&gt;" })
			ask(nil)
			helpers.assert_eq(#given, 1, "a refused or cancelled value is not handed over")
			helpers.assert_eq(#shown, 1, "a cancel is no error")
		end)
	end)

	helpers.it("an application is picked, never typed", function()
		with_prompt(function(Prompt, world, gestures)
			helpers.assert_eq(Prompt.collect(gestures, "open_app", "app", ""), "org.gnome.Nautilus")
			helpers.assert_eq(#world.typed, 0)
		end)
	end)
end)
