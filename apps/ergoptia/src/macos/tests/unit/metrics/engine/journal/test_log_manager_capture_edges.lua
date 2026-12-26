--- tests/unit/metrics/engine/journal/test_log_manager_capture_edges.lua

--- ==============================================================================
--- MODULE: Capture And Start Edge Tests
--- DESCRIPTION:
--- The answers and log lines of the entry points, of the device identity and of
--- the timers, at the limits of what each accepts.
---
--- FEATURES & RATIONALE:
--- 1. A wrong identity or a lost entry empties a user's history without a sound.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire
local HOST_SLOTS = { "metrics.engine.capture.host_signature", "metrics.engine.media.store",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.helpers" }

--- The identity published by a first start.
local function published(world)
	for _, file in ipairs(world.created) do
		if file.path:match("/device%.json$") then return require("hs.json").decode(file.body) end
	end
end

--- Runs a case with a process-wide function replaced, and always puts it back.
local function replacing(owner, name, replacement, run)
	local original = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(run)
	owner[name] = original
	assert(ok, failure)
end





-- ====================================
-- ====================================
-- ======= 1/ Device Identity =========
-- ====================================
-- ====================================

helpers.describe("the identity of a first start", function()
	helpers.it("can draw a zero byte anywhere in a new identifier", function()
		replacing(math, "random", function(low) return low or 0 end, function()
			World.with(nil, function(_, world)
				helpers.assert_eq(published(world).device_id, "00000000-0000-4000-8000-000000000000")
			end)
		end)
	end)

	helpers.it("uses the prefetched hardware identifier", function()
		helpers.with_stub_scope(HOST_SLOTS, function()
			World.with(function()
				package.loaded["metrics.engine.capture.host_signature"] =
					{ value = function() return "PREFETCHED-HOST" end, status = function() return "ready" end }
			end, function(_, world)
				helpers.assert_eq(published(world).host_signature, "PREFETCHED-HOST")
			end)
		end)
	end)

	helpers.it("accepts a hardware identifier of exactly eight characters", function()
		World.with(function(world) world.hs = { execute = function() return "ABCD1234\n" end } end, function(_, world)
			helpers.assert_eq(published(world).host_signature, "ABCD1234")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Older Caches ========
-- ================================
-- ================================

--- Attributes of a machine whose only cache is the one left in TMPDIR, and that
--- refuse a missing path the way the native call does.
local function legacy_only(world)
	world.attributes = function(path)
		assert(type(path) == "string", "a path is required")
		if path:find("db.sqlite", 1, true) and not path:find("/legacy/", 1, true) then return nil end
		return { mode = "file", size = 1 }
	end
end

helpers.describe("the cache an earlier version left", function()
	helpers.it("starts without a TMPDIR to look into", function()
		local getenv = os.getenv
		replacing(os, "getenv", function(name) if name ~= "TMPDIR" then return getenv(name) end end, function()
			World.with(legacy_only, function(_, world)
				helpers.assert_eq(world.initialised, true)
			end)
		end)
	end)

	helpers.it("moves the journal beside the database it belongs to", function()
		local getenv, renames = os.getenv, {}
		replacing(os, "getenv", function(name) if name == "TMPDIR" then return "/legacy/" end return getenv(name) end,
			function()
				replacing(os, "rename", function(from, to) renames[#renames + 1] = { from, to }; return true end,
					function()
						World.with(function(world) World.known_device(world); legacy_only(world) end, function()
							local old = "/legacy/ergopti_metrics/mine/db.sqlite"
							local new = "/virtual/cache/mine/db.sqlite"
							helpers.assert_eq(renames, { { old .. "-journal", new .. "-journal" }, { old, new } })
						end)
					end)
			end)
	end)

	helpers.it("keeps the saved Studio read of a cache that is not new", function()
		local retired = 0
		World.with(function()
			package.loaded["metrics.engine.studio_snapshot"].retire = function() retired = retired + 1; return true end
		end, function()
			helpers.assert_eq(retired, 0)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Entry Points ==========
-- ==================================
-- ==================================

helpers.describe("the waiting entries", function()
	helpers.it("arms their write without reporting a failure", function()
		World.with(nil, function(manager, world)
			manager.append_log({ type = "shortcut" })
			helpers.assert_nil(logged(world, "Cannot schedule deferred keystats drain"))
		end)
	end)

	helpers.it("keeps the text a deferred builder hands over", function()
		World.with(nil, function(manager, world)
			manager.defer_typing_builder(function()
				return { buffer_events = {}, rich_chunks = {}, buffer_text = "abc" }
			end)
			fire(world)
			helpers.assert_eq(world.appended[1].text, "abc")
		end)
	end)

	helpers.it("answers that stopping is incomplete while an entry cannot be built", function()
		World.with(nil, function(manager)
			manager.defer_entry_builder(function() error("no data") end)
			helpers.assert_eq(manager.stop({ process_exit = true }), false)
		end)
	end)

	helpers.it("says when the waiting entries could not be drained", function()
		World.with(nil, function(manager, world)
			package.loaded["metrics.engine.journal.rotation"].pending_entries = function() return { {} } end
			manager.append_log({ type = "shortcut" })
			fire(world)
			helpers.assert_true(logged(world, "error Deferred keystats drain failed:") ~= nil)
		end)
	end)

	helpers.it("says a builder must be a function", function()
		World.with(nil, function(manager, world)
			helpers.assert_eq(manager.defer_entry_builder("x"), false)
			helpers.assert_true(logged(world, "error defer_entry_builder(): builder must be a function.") ~= nil)
		end)
	end)

	helpers.it("names what is wrong with a refused physical event", function()
		World.with(nil, function(manager)
			local press = { capture = "c", device = "1", keycode = 1, app = "A", timestamp = "yesterday" }
			local ok, failure = pcall(manager.log_physical_press, press)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("Invalid original physical timestamp", 1, true) ~= nil, failure)
			ok, failure = pcall(manager.log_physical_media, "physical_media_press", "row")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("Invalid physical media event", 1, true) ~= nil, failure)
		end)
	end)

	helpers.it("answers with the category the application declares", function()
		World.with(function()
			package.loaded["metrics.engine.reader.export"].get_native_app_category = function(name)
				return name .. " category"
			end
		end, function(manager)
			helpers.assert_eq(manager.get_native_app_category("Mail"), "Mail category")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 4/ Refused Resources =======
-- ====================================
-- ====================================

helpers.describe("a refused start resource", function()
	for _, case in ipairs({
		{ "raises", function() error("no run loop") end, "no run loop" },
		{ "answers nothing", function() return nil end, "hs.timer.new returned nil" },
	}) do
		helpers.it("says why when the ingest timer " .. case[1], function()
			World.with(function(world)
				world.hs = { timer = { absoluteTime = function() return world.clock end, new = case[2] } }
			end, function(_, world)
				helpers.assert_eq(world.initialised, false)
				local line = logged(world, "Cannot create ingest timer:")
				helpers.assert_true(line ~= nil and line:find(case[3], 1, true) ~= nil, tostring(line))
			end)
		end)
	end

	for _, case in ipairs({
		{ "answers a status without committing", "disk full", "disk full" },
		{ "answers no usable receipt", nil, "invalid publication receipt" },
	}) do
		helpers.it("says why when a first file " .. case[1], function()
			World.with(function(world)
				package.loaded["core.fs.adapters.file_system"].path_status = function() return "absent" end
				world.create = function() return true, "exists", case[2] end
			end, function(_, world)
				helpers.assert_eq(world.initialised, false)
				local line = logged(world, "publication remains incomplete")
				helpers.assert_true(line:find(case[3] .. " (exists)", 1, true) ~= nil, line)
			end)
		end)
	end
end)
