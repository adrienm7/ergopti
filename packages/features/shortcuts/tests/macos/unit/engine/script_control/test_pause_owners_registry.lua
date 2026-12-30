--- tests/unit/shortcuts/engine/script_control/test_pause_owners_registry.lua

--- ==============================================================================
--- MODULE: Script Control Pause Owner Registry
--- DESCRIPTION:
--- Owners created at runtime join the pause under a fixed name, in a fixed
--- order; one that joins a paused driver is quiesced at once, and one that
--- refuses is either released or kept until a resume settles it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local function started(scenario)
	Desk.run(function(desk)
		desk.enabled = false
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end)
end

--- An owner whose two operations are recorded and can be told to fail.
local function owner(desk, name)
	local function operation(suffix)
		return function()
			local key = name .. "." .. suffix
			desk.calls[#desk.calls + 1] = key
			if desk.fail[key] == "false" then return false, key .. " refused" end
			return true
		end
	end
	return { pause = operation("pause"), resume = operation("resume") }
end

helpers.describe("script control: runtime pause owners", function()
	helpers.it("pauses registered owners first, in the fixed order", function()
		started(function(desk)
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "startup")), true)
			helpers.assert_eq(desk.sc.register_pause_owner("mlx_dependency_bootstrap", owner(desk, "bootstrap")), true)
			helpers.assert_true(desk.logged("debug", "Pause owner registered: llm_startup."))
			helpers.assert_eq(#desk.calls, 0, "an active driver pauses nothing at registration")
			desk.sc.pause_all()
			helpers.assert_eq(desk.calls[1], "bootstrap.pause")
			helpers.assert_eq(desk.calls[2], "startup.pause")
			helpers.assert_eq(desk.calls[3], "keymap.pause")
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("bootstrap.resume"), 1)
			helpers.assert_eq(desk.count("startup.resume"), 1)
		end)
	end)

	helpers.it("names the owner's refusal", function()
		started(function(desk)
			desk.sc.register_pause_owner("llm_startup", owner(desk, "startup"))
			desk.fail["startup.pause"] = "false"
			desk.sc.pause_all()
			helpers.assert_true(desk.logged("error", "llm_startup.pause returned false"))
			desk.fail = {}
			desk.sc.pause_all()
			desk.fail["startup.resume"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error", "llm_startup.resume returned false"))
		end)
	end)

	helpers.it("refuses an unknown name, a partial owner and a replacement", function()
		started(function(desk)
			local first = owner(desk, "startup")
			local bad = {
				{ "stranger", owner(desk, "stranger") },
				{ "llm_startup", "owner" },
				{ "llm_startup", { pause = first.pause } },
				{ "llm_startup", { resume = first.resume } },
			}
			for _, case in ipairs(bad) do
				desk.forget_logs()
				helpers.assert_eq(desk.sc.register_pause_owner(case[1], case[2]), false)
				helpers.assert_true(desk.logged("error", "Pause-owner registration rejected for '" .. case[1] .. "'."))
			end
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", first), true)
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", first), true)
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "other")), false)
			helpers.assert_true(desk.logged("error",
				"Pause-owner 'llm_startup' is already registered; replacement refused."))
			desk.sc.pause_all()
			helpers.assert_eq(desk.count("startup.pause"), 1)
			helpers.assert_eq(desk.count("other.pause"), 0)
		end)
	end)

	helpers.it("quiesces an owner that joins a paused driver, to restore it on resume", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.clear()
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "late")), true)
			helpers.assert_eq(desk.count("late.pause"), 1)
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("late.resume"), 1)
		end)
		Desk.run(function(desk)
			desk.sc.pause_all()
			for i = #desk.calls, 1, -1 do desk.calls[i] = nil end
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "late")), true)
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("late.resume"), 1)
		end)
	end)
end)

helpers.describe("script control: owners that cannot join a pause", function()
	helpers.it("releases an owner that cannot join but restores itself", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.fail["late.pause"] = "false"
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "late")), false)
			helpers.assert_eq(desk.count("late.resume"), 1)
			helpers.assert_true(desk.logged("error",
				"Pause-owner 'llm_startup' could not join the settled pause: llm_startup.pause returned false"))
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
			desk.clear()
			desk.fail = {}
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "next")), true,
				"the name is free again")
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("late.resume"), 0)
			helpers.assert_eq(desk.count("next.resume"), 1)
		end)
	end)

	helpers.it("keeps an owner that can neither join nor restore itself", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.fail["late.pause"] = "false"
			desk.fail["late.resume"] = "false"
			helpers.assert_eq(desk.sc.register_pause_owner("llm_startup", owner(desk, "late")), true)
			helpers.assert_true(desk.logged("error",
				"Pause-owner 'llm_startup' registration rollback remains owned: llm_startup.resume returned false"))
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			desk.clear()
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_true(desk.logged("error",
				"retained resume rollback debt: llm_startup.resume retained rollback returned false"))
			helpers.assert_eq(desk.count("late.pause"), 1, "the re-pause is retried first")
			desk.fail = {}
			helpers.assert_eq(desk.sc.resume_all(), true)
			helpers.assert_eq(desk.count("late.resume"), 1)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("owes one re-pause per owner however often its registration fails", function()
		started(function(desk)
			desk.sc.pause_all()
			local late = owner(desk, "late")
			desk.fail["late.pause"] = "false"
			desk.fail["late.resume"] = "false"
			desk.sc.register_pause_owner("llm_startup", late)
			desk.sc.register_pause_owner("llm_startup", late)
			desk.clear()
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("late.pause"), 1)
		end)
	end)

	helpers.it("aborts a resume that a late re-pause debt left incomplete", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.hooks["keystats.resync"] = nil
			desk.hooks["keymap.resume"] = function()
				desk.hooks["keymap.resume"] = nil
				desk.fail["late.pause"] = "false"
				desk.fail["late.resume"] = "false"
				desk.sc.register_pause_owner("llm_startup", owner(desk, "late"))
			end
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)
end)

local function last(records) return records[#records] end

--- A started driver with an observer of the pause's lifecycle.
local function observed(scenario)
	started(function(desk)
		local records, watcher = {}, {}
		local token = desk.sc.bind_physical_pause_observer(watcher, 100, function(record)
			records[#records + 1] = record
			return true
		end)
		helpers.assert_true(token ~= nil)
		local ticks = 0
		package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
			ticks = ticks + 1
			return 1000 + ticks
		end
		scenario(desk, records, watcher, token)
	end)
end

helpers.describe("script control: the pause observer", function()
	helpers.it("receives the settled state of a pause, a resume and a stop", function()
		observed(function(desk, records)
			desk.sc.pause_all()
			helpers.assert_eq(last(records).source, "pause")
			helpers.assert_eq(last(records).paused, true)
			helpers.assert_eq(last(records).settled, true)
			helpers.assert_eq(last(records).admission_released, false)
			helpers.assert_eq(last(records).complete, true)
			desk.sc.resume_all()
			helpers.assert_eq(last(records).source, "resume")
			helpers.assert_eq(last(records).paused, false)
			helpers.assert_eq(last(records).admission_released, true)
			helpers.assert_eq(last(records).complete, true)
			desk.sc.stop()
			helpers.assert_eq(last(records).source, "stop")
			helpers.assert_eq(last(records).complete, false)
		end)
	end)

	helpers.it("does not call a state settled while anything is owed", function()
		observed(function(desk, records)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["keymap.resume"] = "false"
			desk.sc.pause_all()
			helpers.assert_eq(last(records).settled, false, "a refused inverse is still owed")
			desk.fail = { ["input.release"] = "false", ["keymap.pause"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(last(records).settled, false, "synthetic input is still closed")
		end)
	end)

	helpers.it("stops receiving once detached, and only its own owner detaches it", function()
		observed(function(desk, records, watcher, token)
			helpers.assert_eq(desk.sc.unbind_physical_pause_observer({}, token), false)
			helpers.assert_eq(desk.sc.unbind_physical_pause_observer(watcher, token), true)
			local seen = #records
			desk.sc.pause_all()
			helpers.assert_eq(#records, seen)
		end)
	end)
end)

helpers.describe("script control: binding the pause observer", function()
	helpers.it("can ask for the current state at binding, and names a bad request", function()
		started(function(desk)
			local records = {}
			local function receive(record) records[#records + 1] = record; return true end
			local ticks = 0
			package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
				ticks = ticks + 1
				return 1000 + ticks
			end
			local token, reason = desk.sc.bind_physical_pause_observer({}, 100, receive, nil, "yes")
			helpers.assert_nil(token)
			helpers.assert_eq(reason, "Invalid initial lifecycle observation option")
			for _, capacity in ipairs({ 1.5, "1" }) do
				token, reason = desk.sc.bind_physical_pause_observer({}, capacity, receive)
				helpers.assert_nil(token)
				helpers.assert_eq(reason, "Invalid native pause receipt budget")
			end
			local watcher = {}
			token = desk.sc.bind_physical_pause_observer(watcher, 100, receive, nil, false)
			helpers.assert_eq(#records, 1)
			desk.sc.unbind_physical_pause_observer(watcher, token)
			records = {}
			helpers.assert_true(desk.sc.bind_physical_pause_observer(watcher, 100, receive, nil, true) ~= nil)
			helpers.assert_eq(records[2].source, "initial_snapshot")
			helpers.assert_eq(records[2].paused, false)
			helpers.assert_eq(records[2].observation_complete, true)
		end)
	end)

	helpers.it("retires an observer whose clock is wrong, and logs it", function()
		started(function(desk)
			package.loaded["shortcuts.adapters.physical_observation_clock"].now = function() return -1 end
			local token = desk.sc.bind_physical_pause_observer({}, 100, function() return true end)
			helpers.assert_nil(token)
			helpers.assert_true(desk.logged("error",
				"Physical pause observer retired: Invalid or unordered native lifecycle clock."))
		end)
	end)

	helpers.it("lets a stop that raises through after the observer saw it", function()
		observed(function(desk, records)
			desk.hooks = {}
			package.loaded["core.logger.engine.logger"].start = function() error("logger exploded", 0) end
			local ok, err = pcall(desk.sc.stop)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "logger exploded")
			helpers.assert_eq(last(records).source, "stop")
		end)
	end)
end)
