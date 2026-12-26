--- tests/unit/keyboard/engine/runtime_owner/test_owner_states.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner State Table
--- DESCRIPTION:
--- What keyboard/adapters/runtime/owner.lua answers, reports and logs for each
--- request in each state: initialization, release, start, stop, restart and the
--- capture request.
---
--- ROOT CAUSE ENCODED: an owner released, restarted or bound again while a
--- capture, an admission or a close of another Karabiner is still under way
--- would let two runtimes hold the keyboards at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_owner"
local OPTIONS = { close_other_instances = true }

--- Binds a fresh owner to a modelled Mac.
--- @param tweak function|nil Receives the world before the binding.
--- @return table owner
--- @return table world
local function bound(tweak)
	local world = Fixture.new_world()
	if tweak then tweak(world) end
	local owner = require("keyboard.adapters.runtime.owner")
	helpers.assert_eq(owner.init(world.ports), true)
	return owner, world
end

--- Brings an owner to a named state.
--- @type table<string, function>
local REACH = {
	idle = function() return bound() end,
	starting = function()
		local owner, world = bound(function(w) w.deferred = true end)
		owner.start(OPTIONS)
		return owner, world
	end,
	admitted = function()
		local owner, world = bound()
		owner.start(OPTIONS)
		return owner, world
	end,
	peers_starting = function()
		local owner, world = bound(function(w) w.capture_settles_sync = false end)
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		return owner, world
	end,
	ready = function()
		local owner, world = bound(function(w) w.capture_settles_sync = false end)
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		Fixture.admit_stream(world)
		return owner, world
	end,
	unavailable = function()
		local owner, world = bound(function(w) w.pinned = nil end)
		owner.start(OPTIONS)
		return owner, world
	end,
	failed = function()
		local owner, world = bound(function(w) w.probe_fails = true end)
		owner.start(OPTIONS)
		return owner, world
	end,
	stopping = function()
		local owner, world = bound(function(w) w.capture_settles_sync = false end)
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		owner.stop()
		return owner, world
	end,
	stopped = function()
		local owner, world = bound()
		owner.stop()
		return owner, world
	end,
}

--- What each state answers: admitted(), release(), start(), ensure_peers() and stop().
local TABLE = {
	{ "idle", admitted = false, release = true, start = true, capture = false, stop = { true } },
	{ "starting", admitted = false, release = false, start = false, capture = false, stop = { true } },
	{ "admitted", admitted = true, release = false, start = false, capture = true, stop = { true } },
	{ "peers_starting", admitted = true, release = false, start = false, capture = true, stop = { false, "capture_pending" } },
	{ "ready", admitted = true, release = false, start = false, capture = true, stop = { false, "capture_pending" } },
	{ "unavailable", admitted = false, release = true, start = true, capture = false, stop = { true } },
	{ "failed", admitted = false, release = true, start = true, capture = false, stop = { true } },
	{ "stopping", admitted = false, release = false, start = false, capture = false, stop = { false, "capture_pending" } },
	{ "stopped", admitted = false, release = true, start = true, capture = false, stop = { true } },
}





-- ==================================
-- ==================================
-- ======= 1/ The State Table =======
-- ==================================
-- ==================================

helpers.describe("owned runtime owner: every request in every state", function()
	for _, row in ipairs(TABLE) do
		local name = row[1]

		Scope.it("answers a release while " .. name, function(logs)
			local owner = REACH[name]()
			helpers.assert_eq(owner.status().state, name)
			helpers.assert_eq(owner.admitted(), row.admitted)
			helpers.assert_eq(owner.release(), row.release)
			if row.release then
				helpers.assert_eq(owner.status(), { state = "uninitialized", capture_spent = false })
				logs.one("info", LOG, "released")
			else
				helpers.assert_eq(owner.status().state, name)
				logs.one("warn", LOG, "release refused", name)
			end
		end)

		Scope.it("answers a start while " .. name, function(logs)
			local owner, world = REACH[name]()
			world.pinned, world.probe_fails = { virtual_hid_version = "8.5.0", capture = {} }, false
			logs.clear()
			helpers.assert_eq(owner.start(OPTIONS), row.start)
			helpers.assert_eq(owner.status().state, row.start and "admitted" or name)
			if row.start then
				logs.one("start", LOG, "Admitting")
				logs.one("success", LOG, "admitted")
			else
				logs.one("warn", LOG, "start refused", name)
			end
		end)

		Scope.it("answers a capture request while " .. name, function(logs)
			local owner = REACH[name]()
			logs.clear()
			helpers.assert_eq(owner.ensure_peers(function() end), row.capture)
			helpers.assert_eq(logs.count("warn"), row.capture and 0 or 1)
			if not row.capture then logs.one("warn", LOG, "capture refused", name) end
		end)

		Scope.it("answers a stop while " .. name, function(logs)
			local owner = REACH[name]()
			logs.clear()
			helpers.assert_eq({ owner.stop() }, row.stop)
			helpers.assert_eq(owner.status().state, row.stop[1] and "stopped" or "stopping")
			local begins = (name == "stopping" or name == "stopped") and 0 or 1
			helpers.assert_eq(logs.count("start"), begins, "a repeated stop is not a new one")
			helpers.assert_eq(logs.count("success"), (row.stop[1] and name ~= "stopped") and 1 or 0)
			helpers.assert_eq(logs.count("error"), 0, "nobody has to observe a stop")
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ Binding The Ports ========
-- =====================================
-- =====================================

helpers.describe("owned runtime owner: binding", function()
	Scope.it("is uninitialized, releases nothing and stops nothing before its binding", function(logs)
		local owner = require("keyboard.adapters.runtime.owner")
		helpers.assert_eq(owner.status(), { state = "uninitialized", capture_spent = false })
		helpers.assert_eq(owner.release(), true)
		helpers.assert_eq({ owner.stop(function() error("nothing was stopped") end) }, { true })
		Scope.raises("not initialized", function() owner.start(OPTIONS) end)
		Scope.raises("not initialized", function() owner.restart(OPTIONS) end)
		helpers.assert_eq(#logs.lines, 0, "a refused request announces nothing")
	end)

	Scope.it("logs its binding, and refuses a second one", function(logs)
		local owner, world = bound()
		logs.one("start", LOG, "Initializing")
		logs.one("success", LOG, "nothing is started")
		logs.one("debug", LOG, "state: idle.")
		helpers.assert_eq(logs.count("warn"), 0)
		helpers.assert_eq(owner.init(world.ports), false)
		logs.one("warn", LOG, "already initialized")
		helpers.assert_eq(world.calls.states, { "idle" })
	end)

	Scope.it("ignores the loss report of an earlier binding", function()
		local owner, first = bound()
		helpers.assert_eq(owner.release(), true)
		local second = Fixture.new_world()
		owner.init(second.ports)
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		Fixture.admit_stream(second)
		first.lost_callback("an earlier capture")
		helpers.assert_eq(owner.status().state, "ready")
	end)

	Scope.it("forgets the spent capture with its binding", function()
		local owner, world = REACH.ready()
		owner.stop()
		world.capture_stop_callback()
		helpers.assert_eq(owner.status().capture_spent, true, "a stop does not give the capture back")
		helpers.assert_eq(owner.release(), true)
		helpers.assert_eq(owner.status().capture_spent, false)
	end)

	Scope.it("forgets the waiting callers of a binding released on its failure", function()
		local owner, world
		owner, world = bound(function(w)
			w.capture_accepts = false
			w.ports.observer = function(state) if state == "failed" then owner.release() end end
		end)
		owner.start(OPTIONS)
		local record = Fixture.start_peers(owner)
		helpers.assert_eq(#world.calls.capture_start, 1)
		helpers.assert_eq(record.calls, {})
		helpers.assert_eq(owner.status().state, "uninitialized")
	end)

	Scope.it("runs without an observer, and survives one that raises", function(logs)
		bound(function(w) w.ports.observer = nil end)
		helpers.assert_eq(logs.count("error"), 0)
		package.loaded["keyboard.adapters.runtime.owner"] = nil
		local owner = bound(function(w) w.ports.observer = function(state) error("observer broke on " .. state) end end)
		logs.one("error", LOG, "observer", "broke on idle")
		owner.start(OPTIONS)
		helpers.assert_eq(owner.status().state, "admitted")
		logs.one("error", LOG, "observer", "broke on admitted")
	end)

	Scope.it("tells its observer each state with its reason", function(logs)
		local seen = {}
		local owner = bound(function(w)
			w.pinned = nil
			w.ports.observer = function(state, why) seen[#seen + 1] = { state, why } end
		end)
		owner.start(OPTIONS)
		helpers.assert_eq(seen, { { "idle" }, { "starting" }, { "unavailable", "artifact_unpinned" } })
		logs.one("debug", LOG, "unavailable (artifact_unpinned)")
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ What Is Retained =======
-- ===================================
-- ===================================

helpers.describe("owned runtime owner: a release refused by one retained thing", function()
	Scope.it("refuses while the capture is being requested, before it exists", function()
		local owner, answer
		owner = bound(function(w)
			w.capture_accepts = false
			local start = w.ports.capture.start
			w.ports.capture.start = function(options)
				answer = owner.release()
				return start(options)
			end
		end)
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		helpers.assert_eq(answer, false)
	end)

	Scope.it("refuses in the middle of a stop that retains no capture", function()
		local owner, answer
		owner = bound(function(w)
			w.ports.observer = function(state) if state == "stopping" then answer = owner.release() end end
		end)
		owner.stop()
		helpers.assert_eq(answer, false)
	end)

	Scope.it("refuses while ready, even after a second settlement report of an earlier capture", function()
		local owner, world = REACH.ready()
		owner.stop()
		local settle = world.capture_stop_callback
		settle()
		owner.start(OPTIONS)
		world.capture_state = "starting"
		Fixture.start_peers(owner)
		Fixture.admit_stream(world)
		settle()
		helpers.assert_eq(owner.status().state, "ready")
		helpers.assert_eq(owner.release(), false)
	end)

	Scope.it("refuses a failed owner until its lost capture settles", function()
		local owner, world = REACH.ready()
		world.lost_callback("gone")
		helpers.assert_eq(owner.status().state, "failed")
		helpers.assert_eq(owner.release(), false)
		world.capture_stop_callback()
		helpers.assert_eq(owner.release(), true)
	end)

	Scope.it("refuses a failed owner whose close of another Karabiner is unanswered", function()
		local owner, finish_close
		owner = bound(function(w)
			w.ports.coexistence.detect = function(callback) callback(1); callback(nil) end
			w.ports.coexistence.close = function(callback) finish_close = callback end
		end)
		owner.start(OPTIONS)
		helpers.assert_eq(owner.status().state, "failed")
		helpers.assert_eq(owner.release(), false)
		finish_close(true)
		helpers.assert_eq(owner.release(), true)
	end)
end)
