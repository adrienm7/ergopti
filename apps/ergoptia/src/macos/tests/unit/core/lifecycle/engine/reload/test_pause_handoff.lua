--- tests/unit/core/lifecycle/engine/reload/test_pause_handoff.lua

--- ==============================================================================
--- MODULE: Reload Pause Handoff
--- DESCRIPTION:
--- A reload starts a fresh Lua state, which is awake. These cases end one driver
--- and start the next over the same persistent store: the real script control
--- decides what the user asked for, the real termination coordinator carries it,
--- and the real hand-over writes and consumes it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local HANDOFF = "core.lifecycle.engine.reload.pause_handoff"
local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
local STORAGE = "core.fs.adapters.storage"
local KEY = "reload_while_paused"

--- A persistent store that outlives every driver of one case.
local function new_store()
	local store = { values = {} }
	store.port = {
		set = function(key, value)
			if store.refuse_set then return false end
			store.values[key] = value
			return true
		end,
		read_exact = function(key)
			if store.refuse_read then return false, nil end
			return true, store.values[key]
		end,
		delete = function(key) store.values[key] = nil; return true end,
		delete_exact = function(key)
			if store.refuse_delete then return false end
			store.values[key] = nil
			return true
		end,
	}
	return store
end

--- Runs one driver: a fresh script control that restored what the store holds.
--- @param store table
--- @param scenario function Receives the desk and the handoff.
local function driver(store, scenario)
	Desk.run(function(desk)
		helpers.with_fresh_modules({ HANDOFF, STORAGE }, function()
			package.loaded[STORAGE] = store.port
			local handoff = require(HANDOFF)
			desk.start(true)
			desk.restored = handoff.restore(desk.sc)
			scenario(desk, handoff)
		end)
	end)
end

--- Requests a reload through the real coordinator.
--- @param desk table
--- @param handoff table
--- @param options table|nil { before_mark = function, refused = boolean }
local function reload(desk, handoff, options)
	options = options or {}
	helpers.with_fresh_modules({ COORDINATOR }, function()
		local coordinator = require(COORDINATOR)
		local reloads = 0
		local function accept() return true end
		helpers.assert_true(coordinator.init({
			request_lease = function(_, on_fenced)
				if options.before_mark then options.before_mark() end
				on_fenced(true, "fenced")
				return true
			end,
			drain_input = function(on_idle) on_idle(); return true end,
			teardown = accept,
			begin_drain = function(on_drained) on_drained(true); return true end,
			finalize_teardown = accept,
			reload = function()
				if options.refused then error("the native reload was refused") end
				reloads = reloads + 1
			end,
			exit = accept, fatal_exit = accept, fatal_exit_code = 1,
			capture_pause = desk.sc.is_pause_wanted,
			mark_reload = function(paused) handoff.publish(paused); return true end,
			clear_reload = handoff.retract,
			schedule = function() return { stop = accept } end,
			user_exit_deadline_seconds = 1, reload_deadline_seconds = 1,
		}))
		coordinator.request_reload("test")
		helpers.assert_eq(reloads, options.refused and 0 or 1)
	end)
end

--- Brings a driver to the state a step ends it in.
local function ask(desk, paused)
	if paused then desk.sc.pause_all() else desk.sc.resume_all() end
	helpers.assert_eq(desk.sc.is_paused(), paused)
end

helpers.describe("reload pause: the cases the three systems share", function()
	local file = assert(io.open(helpers.shared("tests/corpus/control/reload_pause_vectors.json"), "r"))
	local cases = require("core.text.engine.json").decode(assert(file:read("*a"))).cases
	file:close()
	helpers.assert_true(#cases > 0, "the shared cases are listed")
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			local store = new_store()
			for number, step in ipairs(case.steps) do
				driver(store, function(desk, handoff)
					ask(desk, step.paused)
					if step["end"] ~= "stop" then
						reload(desk, handoff, { refused = step["end"] == "refused_reload" })
					end
				end)
				if step.next_paused ~= nil then
					-- Read on a copy: the next step's own driver restores the store.
					local successor = new_store()
					for key, value in pairs(store.values) do successor.values[key] = value end
					successor.refuse_delete = step.record == "kept"
					driver(successor, function(desk)
						helpers.assert_eq(desk.sc.is_paused(), step.next_paused, case.name .. ", step " .. number)
						helpers.assert_eq(next(successor.values) == nil, step.record ~= "kept", "the record is consumed")
					end)
				end
			end
		end)
	end
end)

helpers.describe("reload pause: what macOS adds", function()
	helpers.it("starts awake after the resume that reloads on purpose, although its own reload refuses it", function()
		-- The app's own Karabiner runtime starts once per Lua state, so a resume may
		-- reload: script control is still paused then, and stays so when the reload
		-- takes the lease the resume was waiting for.
		local store = new_store()
		driver(store, function(desk, handoff)
			helpers.assert_eq(desk.sc.stop(), true)
			desk.start()
			desk.pause()
			helpers.assert_eq(desk.sc.is_paused(), true)
			desk.sc.resume_all()
			desk.turn()
			helpers.assert_eq({ desk.sc.is_paused(), desk.sc.is_pause_wanted() }, { true, false })
			reload(desk, handoff, { before_mark = function()
				desk.answer(false, "shutdown-in-progress")
				helpers.assert_eq({ desk.sc.is_paused(), desk.sc.is_pause_wanted() }, { true, true })
			end })
		end)
		driver(store, function(desk) helpers.assert_eq(desk.sc.is_paused(), false) end)
	end)

	helpers.it("pauses through the running Karabiner integration, not beside it", function()
		local store = new_store()
		store.values[KEY] = true
		Desk.run(function(desk)
			helpers.with_fresh_modules({ HANDOFF, STORAGE }, function()
				package.loaded[STORAGE] = store.port
				desk.start()
				helpers.assert_eq(require(HANDOFF).restore(desk.sc), true)
				helpers.assert_eq(desk.sc.is_paused(), false, "the remapper has not answered yet")
				desk.turn()
				desk.answer(true, "paused")
				helpers.assert_eq(desk.sc.is_paused(), true)
			end)
		end)
	end)

	helpers.it("starts awake and says so when the record cannot be read, removed or understood", function()
		for label, prepare in pairs({
			unreadable = function(store) store.refuse_read = true end,
			kept = function(store) store.refuse_delete = true end,
			unknown = function(store) store.values[KEY] = "yes" end,
		}) do
			local store = new_store()
			store.values[KEY] = true
			prepare(store)
			driver(store, function(desk)
				helpers.assert_eq({ desk.restored, desk.sc.is_paused() }, { false, false }, label)
				helpers.assert_true(desk.logged("error", "the driver stays awake"), label)
			end)
		end
	end)

	helpers.it("reports a pause it could not record, and refuses a state that is none", function()
		local store = new_store()
		driver(store, function(desk, handoff)
			store.refuse_set = true
			helpers.assert_eq(handoff.publish(true), false)
			helpers.assert_true(desk.logged("error", "the driver starts awake after this reload"))
			local ok, err = pcall(function() return handoff.publish(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "paused must be a boolean")
		end)
	end)
end)

return true
