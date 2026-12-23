--- tests/unit/menu/ui/shortcuts/test_script_control_prompts_parameter.lua

--- ==============================================================================
--- MODULE: Regression — a parameterized action must be configured before binding
--- DESCRIPTION:
--- Binding "Ouvrir un lien" or "Rechercher sur le web" to AltGr+Entrée from the
--- script-control picker produced a key that did nothing at all.
---
--- ROOT CAUSE ENCODED:
--- script_control.ACTIONS is GestActions.SG_NAMES — the FULL gesture action list,
--- open_url and search_web included. Those handlers read
--- get_action_parameter(binding, action) and return silently when it is empty:
---     sg("open_url", function(binding)
---         local url = M.get_action_parameter(binding, "open_url")
---         if M.validate_action_parameter("open_url", url) then open_url(url) end
---     end)
--- The gestures menu prompts for that value before assigning. The script-control
--- picker assigned straight away, so the parameter was never collected and the
--- binding was inert.
---
--- WHY IT WAS SILENT:
--- Every visible signal reported success — the checkmark moved, the preference
--- was saved, the menu rebuilt. Only pressing the key did nothing, and the
--- handler's own guard is what swallowed it: an empty parameter is
--- indistinguishable from "the user asked for nothing".
---
--- The parameter store is keyed by (binding, action) and is agnostic to what
--- `binding` is, so a script-control key name works exactly like a gesture slot —
--- the storage was never the obstacle, only the missing prompt.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ================================================
-- ================================================
-- ======= 1/ The Prompt Lives In One Place =======
-- ================================================
-- ================================================

helpers.describe("the parameter prompt is shared, not duplicated", function()
	helpers.it("shortcut_utils exposes prompt_action_parameter", function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")

		helpers.assert_eq(type(SU.prompt_action_parameter), "function",
			"the prompt must live in the module that already owns shortcut dialogs, so the "
			.. "gestures menu and the script-control picker cannot drift apart on what counts "
			.. "as a valid parameter")
	end)

	helpers.it("stores the value against the binding it was given", function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")

		local stored = {}
		local gestures = {
			get_action_label     = function(a) return a end,
			parameter_prompt = function() return "prompt" end,
			parameter_error = function() return "refused" end,
			get_action_parameter = function() return "" end,
			validate_action_parameter = function(_a, v) return v == "https://example.com" end,
			set_action_parameter = function(binding, action, value)
				stored[#stored + 1] = { binding = binding, action = action, value = value }
				return true
			end,
		}

		-- dialog_util is stubbed by the harness; drive it to return a valid value.
		-- The stub echoes back the CONFIRM label the caller passed rather than a
		-- literal: hardcoding "Enregistrer" pinned the test to a French spelling
		-- that only held while the button itself was hardcoded, so routing it
		-- through i18n turned this green test red for no behavioural reason.
		local dialog = package.loaded["core.ui.engine.dialog_util"]
		if type(dialog) == "table" then
			dialog.text_prompt = function(_title, _prompt, _prior, confirm)
				return confirm, "https://example.com"
			end
		end

		local ok = SU.prompt_action_parameter(gestures, "return_key", "open_url", "url")

		helpers.assert_true(ok, "a valid value must be accepted")
		helpers.assert_eq(#stored, 1, "exactly one parameter must be stored")
		helpers.assert_eq(stored[1].binding, "return_key",
			"the parameter must be keyed by the SCRIPT-CONTROL key name, not by a gesture "
			.. "slot — the store is keyed by (binding, action) and never cared which kind of "
			.. "binding it was, which is why no new storage layer was needed")
	end)

	helpers.it("stores nothing when the user cancels", function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")

		local stored = 0
		local gestures = {
			get_action_label     = function(a) return a end,
			parameter_prompt = function() return "prompt" end,
			parameter_error = function() return "refused" end,
			get_action_parameter = function() return "" end,
			validate_action_parameter = function() return true end,
			set_action_parameter = function() stored = stored + 1 end,
		}
		-- Echo the CANCEL label the caller passed, for the same reason as above.
		local dialog = package.loaded["core.ui.engine.dialog_util"]
		if type(dialog) == "table" then
			dialog.text_prompt = function(_title, _prompt, _prior, _confirm, cancel)
				return cancel, nil
			end
		end

		local ok = SU.prompt_action_parameter(gestures, "return_key", "open_url", "url")

		helpers.assert_true(not ok, "cancelling must report failure")
		helpers.assert_eq(stored, 0, "cancelling must not store a parameter")
	end)

	helpers.it("contains a native prompt exception and reports failure", function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")
		local dialog = package.loaded["core.ui.engine.dialog_util"]
		dialog.text_prompt = function() error("PROMPT_THROW") end

		local setter_calls = 0
		local ok, result = pcall(SU.prompt_action_parameter, {
			get_action_label = function(action) return action end,
			parameter_prompt = function() return "prompt" end,
			parameter_error = function() return "refused" end,
			get_action_parameter = function() return "" end,
			validate_action_parameter = function() return true end,
			set_action_parameter = function()
				setter_calls = setter_calls + 1
				return true
			end,
		}, "return_key", "open_url", "url")

		helpers.assert_eq(ok, true, "the dialog exception must stay inside the menu action")
		helpers.assert_eq(result, false, "a dialog exception cannot configure the parameter")
		helpers.assert_eq(setter_calls, 0, "storage must not run without a prompt result")
	end)

	for _, refusal in ipairs({ false, "nil", "throw" }) do
		helpers.it("reports " .. tostring(refusal) .. " storage refusal", function()
			package.loaded["shortcuts.ui.menu.utils"] = nil
			local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")
			local dialog = package.loaded["core.ui.engine.dialog_util"]
			dialog.text_prompt = function(_title, _prompt, _prior, confirm)
				return confirm, "https://example.com"
			end

			local setter_calls = 0
			local gestures = {
				get_action_label = function(action) return action end,
				parameter_prompt = function() return "prompt" end,
				parameter_error = function() return "refused" end,
				get_action_parameter = function() return "" end,
				validate_action_parameter = function() return true end,
				set_action_parameter = function()
					setter_calls = setter_calls + 1
					if refusal == "throw" then error("SETTER_THROW") end
					if refusal == "nil" then return nil end
					return refusal
				end,
			}

			local ok, result = pcall(
				SU.prompt_action_parameter, gestures, "return_key", "open_url", "url")
			helpers.assert_eq(ok, true, "storage refusal must stay inside the menu action")
			helpers.assert_eq(result, false, "only literal committed storage may report success")
			helpers.assert_eq(setter_calls, 1, "the exact candidate must be attempted once")
		end)
	end
end)





-- ========================================================
-- ========================================================
-- ======= 2/ The Picker Gates The Assignment On It =======
-- ========================================================
-- ========================================================

helpers.describe("the script-control picker configures before it binds", function()
	helpers.it("asks for a parameter spec before assigning", function()
		-- Selected by a declaration unique to shortcuts/ui/script_action_picker.lua rather than
		-- by path. Driving the picker behaviourally needs a full menu context plus a
		-- menubar; what is decidable is that the assignment is gated on the prompt.
		local src = helpers.read_driver_source("function M.open(ctx, script_control, slot_id")
		helpers.assert_true(src ~= nil, "the picker source must be locatable")
		if not src then return end

		local at = src:find("local function assign()", 1, true)
		helpers.assert_true(at ~= nil, "the script-control assignment must be locatable")
		if not at then return end

		-- Bounded by the END of the submenu builder rather than by a byte count.
		-- A fixed window silently turns into a spelling pin: adding a few lines of
		-- guard between the assignment and the prompt pushed the call out of a
		-- 1400-char window and reported a correctly-gated picker as broken.
		local stop = src:find("return sub", at, true) or (at + 4000)
		local window = src:sub(math.max(1, at - 200), stop)
		helpers.assert_true(window:find("get_action_parameter_spec", 1, true) ~= nil,
			"the picker must ask whether the chosen action needs a parameter. Without it, "
			.. "open_url and search_web bind to a key that silently does nothing when pressed")
		helpers.assert_true(window:find("prompt_action_parameter", 1, true) ~= nil,
			"and it must collect that parameter through the shared prompt rather than "
			.. "reimplementing the validate/retry loop the gestures menu already has")
	end)

	helpers.it("prompts under the key dispatch actually reads (M11)", function()
		-- The prompt storing the value is only half the contract. The parameter
		-- store is keyed by (binding, action), and script_control dispatches under
		-- a PREFIXED key — "script__backspace", never "backspace". Prompting under
		-- the bare key name wrote the URL to an entry nothing consults, so the
		-- handler found an empty parameter and returned silently: the same inert
		-- binding the prompt was added to prevent, one layer deeper.
		local SC = helpers.load_with_stubs("shortcuts.engine.script_control")
		helpers.assert_eq(type(SC.BINDING_PREFIX), "string",
			"script_control must EXPORT the binding prefix. Re-spelling it in the menu is "
				.. "precisely the drift that made the configured link unreadable")

		local sc_src = helpers.read_driver_source("BINDING_PREFIX")
		-- One sentinel branch and one fallback branch serve every shared slot
		-- (script-chords-three-os-2026-09-30).
		local routed = 0
		for _ in sc_src:gmatch("return finish%(defer_dispatch%(") do routed = routed + 1 end
		helpers.assert_eq(routed, 2,
			"the sentinel and the fallback branches must route through the shared deferred dispatcher (found "
				.. routed .. ")")
		local prefixed = 0
		for _ in sc_src:gmatch("dispatch_action%(action, M%.BINDING_PREFIX %.%. slot_id%)") do
			prefixed = prefixed + 1
		end
		helpers.assert_eq(prefixed, 1,
			"the one shared dispatcher must derive its storage key from exported BINDING_PREFIX")

		local menu_src = helpers.read_driver_source("function M.open(ctx, script_control, slot_id")
		helpers.assert_true(menu_src ~= nil, "the picker source must be locatable")
		local at = menu_src:find("prompt_action_parameter", 1, true)
		helpers.assert_true(at ~= nil, "the prompt call must be locatable")

		-- The call itself must pass a prefixed binding. Read from the call site
		-- rather than the surrounding block: the fix is which ARGUMENT is passed,
		-- and a window wide enough to catch the comment above it would pass on a
		-- file where only the comment was updated.
		local call = menu_src:sub(at, at + 160)
		helpers.assert_true(call:find("prefix", 1, true) ~= nil,
			"the picker must prompt under the prefixed binding key. Passing the bare keyname "
				.. "stores the URL where nothing reads it, and AltGr+Backspace bound to "
				.. "\"Ouvrir un lien\" simply does nothing when pressed")
		helpers.assert_true(call:find("slot_id", 1, true) ~= nil,
			"and it must still identify WHICH key is being configured, so the four slots do "
				.. "not share one parameter")

		local decl = menu_src:find("local prefix = script_control.SCRIPT_BINDING_PREFIX", 1, true)
		helpers.assert_true(decl ~= nil and decl < at,
			"and that prefix must come from script_control itself — the module that dispatches "
				.. "under it — not from a literal repeated in the menu")
	end)

	helpers.it("does not assign when the prompt is declined", function()
		local src = helpers.read_driver_source("function M.open(ctx, script_control, slot_id")
		helpers.assert_true(type(src) == "string" and src ~= "", "the actual script-control owner source must be locatable")
		if not src then return end

		local at = src:find("prompt_action_parameter")
		helpers.assert_true(at ~= nil, "the prompt call must be locatable")
		if not at then return end

		-- Include the actual if-prefix: the current owner commits assignment
		-- inside the prompt transaction instead of a later local assign() call.
		local window = src:sub(math.max(1, at - #"if ShortcutUtils."), at + 200)
		helpers.assert_true(window:find("if ShortcutUtils%.prompt_action_parameter") ~= nil
			or window:find("then%s*\n?%s*assign") ~= nil,
			"the assignment must sit INSIDE the prompt's success branch — assigning first "
			.. "and prompting after would leave the inert binding in place whenever the user "
			.. "cancels the dialog")
	end)
end)

helpers.it("blank free-language input leaves the existing binding unchanged", function()
	local SU = helpers.load_with_stubs("shortcuts.ui.menu.utils")
	local changes = 0
	local gestures = { get_action_label = function() return "translate" end,
		parameter_prompt = function() return "target" end,
		parameter_error = function() return "refused" end,
		get_action_parameter = function() return "Esperanto" end,
		validate_action_parameter = function() error("blank input must not acquire admission") end,
		set_action_parameter = function() changes = changes + 1; return true end }
	local dialog = package.loaded["core.ui.engine.dialog_util"]
	dialog.text_prompt = function(_, _, prior, confirm)
		helpers.assert_eq(prior, "Esperanto")
		return confirm, ""
	end
	helpers.assert_eq(SU.prompt_action_parameter(gestures, "return_key", "llm_translate_context", "llm_language"), false)
	helpers.assert_eq(changes, 0)
end)
