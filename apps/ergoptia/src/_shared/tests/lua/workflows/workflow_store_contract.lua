--- _shared/tests/lua/workflows/workflow_store_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Store Contract
--- DESCRIPTION:
--- Holds the shared store, on the macOS and Linux runtimes, to what the user's
--- files answer: an absent file, a file too large or not JSON, the choices in
--- file order, a refused save, and every way an approvals file can be wrong.
---
--- ROOT CAUSE ENCODED:
--- An approvals file read without checking would let a shell command of an
--- imported workflow run on a value nobody approved.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")
local Store = require("shortcuts.engine.workflows.store")

local M = {}

local DIGEST = string.rep("a", 64)
local APPROVALS = "/cfg/workflow_approvals.json"
local WORKFLOWS = "/cfg/workflows.json"

local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- A store over an in-memory config folder.
local function harness(catalogue, vocabulary, files)
	local world = { files = files or {}, writes = 0 }
	world.ports = {
		path = function(name) return "/cfg/" .. name end,
		read = function(path) return world.files[path] end,
		write = function(path, text) world.writes = world.writes + 1; world.files[path] = text end,
		catalogue = catalogue,
		context = { vocabulary = vocabulary, timings = { wait_max_ms = 600000 } },
	}
	return Store.new(world.ports), world
end

local function document(...)
	local workflows = {}
	for index, name in ipairs({ ... }) do
		workflows[index] = { id = name, name = "Name of " .. name, origin = "local", steps = Json.array({}) }
	end
	return Json.encode({ schema_version = 1, workflows = Json.array(workflows) })
end

local function approvals(id, digest)
	return '{"schema_version":1,"approvals":{"' .. id .. '":"' .. digest .. '"}}'
end

local function raises(helpers, call, says, row)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, row)
	helpers.assert_true(tostring(message):find(says, 1, true) ~= nil, tostring(message))
end

--- Registers the workflow file checks.
local function register_file(helpers, catalogue, vocabulary)
	helpers.it("workflows: the files have their fixed names", function()
		helpers.assert_eq(Store.WORKFLOWS_FILE, "workflows.json")
		helpers.assert_eq(Store.APPROVALS_FILE, "workflow_approvals.json")
		helpers.assert_eq(Store.APPROVALS_VERSION, 1)
	end)

	helpers.it("workflows: an absent file is an empty list of the current version", function()
		local store = harness(catalogue, vocabulary)
		local doc, refusal = store.load()
		helpers.assert_nil(refusal)
		helpers.assert_eq(doc.schema_version, catalogue.schema_version)
		helpers.assert_eq(#doc.workflows, 0)
		helpers.assert_true(Json.is_array(doc.workflows))
		helpers.assert_eq(store.choices(), {})
		helpers.assert_nil(store.find("a"))
	end)

	helpers.it("workflows: a file over the size limit or not JSON is refused with its reason", function()
		local text = document("a")
		local limits = {}
		for key, value in pairs(catalogue.limits) do limits[key] = value end
		limits.file_bytes = #text
		local small = {}
		for key, value in pairs(catalogue) do small[key] = value end
		small.limits = limits
		local store, world = harness(small, vocabulary, { [WORKFLOWS] = text })
		helpers.assert_eq(store.load().workflows[1].id, "a", "a file of exactly the limit is read")
		world.files[WORKFLOWS] = text .. " "
		local doc, refusal = store.load()
		helpers.assert_nil(doc)
		helpers.assert_eq(refusal, { reason = "too_long", path = "" })
		for _, bad in ipairs({ "{", "", "null" }) do
			world.files[WORKFLOWS] = bad
			doc, refusal = store.load()
			helpers.assert_nil(doc, bad)
			helpers.assert_eq(refusal, { reason = "not_object", path = "" }, bad)
		end
		world.files[WORKFLOWS] = '{"schema_version":1,"workflows":[{"id":"a"}]}'
		doc, refusal = store.load()
		helpers.assert_nil(doc)
		helpers.assert_eq(refusal, { reason = "missing_field", path = "/workflows/0/name" })
		local found, why = store.find("a")
		helpers.assert_nil(found)
		helpers.assert_eq(why.reason, "missing_field")
		local choices, choices_why = store.choices()
		helpers.assert_nil(choices)
		helpers.assert_eq(choices_why.path, "/workflows/0/name")
	end)

	helpers.it("workflows: a workflow is found by its id, and the choices keep the file order", function()
		local store = harness(catalogue, vocabulary, { [WORKFLOWS] = document("b", "a") })
		helpers.assert_eq(store.find("a").name, "Name of a")
		helpers.assert_nil(store.find("c"))
		helpers.assert_eq(store.choices(), { { value = "b", label = "Name of b" }, { value = "a", label = "Name of a" } })
	end)

	helpers.it("workflows: a save is checked first, and writes what was given", function()
		local store, world = harness(catalogue, vocabulary)
		local saved, refusal = store.save(Json.decode_lossless('{"schema_version":1,"workflows":[{"id":"a"}]}'))
		helpers.assert_eq(saved, false)
		helpers.assert_eq(refusal, { reason = "missing_field", path = "/workflows/0/name" })
		helpers.assert_eq(world.writes, 0)
		saved, refusal = store.save(Json.decode_lossless(document("a")))
		helpers.assert_eq(saved, true)
		helpers.assert_nil(refusal)
		helpers.assert_eq(store.find("a").name, "Name of a")
	end)
end

--- Registers the approvals checks.
local function register_approvals(helpers, catalogue, vocabulary)
	helpers.it("workflows: an approvals file in any other shape is refused", function()
		local id64 = string.rep("i", 64)
		local BAD = {
			"{", "null", "1", "[]", '"x"',
			'{"schema_version":1,"approvals":{},"extra":1}',
			'{"schema_version":2,"approvals":{}}', '{"approvals":{}}',
			'{"schema_version":1}', '{"schema_version":1,"approvals":"x"}', '{"schema_version":1,"approvals":[]}',
			'{"schema_version":1,"approvals":["' .. DIGEST .. '"]}',
			approvals("a b", DIGEST), approvals("", DIGEST), approvals(id64 .. "i", DIGEST),
			approvals("a", DIGEST:sub(2)), approvals("a", DIGEST .. "a"), approvals("a", "g" .. DIGEST:sub(2)),
			'{"schema_version":1,"approvals":{"a":1}}',
		}
		for _, text in ipairs(BAD) do
			local store, world = harness(catalogue, vocabulary, { [APPROVALS] = text })
			local says = "workflows.store: workflow_approvals.json is not a valid approvals file"
			raises(helpers, function() return store.approval("a") end, says, text)
			raises(helpers, function() store.approve("a", DIGEST) end, says, text)
			helpers.assert_eq(world.writes, 0, text)
		end
	end)

	helpers.it("workflows: the approvals a file holds are read back, ids of every allowed shape", function()
		for _, id in ipairs({ "a", "A_b-9", string.rep("i", 64) }) do
			local store = harness(catalogue, vocabulary, { [APPROVALS] = approvals(id, DIGEST) })
			helpers.assert_eq(store.approval(id), DIGEST, id)
			helpers.assert_nil(store.approval("other"))
		end
		local store = harness(catalogue, vocabulary, { [APPROVALS] = approvals("a", DIGEST:upper()) })
		helpers.assert_eq(store.approval("a"), DIGEST:upper())
	end)

	helpers.it("workflows: an approval is added beside the others", function()
		local store, world = harness(catalogue, vocabulary)
		helpers.assert_nil(store.approval("a"))
		store.approve("a", DIGEST)
		store.approve("b", DIGEST:upper())
		helpers.assert_eq(Json.decode(world.files[APPROVALS]),
			{ schema_version = 1, approvals = { a = DIGEST, b = DIGEST:upper() } })
	end)

	helpers.it("workflows: only a shell digest can be approved", function()
		local store, world = harness(catalogue, vocabulary)
		for _, digest in ipairs({ false, 5, DIGEST:sub(2), DIGEST .. "a", "g" .. DIGEST:sub(2) }) do
			raises(helpers, function() store.approve("a", digest) end, "a workflow approval needs a shell digest",
				tostring(digest))
		end
		raises(helpers, function() store.approve("a", nil) end, "a workflow approval needs a shell digest", "nil")
		helpers.assert_eq(world.writes, 0)
	end)

	helpers.it("workflows: a store refuses to start without each port, and says which", function()
		local _, world = harness(catalogue, vocabulary)
		raises(helpers, function() Store.new(nil) end, "a workflow store needs its ports", "nil")
		for _, name in ipairs({ "path", "read", "write", "catalogue", "context" }) do
			local ports = {}
			for key, value in pairs(world.ports) do ports[key] = value end
			ports[name] = nil
			local says = (name == "catalogue" or name == "context")
				and "a workflow store needs the catalogue and the check context" or "a workflow store needs the port " .. name
			raises(helpers, function() Store.new(ports) end, says, name)
		end
	end)
end

--- Registers the store checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local catalogue = load_json(shared_path, Model.CATALOGUE_PATH)
	local vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json")
	helpers.describe("workflows: store", function()
		register_file(helpers, catalogue, vocabulary)
		register_approvals(helpers, catalogue, vocabulary)
	end)
end

return M
