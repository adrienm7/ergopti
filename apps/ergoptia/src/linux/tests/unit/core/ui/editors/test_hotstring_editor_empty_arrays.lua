--- tests/unit/core/ui/editors/test_hotstring_editor_empty_arrays.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Payload Keeps Empty Arrays
--- DESCRIPTION:
--- Pushes the real Linux hotstring editor payload for an absent personal file
--- and for a personal section without entries, and reads the JSON the page
--- receives through window.initData.
---
--- ROOT CAUSE ENCODED: the shared JSON encoder writes an empty Lua table as {}.
--- The page calls D.sections.findIndex and entries.forEach, so an absent file
--- (every new user) or an empty section made render() throw: the rows after it
--- were never drawn and the shortcut's add-entry form never opened. Found by
--- tests/hardware/run_editor_receiving_webkit.lua in real WebKit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- Pushes the payload for one classified personal source; returns the decoded initData argument.
--- @param content string|nil Personal file bytes, nil for an absent file.
--- @param prepare function|nil prepare(handler) Runs before the page is ready.
--- @return string encoded The raw JSON argument handed to the page.
local function pushed_payload(content, prepare)
	local saved_writer = package.loaded["core.text.engine.toml_codec.writer"]
	local saved_manager = package.loaded["core.ui.ui.webview_manager"]
	local saved_gestures = package.loaded["gestures.engine.manager"]
	local saved_workflows = package.loaded["shortcuts.engine.workflows"]
	package.loaded["gestures.engine.manager"] = { get_hotstring_action_choices = function()
		return { { value = "select_all", label = "Select all" } }
	end }
	package.loaded["shortcuts.engine.workflows"] = { choices = function()
		return { { value = "wf_1", label = "Morning" } }
	end }
	local real_writer = require("core.text.engine.toml_codec.writer")
	package.loaded["core.text.engine.toml_codec.writer"] = {
		read_classified = function()
			if content == nil then return nil, "absent" end
			return content, "ok"
		end,
		write = real_writer.write,
	}
	local pushed = nil
	package.loaded["core.ui.ui.webview_manager"] = {
		current_epoch = function() return 41 end,
		eval_js = function(_, code) pushed = code; return true end,
	}
	local ok, err = pcall(function()
		local handler = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
		if prepare then prepare(handler) end
		local state = { config = { get_config_dir = function() return "/virtual/ergopti/hotstrings" end } }
		helpers.assert_true(handler.push_init(state, { app_name = "hotstring_editor", epoch = 41 }),
			"the opening must be pushed")
	end)
	package.loaded["core.text.engine.toml_codec.writer"] = saved_writer
	package.loaded["core.ui.ui.webview_manager"] = saved_manager
	package.loaded["gestures.engine.manager"] = saved_gestures
	package.loaded["shortcuts.engine.workflows"] = saved_workflows
	package.loaded["hotstrings.ui.hotstring_editor.bridge"] = nil
	if not ok then error(err, 0) end
	local encoded = type(pushed) == "string" and pushed:match("window%.initData%((.*)%)$") or nil
	helpers.assert_true(type(encoded) == "string", "the push must call window.initData with a JSON argument")
	return encoded
end

helpers.describe("hotstring editor payload arrays", function()
	helpers.it("sends an absent personal file's sections as an empty JSON array", function()
		local encoded = pushed_payload(nil)
		helpers.assert_true(encoded:find('"sections":[]', 1, true) ~= nil,
			"an absent file must reach the page as sections: [] — got " .. encoded)
		helpers.assert_true(type(Json.decode(encoded)) == "table", "the payload must stay valid JSON")
	end)

	helpers.it("sends a section without entries with an empty JSON entries array", function()
		local encoded = pushed_payload("[[Empty]]\n\n[[Full]]\n\"abc\" = { output = \"alphabet\" }\n")
		helpers.assert_true(encoded:find('"entries":[]', 1, true) ~= nil,
			"an empty section must reach the page as entries: [] — got " .. encoded)
		helpers.assert_true(encoded:find('"alphabet"', 1, true) ~= nil,
			"control: the section with an entry still carries it")
	end)

	helpers.it("sends no installed import source as an empty JSON array (import-detection)", function()
		local saved = package.loaded["hotstrings.engine.catalogue.import_sources"]
		package.loaded["hotstrings.engine.catalogue.import_sources"] = { detected = function() return Json.array({}) end }
		local ok, encoded = pcall(pushed_payload, nil)
		package.loaded["hotstrings.engine.catalogue.import_sources"] = saved
		if not ok then error(encoded, 0) end
		helpers.assert_true(encoded:find('"import_detected":[]', 1, true) ~= nil)
	end)

	helpers.it("opens on the import dialog: at once in an open editor, else with its page (onboarding-import)", function()
		local shown, evaluated = 0, {}
		local payload = Json.decode(pushed_payload(nil, function(handler)
			helpers.assert_true(handler.open_import({
				eval_js = function(app, code) evaluated = { app, code }; return false end,
				show = function(app) helpers.assert_eq(app, "hotstring_editor"); shown = shown + 1; return true end,
			}))
		end))
		helpers.assert_eq(evaluated, { "hotstring_editor", "HotstringImportWizard.open()" })
		helpers.assert_eq({ shown, payload.open_mode }, { 1, "import" })

		payload = Json.decode(pushed_payload(nil, function(handler)
			helpers.assert_true(handler.open_import({
				eval_js = function() return true end,
				show = function() shown = shown + 1; return true end,
			}))
		end))
		helpers.assert_eq({ shown, payload.open_mode }, { 2, "menu" }, "the open window comes forward and keeps its mode")

		payload = Json.decode(pushed_payload(nil, function(handler)
			helpers.assert_eq(handler.open_import({
				eval_js = function() return false end, show = function() return false end,
			}), false)
		end))
		helpers.assert_eq(payload.open_mode, "menu", "a refused window leaves no import mode behind")
	end)

	helpers.it("sends an action entry's fields and the action choices", function()
		local payload = Json.decode(pushed_payload(
			"[[Mine]]\n\"wf\" = { output = \"\", action = \"run_workflow\", workflow = \"wf_1\", erase_trigger = false }\n"
			.. "\"sa\" = { action = \"select_all\" }\n"))
		local entries = payload.sections[1].entries
		helpers.assert_eq(entries[1].workflow, "wf_1")
		helpers.assert_eq(entries[1].erase_trigger, false)
		helpers.assert_eq(entries[2].action, "select_all")
		helpers.assert_eq(entries[2].erase_trigger, true, "an action entry erases its trigger by default")
		helpers.assert_eq(payload.actions[1].value, "select_all")
		helpers.assert_eq(payload.workflows[1].value, "wf_1")
	end)
end)
