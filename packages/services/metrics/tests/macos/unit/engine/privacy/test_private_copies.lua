--- tests/unit/metrics/engine/privacy/test_private_copies.lua

--- ==============================================================================
--- MODULE: Regression - copies of a purged or unrecorded history stay on disk
--- DESCRIPTION:
--- The dashboards, the Studio and an old cache keep copies of the typing
--- history beside the store. A purge removed only what the open page asked for,
--- a killed process left its half-written files for good, and a build started
--- before a purge saved the purged figures again.
---
--- FEATURES & RATIONALE:
--- 1. Real files in a private temporary folder; only the folder is injected.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.adapters.private_copies", "metrics.engine.save_admission", "metrics.engine.studio_snapshot",
	"metrics.engine.view.studio_ngrams", "metrics.ui.metrics_typing.snapshot", "core.logger.engine.logger",
	"core.fs.engine.dir" }

local PAYLOAD = '{"manifest":{}}'

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text or "private"))
	assert(file:close())
end

local function present(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

--- A store folder and a temporary folder of their own, with every private copy
--- in them, around a fresh module.
--- @param body function Receives the module, the paths and the logged errors.
local function with_copies(body)
	helpers.with_stub_scope(SLOTS, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message) errors[#errors + 1] = message end
		package.loaded["core.logger.engine.logger"] = logger
		-- The native listing and attributes, read from the real folder
		package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(folder)
			local names = {}
			local listing = assert(io.popen("/bin/ls -a '" .. folder .. "'"))
			for name in listing:lines() do names[#names + 1] = name end
			listing:close()
			return names, true
		end }
		_G.hs.fs.attributes = function(path, attribute)
			local folder = os.execute("/bin/test -d '" .. path .. "'") and "directory" or nil
			local mode = folder or (present(path) and "file") or nil
			if attribute == "mode" then return mode end
			return mode and { mode = mode } or nil
		end
		local base = os.tmpname()
		os.remove(base)
		assert(os.execute("/bin/mkdir -p '" .. base .. "/tmp' '" .. base .. "/store'"))
		local real_getenv = os.getenv
		os.getenv = function(name)
			if name == "TMPDIR" then return base .. "/tmp" end
			return real_getenv(name)
		end
		package.loaded["metrics.engine.studio_snapshot"] = { retire = function(store)
			local path = require("metrics.engine.view.studio_ngrams").snapshot_path(store)
			os.remove(path)
			return not present(path)
		end }
		local ok, failure = xpcall(function()
			local copies = require("metrics.adapters.private_copies")
			local store = base .. "/store/db.sqlite"
			local studio = require("metrics.engine.view.studio_ngrams").snapshot_path(store)
			local lock = studio .. ".tmp.9f.1.stage-lock"
			local paths = { store = store, typing = copies.typing_path(), partial = copies.typing_path() .. ".partial",
				apps = copies.apps_path(), studio = studio, staging = lock .. "/payload", kept = store .. ".bak",
				ledger = base .. "/store/data.sql" }
			paths.ledger_staging = paths.ledger .. ".tmp.9f.2.stage-lock/payload"
			-- An atomic write stages its payload inside a lock folder of its own
			assert(os.execute("/bin/mkdir -p '" .. lock .. "' '" .. paths.ledger .. ".tmp.9f.2.stage-lock'"))
			for _, name in ipairs({ "typing", "partial", "apps", "studio", "staging", "kept", "ledger", "ledger_staging" }) do
				write(paths[name])
			end
			write(store)
			body(copies, paths, errors)
		end, debug.traceback)
		os.getenv = real_getenv
		os.execute("/bin/rm -rf '" .. base .. "'")
		if not ok then error(failure, 0) end
	end)
end

helpers.describe("private copies of the history", function()
	helpers.it("removes only what a killed process left half written at a start", function()
		with_copies(function(copies, paths)
			copies.start(paths.store, { paths.kept })
			helpers.assert_eq(present(paths.partial), false)
			helpers.assert_eq(present(paths.staging), false)
			for _, name in ipairs({ "typing", "apps", "studio", "kept", "store" }) do
				helpers.assert_eq(present(paths[name]), true, name .. " is still in use")
			end
		end)
	end)

	helpers.it("removes a half-written ledger at a start only", function()
		with_copies(function(copies, paths, errors)
			copies.forget_purged(paths.store, {})
			helpers.assert_eq(present(paths.ledger_staging), true, "later on it may be the one being written")
			copies.start(paths.store, {}, { paths.ledger })
			helpers.assert_eq(present(paths.ledger_staging), false)
			helpers.assert_eq(present(paths.ledger), true)
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("removes every copy when the history is purged, and never the store", function()
		with_copies(function(copies, paths, errors)
			helpers.assert_eq(copies.forget_purged(paths.store, { paths.kept }), true)
			for _, name in ipairs({ "typing", "partial", "apps", "studio", "staging", "kept" }) do
				helpers.assert_eq(present(paths[name]), false, name .. " keeps purged data")
			end
			helpers.assert_eq(present(paths.store), true)
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("retries at the next start a removal the purge could not finish", function()
		with_copies(function(copies, paths, errors)
			os.remove(paths.apps)
			assert(os.execute("/bin/mkdir '" .. paths.apps .. "'"))
			write(paths.apps .. "/held")
			helpers.assert_eq(copies.forget_purged(paths.store, {}), false)
			helpers.assert_eq(present(paths.typing), false, "one file that stays keeps no other")
			helpers.assert_eq(#errors, 1)
			os.remove(paths.apps .. "/held")
			os.remove(paths.apps)
			write(paths.apps)
			write(paths.typing)
			copies.start(paths.store, {})
			helpers.assert_eq(present(paths.apps), false)
			helpers.assert_eq(present(paths.typing), false)
			write(paths.typing)
			copies.start(paths.store, {})
			helpers.assert_eq(present(paths.typing), true, "a settled purge is not replayed")
		end)
	end)
end)

helpers.describe("private copies a purge could not remove", function()
	helpers.it("go as soon as they can, without touching what was saved since", function()
		with_copies(function(copies, paths, errors)
			os.remove(paths.apps)
			assert(os.execute("/bin/mkdir '" .. paths.apps .. "'"))
			write(paths.apps .. "/held")
			helpers.assert_eq(copies.forget_purged(paths.store, {}), false)
			local generation = copies.generation()
			write(paths.typing)
			copies.retry_purged()
			helpers.assert_eq({ present(paths.apps), #errors }, { true, 1 }, "a copy still held is not reported again")
			os.remove(paths.apps .. "/held")
			copies.retry_purged()
			helpers.assert_eq(present(paths.apps), false)
			copies.start(paths.store, {})
			helpers.assert_eq({ present(paths.typing), copies.generation() }, { true, generation },
				"a snapshot saved after the purge stays, also at the next start")
			write(paths.apps)
			copies.retry_purged()
			helpers.assert_eq(present(paths.apps), true, "nothing is left to retry")
		end)
	end)
end)

helpers.describe("private copies: what may still be saved", function()
	helpers.it("refuses a snapshot read before a purge and accepts one read after it", function()
		with_copies(function(copies, paths)
			local snapshot = require("metrics.ui.metrics_typing.snapshot")
			local before = copies.generation()
			copies.forget_purged(paths.store, {})
			helpers.assert_eq(snapshot.save(PAYLOAD, 10, before), false)
			helpers.assert_eq(present(paths.typing), false)
			helpers.assert_eq(snapshot.save(PAYLOAD, 10, copies.generation()), true)
			helpers.assert_eq(present(paths.typing), true)
		end)
	end)

	helpers.it("saves nothing while the metrics are off", function()
		with_copies(function(copies, paths)
			local snapshot = require("metrics.ui.metrics_typing.snapshot")
			os.remove(paths.typing)
			copies.set_off(true)
			helpers.assert_eq(snapshot.save(PAYLOAD, 10, copies.generation()), false)
			helpers.assert_eq(present(paths.typing), false)
			copies.set_off(false)
			helpers.assert_eq(snapshot.save(PAYLOAD, 10, copies.generation()), true)
		end)
	end)
end)
