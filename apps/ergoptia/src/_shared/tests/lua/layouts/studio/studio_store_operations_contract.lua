--- _shared/tests/lua/layouts/studio/studio_store_operations_contract.lua

--- ==============================================================================
--- MODULE: Studio Store Operations Contract
--- DESCRIPTION:
--- The operations _shared/layouts/engine/composer/studio_store.lua builds over
--- a driver's file ports: the layout list, save and removal, the built-in
--- corpus tables and setup stub reads, their bounds and every refusal, with
--- the exact answer the page receives and what reaches the disk.
--- ==============================================================================

local M = {}

local StudioStore = require("layouts.engine.composer.studio_store")
local Json = require("core.text.engine.json")
local Disk = require("tests.lua.layouts.studio.studio_store_disk")

local SETTINGS = {
	folder = "src", file = "layouts.json", id_pattern = "^user_[a-z]+$", id_max_length = 20, max_layouts = 2,
	max_layout_bytes = 100, corpus_folder = "ui/corpus", corpus_prefix = "pre_", corpus_id_pattern = "^[a-z_]+$",
	max_corpus_bytes = 200, profile_file = "profile.json", max_profile_bytes = 30, workspace_file = "workspace.json",
	max_workspace_bytes = 40, setup_stub_file = "ui/bin/setup.exe", max_setup_stub_bytes = 50,
	failures = { invalid = "e_invalid", write = "e_write", unreadable = "e_unreadable", corpus = "e_corpus",
		setup_stub = "e_stub" },
}
local STORE = "/cfg/src/layouts.json"
-- max_layouts * (max_layout_bytes * 2 + id_max_length + 8) + 64
local STORE_BOUND = 520

local A, B = '{"id":"user_a"}', '{"id":"user_b"}'

local store, call = Disk.store(SETTINGS), Disk.call

local function stored(layouts) return Json.encode({ schema = 1, layouts = layouts }) end

local function register_new(helpers)
	helpers.describe("studio store ports (studio-store-operations)", function()
		helpers.it("requires every port and both folders", function()
			local function env(key, value)
				local ports = { settings = SETTINGS, config_dir = "/c/", shared_dir = "/s/" }
				for _, port in ipairs({ "exists", "read_bounded", "write", "log" }) do ports[port] = function() end end
				ports[key] = value
				return ports
			end
			helpers.assert_true(StudioStore.new(env("settings", SETTINGS)) ~= nil)
			for _, port in ipairs({ "exists", "read_bounded", "write", "log" }) do
				local ok, err = pcall(StudioStore.new, env(port, "x"))
				helpers.assert_eq(ok, false, port)
				helpers.assert_contains(tostring(err), "env." .. port .. " is required")
			end
			for _, dir in ipairs({ "config_dir", "shared_dir" }) do
				for _, value in ipairs({ "/c", 7 }) do
					local ok, err = pcall(StudioStore.new, env(dir, value))
					helpers.assert_eq(ok, false, dir)
					helpers.assert_contains(tostring(err), "env." .. dir .. " must be a folder")
				end
			end
			helpers.assert_eq(StudioStore.new(env("settings", SETTINGS)).path(), "/c/src/layouts.json")
			for _, broken in ipairs({ env("log", false), env("config_dir", "/c") }) do
				local ok, err = pcall(function()
					local built = StudioStore.new(broken)
					return built
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "studio_store_operations_contract.lua", "the wiring is blamed")
			end
		end)
	end)
end

local function register_list(helpers)
	helpers.describe("studio store list (studio-store-operations)", function()
		helpers.it("lists an absent store as empty, without reading it", function()
			local seen = store()
			helpers.assert_eq(call(seen.operations.list), { true, {} })
			helpers.assert_eq(seen.reads, {})
		end)

		helpers.it("lists the stored texts by id, reading within the store's bound", function()
			local seen = store({ files = { [STORE] = stored({ user_b = B, user_a = A }) } })
			helpers.assert_eq(call(seen.operations.list), { true, { A, B } })
			helpers.assert_eq(seen.reads, { { STORE, STORE_BOUND } })
		end)

		helpers.it("refuses an unreadable or foreign store, naming the file", function()
			local unreadable = STORE .. " could not be read "
			local shape = STORE .. ": the store is not a schema 1 layout store"
			local foreign = STORE .. ": the store holds an entry that is not a personal layout"
			for _, case in ipairs({
				{ read = { nil, "denied", "EACCES" }, detail = unreadable .. "(denied EACCES)" },
				{ read = { "text", "too_large" }, detail = unreadable .. "(too_large nil)" },
				{ read = { 7, "ok" }, detail = unreadable .. "(ok nil)" },
				{ text = "{", detail = shape },
				{ text = "3", detail = shape },
				{ text = '{"schema":2,"layouts":{}}', detail = shape },
				{ text = '{"schema":1,"layouts":"x"}', detail = shape },
				{ text = stored({ bepo = A }), detail = foreign },
				{ text = '{"schema":1,"layouts":{"user_a":7}}', detail = foreign },
				{ text = stored({ user_a = A, user_b = B, user_c = A }),
					detail = STORE .. ": the store holds more layouts than its bound" },
			}) do
				local seen = store({ files = { [STORE] = case.text or "x" }, read = case.read })
				helpers.assert_eq(call(seen.operations.list), { false, "e_unreadable", case.detail })
				helpers.assert_eq(seen.levels, { "error" })
			end
		end)
	end)
end

local function register_save(helpers)
	helpers.describe("studio store save and removal (studio-store-operations)", function()
		helpers.it("writes the schema file with the text exactly as given", function()
			local seen = store()
			helpers.assert_eq(call(seen.operations.save, { id = "user_a", text = A }), { true, nil, "user_a" })
			helpers.assert_eq(#seen.writes, 1)
			local path, text = seen.writes[1][1], seen.writes[1][2]
			helpers.assert_eq(path, STORE)
			helpers.assert_eq(seen.levels, { "info" })
			helpers.assert_eq(text:sub(-1), "\n")
			helpers.assert_eq(Json.decode(text), { schema = 1, layouts = { user_a = A } })
		end)

		helpers.it("counts only the other layouts against the bound", function()
			local seen = store({ files = { [STORE] = stored({ user_a = A, user_b = B }) } })
			helpers.assert_eq(call(seen.operations.save, { id = "user_c", text = '{"id":"user_c"}' }),
				{ false, "e_invalid", "the store already holds its maximum number of layouts" })
			helpers.assert_eq(seen.writes, {})
			helpers.assert_eq(call(seen.operations.save, { id = "user_a", text = A }), { true, nil, "user_a" })
		end)

		helpers.it("refuses a bad request before touching the store", function()
			local seen = store({ files = { [STORE] = "{" } })
			helpers.assert_eq(call(seen.operations.save, { id = "bepo", text = A }),
				{ false, "e_invalid", "the layout id is not a personal layout id" })
			helpers.assert_eq(seen.reads, {})
			helpers.assert_eq(seen.writes, {})
			helpers.assert_eq(seen.levels, { "warn" })
		end)

		helpers.it("never writes over an unreadable store", function()
			for _, operation in ipairs({ "save", "remove" }) do
				local seen = store({ files = { [STORE] = "{" } })
				helpers.assert_eq(call(seen.operations[operation], { id = "user_a", text = A }),
					{ false, "e_unreadable", STORE .. ": the store is not a schema 1 layout store" })
				helpers.assert_eq(seen.writes, {})
				helpers.assert_eq(seen.levels, { "error" })
			end
		end)

		helpers.it("answers a failed write with its reason", function()
			local seen = store({ files = { [STORE] = stored({ user_a = A }) }, write_error = "disk full" })
			helpers.assert_eq(call(seen.operations.save, { id = "user_b", text = B }), { false, "e_write", "disk full" })
			helpers.assert_eq(call(seen.operations.remove, { id = "user_a" }), { false, "e_write", "disk full" })
			helpers.assert_eq(seen.levels, { "error", "error" })
		end)

		helpers.it("removes one layout, and writes nothing for an absent one", function()
			local seen = store({ files = { [STORE] = stored({ user_a = A, user_b = B }) } })
			helpers.assert_eq(call(seen.operations.remove, { id = "user_c" }), { true, nil, "user_c" })
			helpers.assert_eq(seen.writes, {})
			helpers.assert_eq(call(seen.operations.remove, { id = "user_a" }), { true, nil, "user_a" })
			helpers.assert_eq(#seen.writes, 1)
			helpers.assert_eq(seen.levels, { "info" })
			helpers.assert_eq(Json.decode(seen.writes[1][2]), { schema = 1, layouts = { user_b = B } })
		end)

		helpers.it("refuses a removal without a personal id", function()
			local refusal = { false, "e_invalid", "the layout id is not a personal layout id" }
			for _, payload in ipairs({ "user_a", { id = "bepo" }, {} }) do
				local seen = store()
				helpers.assert_eq(call(seen.operations.remove, payload), refusal)
				helpers.assert_eq(seen.writes, {})
			end
		end)
	end)
end

local CORPUS = "/shared/ui/corpus/pre_fr.js"
local STUB = "/shared/ui/bin/setup.exe"

local function register_reads(helpers)
	helpers.describe("studio store corpus and setup stub (studio-store-operations)", function()
		helpers.it("serves one corpus file within its bound, with the code of a script that fails", function()
			local seen = store({ files = { [CORPUS] = "var x" } })
			helpers.assert_eq(call(seen.operations.corpus, { id = "fr" }), { true, "var x", "e_corpus" })
			helpers.assert_eq(seen.reads, { { CORPUS, 200 } })
		end)

		helpers.it("refuses an id that cannot name a corpus, without reading", function()
			local refusal = { false, "e_corpus", "the corpus id is not a built-in corpus id" }
			local files = { ["/shared/ui/corpus/pre_" .. string.rep("a", 21) .. ".js"] = "x" }
			for _, payload in ipairs({ "fr", { id = 7 }, {}, { id = "../x" }, { id = string.rep("a", 21) } }) do
				local seen = store({ files = files })
				helpers.assert_eq(call(seen.operations.corpus, payload), refusal)
				helpers.assert_eq(seen.reads, {})
				helpers.assert_eq(seen.levels, { "warn" })
			end
			local longest = string.rep("a", 20)
			local seen = store({ files = { ["/shared/ui/corpus/pre_" .. longest .. ".js"] = "x" } })
			helpers.assert_eq(call(seen.operations.corpus, { id = longest })[1], true)
		end)

		helpers.it("names an absent or unreadable corpus", function()
			local absent = store()
			helpers.assert_eq(call(absent.operations.corpus, { id = "fr" }),
				{ false, "e_corpus", CORPUS .. " does not exist" })
			helpers.assert_eq(absent.levels, { "warn" })
			for _, read in ipairs({ { nil, "denied", "why" }, { "part", "too_large", "why" }, { 7, "ok", "why" } }) do
				local seen = store({ files = { [CORPUS] = "x" }, read = read })
				helpers.assert_eq(call(seen.operations.corpus, { id = "fr" }),
					{ false, "e_corpus", CORPUS .. " could not be read (" .. read[2] .. " why)" })
				helpers.assert_eq(seen.levels, { "error" })
			end
		end)

		helpers.it("serves the setup stub's bytes within its bound", function()
			local seen = store({ files = { [STUB] = "MZ" } })
			helpers.assert_eq(call(seen.operations.setup_stub), { true, "MZ" })
			helpers.assert_eq(seen.reads, { { STUB, 50 } })
		end)

		helpers.it("names an absent or unreadable setup stub", function()
			local absent = store()
			helpers.assert_eq(call(absent.operations.setup_stub), { false, "e_stub", STUB .. " does not exist" })
			helpers.assert_eq(absent.levels, { "error" })
			for _, read in ipairs({ { nil, "denied", "why" }, { "part", "too_large", "why" }, { 7, "ok", "why" } }) do
				local seen = store({ files = { [STUB] = "x" }, read = read })
				helpers.assert_eq(call(seen.operations.setup_stub),
					{ false, "e_stub", STUB .. " could not be read (" .. read[2] .. " why)" })
				helpers.assert_eq(seen.levels, { "error" })
			end
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_new(helpers)
	register_list(helpers)
	register_save(helpers)
	register_reads(helpers)
end

return M
