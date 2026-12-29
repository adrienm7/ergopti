--- tests/unit/updater/engine/test_auto_check_race_guards.lua

--- ==============================================================================
--- MODULE: Automatic Check Race Guards (macOS)
--- DESCRIPTION:
--- Late, doubled and retired callbacks of the timer and both transports change
--- nothing, and a start reports whether the schedule it restarted holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.auto_check_world")

local with_world, wrote, texts = World.with_world, World.wrote, World.texts

local DOWN = { status = 0, error = "down" }
local BEHIND = "The wall clock moved behind startup; restarting the update-check boot delay."

helpers.describe("automatic check: the timer callback", function()
	helpers.it("keeps a timer it could not cancel when that timer fires", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.cancel_answer = false
			helpers.assert_eq(owner.stop(), false)
			world.timers[1].fn()
			helpers.assert_eq(owner.stop(), false, "the handle is still owned")
			helpers.assert_eq(#world.cancels, 2)
		end)
	end)

	helpers.it("owns nothing after a timer fired that arms no other", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.state.update_check_interval_seconds = 0
			world.fire()
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(#world.cancels, 0)
		end)
	end)

	helpers.it("does nothing before the start", function()
		with_world(function(world)
			world.new()._evaluate()
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.reads, 0)
		end)
	end)

	helpers.it("says nothing about the clock or a schedule switched off at the start", function()
		with_world(function(world, lines)
			world.new().start()
			for _, line in ipairs(texts(lines, "info")) do helpers.assert_true(line ~= BEHIND, line) end
		end)
		with_world(function(world, lines)
			world.state.update_check_interval_seconds = 0
			world.new().start()
			helpers.assert_eq(texts(lines, "debug"), {})
		end)
	end)

	for label, pause in pairs({ paused = true, unknown = "unknown", due = false }) do
		helpers.it("restarts a schedule that is already due (" .. label .. ")", function()
			with_world(function(world)
				local owner = world.new()
				owner.start()
				world.now = world.now + world.timing.boot_check_delay_sec
				world.paused = pause
				helpers.assert_eq(owner.start(), true)
				world.after = function(handle) return handle, false end
				helpers.assert_eq(owner.start(), false, "a due schedule without its next timer did not start")
			end)
		end)
	end
end)

helpers.describe("automatic check: doubled and retired answers", function()
	helpers.it("reads one answer of the list request", function()
		with_world(function(world)
			world.due()
			world.requests[1].callback(World.answer())
			world.requests[1].callback({ ok = true, status = 200, body = "[{}]" })
			helpers.assert_eq(world.record().failures, 0)
		end)
	end)

	helpers.it("discards the feed answer of a session restarted meanwhile", function()
		with_world(function(world)
			local owner = world.due()
			world.requests[1].callback(DOWN)
			owner.start()
			world.requests[2].callback(World.feed({ World.NEW }))
			helpers.assert_nil(world.record().last_check_at)
		end)
	end)

	helpers.it("names a transfer that answered no status", function()
		with_world(function(world, lines)
			world.due()
			world.requests[1].callback({ ok = false })
			wrote(lines, "info", "Background check: the GitHub API gave no list (HTTP 0); reading the Atom feed.")
		end)
	end)

	helpers.it("seeds a new record from the clock and the processor time", function()
		with_world(function(world)
			local clock = os.clock
			os.clock = function() return 5000.5 end
			world.now = World.T0 + 4294967296
			local ok, err = pcall(function() world.new().check_record() end)
			os.clock = clock
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(world.record().seed,
				string.format("%08x%08x", World.T0, 5000500000 % 4294967296))
		end)
	end)

	helpers.it("accepts addresses that open with the repository", function()
		with_world(function(world)
			local Files = require("core.fs.adapters.file_system")
			local Json = require("core.text.engine.json")
			local read = Files.read
			local handle = assert(io.open(helpers.shared("updater/data/defaults.json"), "rb"))
			local defaults = Json.decode(handle:read("*a"))
			handle:close()
			defaults.update_check.releases_url = "{owner}/{repo}/list"
			defaults.release_sources.atom_feed_url = "{owner}/{repo}.atom"
			Files.read = function() return Json.encode(defaults) end
			local ok, config = pcall(world.AutoCheck.load_config)
			Files.read = read
			helpers.assert_true(ok, tostring(config))
			helpers.assert_eq(config.releases_url, "adrienm7/ergopti/list")
			helpers.assert_eq(config.feed_url, "adrienm7/ergopti.atom")
		end)
	end)
end)

helpers.describe("manual check: late and retired answers", function()
	helpers.it("calls only an HTTP 5xx answer an unavailable service", function()
		for status, state in pairs({ [499] = "error", [500] = "unavailable", [599] = "unavailable",
			[600] = "error" }) do
			with_world(function(world)
				world.new()
				local answers = world.check()
				world.requests[1].callback({ status = status })
				world.requests[2].callback(DOWN)
				helpers.assert_eq(answers[1].state, state, tostring(status))
			end)
		end
	end)

	helpers.it("delivers nothing when the owner stops while the list is judged", function()
		with_world(function(world)
			local answers = {}
			world.new(function(o) o.system_refusal = function() world.owner.stop() end end)
			answers = world.check()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(#answers, 0)
		end)
	end)

	helpers.it("records nothing for a request refused by a stopped owner", function()
		with_world(function(world)
			world.new()
			world.dispatch = function()
				world.owner.stop()
				return false
			end
			world.check()
			helpers.assert_nil(world.record())
		end)
	end)

	helpers.it("ignores a late answer of a request it already failed", function()
		with_world(function(world)
			world.new()
			world.dispatch = function() return false end
			local answers = world.check()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world.record().failures, 1)
		end)
	end)

	helpers.it("lets no older success undo a newer failure", function()
		with_world(function(world)
			world.new()
			world.check()
			world.check()
			world.requests[2].callback({ ok = true, status = 200, body = "[{}]" })
			world.requests[1].callback(World.answer())
			helpers.assert_eq(world.record().failures, 1)
			helpers.assert_nil(world.owner.latest())
		end)
	end)
end)

helpers.describe("automatic check: what a stop, a restart and a channel change forget", function()
	--- Lets the boot delay pass and runs one evaluation.
	local function later(world)
		world.now = world.now + world.timing.boot_check_delay_sec
		world.owner._evaluate()
	end

	helpers.it("cancels its timer once and evaluates nothing after a stop", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(#world.cancels, 1)
			later(world)
			helpers.assert_eq({ #world.requests, #world.timers }, { 0, 1 })
		end)
	end)

	helpers.it("seeds the record at the start even with checks switched off", function()
		with_world(function(world)
			world.state.update_check_interval_seconds = 0
			world.new().start()
			helpers.assert_eq(type(world.record().seed), "string")
		end)
	end)

	helpers.it("evaluates nothing after a restart its stuck timer refused", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.cancel_answer = false
			helpers.assert_eq(owner.start(), false)
			later(world)
			helpers.assert_eq(#world.requests, 0)
		end)
	end)

	helpers.it("frees the in-flight slot when started again", function()
		with_world(function(world)
			world.due()
			world.owner.start()
			world.owner._evaluate()
			helpers.assert_eq(#world.requests, 2)
		end)
	end)

	for _, restart in ipairs({ false, true }) do
		helpers.it("drops an answer asked before a channel change (restart=" .. tostring(restart) .. ")", function()
			with_world(function(world)
				local owner = world.due()
				owner.on_channel_changed()
				if restart then owner.start() end
				local sent = #world.requests
				world.requests[1].callback(DOWN)
				helpers.assert_eq(#world.requests, sent, "no feed is read for the dropped request")
				world.requests[1].callback(World.answer())
				helpers.assert_nil(world.record().last_check_at)
				helpers.assert_nil(owner.latest())
			end)
		end)
	end
end)

helpers.describe("automatic check: answers nobody waits for any more", function()
	helpers.it("ignores the answer of a request already reported as not sent", function()
		with_world(function(world)
			world.dispatch = function() return false end
			world.due()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(world.record().failures, 1)
			helpers.assert_eq(#world.announced, 0)
		end)
	end)

	helpers.it("tells an older failed manual check what the record says now", function()
		with_world(function(world)
			world.new()
			local first = world.check()
			world.check()
			world.requests[2].callback(World.answer())
			world.requests[1].callback({ ok = true, status = 200, body = "[{}]" })
			helpers.assert_eq(first[1].stale, false)
		end)
	end)
end)
