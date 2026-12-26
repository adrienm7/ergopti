--- tests/unit/shortcuts/engine/bindings/test_bindings_reentrancy.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Reentrancy and Snapshots
--- DESCRIPTION:
--- A native factory or release can run a lifecycle call in the middle of
--- another one, and a pause leaves a snapshot behind. These cases check that
--- neither leaves the registry blocked, stale or delivering.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"
local FACTORY = WRAP .. ".factory"

--- Runs a scenario over a started layer holding the wrap tap.
local function started(options, scenario)
	Desk.with_bindings(options, function(bindings, desk)
		helpers.assert_eq(bindings.enable(WRAP), true)
		helpers.assert_eq(bindings.start(), true)
		Desk.forget(desk)
		scenario(bindings, desk)
	end)
end

--- Declares every child parked, so only the registry's own debts are left.
local function park(desk)
	for _, state in pairs(desk.state) do state.paused, state.pending = true, false end
end

helpers.describe("bindings: a lifecycle call inside a factory", function()
	for _, edge in ipairs({ "stop", "pause", "pause_hotkeys_only" }) do
		helpers.it("leaves the registry free for a preference edit after " .. edge, function()
			Desk.with_bindings(nil, function(bindings, desk)
				bindings.pause()
				bindings.enable(WRAP)
				local edited
				desk.hooks[FACTORY] = function()
					desk.hooks[FACTORY] = nil
					bindings[edge]()
					edited = bindings.enable(WRAP)
				end
				bindings.resume_after_pause(true)
				helpers.assert_eq(Desk.logged(desk.errors, "a start transaction is pending"), false,
					table.concat(desk.errors, "\n"))
				helpers.assert_eq(edited, true)
			end)
		end)
	end

	helpers.it("retries nothing while the start that recorded the refusal is running", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			bindings.pause()
			bindings.enable(WRAP)
			local attempts, answer = 0, nil
			local function hook(id)
				return function()
					attempts = attempts + 1
					if attempts == 1 then desk.answers[id .. ".factory"] = "nil" end
					if attempts == 2 then answer = bindings.bind_pending() end
				end
			end
			desk.hooks[FACTORY] = hook(WRAP)
			desk.hooks["tap_keys.factory"] = hook("tap_keys")
			helpers.assert_eq(bindings.resume_after_pause(true), true)
			helpers.assert_eq(answer, false, "one refusal is pending")
			helpers.assert_eq(attempts, 2)
		end)
	end)

	helpers.it("keeps the hotkey a release callback bound again", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.hooks[FACTORY] = function()
				desk.hooks[FACTORY] = nil
				desk.hooks[RELEASE] = function()
					desk.hooks[RELEASE] = nil
					bindings.release_pause_admission()
					bindings.start()
				end
				bindings.pause()
			end
			helpers.assert_eq(bindings.enable(WRAP), false, "the first acquisition was superseded")
			helpers.assert_eq(bindings.is_bound(WRAP), true, "the newer hotkey stays owned")
		end)
	end)

	helpers.it("owes an acquisition still running over parked children", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.stop()
			local owed
			desk.hooks[FACTORY] = function() owed = bindings.has_pause_debt() end
			bindings.enable(WRAP)
			helpers.assert_eq(owed, true)
		end)
	end)
end)

helpers.describe("bindings: a second start and a refused start", function()
	helpers.it("leave no transaction pending", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.disable(WRAP), true)
			helpers.assert_eq(bindings.enable(WRAP), true)
			desk.answers["awake.stop_awake"] = false
			bindings.stop()
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(bindings.enable(WRAP), true)
			helpers.assert_eq(Desk.logged(desk.errors, "a start transaction is pending"), false)
		end)
	end)

	helpers.it("seeds the keep-awake jitter once the start commits", function()
		Desk.with_bindings(nil, function(bindings)
			local seeds, seed = 0, math.randomseed
			math.randomseed = function(...) seeds = seeds + 1; return seed(...) end
			local ok, detail = pcall(bindings.start)
			math.randomseed = seed
			helpers.assert_true(ok, tostring(detail))
			helpers.assert_eq(seeds, 1)
		end)
	end)
end)

helpers.describe("bindings: the pause snapshot", function()
	local RESTARTS = {
		["a start"] = function(bindings) return bindings.start() end,
		["a hotkey resume"] = function(bindings) return bindings.resume_hotkeys_after_pause() end,
	}
	for label, restart in pairs(RESTARTS) do
		helpers.it("is spent by " .. label .. " that follows the pause", function()
			started(nil, function(bindings, desk)
				bindings.pause()
				bindings.release_pause_admission()
				helpers.assert_eq(restart(bindings), true)
				Desk.forget(desk)
				helpers.assert_eq(bindings.resume_after_pause(), true)
				helpers.assert_eq(Desk.take(desk), "", "the keep-awake is not resumed a second time")
			end)
		end)
	end

	helpers.it("is dropped by a stop that had work left", function()
		started(nil, function(bindings, desk)
			bindings.pause()
			desk.state.text.paused = false
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	helpers.it("is dropped by a resume of a keep-awake that cannot resume", function()
		started({ without = { "system.resume_awake" } }, function(bindings)
			bindings.pause()
			bindings.resume_after_pause()
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	for _, without in ipairs({ {}, { "system.resume_awake" } }) do
		helpers.it("owes no rebind once resumed, " .. (#without == 0 and "with" or "without")
			.. " a keep-awake resume", function()
			started({ without = without }, function(bindings, desk)
				bindings.pause_hotkeys_only()
				helpers.assert_eq(bindings.resume_rebind_after_pause(), true)
				helpers.assert_eq(bindings.has_pause_debt(), false)
				helpers.assert_eq(#desk.errors, 0)
			end)
		end)
	end

	helpers.it("logs no error for a pause that settled", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_eq(#desk.errors, 0)
		end)
	end)
end)

helpers.describe("bindings: a rebind that stays owed", function()
	helpers.it("is owed after a refused re-arm, even over parked children", function()
		started(nil, function(bindings, desk)
			desk.hooks[FACTORY] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.rebind(), false)
			park(desk)
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("is owed after hotkeys were paused, even over parked children", function()
		started(nil, function(bindings, desk)
			bindings.pause_hotkeys_only()
			park(desk)
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("is owed when the rebind snapshot cannot be restored", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.stop()
			desk.answers["text.resume"] = false
			helpers.assert_eq(bindings.resume_rebind_after_pause(), false)
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("survives a start the layer refused", function()
		started(nil, function(bindings, desk)
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			desk.hooks[FACTORY] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.start(), false)
			park(desk)
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("touches no child, parked or not, in either direction", function()
		started(nil, function(bindings, desk)
			desk.state.pixel.paused = true
			helpers.assert_eq(bindings.rebind(), true)
			helpers.assert_eq(Desk.take(desk), RELEASE .. "," .. FACTORY)
			helpers.assert_eq(bindings.pause_hotkeys_only(), true)
			Desk.forget(desk)
			helpers.assert_eq(bindings.resume_hotkeys_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), FACTORY)
		end)
	end)

	helpers.it("silences a hotkey the rebind cannot release", function()
		started(nil, function(bindings, desk)
			bindings.stop()
			bindings.release_pause_admission()
			bindings.enable(WRAP)
			bindings.start()
			local admitted = desk.handles[#desk.handles].args[2]
			desk.answers[RELEASE] = false
			helpers.assert_eq(bindings.rebind(), false)
			helpers.assert_eq(admitted(), false)
		end)
	end)
end)

return true
