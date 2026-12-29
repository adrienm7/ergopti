--- tests/unit/menu/ui/shortcuts/test_script_chord_action_picker.lua

--- ==============================================================================
--- MODULE: Script Chord Action Picker
--- DESCRIPTION:
--- Choosing what a script chord runs: what the picker shows, what a pick binds,
--- and how an action that needs a value is asked for before anything changes.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"shortcuts.ui.script_action_picker", "shortcuts.ui.action_picker", "core.timing.engine.deferred_work",
	"layouts.ui.menu.keyboard_slots", "core.logger.engine.logger", "shortcuts.ui.menu.utils",
}

--- Runs one case over a recorded picker, scheduler and parameter prompt.
--- @param options table { prefix?, spec?, current?, accepted?, context?, control?, gestures? }
--- @param body function body(seen) with seen.pick(action, value) confirming.
local function open(options, body)
	local saved = {}
	for _, name in ipairs(OWNED) do saved[name] = package.loaded[name] end
	local seen = { commits = {}, updates = 0, deferred = {}, prompts = {}, errors = {}, applied = {} }
	local ok, failure = xpcall(function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = function(module, message, ...)
			seen.errors[#seen.errors + 1] = { module = module, text = string.format(message, ...) }
		end }, { __index = function() return function() end end })
		package.loaded["shortcuts.ui.action_picker"] = { open = function(opts, confirm)
			seen.options, seen.pick = opts, confirm
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, work, label)
			seen.deferred[#seen.deferred + 1] = { delay = delay, work = work, label = label }
			return "scheduled"
		end }
		package.loaded["layouts.ui.menu.keyboard_slots"] = { build_action_items = function(gestures)
			seen.items_for = gestures
			return { "items" }
		end }
		package.loaded["shortcuts.ui.menu.utils"] = {
			picker_parameter_fields = function(gestures, items, binding)
				seen.fields = { gestures = gestures, items = items, binding = binding }
				return { send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p", default_count = 2,
					vision_choices = "vc", language_choices = "lc", edit_current_label = "e" }
			end,
			prompt_action_parameter = function(...)
				seen.prompts[#seen.prompts + 1] = table.pack(...)
				return options.accepted == true
			end,
		}
		local gestures = options.gestures
		if gestures == nil then
			gestures = { get_action_parameter_spec = function(action)
				if action == "open_url" or action == "run_program" then return options.spec end
			end }
		end
		local state = { script_control_shortcuts = { escape = options.current } }
		local context = { gestures = gestures or nil, state = state,
			updateMenu = function() seen.updates = seen.updates + 1 end,
			commit_script_action = function(slot, action)
				seen.commits[#seen.commits + 1] = { slot, action }
				return options.commit ~= false
			end,
			commit_program_parameter = "session transaction" }
		for key, value in pairs(options.context or {}) do context[key] = value end
		local control = { SCRIPT_BINDING_PREFIX = "script__" }
		if options.prefix == false then control.SCRIPT_BINDING_PREFIX = nil end
		for key, value in pairs(options.control or {}) do control[key] = value end
		seen.state, seen.gestures = state, gestures or nil
		require("shortcuts.ui.script_action_picker").open(context, control, "escape", "AltGr + Escape")
		body(seen)
	end, debug.traceback)
	for _, name in ipairs(OWNED) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end





-- =================================
-- =================================
-- ======= 1/ Plain Actions ========
-- =================================
-- =================================

helpers.describe("script chord picker", function()
	helpers.it("shows the slot, its current action and the editor the binding feeds", function()
		open({ current = "pause" }, function(seen)
			helpers.assert_eq(seen.items_for, seen.gestures)
			helpers.assert_eq(seen.fields.binding, "script__escape")
			helpers.assert_eq(seen.fields.items, { "items" })
			helpers.assert_eq(seen.options, { title = "AltGr + Escape", current = "pause", items = { "items" },
				send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p", default_count = 2,
				vision_choices = "vc", language_choices = "lc", edit_current_label = "e" })
		end)
		open({ prefix = false }, function(seen)
			helpers.assert_eq(seen.options.current, "none")
			helpers.assert_nil(seen.fields.binding)
		end)
	end)

	helpers.it("binds the picked action once committed, then redraws the menu", function()
		open({}, function(seen)
			helpers.assert_eq(seen.pick("pause"), true)
			helpers.assert_eq(seen.commits, { { "escape", "pause" } })
			helpers.assert_eq(seen.updates, 1)
			helpers.assert_eq(#seen.deferred, 0)
		end)
	end)

	helpers.it("changes nothing when closed, refused or without a committer", function()
		open({}, function(seen)
			helpers.assert_nil(seen.pick(nil))
			helpers.assert_nil(seen.pick(4))
			helpers.assert_eq(#seen.commits, 0)
			helpers.assert_eq(seen.updates, 0)
		end)
		open({ commit = false }, function(seen)
			helpers.assert_eq(seen.pick("pause"), false)
			helpers.assert_eq(seen.updates, 0)
		end)
		open({ context = { commit_script_action = false } }, function(seen)
			helpers.assert_eq(seen.pick("pause"), false)
			helpers.assert_eq(seen.updates, 0)
		end)
	end)

	helpers.it("binds without a value when the facade names no parameter kinds", function()
		for _, gestures in ipairs({ {}, false }) do
			open({ gestures = gestures }, function(seen)
				helpers.assert_eq(seen.pick("open_url"), true)
				helpers.assert_eq(seen.commits, { { "escape", "open_url" } })
			end)
		end
	end)

	helpers.it("only redraws for a program the session already stored", function()
		open({}, function(seen)
			helpers.assert_eq(seen.pick("run_program"), true)
			helpers.assert_eq(#seen.commits, 0)
			helpers.assert_eq(seen.updates, 1)
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 2/ Actions With a Value =======
-- =======================================
-- =======================================

local KEY = require("settings.engine.keys").KEY

--- Picks an action that needs a value and runs the deferred prompt.
local function prompted(options, body)
	options.spec = "url"
	open(options, function(seen)
		helpers.assert_eq(seen.pick("open_url", "https://a"), "scheduled")
		helpers.assert_eq(#seen.commits, 0, "nothing is bound before the value")
		helpers.assert_eq(#seen.prompts, 0, "the prompt waits for the picker to close")
		seen.deferred[1].work()
		body(seen)
	end)
end

helpers.describe("script chord action with a value", function()
	helpers.it("asks under the key dispatch reads, after the hand-off delay", function()
		prompted({ accepted = true }, function(seen)
			helpers.assert_eq(seen.deferred[1].delay, require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(seen.deferred[1].label, "menu_shortcuts.action_parameter")
			local call = seen.prompts[1]
			helpers.assert_eq(call[1], seen.gestures)
			helpers.assert_eq({ call[2], call[3], call[4], call[5] }, { "script__escape", "open_url", "url", "https://a" })
			helpers.assert_eq({ call[6].section, call[6].key }, { KEY.SHORTCUTS_SCRIPT_CONTROL, "escape" })
			helpers.assert_eq(call[7], "session transaction")
			helpers.assert_eq(seen.updates, 1)
		end)
		prompted({}, function(seen) helpers.assert_eq(seen.updates, 0, "a refused value redraws nothing") end)
	end)

	helpers.it("reads, applies and restores the chord through its owner", function()
		local actions, sets = { escape = "old" }, {}
		local control = {
			get_shortcut_actions = function() return actions end,
			set_shortcut_action = function(slot, action)
				sets[#sets + 1] = { slot, action }
				return action ~= "refused"
			end,
		}
		prompted({ current = "old", control = control }, function(seen)
			local mutation = seen.prompts[1][6]
			helpers.assert_eq(mutation.read(), "old")
			actions.escape = nil
			helpers.assert_eq(mutation.read(), "none")
			helpers.assert_eq(mutation.read_menu(), "old")
			helpers.assert_eq(mutation.apply(), true)
			helpers.assert_eq(sets, { { "escape", "open_url" } })
			helpers.assert_eq(seen.state.script_control_shortcuts.escape, "open_url")
			helpers.assert_eq(mutation.restore("old"), true)
			helpers.assert_eq(sets[2], { "escape", "old" })
			helpers.assert_eq(seen.state.script_control_shortcuts.escape, "old")
			helpers.assert_eq(mutation.restore("refused"), false)
			seen.state.script_control_shortcuts.escape = nil
			helpers.assert_eq(mutation.read_menu(), "none")
		end)
	end)

	helpers.it("reads nothing and keeps the menu when the owner cannot answer or refuses", function()
		prompted({ current = "old" }, function(seen)
			local mutation = seen.prompts[1][6]
			helpers.assert_nil(mutation.read())
			helpers.assert_eq(mutation.apply(), false)
			helpers.assert_eq(seen.state.script_control_shortcuts.escape, "old")
		end)
		prompted({ current = "old", control = {
			get_shortcut_actions = function() return "broken" end,
			set_shortcut_action = function() return "yes" end,
		} }, function(seen)
			local mutation = seen.prompts[1][6]
			helpers.assert_nil(mutation.read())
			helpers.assert_eq(mutation.apply(), false)
			helpers.assert_eq(seen.state.script_control_shortcuts.escape, "old")
			helpers.assert_eq(mutation.restore("x"), false)
		end)
	end)

	helpers.it("refuses to store a value without the dispatch prefix", function()
		open({ prefix = false, spec = "url" }, function(seen)
			helpers.assert_eq(seen.pick("open_url"), false)
			helpers.assert_eq(#seen.deferred, 0)
			helpers.assert_eq(#seen.commits, 0)
			helpers.assert_eq(seen.errors[1].module, "menu_shortcuts.script_actions")
			helpers.assert_true(seen.errors[1].text:find("refusing to store 'open_url'", 1, true) ~= nil)
		end)
	end)
end)
