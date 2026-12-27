--- _shared/tests/lua/workflows/workflow_editor_host_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflows Editor Host Edges Contract
--- DESCRIPTION:
--- What the « Workflows personnalisés… » window gets when the workflow file is
--- broken, a dialog is canceled, a write fails, a picked file is unfit or the
--- page sends something unexpected, and that every text the page asks for has
--- a translation, on the macOS and Linux runtimes.
---
--- ROOT CAUSE ENCODED:
--- A refusal the host swallows leaves the user with a window that looks saved,
--- imported or exported when nothing happened.
--- ==============================================================================

local Json = require("core.text.engine.json")
local EditorHost = require("shortcuts.engine.workflows.editor_host")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")

local M = {}

local PNG_HEAD = "\137PNG\r\n\26\n"
local PORTS = { "translate", "action_ids", "parameter_kind", "pick_parameter", "menu_items", "save_path",
	"open_path", "read_file", "write_file", "close" }

--- @param shared_path function
--- @param relative string
--- @return table
local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- The ports of a window whose dialogs answer nothing.
local function quiet_ports(owner, pushed)
	return {
		workflows = { owner = function() return owner end },
		push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
		translate = function(key) return "<" .. key .. ">" end,
		action_ids = function() return { "open_url" } end,
		parameter_kind = function(id) return id == "open_url" and "url" or nil end,
		pick_parameter = function() end,
		menu_items = function() return {} end,
		save_path = function() return nil end,
		open_path = function() return nil end,
		read_file = function() return nil end,
		write_file = function() return true end,
		close = function() end,
	}
end

--- @param steps table
--- @param id string
--- @return table workflow
local function workflow_of(steps, id)
	return { id = id or "wf_1", name = "Mine", origin = "local", steps = Json.array(steps) }
end

--- @return table doc
local function doc_of(...)
	return { schema_version = 1, workflows = Json.array({ ... }) }
end

local SHELL = { kind = "shell", command = "echo a" }
local NOTIFY = { kind = "notify", text = "hi" }
local WAIT = { kind = "wait", duration_ms = 5 }

--- The shared fixtures: one window over an in-memory config folder.
local function fixture_of(helpers, shared_path)
	local catalogue = load_json(shared_path, "shortcuts/data/workflows/steps.json")
	local vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json")
	local fixture = { catalogue = catalogue }
	local reads_text

	--- Whether the host reads a message as JSON text, asked of a throwaway window so
	--- that these cases hold whichever form a driver's bridge delivers.
	local function takes_text()
		if reads_text == nil then
			local pushed = {}
			local owner = OwnerContract.harness(catalogue, vocabulary, {})
			EditorHost.new(quiet_ports(owner, pushed)).on_message('{"action":"ready"}')
			reads_text = #pushed > 0
		end
		return reads_text
	end

	--- @param options table|nil { files, ports, effects, catalogue }
	--- @return table window { host, world, pushed, ports, owner }
	function fixture.open(options)
		options = options or {}
		local owner, world = OwnerContract.harness(catalogue, vocabulary, options.files or {}, options.effects)
		if options.catalogue then
			owner = setmetatable({ catalogue = function() return options.catalogue end }, { __index = owner })
		end
		local pushed = {}
		local ports = quiet_ports(owner, pushed)
		for name, port in pairs(options.ports or {}) do ports[name] = port end
		local window = { world = world, pushed = pushed, ports = ports, owner = owner, host = EditorHost.new(ports) }
		function window.send(message)
			window.host.on_message(takes_text() and Json.encode(message) or message)
		end
		function window.last(name)
			local entry = pushed[#pushed]
			helpers.assert_true(entry ~= nil, "nothing was pushed")
			helpers.assert_eq(entry.name, name)
			return entry.payload
		end
		return window
	end

	return fixture
end

--- The first data of the window and its texts.
local function register_ready(helpers, fixture, shared_path)
	local catalogue = fixture.catalogue

	helpers.describe("workflows: editor host first data", function()
		helpers.it("workflows: the window has the id, bridge and export name the drivers open it by", function()
			local apps = load_json(shared_path, "ui/apps.manifest.json")
			helpers.assert_eq(EditorHost.APP_ID, "user_workflows")
			helpers.assert_true(apps.apps[EditorHost.APP_ID] ~= nil, "the app is in the manifest")
			helpers.assert_eq(EditorHost.BRIDGE, "hsWorkflows")
			helpers.assert_eq(EditorHost.EXPORT_FILE_NAME, "workflows.json")
		end)

		helpers.it("workflows: every text the page asks for is translated, once each and sorted", function()
			local locale = load_json(shared_path, "core/i18n/data/locales/en.json")
			local keys = EditorHost.string_keys(catalogue)
			local offered, sorted = {}, {}
			for index, key in ipairs(keys) do
				helpers.assert_true(type(locale[key]) == "string", key .. " has no English text")
				helpers.assert_eq(offered[key], nil, key .. " is offered twice")
				offered[key], sorted[index] = true, key
			end
			table.sort(sorted)
			helpers.assert_eq(keys, sorted)
			for key in pairs(locale) do
				if key:match("^workflows%.editor%.") or key:match("^workflows%.refusal%.")
					or key:match("^workflows%.reason%.") or key:match("^workflows%.step%.") then
					helpers.assert_true(offered[key], key .. " is never given to the page")
				end
			end
		end)

		helpers.it("workflows: a step, field or value of the catalogue has its label offered", function()
			local offered = {}
			for _, key in ipairs(EditorHost.string_keys(catalogue)) do offered[key] = true end
			for _, key in ipairs({ "workflows.field.type", "workflows.field.combo", "workflows.value.app",
				"workflows.value.image", "workflows.field.image", "workflows.value.visible", "workflows.field.target",
				"workflows.value.matches", "workflows.field.op", "workflows.value.starts_with", "workflows.step.shell",
				"workflows.refusal.not_object", "workflows.reason.aborted" }) do
				helpers.assert_true(offered[key], key)
			end
		end)

	end)
end

--- The ports a window needs and what it opens on.
local function register_opening(helpers, fixture)
	local catalogue = fixture.catalogue

	helpers.describe("workflows: editor host opening", function()
		helpers.it("workflows: a window needs the workflow module and every port", function()
			local window = fixture.open()
			local function refused(ports, text)
				local ok, err = pcall(EditorHost.new, ports)
				helpers.assert_eq(ok, false, text)
				helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, tostring(err))
			end
			local module_text = "a workflow editor host needs the workflow module and a push port"
			refused(nil, module_text)
			for _, name in ipairs({ "workflows", "push" }) do
				local ports = quiet_ports(window.owner, {})
				ports[name] = nil
				refused(ports, module_text)
			end
			for _, name in ipairs(PORTS) do
				local ports = quiet_ports(window.owner, {})
				ports[name] = nil
				refused(ports, "a workflow editor host needs the port " .. name)
			end
		end)

		helpers.it("workflows: a new config opens on an empty list with every text and the timing bound", function()
			local window = fixture.open()
			window.send({ action = "ready" })
			local data = window.last("initData")
			helpers.assert_eq(data.doc.schema_version, 1)
			helpers.assert_eq(#data.doc.workflows, 0)
			helpers.assert_eq(data.approved, {})
			helpers.assert_eq(data.timings, { wait_max_ms = require("shortcuts.engine.workflows.runner")
				.registry_timeouts().wait_max_ms })
			helpers.assert_true(data.vocabulary ~= nil and data.vocabulary.modifiers ~= nil)
			helpers.assert_eq(data.actions, { { id = "open_url", label = "<sg_actions.open_url>", parameter = "url" } })
			for _, key in ipairs(EditorHost.string_keys(catalogue)) do
				helpers.assert_eq(data.strings[key], "<" .. key .. ">")
			end
		end)

		helpers.it("workflows: the window shows which commands are approved", function()
			local doc = doc_of(workflow_of({ SHELL }, "asked"), workflow_of({ NOTIFY }, "plain"),
				workflow_of({ { kind = "shell", command = "echo b" } }, "yes"))
			local window = fixture.open({ files = { ["/cfg/workflows.json"] = Json.encode(doc) } })
			window.send({ action = "approve_shell", doc = doc, id = "yes" })
			window.send({ action = "ready" })
			local data = window.last("initData")
			helpers.assert_eq(data.approved, { asked = false, plain = false, yes = true })
			helpers.assert_eq(#data.doc.workflows, 3)
		end)

		helpers.it("workflows: a broken file opens empty and says why", function()
			local window = fixture.open({ files = { ["/cfg/workflows.json"] = "{" } })
			window.send({ action = "ready" })
			helpers.assert_eq(window.pushed[1].name, "initData")
			helpers.assert_eq(#window.pushed[1].payload.doc.workflows, 0)
			helpers.assert_eq(window.pushed[1].payload.approved, {})
			helpers.assert_eq(window.last("onSaved"), { ok = false, reason = "not_object", path = "" })
		end)
	end)
end

--- Saves, test runs and approvals.
local function register_edits(helpers, fixture)
	helpers.describe("workflows: editor host saves and runs", function()
		helpers.it("workflows: a save answers the approvals, a refused one its place", function()
			local window = fixture.open()
			window.send({ action = "save", doc = doc_of(workflow_of({ SHELL })) })
			helpers.assert_eq(window.last("onSaved"), { ok = true, approved = { wf_1 = false } })
			window.send({ action = "save", doc = doc_of(workflow_of({ { kind = "notify", text = "" } })) })
			helpers.assert_eq(window.last("onSaved"),
				{ ok = false, reason = "bad_text", path = "/workflows/0/steps/0/text" })
			helpers.assert_true(window.world.files["/cfg/workflows.json"]:find("echo a", 1, true) ~= nil,
				"a refused save writes nothing")
		end)

		helpers.it("workflows: a test run reports its steps and end", function()
			local window = fixture.open({ effects = { notify = function(_, done) done(false, nil) end } })
			window.send({ action = "test_run", doc = doc_of(workflow_of({ NOTIFY })), id = "wf_1" })
			helpers.assert_eq(window.pushed[1], { name = "onRunStep", payload = { path = "1" } })
			local ended = window.last("onRunEnd")
			helpers.assert_eq(ended.op, "failed")
			helpers.assert_eq(ended.reason, "step_failed")
			helpers.assert_eq(ended.path, "1")
			helpers.assert_eq(ended.kind, "notify")
		end)

		helpers.it("workflows: a test run that cannot start ends as failed with its cause", function()
			local window = fixture.open()
			for _, doc in ipairs({ doc_of(workflow_of({ NOTIFY }, "other")), {}, false }) do
				window.send({ action = "test_run", doc = doc or nil, id = "wf_1" })
				helpers.assert_eq(window.last("onRunEnd"), { op = "failed", reason = "step_failed" })
			end
			local before = #window.pushed
			window.send({ action = "test_run", doc = doc_of(workflow_of({ { kind = "notify", text = "" } })), id = "wf_1" })
			helpers.assert_eq(window.pushed[before + 1],
				{ name = "onSaved", payload = { ok = false, reason = "bad_text", path = "/steps/0/text" } })
			helpers.assert_eq(window.last("onRunEnd"), { op = "failed", reason = "step_failed" })
			helpers.assert_eq(#window.pushed, before + 2)
		end)

		helpers.it("workflows: a second run of a running workflow is refused, Stop and Close end it", function()
			for _, stop in ipairs({ "stop", "close" }) do
				local closed = 0
				local window = fixture.open({ ports = { close = function() closed = closed + 1 end } })
				local doc = doc_of(workflow_of({ WAIT, NOTIFY }))
				window.send({ action = "test_run", doc = doc, id = "wf_1" })
				window.send({ action = "test_run", doc = doc, id = "wf_1" })
				helpers.assert_eq(window.last("onRunEnd"), { op = "failed", reason = "already_running" })
				window.send({ action = stop })
				helpers.assert_eq(window.last("onRunEnd").op, "aborted")
				helpers.assert_eq(window.owner.is_running(), false)
				helpers.assert_eq(closed, stop == "close" and 1 or 0)
			end
		end)

		helpers.it("workflows: only a workflow that runs commands can be approved", function()
			local window = fixture.open()
			window.send({ action = "approve_shell", doc = doc_of(workflow_of({ NOTIFY })), id = "wf_1" })
			window.send({ action = "approve_shell", doc = doc_of(workflow_of({ SHELL })), id = "missing" })
			window.send({ action = "approve_shell", id = "wf_1" })
			helpers.assert_eq(#window.pushed, 0)
			helpers.assert_eq(window.world.files["/cfg/workflow_approvals.json"], nil)
		end)
	end)
end

--- Exports, imports and picked files.
local function register_files(helpers, fixture)
	local doc = doc_of(workflow_of({ NOTIFY }))

	helpers.describe("workflows: editor host files", function()
		helpers.it("workflows: an export writes the document to the chosen file", function()
			local written, proposed = {}, nil
			local window = fixture.open({ ports = {
				save_path = function(name) proposed = name; return "/out/x.json" end,
				write_file = function(path, text) written[path] = text; return true end,
			} })
			window.send({ action = "export", doc = doc })
			helpers.assert_eq(proposed, "workflows.json")
			helpers.assert_eq(written["/out/x.json"], Json.encode(doc))
			helpers.assert_eq(#window.pushed, 0)
		end)

		helpers.it("workflows: an export refused, canceled or unwritten says so or writes nothing", function()
			local writes, target = 0, nil
			local window = fixture.open({ ports = {
				save_path = function() return target end,
				write_file = function() writes = writes + 1; return false end,
			} })
			window.send({ action = "export", doc = doc })
			helpers.assert_eq({ writes, #window.pushed }, { 0, 0 })
			target = "/out/x.json"
			window.send({ action = "export", doc = doc_of(workflow_of({ { kind = "notify", text = "" } })) })
			helpers.assert_eq(window.last("onSaved"),
				{ ok = false, reason = "bad_text", path = "/workflows/0/steps/0/text" })
			helpers.assert_eq(writes, 0)
			window.send({ action = "export", doc = doc })
			helpers.assert_eq(window.last("onSaved"), { ok = false, reason = "bad_type", path = "/" })
		end)

		helpers.it("workflows: a canceled import reads nothing, an unfit file is refused", function()
			local reads, target, content, kinds = 0, nil, nil, {}
			local window = fixture.open({ ports = {
				open_path = function(kind) kinds[#kinds + 1] = kind; return target end,
				read_file = function() reads = reads + 1; return content end,
			} })
			window.send({ action = "import" })
			helpers.assert_eq({ reads, #window.pushed, kinds[1] }, { 0, 0, "workflows" })
			target = "/in/a.json"
			for _, text in ipairs({ false, "{" }) do
				content = text or nil
				window.send({ action = "import" })
				helpers.assert_eq(window.last("onImported"), { ok = false, reason = "not_object", path = "/" })
			end
			content = Json.encode(doc_of(workflow_of({ { kind = "notify", text = "" } })))
			window.send({ action = "import" })
			helpers.assert_eq(window.last("onImported"),
				{ ok = false, reason = "bad_text", path = "/workflows/0/steps/0/text" })
		end)

		helpers.it("workflows: every imported workflow is stamped as imported", function()
			local content = Json.encode(doc_of(workflow_of({ SHELL }, "a"), workflow_of({ NOTIFY }, "b")))
			local window = fixture.open({ ports = {
				open_path = function() return "/in/a.json" end,
				read_file = function() return content end,
			} })
			window.send({ action = "import" })
			local imported = window.last("onImported")
			helpers.assert_eq(imported.ok, true)
			helpers.assert_eq({ imported.workflows[1].origin, imported.workflows[2].origin }, { "import", "import" })
		end)
	end)
end

--- Images, action values and unexpected messages.
local function register_messages(helpers, fixture)
	--- A window whose picked file is path holding bytes.
	local function picking(path, bytes, catalogue)
		local kinds = {}
		local window = fixture.open({ catalogue = catalogue, ports = {
			open_path = function(kind) kinds[#kinds + 1] = kind; return path end,
			read_file = function() return bytes end,
		} })
		window.send({ action = "pick_image" })
		return window, kinds
	end

	helpers.describe("workflows: editor host images and messages", function()
		helpers.it("workflows: a picked image is offered under its file name without the extension", function()
			for path, name in pairs({ ["/in/shot.png"] = "shot", ["/in/Shot.PnG"] = "Shot",
				["/in/a.png.bak"] = "a.png.bak", ["/"] = "image" }) do
				local window, kinds = picking(path, PNG_HEAD)
				local payload = window.last("onImagePicked")
				helpers.assert_eq({ payload.ok, payload.name, kinds[1] }, { true, name, "png" }, path)
				helpers.assert_eq(payload.data, require("core.lifecycle.engine.compat.base64").encode(PNG_HEAD))
			end
		end)

		helpers.it("workflows: an image that is no PNG or too large is refused, a cancel says nothing", function()
			for _, bytes in ipairs({ false, "GIF89a", PNG_HEAD:sub(1, 7), "x" .. PNG_HEAD }) do
				local window = picking("/in/a.png", bytes or nil)
				helpers.assert_eq(window.last("onImagePicked"), { ok = false, reason = "bad_image" })
			end
			local encoded = require("core.lifecycle.engine.compat.base64").encode(PNG_HEAD)
			for limit, ok in pairs({ [#encoded] = true, [#encoded - 1] = false }) do
				local limits = {}
				for key, value in pairs(fixture.catalogue.limits) do limits[key] = value end
				limits.image_base64_bytes = limit
				local copy = {}
				for key, value in pairs(fixture.catalogue) do copy[key] = value end
				copy.limits = limits
				local payload = picking("/in/a.png", PNG_HEAD, copy).last("onImagePicked")
				helpers.assert_eq(payload.ok, ok)
				if not ok then helpers.assert_eq(payload.reason, "too_long") end
			end
			local window = picking(nil, PNG_HEAD)
			helpers.assert_eq(#window.pushed, 0)
		end)

		helpers.it("workflows: a value is asked only for an action that takes one", function()
			local asked = {}
			local window = fixture.open({ ports = { pick_parameter = function(id, value, done)
				asked[#asked + 1] = { id, value }
				done("new")
			end } })
			for _, message in ipairs({ { target = 1, value = "" }, { target = "open_url", value = 2 },
				{ target = "select_all", value = "" }, { value = "" } }) do
				message.action = "pick_parameter"
				window.send(message)
			end
			helpers.assert_eq({ #asked, #window.pushed }, { 0, 0 })
			window.send({ action = "pick_parameter", target = "open_url", value = "" })
			helpers.assert_eq(asked, { { "open_url", "" } })
			helpers.assert_eq(window.last("onParameterPicked"), { target = "open_url", value = "new" })
		end)

		helpers.it("workflows: a message without a known action changes nothing", function()
			local closed = false
			local window = fixture.open({ ports = { close = function() closed = true end } })
			window.send({})
			window.send({ action = 3 })
			window.send({ action = "nope" })
			helpers.assert_eq({ #window.pushed, closed, next(window.world.files) }, { 0, false, nil })
		end)
	end)
end

--- The binding that waits for a workflow created in the window.
local function register_creation(helpers, fixture)
	local old = workflow_of({ NOTIFY }, "old")
	local new = workflow_of({ NOTIFY }, "new")

	helpers.describe("workflows: editor host creation", function()
		helpers.it("workflows: a creation watch needs its callback", function()
			local window = fixture.open()
			local ok, err = pcall(window.host.watch_creation, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("a creation watch needs its callback", 1, true) ~= nil, tostring(err))
		end)

		helpers.it("workflows: the latest waiting binding gets the new workflow, once", function()
			local window = fixture.open({ files = { ["/cfg/workflows.json"] = Json.encode(doc_of(old)) } })
			local bound = {}
			window.host.watch_creation(function(id) bound[#bound + 1] = "first " .. id end)
			window.host.watch_creation(function(id) bound[#bound + 1] = "second " .. id end)
			window.send({ action = "save", doc = doc_of(old) })
			helpers.assert_eq(bound, {})
			window.send({ action = "save", doc = doc_of(old, new, workflow_of({}, "also")) })
			helpers.assert_eq(bound, { "second new" })
			window.send({ action = "save", doc = doc_of(old, new, workflow_of({}, "later")) })
			helpers.assert_eq(bound, { "second new" })
		end)

		helpers.it("workflows: with a broken file every saved workflow is new", function()
			local window = fixture.open({ files = { ["/cfg/workflows.json"] = "{" } })
			local bound = {}
			window.host.watch_creation(function(id) bound[#bound + 1] = id end)
			window.send({ action = "save", doc = doc_of(old) })
			helpers.assert_eq(bound, { "old" })
		end)
	end)
end

--- Registers the edge checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local fixture = fixture_of(helpers, shared_path)
	register_ready(helpers, fixture, shared_path)
	register_opening(helpers, fixture)
	register_edits(helpers, fixture)
	register_files(helpers, fixture)
	register_messages(helpers, fixture)
	register_creation(helpers, fixture)
end

return M
