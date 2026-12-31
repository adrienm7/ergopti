--- tests/unit/metrics/engine/privacy/test_network_name_cleanup_steps.lua

--- ==============================================================================
--- MODULE: Stored Wi-Fi Name Cleanup, Step By Step (macOS)
--- DESCRIPTION:
--- Drives the cleanup over scripted writer, ledger copy and timer: when it
--- starts, how long it waits, what ends it, and that a failure records nothing
--- and is reported without the stored values.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "metrics.engine.privacy.network_name_cleanup", "core.logger.engine.logger",
	"metrics.engine.privacy.stored_rows_cleanup",
	"core.events.timer_scheduler", "core.crypto.crypto", "metrics.engine.journal.sqlite_writer",
	"metrics.engine.journal.log_manager", "metrics.engine.privacy.text_migration",
	"core.fs.adapters.ledger_rewrite_files", "metrics.engine.journal.ledger_rewrite" }

local function with_cleanup(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = { db = {}, queue = {}, errors = {}, replaced = {}, idle = true, armed = true,
			status = { "done" }, rewrites = 0, cancelled = 0, discarded = 0, stages = {}, cancelled_timers = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, template, ...) world.errors[#world.errors + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function() return 0 end,
			after = function(delay, fn)
				world.queue[#world.queue + 1] = { delay = delay, fn = fn }
				return {}, world.armed
			end,
			cancel = function() world.cancelled_timers = world.cancelled_timers + 1 end,
		}
		package.loaded["core.crypto.crypto"] = { sha256 = function() return "digest" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = {
			get_db = function() return world.db end,
			get_meta = function() return world.record end,
			replace_event_metadata = function(action, _, options)
				world.replaced[#world.replaced + 1] = { action = action, path = options.path, record = options.record }
				if world.refuse == (options.path or "cache") then return nil end
				if options.record then world.record = options.record.value end
				return 1
			end,
		}
		package.loaded["metrics.engine.journal.log_manager"] = {
			ledger_for_rewrite = function()
				if world.no_ledger then return nil end
				return { path = "/ledger", is_idle = function() return world.idle end }
			end,
			kept_cache_copies = function() return { "/kept" } end,
		}
		package.loaded["metrics.engine.privacy.text_migration"] = {
			is_running = function() return world.sealing end, is_rewriting = function() return world.rewriting end,
		}
		package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
			identity = function() return world.file or (not world.missing and "1:1" or nil) end,
			new = function(_, _, suffix)
				world.stages[#world.stages + 1] = suffix
				return { discard = function() world.discarded = world.discarded + 1 end }
			end,
		}
		package.loaded["metrics.engine.journal.ledger_rewrite"] = { NO_LEDGER = "the ledger is missing", new = function(options)
			world.rewrites, world.budget = world.rewrites + 1, options.budget_ms
			return {
				step = function()
					if world.raise then error("ledger text: Home Network") end
					return table.remove(world.status, 1) or "done", world.reason
				end,
				state = function() return { changed = 2 } end,
				cancel = function() world.cancelled = world.cancelled + 1 end,
			}
		end }
		--- Runs the next armed slice and returns its delay.
		function world.tick()
			local slice = table.remove(world.queue, 1)
			if not slice then return nil end
			slice.fn()
			return slice.delay
		end
		function world.run()
			for _ = 1, 20 do
				if not world.tick() then return end
			end
		end
		scenario(world, require("metrics.engine.privacy.network_name_cleanup"))
	end)
end

helpers.describe("starting the Wi-Fi name cleanup", function()
	helpers.it("needs an open cache that does not record it as done", function()
		with_cleanup(function(world, cleanup)
			world.db = nil
			helpers.assert_eq(cleanup.start(), false)
			world.db, world.record = {}, "1"
			helpers.assert_eq(cleanup.start(), false)
			helpers.assert_eq(#world.queue, 0)
			world.record = "0"
			helpers.assert_eq(cleanup.start(), true)
			helpers.assert_eq(cleanup.start(), true)
			helpers.assert_eq(#world.queue, 1, "one cleanup at a time")
			helpers.assert_eq(world.queue[1].delay, 0.05)
		end)
	end)

	helpers.it("reports a timer that cannot be armed and can be asked again", function()
		with_cleanup(function(world, cleanup)
			world.armed = false
			helpers.assert_eq(cleanup.start(), false)
			helpers.assert_eq(world.cancelled_timers, 1)
			helpers.assert_eq(#world.errors, 1)
			world.armed = true
			helpers.assert_eq(cleanup.start(), true)
		end)
	end)
end)

helpers.describe("running the Wi-Fi name cleanup", function()
	for _, case in ipairs({
		{ "a vault pass runs", function(world) world.sealing = true end },
		{ "the ledger is being rewritten", function(world) world.rewriting = true end },
		{ "the ledger is not available", function(world) world.no_ledger = true end },
		{ "the ledger is being appended to", function(world) world.idle = false end },
	}) do
		helpers.it("waits five seconds while " .. case[1], function()
			with_cleanup(function(world, cleanup)
				case[2](world)
				cleanup.start()
				world.tick()
				helpers.assert_eq(world.queue[1].delay, 5)
				helpers.assert_eq(world.rewrites, 0)
				helpers.assert_eq(#world.replaced, 0)
			end)
		end)
	end

	helpers.it("copies the ledger first, then the kept copies, then the cache with its record", function()
		with_cleanup(function(world, cleanup)
			world.status = { "more", "done" }
			cleanup.start()
			world.tick()
			helpers.assert_eq(world.queue[1].delay, 0.05)
			helpers.assert_eq(#world.replaced, 0)
			world.run()
			helpers.assert_eq(world.rewrites, 1, "one copy, resumed")
			helpers.assert_eq(world.discarded, 1)
			helpers.assert_eq(world.stages[1], ".network-names")
			helpers.assert_eq(world.budget, 15)
			helpers.assert_eq(#world.replaced, 2)
			helpers.assert_eq(world.replaced[1].path, "/kept")
			helpers.assert_nil(world.replaced[1].record)
			helpers.assert_nil(world.replaced[2].path)
			helpers.assert_eq(world.record, "1")
			helpers.assert_eq(#world.errors, 0)
			helpers.assert_eq(cleanup.start(), false)
		end)
	end)
end)

helpers.describe("what ends the Wi-Fi name cleanup", function()
	helpers.it("starts its copy again when the ledger became another file", function()
		with_cleanup(function(world, cleanup)
			world.status = { "more" }
			cleanup.start()
			world.tick()
			world.file = "1:2"
			world.run()
			helpers.assert_eq(world.cancelled, 1)
			helpers.assert_eq(world.rewrites, 2)
		end)
	end)

	for _, case in ipairs({
		{ "the ledger is missing", function(world) world.missing = true end, "the ledger is missing" },
		{ "the copy fails", function(world) world.status, world.reason = { "failed" }, "read refused" end,
			"read refused" },
		{ "the copy fails without a reason", function(world) world.status = { "failed" } end,
			"the ledger could not be copied" },
		{ "a step raises", function(world) world.raise = true end, "a step raised an error" },
		{ "a kept copy refuses", function(world) world.refuse = "/kept" end, "a database refused the change" },
		{ "the cache refuses", function(world) world.refuse = "cache" end, "a database refused the change" },
	}) do
		helpers.it("records nothing when " .. case[1], function()
			with_cleanup(function(world, cleanup)
				case[2](world)
				cleanup.start()
				world.run()
				helpers.assert_eq(#world.queue, 0)
				helpers.assert_nil(world.record)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_true(world.errors[1]:find(case[3], 1, true) ~= nil, world.errors[1])
				helpers.assert_nil(world.errors[1]:find("Home Network", 1, true))
				world.missing, world.raise, world.refuse, world.status = nil, nil, nil, { "done" }
				helpers.assert_eq(cleanup.start(), true, "the next start tries again")
				helpers.assert_eq(#world.queue, 1)
			end)
		end)
	end

	helpers.it("stops quietly when the cache closes", function()
		with_cleanup(function(world, cleanup)
			world.status = { "more" }
			cleanup.start()
			world.tick()
			world.db = nil
			world.run()
			helpers.assert_eq(world.cancelled, 1, "the copy in flight is dropped")
			helpers.assert_eq(#world.errors, 0)
			helpers.assert_eq(#world.replaced, 0)
		end)
	end)
end)
