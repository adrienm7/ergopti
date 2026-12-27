--- _shared/tests/lua/workflows/workflow_editor_host_log_contract.lua

--- ==============================================================================
--- MODULE: User Workflows Editor Host Log Contract
--- DESCRIPTION:
--- What the log says about each thing the « Workflows personnalisés… » window
--- does or refuses, on the macOS and Linux runtimes: it is what a user sends
--- with a report when a save, an import or a run went wrong.
---
--- ROOT CAUSE ENCODED:
--- A refusal without its line in the log cannot be told from a click that
--- never reached the driver.
--- ==============================================================================

local Json = require("core.text.engine.json")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")

local M = {}

local HOST_MODULE = "shortcuts.engine.workflows.editor_host"
local LOGGER_MODULE = "core.logger.engine.shim"
local TAG = "workflows.editor"

--- @param shared_path function
--- @param relative string
--- @return table
local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- Loads the host over a recording logger.
--- @return table module, table lines Each « LEVEL text » of the host's own tag.
local function load_host()
	local previous_logger, previous_host = package.loaded[LOGGER_MODULE], package.loaded[HOST_MODULE]
	local lines = {}
	local function record(level)
		return function(tag, format, ...)
			local prefix = tag == TAG and level or (level .. " " .. tostring(tag))
			lines[#lines + 1] = prefix .. " " .. string.format(format, ...)
		end
	end
	package.loaded[LOGGER_MODULE] = setmetatable({ info = record("INFO"), warn = record("WARNING"),
		error = record("ERROR") }, { __index = function() return function() end end })
	package.loaded[HOST_MODULE] = nil
	local module = require(HOST_MODULE)
	package.loaded[LOGGER_MODULE], package.loaded[HOST_MODULE] = previous_logger, previous_host
	return module, lines
end

--- @param steps table
--- @param id string|nil
--- @return table doc One document of one workflow.
local function doc_of(steps, id)
	return { schema_version = 1, workflows = Json.array({
		{ id = id or "wf_1", name = "Mine", origin = "local", steps = Json.array(steps) } }) }
end

local NOTIFY = { kind = "notify", text = "hi" }
local BROKEN = { kind = "notify", text = "" }

--- @param helpers table
--- @param shared_path function
--- @return function open(files, ports) -> window { send, lines, host }
local function opener(helpers, shared_path)
	local catalogue = load_json(shared_path, "shortcuts/data/workflows/steps.json")
	local vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json")
	return function(files, overrides)
		local EditorHost, lines = load_host()
		local owner = OwnerContract.harness(catalogue, vocabulary, files or {})
		local pushed = {}
		local ports = {
			workflows = { owner = function() return owner end },
			push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
			translate = function(key) return key end,
			action_ids = function() return {} end,
			parameter_kind = function() return nil end,
			pick_parameter = function() end,
			menu_items = function() return {} end,
			save_path = function() return "/out/x.json" end,
			open_path = function() return "/in/x" end,
			read_file = function() return nil end,
			write_file = function() return true end,
			close = function() end,
		}
		for name, port in pairs(overrides or {}) do ports[name] = port end
		local window = { host = EditorHost.new(ports), lines = lines, pushed = pushed }
		-- The message goes in the form the host reads: JSON text, or the decoded object.
		local probe = {}
		local probe_ports = setmetatable({ push = function() probe[#probe + 1] = true end }, { __index = ports })
		load_host().new(probe_ports).on_message('{"action":"ready"}')
		function window.send(message)
			window.host.on_message(#probe > 0 and Json.encode(message) or message)
		end
		--- Expects these log lines, and no other, since the last call.
		function window.logged(...)
			helpers.assert_eq(lines, { ... })
			for index = #lines, 1, -1 do lines[index] = nil end
		end
		return window
	end
end

--- Saves, approvals and the waiting binding.
local function register_edits(helpers, open)
	helpers.describe("workflows: editor host log of edits", function()
		helpers.it("workflows: a broken file, a save and a refused save are logged", function()
			local window = open({ ["/cfg/workflows.json"] = "{" })
			window.send({ action = "ready" })
			window.logged("ERROR workflows.json is invalid (not_object at ): the editor opens empty.")
			window.send({ action = "save", doc = doc_of({ BROKEN }) })
			window.logged("WARNING The editor's workflows were refused (bad_text at /workflows/0/steps/0/text).")
			window.send({ action = "save", doc = doc_of({ NOTIFY }) })
			window.logged("INFO Saved 1 workflow(s) from the editor.")
			window.send({ action = "ready" })
			window.logged()
		end)

		helpers.it("workflows: the binding that waits for a new workflow is followed", function()
			local window = open()
			window.host.watch_creation(function() end)
			window.logged()
			window.host.watch_creation(function() end)
			window.logged("INFO A newer « New workflow » request replaces the waiting one.")
			window.send({ action = "save", doc = doc_of({ NOTIFY }, "fresh") })
			window.logged("INFO Saved 1 workflow(s) from the editor.",
				"INFO The new workflow fresh is bound where it was asked for.")
		end)

		helpers.it("workflows: an approval is logged and answers the page", function()
			local window = open()
			window.send({ action = "approve_shell", doc = doc_of({ { kind = "shell", command = "echo a" } }), id = "wf_1" })
			window.logged("INFO The user approved the commands and programs of workflow wf_1.")
			helpers.assert_eq(window.pushed, { { name = "onSaved", payload = { ok = true, approved = { wf_1 = true } } } })
		end)

		helpers.it("workflows: a test run of a workflow the page does not hold only ends it", function()
			local window = open()
			window.send({ action = "test_run", doc = doc_of({ NOTIFY }), id = "other" })
			helpers.assert_eq(window.pushed, { { name = "onRunEnd", payload = { op = "failed", reason = "step_failed" } } })
		end)
	end)
end

--- Files, picks and messages the host refuses.
local function register_files(helpers, open)
	helpers.describe("workflows: editor host log of files and messages", function()
		helpers.it("workflows: an export is counted, an unwritten one is an error", function()
			local written = false
			local window = open({}, { write_file = function() return written end })
			window.send({ action = "export", doc = doc_of({ NOTIFY }) })
			window.logged("ERROR The workflow export could not be written.")
			written = true
			window.send({ action = "export", doc = doc_of({ NOTIFY }) })
			window.logged("INFO Exported 1 workflow(s).")
		end)

		helpers.it("workflows: an import is counted and a picked file that is no PNG noted", function()
			local content = Json.encode(doc_of({ NOTIFY }))
			local window = open({}, { read_file = function() return content end })
			window.send({ action = "import" })
			window.logged("INFO Imported 1 workflow(s); their commands and programs wait for an approval.")
			window.send({ action = "pick_image" })
			window.logged("WARNING The picked image is not a PNG file.")
		end)

		helpers.it("workflows: a value no action takes, and a message without a known action, are noted", function()
			local window = open()
			window.send({ action = "pick_parameter", target = "select_all", value = "" })
			window.logged("WARNING The workflow editor asked for a value no action takes.")
			window.send({})
			window.send({ action = 3 })
			window.logged("WARNING The workflow editor sent a message without an action.",
				"WARNING The workflow editor sent a message without an action.")
			window.send({ action = "nope" })
			window.logged("WARNING The workflow editor sent an unknown action 'nope'.")
		end)
	end)
end

--- Registers the log checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local open = opener(helpers, shared_path)
	register_edits(helpers, open)
	register_files(helpers, open)
end

return M
