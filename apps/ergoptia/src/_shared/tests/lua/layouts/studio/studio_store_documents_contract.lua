--- _shared/tests/lua/layouts/studio/studio_store_documents_contract.lua

--- ==============================================================================
--- MODULE: Studio Store Documents Contract
--- DESCRIPTION:
--- The fingering profile and the editor workspace that
--- _shared/layouts/engine/composer/studio_store.lua keeps each in its own file
--- (loaded as the text the page sent, never replaced by a load, reset by
--- saving none), and the registry entry points both drivers add for them.
--- ==============================================================================

local M = {}

local StudioStore = require("layouts.engine.composer.studio_store")
local Json = require("core.text.engine.json")
local Disk = require("tests.lua.layouts.studio.studio_store_disk")

local SETTINGS = {
	folder = "src", file = "layouts.json", profile_file = "profile.json", max_profile_bytes = 30,
	workspace_file = "workspace.json", max_workspace_bytes = 40, setup_stub_file = "x/y", max_setup_stub_bytes = 1,
	failures = { invalid = "e_invalid", write = "e_write", unreadable = "e_unreadable" },
}

local store, call = Disk.store(SETTINGS), Disk.call

-- name, file, field, label, bound
local DOCUMENTS = {
	{ "profile", "/cfg/src/profile.json", "profile", "fingering profile", 30 },
	{ "workspace", "/cfg/src/workspace.json", "workspace", "editor workspace", 40 },
}

local function each(helpers, title, body)
	for _, document in ipairs(DOCUMENTS) do
		helpers.it(document[1] .. ": " .. title, function()
			local name, file, field, label, bound = (table.unpack or unpack)(document)
			body({ name = name, file = file, field = field, label = label, bound = bound })
		end)
	end
end

local function register_load(helpers)
	helpers.describe("studio documents: load (studio-store-documents)", function()
		each(helpers, "has nothing saved without a file or without its field", function(d)
			local seen = store()
			helpers.assert_eq(seen.operations[d.name .. "_path"](), d.file)
			helpers.assert_eq(call(seen.operations[d.name .. "_load"]), { true })
			helpers.assert_eq(seen.reads, {})
			seen = store({ files = { [d.file] = '{"schema":1}' } })
			helpers.assert_eq(call(seen.operations[d.name .. "_load"]), { true })
		end)

		each(helpers, "loads the saved text, reading within twice the bound", function(d)
			local seen = store({ files = { [d.file] = Json.encode({ schema = 1, [d.field] = '{"a":1}' }) } })
			helpers.assert_eq(call(seen.operations[d.name .. "_load"]), { true, '{"a":1}' })
			helpers.assert_eq(seen.reads, { { d.file, d.bound * 2 + 64 } })
		end)

		each(helpers, "refuses a damaged file and keeps it", function(d)
			local shape = d.file .. " is not a schema 1 " .. d.label
			local unreadable = d.file .. " could not be read "
			for _, case in ipairs({
				{ read = { nil, "denied", "why" }, detail = unreadable .. "(denied why)" },
				{ read = { "part", "too_large" }, detail = unreadable .. "(too_large nil)" },
				{ read = { 7, "ok" }, detail = unreadable .. "(ok nil)" },
				{ text = "{", detail = shape },
				{ text = "3", detail = shape },
				{ text = '{"schema":2}', detail = shape },
				{ text = Json.encode({ schema = 1, [d.field] = 7 }), detail = shape },
			}) do
				local text = case.text or "x"
				local seen = store({ files = { [d.file] = text }, read = case.read })
				helpers.assert_eq(call(seen.operations[d.name .. "_load"]), { false, "e_unreadable", case.detail })
				helpers.assert_eq(seen.writes, {})
				helpers.assert_eq(seen.files[d.file], text)
				helpers.assert_eq(seen.levels, { "error" })
			end
		end)
	end)
end

local function register_save(helpers)
	helpers.describe("studio documents: save (studio-store-documents)", function()
		each(helpers, "writes a JSON object as given, up to its bound", function(d)
			local text = "  {}" .. string.rep(" ", d.bound - 4)
			local seen = store()
			helpers.assert_eq(call(seen.operations[d.name .. "_save"], { text = text }), { true })
			helpers.assert_eq(#seen.writes, 1)
			helpers.assert_eq(seen.writes[1][1], d.file)
			helpers.assert_eq(seen.levels, { "info" })
			helpers.assert_eq(seen.writes[1][2]:sub(-1), "\n")
			helpers.assert_eq(Json.decode(seen.writes[1][2]), { schema = 1, [d.field] = text })
		end)

		each(helpers, "restores the defaults on a reset, whatever text comes with it", function(d)
			local seen = store()
			helpers.assert_eq(call(seen.operations[d.name .. "_save"], { reset = true, text = "{}" }), { true })
			helpers.assert_eq(Json.decode(seen.writes[1][2]), { schema = 1 })
		end)

		each(helpers, "tells a save from a reset in the log, without the page's text", function(d)
			local seen = store()
			call(seen.operations[d.name .. "_save"], { text = '{"private":1}' })
			call(seen.operations[d.name .. "_save"], { reset = true })
			local saved, reset = seen.messages[1], seen.messages[2]
			helpers.assert_eq(type(saved), "string")
			helpers.assert_eq(type(reset), "string")
			helpers.assert_true(saved ~= reset, "a reset is not reported as a save")
			helpers.assert_nil(saved:find("private", 1, true), "the user's text never reaches the log")
		end)

		each(helpers, "refuses anything but a bounded JSON object", function(d)
			local empty = "the " .. d.label .. " is empty"
			local object = "the " .. d.label .. " is not a JSON object"
			for _, case in ipairs({
				{ "x", empty }, { {}, empty }, { { text = "" }, empty }, { { text = 7 }, empty },
				{ { reset = "yes" }, empty },
				{ { text = "{}" .. string.rep(" ", d.bound - 1) }, "the " .. d.label .. " is larger than its bound" },
				{ { text = "{bad" }, object }, { { text = "[1]" }, object }, { { text = "5" }, object },
				{ { text = 'x{"a":1}' }, object },
			}) do
				local seen = store()
				helpers.assert_eq(call(seen.operations[d.name .. "_save"], case[1]), { false, "e_invalid", case[2] })
				helpers.assert_eq(seen.writes, {})
				helpers.assert_eq(seen.levels, { "warn" })
			end
		end)

		each(helpers, "answers a failed write with its reason", function(d)
			local seen = store({ write_error = "disk full" })
			helpers.assert_eq(call(seen.operations[d.name .. "_save"], { text = "{}" }), { false, "e_write", "disk full" })
			helpers.assert_eq(seen.levels, { "error" })
		end)
	end)
end

--- A registry whose store is either usable or refused; records each dispatch.
local function registry(refusal)
	local target, calls = {}, {}
	local operations = {}
	for _, name in ipairs({ "profile_load", "profile_save", "workspace_load", "workspace_save", "setup_stub" }) do
		operations[name] = function(...)
			local args = { ... }
			calls[#calls + 1] = { name, args[1] }
			args[#args](true, name)
		end
	end
	StudioStore.document_entries(target, function(deps, run, refuse)
		calls.deps = deps
		if refusal then refuse(refusal) return false end
		run(operations)
		return true
	end, "e_fail")
	return target, calls
end

local ENTRIES = { "studio_profile_load", "studio_profile_save", "studio_workspace_load", "studio_workspace_save",
	"studio_setup_stub" }

local function invoke(target, entry, on_done)
	if entry:find("_save", 1, true) then return target[entry]("payload", on_done, "deps") end
	return target[entry](on_done, "deps")
end

local function register_entries(helpers)
	helpers.describe("studio registry entries (studio-store-documents)", function()
		helpers.it("dispatches each entry to its operation and reports it was dispatched", function()
			for _, entry in ipairs(ENTRIES) do
				local target, calls = registry(nil)
				local answer
				helpers.assert_eq(invoke(target, entry, function(...) answer = { ... } end), true)
				local operation = entry:sub(#"studio_" + 1)
				helpers.assert_eq(answer, { true, operation })
				helpers.assert_eq(calls.deps, "deps")
				helpers.assert_eq(calls[1][1], operation)
				if entry:find("_save", 1, true) then helpers.assert_eq(calls[1][2], "payload") end
			end
		end)

		helpers.it("refuses with the registry's code when the store is unusable", function()
			for _, entry in ipairs(ENTRIES) do
				local target, calls = registry("no settings")
				local answer
				helpers.assert_eq(invoke(target, entry, function(...) answer = { ... } end), false)
				helpers.assert_eq(answer, { false, "e_fail", "no settings" })
				helpers.assert_eq(#calls, 0)
			end
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_load(helpers)
	register_save(helpers)
	register_entries(helpers)
end

return M
