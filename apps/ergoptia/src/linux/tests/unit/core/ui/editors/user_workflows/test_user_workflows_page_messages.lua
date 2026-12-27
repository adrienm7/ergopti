--- tests/unit/core/ui/editors/user_workflows/test_user_workflows_page_messages.lua

--- ==============================================================================
--- MODULE: User Workflows Page Messages Through The Web View (Linux)
--- DESCRIPTION:
--- The workflow editor's messages take the whole way a page's message takes: the
--- WebKit signal, the web view manager's own conversion of the JavaScript value,
--- its routing, the bridge, the editor host and the real workflow owner. Only
--- GTK and WebKit are replaced.
---
--- ROOT CAUSE ENCODED:
--- The page posted an object. The manager decodes one into plain tables, which do
--- not tell an array from an object, and the model refused every save, test run,
--- approval and export with « bad_type » at /workflows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Double = require("tests.support.core.ui.webview_double")
local Window = require("tests.unit.core.ui.editors.user_workflows.user_workflows_window")

local APP = "user_workflows"
local BRIDGE_MODULE = "shortcuts.ui.user_workflows_bridge"

--- Posts a text as host_bridge.js does: a JavaScript string value.
local function post_text(native, text)
	local value = { is_string = function() return true end, to_string = function() return text end }
	native.ucms[#native.ucms].receivers.hsWorkflows(nil, { get_js_value = function() return value end })
end

--- The payloads the page received for one of its functions.
local function received(native, name)
	local found = {}
	for _, call in ipairs(Double.calls(native, "view.run_javascript")) do
		local payload = call.args[1]:match("^if%(window%." .. name .. "%) window%." .. name .. "%((.*)%)$")
		if payload then found[#found + 1] = Json.decode_lossless(payload) end
	end
	return found
end

--- Runs a case in the real window over the real bridge.
--- @param saved string|nil The bytes of workflows.json.
--- @param run function (page) with post(text), received(name), files, owner.
local function with_page(saved, run)
	local names = { BRIDGE_MODULE, "shortcuts.engine.workflows.editor_host", "shortcuts.engine.workflows", "menu.ui.command" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local ok, failure = xpcall(function()
		Double.with(nil, function(manager, native)
			local owner, world = Window.owner()
			world.files[Window.FILE] = saved
			local workflows = { owner = function() return owner end, abort_all = owner.abort_all }
			package.loaded[BRIDGE_MODULE], package.loaded["shortcuts.engine.workflows.editor_host"] = nil, nil
			package.loaded["shortcuts.engine.workflows"] = workflows
			package.loaded["menu.ui.command"] = { rows = function() return {} end }
			manager.set_daemon_state({ workflows = workflows, i18n = { get = function(key) return key end },
				gestures = { get_action_names = function() return {} end, get_action_parameter_spec = function() end } })
			helpers.assert_true(require(BRIDGE_MODULE).open())
			run({ post = function(text) post_text(native, text) end, files = world.files, owner = owner,
				received = function(name) return received(native, name) end })
			manager.hide(APP)
		end)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(failure, 0) end
end

--- One workflow whose empty parts are a list and an object.
local function workflow(members)
	return '{"schema_version":1,"workflows":[{"id":"wf_1","name":"Mine","origin":"local",' .. members .. "}]}"
end

local DOCUMENTS = {
	["a workflow with a step"] = workflow('"steps":[{"kind":"notify","text":"hi"}]'),
	["a workflow with no step"] = workflow('"steps":[]'),
	["an empty object of images"] = workflow('"steps":[],"images":{}'),
	["an empty branch of a condition"] = workflow('"steps":[{"kind":"if","condition":{"type":"app_front","app":"A"},'
		.. '"then":[{"kind":"notify","text":"hi"}],"else":[]}]'),
	["an empty list of workflows"] = '{"schema_version":1,"workflows":[]}',
}

helpers.describe("workflow editor messages through the web view (Linux)", function()
	for name, document in pairs(DOCUMENTS) do
		helpers.it("saves " .. name .. " as the page wrote it", function()
			with_page(nil, function(page)
				page.post('{"action":"save","doc":' .. document .. "}")
				helpers.assert_eq(page.received("onSaved")[1].ok, true)
				helpers.assert_eq(page.files[Window.FILE], Json.encode(Json.decode_lossless(document)))
			end)
		end)

		helpers.it("opens a file already saved with " .. name .. ", and saves the same bytes", function()
			local saved = Json.encode(Json.decode_lossless(document))
			with_page(saved, function(page)
				page.post('{"action":"ready"}')
				helpers.assert_eq(page.received("onSaved"), {}, "the file is accepted")
				-- The page posts back the document it was given.
				local shown = Json.encode(page.received("initData")[1].doc)
				helpers.assert_eq(shown, saved)
				page.files[Window.FILE] = nil
				page.post('{"action":"save","doc":' .. shown .. "}")
				helpers.assert_eq(page.files[Window.FILE], saved)
			end)
		end)
	end

	helpers.it("still refuses an object where a list is due", function()
		with_page(nil, function(page)
			page.post('{"action":"save","doc":{"schema_version":1,"workflows":{}}}')
			local answer = page.received("onSaved")[1]
			helpers.assert_eq({ answer.ok, answer.reason, answer.path }, { false, "bad_type", "/workflows" })
			helpers.assert_eq(page.files[Window.FILE], nil)
		end)
	end)

	helpers.it("runs and approves the workflow on screen", function()
		with_page(nil, function(page)
			page.post('{"action":"test_run","id":"wf_1","doc":' .. DOCUMENTS["a workflow with a step"] .. "}")
			helpers.assert_eq(page.received("onRunEnd")[1].op, "done")
			page.post('{"action":"approve_shell","id":"wf_1","doc":' .. workflow('"steps":[{"kind":"shell","command":"ls"}]') .. "}")
			helpers.assert_eq(page.received("onSaved")[1].approved.wf_1, true)
		end)
	end)
end)
