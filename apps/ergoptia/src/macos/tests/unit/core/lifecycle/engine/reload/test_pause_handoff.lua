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
local CHORDS_KEY = "reload_paused_chords"

--- A persistent store that outlives every driver of one case.
local function new_store()
	local store = { values = {} }
	store.port = {
		set = function(key, value)
			if store.refuse_set == true or store.refuse_set == key then return false end
			store.values[key] = value
			return true
		end,
		read_exact = function(key)
			if store.refuse_read then return false, nil end
			return true, store.values[key]
		end,
		delete = function(key)
			if store.refuse_chords_delete then return false end
			store.values[key] = nil
			return true
		end,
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
--- @param configure function|nil Applies the saved configuration, as the menu does at boot.
--- @param remapper boolean|nil Whether Karabiner, switched off, is there to read the plan.
local function driver(store, scenario, configure, remapper)
	Desk.run(function(desk)
		helpers.with_fresh_modules({ HANDOFF, STORAGE }, function()
			package.loaded[STORAGE] = store.port
			local handoff = require(HANDOFF)
			if remapper then desk.enabled = false end
			desk.start(not remapper)
			desk.held = handoff.hold_chords(desk.sc)
			if configure then configure(desk) end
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
			mark_reload = function(paused) handoff.publish(paused, desk.sc.pause_chords_text()); return true end,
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

--- The slot that toggles the pause now, nil when none does.
local function pause_slot(desk)
	local found
	for _, slot in ipairs(desk.sc.slots()) do
		if desk.sc.hint_slot("script_pause_toggle") == slot.id and desk.sc.slot_runs(slot.id) then
			helpers.assert_nil(found, "one slot toggles the pause")
			found = slot.id
		end
	end
	return found
end

local function read_corpus(name)
	local file = assert(io.open(helpers.shared("tests/corpus/control/" .. name), "r"))
	local document = require("core.text.engine.json").decode(assert(file:read("*a")))
	file:close()
	return document
end

--- Changes the chords as the menu does; `saved` is config.toml.
local function change(desk, saved, changes)
	for key, value in pairs(changes) do
		if saved then saved[key] = value end
		if key == "chords_enabled" then
			helpers.assert_true(desk.sc.set_chords_enabled(value))
		else
			helpers.assert_true(desk.sc.set_shortcut_action(key, value))
		end
	end
end

--- Runs one driver of a shared case: what it changes, what resumes it, how it ends.
local function run_step(desk, handoff, step, saved, label)
	if step.before then change(desk, saved, step.before) end
	ask(desk, true)
	if step.during then change(desk, saved, step.during) end
	helpers.assert_eq(pause_slot(desk), step.resumes, label)
	if step["end"] == "reload" or step["end"] == "refused_reload" then
		reload(desk, handoff, { refused = step["end"] == "refused_reload" })
	end
	-- A last driver, or one whose reload was refused, is resumed.
	if step["end"] == nil or step["end"] == "refused_reload" then
		ask(desk, false)
		helpers.assert_eq(pause_slot(desk), step["then"], label .. ", resumed")
		for key, value in pairs(saved) do
			if key == "chords_enabled" then
				helpers.assert_eq(desk.sc.chords_enabled(), value, label)
			else
				helpers.assert_eq(desk.sc.get_shortcut_actions()[key], value, label)
			end
		end
	end
end

helpers.describe("reload pause: the chord that resumes, in the cases the three systems share", function()
	local corpus = read_corpus("paused_chord_vectors.json")
	helpers.assert_true(#corpus.cases > 0, "the shared cases are listed")
	for _, case in ipairs(corpus.cases) do
		helpers.it(case.name, function()
			local store, saved = new_store(), {}
			for key, value in pairs(corpus.configured) do saved[key] = value end
			for number, step in ipairs(case.drivers) do
				local label = case.name .. ", driver " .. number
				driver(store, function(desk, handoff)
					local reloaded = number > 1 and case.drivers[number - 1]["end"] == "reload"
					helpers.assert_eq(desk.sc.is_paused(), reloaded, label)
					run_step(desk, handoff, step, saved, label)
				end, function(desk) change(desk, nil, saved) end)
			end
		end)
	end

	helpers.it("writes the text the three systems write", function()
		driver(new_store(), function(desk)
			change(desk, nil, corpus.configured)
			helpers.assert_eq(desk.sc.pause_chords_text(), corpus.carried_text)
		end)
	end)
end)

helpers.describe("reload pause: the chords on macOS", function()
	helpers.it("holds the chords before Karabiner reads its plan, and asks for the new plan on the resume", function()
		local store, carried = new_store(), read_corpus("paused_chord_vectors.json").carried_text
		store.values[KEY], store.values[CHORDS_KEY] = true, carried
		driver(store, function(desk)
			helpers.assert_eq({ desk.held, desk.restored, desk.sc.is_paused() }, { true, true, true })
			helpers.assert_eq(#desk.later, 0, "the deployed plan is the one of pause time")
			helpers.assert_eq(desk.sc.get_shortcut_actions().script_altgr_enter, "none", "the menu shows the configuration")
			desk.sc.resume_all()
			helpers.assert_eq(#desk.later, 1, "the configured plan is deployed after the resume")
			helpers.assert_nil(desk.sc.karabiner_chords().normal.script_altgr_enter)
		end, function(desk)
			change(desk, nil, { script_altgr_enter = "none", script_altgr_backspace = "script_pause_toggle" })
			local plan = desk.sc.karabiner_chords()
			helpers.assert_eq({ plan.paused.script_altgr_enter, plan.normal.script_altgr_enter }, { true, true })
		end, true)
	end)

	helpers.it("keeps the pause and the configured chords when the carried ones cannot be used", function()
		local carried = read_corpus("paused_chord_vectors.json").carried_text
		for label, chords in pairs({
			number = 5, empty = "", ["no switch"] = (carried:gsub("chords_enabled=1\n", "")),
			["odd switch"] = (carried:gsub("enabled=1", "enabled=2")), ["missing slot"] = (carried:gsub("script_altgr_escape=[^\n]*\n", "")),
			["retired action"] = (carried:gsub("script_quit", "an_action_of_another_build")),
			["unknown slot"] = carried .. "script_altgr_tab=none\n", ["no equals"] = carried .. "noequals\n",
		}) do
			local store = new_store()
			store.values[KEY], store.values[CHORDS_KEY] = true, chords
			driver(store, function(desk)
				helpers.assert_eq({ desk.held, desk.sc.is_paused() }, { false, true }, label)
				helpers.assert_eq(pause_slot(desk), "script_altgr_escape", label)
				helpers.assert_true(desk.logged("error", "the configured chords answer"), label)
				helpers.assert_nil(next(store.values), label .. ": nothing is left for a later start")
			end, function(desk)
				change(desk, nil, { script_altgr_enter = "none", script_altgr_escape = "script_pause_toggle" })
			end)
		end
	end)

	helpers.it("arms the configured chords of a driver whose carried pause is not applied", function()
		local store = new_store()
		store.values[KEY], store.values[CHORDS_KEY] = true, read_corpus("paused_chord_vectors.json").carried_text
		store.refuse_delete = true
		driver(store, function(desk)
			helpers.assert_eq({ desk.held, desk.sc.is_paused() }, { true, false })
			helpers.assert_eq(pause_slot(desk), "script_altgr_escape")
		end, function(desk)
			change(desk, nil, { script_altgr_enter = "none", script_altgr_escape = "script_pause_toggle" })
		end)
	end)

	helpers.it("ends the hold when the restore itself raises", function()
		local store, released = new_store(), 0
		store.values[KEY] = true
		driver(store, function(_, handoff)
			store.values[KEY] = true
			local ok, err = pcall(handoff.restore, { is_paused = function() error("lost") end,
				release_pause_chords = function() released = released + 1 end })
			helpers.assert_eq({ ok, released }, { false, 1 })
			helpers.assert_contains(err, "lost")
		end)
	end)

	helpers.it("records the pause without the chords it could not record", function()
		local store = new_store()
		driver(store, function(desk, handoff)
			store.refuse_set = CHORDS_KEY
			helpers.assert_eq(handoff.publish(true, "chords"), true)
			helpers.assert_eq({ store.values[KEY], store.values[CHORDS_KEY] }, { true, nil })
			helpers.assert_true(desk.logged("error", "the configured ones answer after this reload"))
		end)
	end)
end)

helpers.describe("reload pause: carried chords the store keeps", function()
	helpers.it("restores the pause and says so when the carried chords cannot be removed", function()
		local store = new_store()
		store.values[KEY], store.values[CHORDS_KEY] = true, read_corpus("paused_chord_vectors.json").carried_text
		store.refuse_chords_delete = true
		driver(store, function(desk)
			helpers.assert_eq({ desk.held, desk.restored, desk.sc.is_paused() }, { true, true, true })
			helpers.assert_true(desk.logged("warn", "could not be removed"))
			helpers.assert_nil(store.values[KEY], "the pause is consumed: the chords left there are never read again")
		end)
		driver(store, function(desk) helpers.assert_eq({ desk.held, desk.sc.is_paused() }, { false, false }) end)
	end)
end)

helpers.describe("reload pause: the pause on macOS", function()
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
			helpers.assert_eq(handoff.publish(true, "chords"), false)
			helpers.assert_true(desk.logged("error", "the driver starts awake after this reload"))
			local ok, err = pcall(function() return handoff.publish(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "paused must be a boolean")
		end)
	end)
end)

return true
