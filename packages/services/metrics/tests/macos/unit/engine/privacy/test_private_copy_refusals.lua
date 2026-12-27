--- tests/unit/metrics/engine/privacy/test_private_copy_refusals.lua

--- ==============================================================================
--- MODULE: Private Copy Refusals
--- DESCRIPTION:
--- What is answered, logged and kept for later when the disk refuses to remove
--- a copy of the typing history. The disk is a table of paths, so each refusal
--- is chosen by the test.
--- ==============================================================================

local helpers = require("tests.helpers")

local TAG = "keystats.private_copies"
local STORE = "/store/db.sqlite"
local MARKER = STORE .. ".purge-pending"
local STUDIO = "/store/studio.json"
local NO_SUCH_FILE, DEVICE_BUSY = 2, 16

--- The library functions the module reaches the disk through, over a table.
local function scripted_disk(world)
	local disk = {}
	function disk.getenv(name) return name == "TMPDIR" and world.temporary or nil end
	function disk.remove(path)
		assert(type(path) == "string", "bad argument #1 to 'remove'")
		world.removals[#world.removals + 1] = path
		if world.busy[path] then return nil, "busy", DEVICE_BUSY end
		if not world.nodes[path] then return nil, "missing", NO_SUCH_FILE end
		world.nodes[path] = nil
		return true
	end
	function disk.open(path, mode)
		if world.open_raises then error("no handle left") end
		if mode == "r" and not world.nodes[path] or world.open_refused then return nil, "refused" end
		world.nodes[path] = "file"
		world.opened = world.opened + 1
		return { close = function() world.opened = world.opened - 1 end }
	end
	return disk
end

--- Loads fresh copies over the scripted disk.
--- @param body function Receives the module and its world.
local function with_disk(body)
	helpers.with_stub_scope({ "metrics.adapters.private_copies", "metrics.engine.save_admission",
		"metrics.engine.studio_snapshot", "metrics.engine.view.studio_ngrams", "core.logger.engine.logger",
		"core.fs.engine.dir" }, function()
		local world = { nodes = {}, busy = {}, removals = {}, listings = {}, listed = {}, records = {}, opened = 0,
			temporary = "/private/t" }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "info" }) do
			logger[level] = function(tag, message)
				helpers.assert_eq(tag, TAG)
				world.records[#world.records + 1] = level .. ": " .. message
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(folder)
			world.listed[#world.listed + 1] = folder
			return world.listings[folder] or {}, world.listings[folder] ~= nil
		end }
		package.loaded["metrics.engine.view.studio_ngrams"] = { snapshot_path = function() return STUDIO end }
		package.loaded["metrics.engine.studio_snapshot"] = { retire = function() return world.studio_held ~= true end }
		local copies = helpers.load_with_stubs("metrics.adapters.private_copies",
			{ fs = { attributes = function(path, name) return name == "mode" and world.nodes[path] or nil end } })
		local disk = scripted_disk(world)
		local getenv, remove, open = os.getenv, os.remove, io.open
		os.getenv, os.remove, io.open = disk.getenv, disk.remove, disk.open
		local ok, failure = xpcall(body, debug.traceback, copies, world)
		os.getenv, os.remove, io.open = getenv, remove, open
		if not ok then error(failure, 0) end
	end)
end

helpers.describe("private copy paths", function()
	helpers.it("stand in the temporary folder, with one slash, or in /tmp without one", function()
		with_disk(function(copies, world)
			for given, folder in pairs({ ["/private/t"] = "/private/t/", ["/private/t/"] = "/private/t/" }) do
				world.temporary = given
				helpers.assert_eq(copies.typing_path(), folder .. "ergopti_metrics_typing_cache.json")
			end
			world.temporary = nil
			helpers.assert_eq(copies.apps_path(), "/tmp/ergopti_metrics_apps_cache_v3.json")
		end)
	end)
end)

helpers.describe("private copy interrupted writes", function()
	local TARGET = "/data/log.sql"
	local FIRST, SECOND = TARGET .. ".tmp.1", TARGET .. ".tmp.2"

	--- Two stagings beside the target: a lock folder with its payload, and a file.
	local function staged(world)
		world.listings["/data"] = { "log.sql", "log.sql.tmp.1", "log.sql.tmp.2" }
		world.listings[FIRST] = { ".", "..", "payload" }
		world.nodes = { ["/data"] = "directory", [TARGET] = "file", [FIRST] = "directory", [FIRST .. "/payload"] = "file",
			[SECOND] = "file" }
	end

	helpers.it("removes the payload, then each staging, and nothing else", function()
		with_disk(function(copies, world)
			staged(world)
			helpers.assert_eq(copies.remove_interrupted_write(TARGET), true)
			helpers.assert_eq(world.removals, { FIRST .. "/payload", FIRST, SECOND })
			helpers.assert_eq(world.listed, { "/data", FIRST })
			helpers.assert_eq(world.nodes, { ["/data"] = "directory", [TARGET] = "file" })
		end)
	end)

	helpers.it("answers false when any staging stays, and still removes the others", function()
		for held, other in pairs({ [FIRST] = SECOND, [SECOND] = FIRST }) do
			with_disk(function(copies, world)
				staged(world)
				world.busy[held] = true
				helpers.assert_eq(copies.remove_interrupted_write(TARGET), false)
				helpers.assert_nil(world.nodes[other])
			end)
		end
	end)

	helpers.it("answers false for a folder it cannot list, true for one that is not there", function()
		with_disk(function(copies, world)
			helpers.assert_eq(copies.remove_interrupted_write(TARGET), true)
			world.nodes["/data"] = "directory"
			helpers.assert_eq(copies.remove_interrupted_write(TARGET), false)
		end)
	end)
end)

helpers.describe("private copy leftovers at a start", function()
	helpers.it("answers and logs the half-written copy that stays", function()
		with_disk(function(copies, world)
			helpers.assert_eq(copies.remove_leftovers(), true)
			helpers.assert_eq(world.records, {})
			world.listings["/store"] = {}
			copies.start(STORE, {})
			world.busy[copies.typing_path() .. ".partial"] = true
			helpers.assert_eq(copies.remove_leftovers(), false)
			helpers.assert_eq(world.records, { "error: A half-written copy of the typing history could not be removed." })
		end)
	end)

	helpers.it("logs a refused ledger staging and admits saving again", function()
		with_disk(function(copies, world)
			world.listings["/store"] = { "data.sql.tmp.1" }
			world.busy["/store/data.sql.tmp.1"] = true
			copies.set_off(true)
			helpers.assert_eq(copies.may_save(copies.generation()), false)
			copies.start(STORE, {}, { "/store/data.sql" })
			helpers.assert_eq(copies.may_save(copies.generation()), true)
			helpers.assert_eq(world.records, { "error: A half-written copy of the typing history could not be removed." })
		end)
	end)

	helpers.it("finishes a purge the last session left pending, and closes its marker", function()
		with_disk(function(copies, world)
			world.listings["/store"] = {}
			world.nodes[MARKER], world.nodes[copies.apps_path()] = "file", "file"
			copies.start(STORE, {})
			helpers.assert_eq(world.nodes, {})
			helpers.assert_eq({ world.opened, #world.records }, { 0, 0 })
		end)
	end)
end)

helpers.describe("private copies a purge cannot remove", function()
	local LATER = "error: A copy of the purged history could not be removed yet; it is tried again."
	local UNRECORDED = "error: The pending removal of the purged copies could not be recorded."

	helpers.it("records the debt, and pays it only once every copy is gone", function()
		with_disk(function(copies, world)
			world.listings["/store"] = {}
			local typing, apps = copies.typing_path(), copies.apps_path()
			world.nodes[typing], world.nodes[apps], world.busy[typing], world.busy[apps] = "file", "file", true, true
			helpers.assert_eq(copies.forget_purged(STORE, {}), false)
			helpers.assert_eq({ world.nodes[MARKER], world.opened }, { "file", 0 })
			helpers.assert_eq(world.records, { LATER })
			world.busy[typing] = nil
			copies.retry_purged()
			helpers.assert_eq({ world.nodes[MARKER], #world.records }, { "file", 1 }, "one copy is still held")
			world.busy[apps] = nil
			copies.retry_purged()
			helpers.assert_eq(world.nodes, {})
			helpers.assert_eq(world.records[2], "info: Every copy of the purged history is removed.")
			local removals = #world.removals
			copies.retry_purged()
			helpers.assert_eq({ #world.removals, #world.records }, { removals, 2 }, "nothing is left to try")
		end)
	end)

	helpers.it("says that the debt itself could not be recorded", function()
		for _, refusal in ipairs({ "open_refused", "open_raises" }) do
			with_disk(function(copies, world)
				world.listings["/store"], world.studio_held, world[refusal] = {}, true, true
				helpers.assert_eq(copies.forget_purged(STORE, {}), false)
				helpers.assert_eq(world.records, { UNRECORDED, LATER })
			end)
		end
	end)

	helpers.it("logs and retries without a store to mark", function()
		with_disk(function(copies, world)
			world.studio_held = true
			helpers.assert_eq(copies.forget_purged(nil, {}), false)
			helpers.assert_eq(world.records, { "error: A copy of the purged history could not be removed." })
			world.studio_held = false
			copies.retry_purged()
			helpers.assert_eq(world.records[2], "info: Every copy of the purged history is removed.")
		end)
	end)

	helpers.it("counts a half-written copy that stays although the stagings go", function()
		with_disk(function(copies, world)
			world.listings["/store"] = {}
			world.busy[copies.typing_path() .. ".partial"] = true
			helpers.assert_eq(copies.forget_purged(STORE, {}), false)
			helpers.assert_eq(world.nodes[MARKER], "file")
		end)
	end)
end)
