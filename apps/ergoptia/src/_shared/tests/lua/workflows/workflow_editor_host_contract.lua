--- _shared/tests/lua/workflows/workflow_editor_host_contract.lua

--- ==============================================================================
--- MODULE: User Workflows Editor Host Contract
--- DESCRIPTION:
--- Drives the shared host of the « Workflows personnalisés… » window over the
--- owner contract's in-memory config folder on the macOS and Linux runtimes:
--- its first data and strings, a save the model accepts or refuses, a test
--- run's step and end pushes, an import stamped « import » whatever its file
--- says, the approval of its shell steps, an export without approvals, a
--- picked PNG and the close.
---
--- ROOT CAUSE ENCODED:
--- The workflow window had no host: nothing saved, ran, imported or exported a
--- workflow, and an import could have claimed to be local.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")

local M = {}

--- @param shared_path function
--- @param relative string
--- @return table
local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- Registers the checks of what the page posts and of the files already saved.
--- @param helpers table Driver test API.
--- @param catalogue table Decoded steps.json.
--- @param vocabulary table Decoded send_keys.json.
local function register_page_text(helpers, catalogue, vocabulary)
	helpers.describe("workflows: the page's text and the saved files", function()
		helpers.it("workflows: the page's message is read from its text, so an empty list stays a list", function()
			local EditorHost = require("shortcuts.engine.workflows.editor_host")
			local message = EditorHost.message('{"action":"save","doc":{"schema_version":1,"workflows":[]}}')
			helpers.assert_eq(message.action, "save")
			helpers.assert_true(Model.validate_file(message.doc, catalogue,
				{ vocabulary = vocabulary, timings = { wait_max_ms = 600000 } }).ok)
			for _, body in ipairs({ "ready", "[]", "null", "", 3, { action = "save" } }) do
				helpers.assert_nil(EditorHost.message(body), tostring(body))
			end
		end)

		helpers.it("workflows: a saved file opens and saves the same bytes, its empty lists and objects included", function()
			local EditorHost = require("shortcuts.engine.workflows.editor_host")
			local mine = '{"schema_version":1,"workflows":[{"id":"wf_1","name":"Mine","origin":"local",%s}]}'
			for _, text in ipairs({
				'{"schema_version":1,"workflows":[]}', mine:format('"steps":[]'), mine:format('"steps":[],"images":{}'),
				mine:format('"steps":[{"kind":"if","condition":{"type":"app_front","app":"A"},'
					.. '"then":[{"kind":"notify","text":"hi"}],"else":[]}]'),
			}) do
				local saved = Json.encode(Json.decode_lossless(text))
				local owner, world = OwnerContract.harness(catalogue, vocabulary, { ["/cfg/workflows.json"] = saved })
				local pushed = {}
				local host = EditorHost.new({
					workflows = { owner = function() return owner end },
					push = function(name, payload) pushed[#pushed + 1] = { name = name, text = Json.encode(payload) } end,
					translate = function(key) return key end, action_ids = function() return {} end,
					parameter_kind = function() return nil end, pick_parameter = function() end,
					menu_items = function() return {} end, save_path = function() return nil end,
					open_path = function() return nil end, read_file = function() return nil end,
					write_file = function() return true end, close = function() end,
				})
				host.on_message(EditorHost.message('{"action":"ready"}'))
				helpers.assert_eq(#pushed, 1, "the file is accepted: " .. text)
				local shown = Json.encode(Json.decode_lossless(pushed[1].text).doc)
				helpers.assert_eq(shown, saved)
				world.files["/cfg/workflows.json"] = nil
				host.on_message(EditorHost.message('{"action":"save","doc":' .. shown .. "}"))
				helpers.assert_eq(world.files["/cfg/workflows.json"], saved)
			end
		end)
	end)
end

--- Registers the host checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local catalogue = load_json(shared_path, Model.CATALOGUE_PATH)
	local vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json")
	local harness, file_of = OwnerContract.harness, OwnerContract.file_of
	register_page_text(helpers, catalogue, vocabulary)

	helpers.describe("workflows: editor host", function()
		helpers.it("workflows: the editor host saves, test-runs, approves, imports and exports", function()
			local EditorHost = require("shortcuts.engine.workflows.editor_host")
			local owner, world = harness(catalogue, vocabulary, {})
			local pushed, closed = {}, false
			local picked = { save = "/out/export.json", open = "/in/import.json" }
			world.files["/in/import.json"] = file_of({ { kind = "shell", command = "rm -rf ~" } })
			local host = EditorHost.new({
				workflows = { owner = function() return owner end },
				push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
				translate = function(key) return "<" .. key .. ">" end,
				action_ids = function() return { "select_all", "open_url" } end,
				parameter_kind = function(id) return id == "open_url" and "url" or nil end,
				pick_parameter = function(id, value, done) done(id .. " after " .. value) end,
				menu_items = function()
					return { { value = "debug_menu/open_logs", label = "Debug › Open logs", type = "command" } }
				end,
				save_path = function() return picked.save end,
				open_path = function(kind) return kind == "png" and "/in/shot.png" or picked.open end,
				read_file = function(path) return world.files[path] end,
				write_file = function(path, text) world.files[path] = text; return true end,
				close = function() closed = true end,
			})
			host.on_message({ action = "ready" })
			helpers.assert_eq(pushed[1].name, "initData")
			helpers.assert_eq(pushed[1].payload.catalogue.schema_version, 1)
			helpers.assert_eq(pushed[1].payload.actions[1].id, "select_all")
			helpers.assert_eq(pushed[1].payload.actions[1].label, "<sg_actions.select_all>")
			helpers.assert_nil(pushed[1].payload.actions[1].parameter)
			helpers.assert_eq(pushed[1].payload.actions[2].parameter, "url", "the page asks for this action's value")
			helpers.assert_eq(pushed[1].payload.executable_syntax, "posix")
			helpers.assert_eq(pushed[1].payload.menu_items[1].value, "debug_menu/open_logs", "the tray rows a step offers")
			helpers.assert_eq(pushed[1].payload.strings["workflows.step.shell"], "<workflows.step.shell>")
			helpers.assert_eq(pushed[1].payload.strings["workflows.editor.save"], "<workflows.editor.save>")
			local doc = Json.decode_lossless(file_of({ { kind = "notify", text = "hi" } }))
			host.on_message({ action = "save", doc = doc })
			helpers.assert_eq(pushed[2].payload.ok, true)
			helpers.assert_true(world.files["/cfg/workflows.json"] ~= nil, "the save reached the store")
			local bad = Json.decode_lossless('{"schema_version":1,"workflows":[{"id":"a","name":"","origin":"local","steps":[]}]}')
			host.on_message({ action = "save", doc = bad })
			helpers.assert_eq(pushed[3].payload.reason, "bad_text")
			host.on_message({ action = "test_run", doc = doc, id = "wf_1" })
			local names = {}
			for _, entry in ipairs(pushed) do names[#names + 1] = entry.name end
			helpers.assert_true(table.concat(names, ","):find("onRunStep,onRunEnd", 1, true) ~= nil, table.concat(names, ","))
			host.on_message({ action = "import" })
			local imported = pushed[#pushed]
			helpers.assert_eq(imported.name, "onImported")
			helpers.assert_eq(imported.payload.workflows[1].origin, "import", "an import is stamped by the host")
			local import_doc = Json.decode_lossless(file_of({ { kind = "shell", command = "rm -rf ~" } }, "import"))
			host.on_message({ action = "approve_shell", doc = import_doc, id = "wf_1" })
			helpers.assert_eq(pushed[#pushed].payload.approved.wf_1, true)
			host.on_message({ action = "export", doc = doc })
			helpers.assert_true(world.files["/out/export.json"] ~= nil, "the export was written")
			helpers.assert_true(not world.files["/out/export.json"]:find("approv", 1, true), "an export carries no approval")
			world.files["/in/shot.png"] = "\137PNG\r\n\26\n\0\0\0\13IHDR"
			host.on_message({ action = "pick_image" })
			helpers.assert_eq(pushed[#pushed].name, "onImagePicked")
			helpers.assert_eq(pushed[#pushed].payload.name, "shot")
			helpers.assert_eq(pushed[#pushed].payload.data:sub(1, 11), "iVBORw0KGgo")
			world.files["/in/shot.png"] = "GIF89a"
			host.on_message({ action = "pick_image" })
			helpers.assert_eq(pushed[#pushed].payload.reason, "bad_image")
			host.on_message({ action = "pick_parameter", target = "open_url", value = "old" })
			helpers.assert_eq(pushed[#pushed].name, "onParameterPicked")
			helpers.assert_eq(pushed[#pushed].payload, { target = "open_url", value = "open_url after old" })
			local count = #pushed
			host.on_message({ action = "pick_parameter", target = "select_all", value = "" })
			host.on_message({ action = "pick_parameter", target = "open_url" })
			helpers.assert_eq(#pushed, count, "an action without a value asks nothing")
			host.on_message({ action = "close" })
			helpers.assert_eq(closed, true)
		end)

		helpers.it("workflows: a workflow created after « New workflow… » is bound once (workflow-create-and-bind)", function()
			local EditorHost = require("shortcuts.engine.workflows.editor_host")
			local owner, world = harness(catalogue, vocabulary, {})
			world.files["/cfg/workflows.json"] = file_of({ { kind = "notify", text = "old" } })
			local host = EditorHost.new({
				workflows = { owner = function() return owner end },
				push = function() end,
				translate = function(key) return key end,
				action_ids = function() return {} end,
				parameter_kind = function() return nil end,
				pick_parameter = function() end,
				menu_items = function() return {} end,
				save_path = function() return nil end,
				open_path = function() return nil end,
				read_file = function() return nil end,
				write_file = function() return true end,
				close = function() end,
			})
			local bound = {}
			host.watch_creation(function(id) bound[#bound + 1] = id end)
			local same = Json.decode_lossless(file_of({ { kind = "notify", text = "edited" } }))
			host.on_message({ action = "save", doc = same })
			helpers.assert_eq(#bound, 0, "editing an existing workflow binds nothing")
			local added = Json.decode_lossless('{"schema_version":1,"workflows":['
				.. '{"id":"wf_1","name":"Mine","origin":"local","steps":[]},'
				.. '{"id":"wf_new","name":"New","origin":"local","steps":[]}]}')
			host.on_message({ action = "save", doc = added })
			helpers.assert_eq(table.concat(bound, ","), "wf_new", "the new workflow is bound")
			host.on_message({ action = "save", doc = added })
			helpers.assert_eq(#bound, 1, "once")
			local invalid = Json.decode_lossless('{"schema_version":1,"workflows":[{"id":"wf_x","name":"","origin":"local","steps":[]}]}')
			host.watch_creation(function(id) bound[#bound + 1] = id end)
			host.on_message({ action = "save", doc = invalid })
			helpers.assert_eq(#bound, 1, "a refused save binds nothing")
		end)
	end)
end

return M
