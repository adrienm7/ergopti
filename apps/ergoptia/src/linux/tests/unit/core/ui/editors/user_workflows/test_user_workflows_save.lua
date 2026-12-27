--- tests/unit/core/ui/editors/user_workflows/test_user_workflows_save.lua

--- ==============================================================================
--- MODULE: User Workflows Window, Saving and Binding (Linux)
--- DESCRIPTION:
--- What the user makes in the workflow editor reaches workflows.json, and the
--- workflow created from the action picker's « New workflow… » is bound once.
---
--- ROOT CAUSE ENCODED:
--- The page posted its document as an object, which the web view converts to Lua
--- tables without telling an array from an object: the model refused every save,
--- test run, approval and export. A window closed from its title bar kept the
--- waiting binding, so a workflow created later replaced an unrelated shortcut,
--- and left its test run going.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Window = require("tests.unit.core.ui.editors.user_workflows.user_workflows_window")

local SAVE = '{"action":"save","doc":%s}'

--- Saves a document holding workflows of these ids.
local function save(window, ...) window.post(SAVE:format(Window.document(...))) end

helpers.describe("workflow editor window: saving (Linux)", function()
	for _, case in ipairs({
		{ name = "a workflow with no step yet", ids = { "wf_1" } },
		{ name = "a list the user just emptied", ids = {} },
	}) do
		helpers.it("writes " .. case.name, function()
			Window.with_window(function(bridge, window)
				bridge.open(window.state)
				save(window, unpack(case.ids))
				helpers.assert_eq(window.received("onSaved")[1].ok, true)
				helpers.assert_eq(window.world.files[Window.FILE], Json.encode(Json.decode_lossless(Window.document(unpack(case.ids)))))
			end)
		end)
	end

	helpers.it("ignores a message that is not a JSON object", function()
		Window.with_window(function(bridge, window)
			bridge.open(window.state)
			for _, text in ipairs({ "ready", "[]", "null", "{", "3" }) do
				helpers.assert_eq(window.post(text), nil)
			end
			window.post(nil)
			helpers.assert_eq(#window.scripts, 0)
			helpers.assert_true(window.has_logged("warn workflows.editor"))
		end)
	end)
end)

--- Opens the window for « New workflow… »; the ids bound are listed in the answer.
local function open_for_binding(bridge, window)
	local bound = {}
	helpers.assert_true(bridge.open(window.state, { on_created = function(id) bound[#bound + 1] = id end }))
	return bound
end

helpers.describe("workflow editor window: binding a new workflow (Linux)", function()
	for _, order in ipairs({ "before the page is ready", "in the window already open" }) do
		helpers.it("binds the first workflow a save adds, once, when asked " .. order, function()
			Window.with_window(function(bridge, window)
				window.world.files[Window.FILE] = Window.document("old")
				if order == "in the window already open" then
					bridge.open(window.state)
					window.post('{"action":"ready"}')
				end
				local bound = open_for_binding(bridge, window)
				if order == "before the page is ready" then window.post('{"action":"ready"}') end
				save(window, "old")
				helpers.assert_eq(bound, {}, "saving what existed creates nothing")
				save(window, "old", "new")
				save(window, "old", "new", "newer")
				helpers.assert_eq(bound, { "new" })
			end)
		end)
	end

	helpers.it("still waits after the page loads again", function()
		Window.with_window(function(bridge, window)
			local bound = open_for_binding(bridge, window)
			window.post('{"action":"ready"}')
			window.post('{"action":"ready"}')
			save(window, "new")
			window.post('{"action":"ready"}')
			save(window, "new", "newer")
			helpers.assert_eq(bound, { "new" })
		end)
	end)

	helpers.it("gives the new workflow to the latest shortcut that asked", function()
		Window.with_window(function(bridge, window)
			local first = open_for_binding(bridge, window)
			helpers.assert_eq(window.has_logged("newer"), false)
			local second = open_for_binding(bridge, window)
			helpers.assert_true(window.has_logged("info bridge.hsWorkflows A newer « New workflow » request replaces the waiting one."))
			save(window, "new")
			helpers.assert_eq({ first, second }, { {}, { "new" } })
		end)
	end)
end)

helpers.describe("workflow editor window: a binding that no longer waits (Linux)", function()
	for _, way in ipairs({ "the title bar", "its button" }) do
		helpers.it("forgets the shortcut when the window closes by " .. way, function()
			Window.with_window(function(bridge, window)
				local bound = open_for_binding(bridge, window)
				window.post('{"action":"ready"}')
				if way == "the title bar" then window.closed_by_user() else window.post('{"action":"close"}') end
				bridge.open(window.state)
				window.post('{"action":"ready"}')
				save(window, "unrelated")
				helpers.assert_eq(window.received("onSaved")[1].ok, true)
				helpers.assert_eq(bound, {})
			end)
		end)
	end

	helpers.it("forgets the shortcut when the window could not open", function()
		Window.with_window(function(bridge, window)
			local bound = {}
			window.show_result = false
			helpers.assert_eq(bridge.open(window.state, { on_created = function(id) bound[#bound + 1] = id end }), false)
			helpers.assert_true(window.has_logged("warn bridge.hsWorkflows The workflow editor window could not be opened."))
			window.show_result = true
			bridge.open(window.state)
			save(window, "unrelated")
			helpers.assert_eq(bound, {})
		end)
	end)

	helpers.it("asks for nothing without a callback", function()
		Window.with_window(function(bridge, window)
			for _, opts in ipairs({ {}, { on_created = "run_workflow" }, "run_workflow" }) do
				helpers.assert_true(bridge.open(window.state, opts))
			end
			save(window, "new")
			helpers.assert_eq(window.received("onSaved")[1].ok, true)
			helpers.assert_eq(window.has_logged("is bound where it was asked for"), false)
		end)
	end)
end)

helpers.describe("workflow editor window: closing (Linux)", function()
	helpers.it("stops the test run when the user closes the window from its title bar", function()
		Window.with_window(function(bridge, window)
			bridge.open(window.state)
			local doc = '{"schema_version":1,"workflows":[{"id":"wf_1","name":"Slow","origin":"local",'
				.. '"steps":[{"kind":"wait","duration_ms":5000},{"kind":"type_text","text":"late"}]}]}'
			window.post('{"action":"test_run","id":"wf_1","doc":' .. doc .. "}")
			helpers.assert_eq(window.owner.is_running(), true)
			window.closed_by_user()
			helpers.assert_eq(window.owner.is_running(), false)
		end)
	end)
end)
