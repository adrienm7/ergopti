--- tests/unit/metrics/engine/privacy/test_network_name_cleanup_report.lua

--- ==============================================================================
--- MODULE: What The Wi-Fi Name Cleanup Tells And Hands Over (macOS)
--- DESCRIPTION:
--- The log says that the cleanup began, how many names each place held and why it
--- stopped; the ledger copy is given a clock in milliseconds, or its slices would
--- hold the main thread; a timer that fires after the end changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local CLEANUP = "metrics.engine.privacy.network_name_cleanup"
local OWNED = { CLEANUP, "metrics.engine.privacy.stored_rows_cleanup", "core.logger.engine.logger", "core.events.timer_scheduler", "core.crypto.crypto",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.journal.log_manager",
	"metrics.engine.privacy.text_migration", "core.fs.adapters.ledger_rewrite_files",
	"metrics.engine.journal.ledger_rewrite" }

--- Names each database held, by path; the cache has none.
local HELD = { ["/kept/one"] = 5, ["/kept/two"] = 8, cache = 13 }
local IN_LEDGER = 21

--- @param scenario function fn(cleanup, world); world = { logs, slices, now_ns, armed, copy }
local function with_cleanup(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = { logs = {}, slices = {}, now_ns = 0, armed = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "error" }) do
			logger[level] = function(source, template, ...)
				world.logs[#world.logs + 1] = { level = level, source = source, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function() return world.now_ns end,
			after = function(_, fn) world.slices[#world.slices + 1] = fn return {}, world.armed end,
			cancel = function() return true end,
		}
		package.loaded["core.crypto.crypto"] = { sha256 = function() return "digest" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = {
			get_db = function() return {} end,
			get_meta = function() return nil end,
			replace_event_metadata = function(_, _, options) return HELD[options.path or "cache"] end,
		}
		package.loaded["metrics.engine.journal.log_manager"] = {
			ledger_for_rewrite = function() return { path = "/ledger", is_idle = function() return true end } end,
			kept_cache_copies = function() return { "/kept/one", "/kept/two" } end,
		}
		local function no() return false end
		package.loaded["metrics.engine.privacy.text_migration"] = { is_running = no, is_rewriting = no }
		package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
			identity = function() return "1:1" end, new = function() return { discard = function() end } end,
		}
		package.loaded["metrics.engine.journal.ledger_rewrite"] = { new = function(options)
			world.copy = options
			return { step = function() return "done" end, state = function() return { changed = IN_LEDGER } end }
		end }
		scenario(require(CLEANUP), world)
	end)
end

--- Fires every armed slice, those armed meanwhile included.
local function run(world)
	local index = 1
	while world.slices[index] do
		world.slices[index]()
		index = index + 1
	end
end

helpers.describe("the report of the Wi-Fi name cleanup", function()
	helpers.it("opens, then ends with what each place held", function()
		with_cleanup(function(cleanup, world)
			cleanup.start()
			run(world)
			helpers.assert_eq({ #world.logs, world.logs[1].level, world.logs[2].level }, { 2, "start", "success" })
			for place, count in pairs({ ["the ledger"] = IN_LEDGER, ["the cache"] = 13, ["kept copies"] = 5 + 8 }) do
				helpers.assert_eq(tonumber(world.logs[2].text:match("(%-?%d+) in " .. place)), count, place)
			end
		end)
	end)

	helpers.it("says that no timer could be armed, and which module says it", function()
		with_cleanup(function(cleanup, world)
			world.armed = false
			cleanup.start()
			local last = world.logs[#world.logs]
			helpers.assert_eq(last.level, "error")
			helpers.assert_true(last.text:find("could not be scheduled", 1, true) ~= nil, last.text)
			helpers.assert_true(last.source:find("network_name_cleanup", 1, true) ~= nil, last.source)
		end)
	end)
end)

helpers.describe("the slices of the Wi-Fi name cleanup", function()
	helpers.it("are timed in milliseconds", function()
		with_cleanup(function(cleanup, world)
			cleanup.start()
			run(world)
			world.now_ns = 3 * 1e9
			helpers.assert_eq(world.copy.now_ms(), 3000.0)
		end)
	end)

	helpers.it("do nothing once the cleanup is over", function()
		with_cleanup(function(cleanup, world)
			cleanup.start()
			run(world)
			local logged = #world.logs
			world.slices[1]()
			helpers.assert_eq(#world.logs, logged)
		end)
	end)
end)
