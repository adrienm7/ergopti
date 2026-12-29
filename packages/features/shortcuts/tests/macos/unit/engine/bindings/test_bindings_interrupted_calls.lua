--- tests/unit/shortcuts/engine/bindings/test_bindings_interrupted_calls.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Interrupted Calls
--- DESCRIPTION:
--- A child owner, a factory or a release can call back into the registry while
--- it is in the middle of a transition. These cases read what the registry
--- answers there and what it holds afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"
local FACTORY = WRAP .. ".factory"
local TAP_FACTORY = "tap_keys.factory"

--- Runs a callback once, the next time a boundary is reached.
local function once(desk, key, callback)
	desk.hooks[key] = function()
		desk.hooks[key] = nil
		callback()
	end
end

--- Reads has_pause_debt() while every other child looks consistent.
local function debt_seen_from_apps(bindings, desk)
	local paused = desk.state.apps.paused
	desk.state.apps.paused = false
	local debt = bindings.has_pause_debt()
	desk.state.apps.paused = paused
	return debt
end

helpers.describe("bindings debt: visible as soon as an edge fails", function()
	for _, case in ipairs({
		{ name = "a missing lifecycle function",
			arrange = function(desk) desk.facades.text.pause_text_actions = nil end },
		{ name = "a refused lifecycle call", arrange = function(desk)
			desk.answers["text.pause"] = false
			desk.hooks["text.pause"] = function() desk.state.text.paused = false end
		end },
	}) do
		helpers.it("reports the debt of " .. case.name .. " to the next child", function()
			Desk.started(nil, function(bindings, desk)
				case.arrange(desk)
				local seen
				once(desk, "apps.pause", function() seen = debt_seen_from_apps(bindings, desk) end)
				helpers.assert_eq(bindings.pause(), false)
				helpers.assert_eq(seen, true)
			end)
		end)
	end

	helpers.it("reports a resume that committed without opening during its rollback", function()
		Desk.started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.pause(), true)
			desk.hooks["text.resume"] = function() desk.state.text.paused = true end
			local seen
			once(desk, "text.pause", function() seen = bindings.has_pause_debt() end)
			helpers.assert_eq(bindings.resume_after_pause(), false)
			helpers.assert_eq(seen, true)
		end)
	end)

	helpers.it("calls a child that takes no claim without any argument", function()
		Desk.started(nil, function(bindings, desk)
			local counts = {}
			for _, name in ipairs({ "pause_apps_actions", "is_apps_actions_paused" }) do
				local inner = desk.facades.apps[name]
				desk.facades.apps[name] = function(...)
					counts[name] = select("#", ...)
					return inner(...)
				end
			end
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_eq(counts.pause_apps_actions, 0)
			helpers.assert_eq(counts.is_apps_actions_paused, 0)
		end)
	end)
end)

helpers.describe("bindings: a lifecycle call inside a child or a release", function()
	helpers.it("survives a release that disables the sibling hotkey", function()
		Desk.started({ assigned = true }, function(bindings, desk)
			local function cross(other)
				return function()
					desk.hooks["tap_keys.release"], desk.hooks[RELEASE] = nil, nil
					bindings.disable(other)
				end
			end
			desk.hooks["tap_keys.release"] = cross(WRAP)
			desk.hooks[RELEASE] = cross("tap_keys")
			helpers.assert_eq(pcall(bindings.stop), true)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
			helpers.assert_eq(bindings.is_bound("tap_keys"), false)
			helpers.assert_eq(bindings.stop(), true)
		end)
	end)

	helpers.it("stops a layer that a child started during a cleanup resume", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.pause()
			once(desk, "text.pause", function() bindings.start() end)
			bindings.resume_after_pause()
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
		end)
	end)

	helpers.it("never turns the layer on from a pause taken during a cleanup resume", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.pause()
			once(desk, "text.pause", function()
				bindings.start()
				bindings.pause()
			end)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	for _, edge in ipairs({ "resume_after_pause", "resume_hotkeys_after_pause" }) do
		helpers.it("supersedes a hotkey whose factory called " .. edge, function()
			Desk.started(nil, function(bindings, desk)
				helpers.assert_eq(bindings.disable(WRAP), true)
				local inner
				once(desk, FACTORY, function() inner = bindings[edge]() end)
				helpers.assert_eq(bindings.enable(WRAP), false)
				helpers.assert_eq(inner, true)
				helpers.assert_eq(bindings.is_bound(WRAP), false)
			end)
		end)
	end
end)

--- Runs a scenario where the start refused both hotkeys.
--- @param refusal string What the factories answer.
--- @param scenario function Receives (bindings, desk).
local function both_refused(refusal, scenario)
	Desk.with_bindings({ assigned = true }, function(bindings, desk)
		bindings.enable(WRAP)
		desk.answers[TAP_FACTORY], desk.answers[FACTORY] = refusal, refusal
		bindings.start()
		Desk.take(desk)
		scenario(bindings, desk)
	end)
end

--- Retries once with a factory that pauses the layer, leaving refusals behind.
local function pause_from_retry(bindings, desk)
	once(desk, TAP_FACTORY, function() bindings.pause() end)
	helpers.assert_eq(bindings.bind_pending(), false)
end

helpers.describe("bindings retries around a pause", function()
	for _, refusal in ipairs({ "nil", "raise" }) do
		helpers.it("keeps both hotkeys listed when a retry that answers " .. refusal .. " pauses", function()
			both_refused(refusal, function(bindings, desk)
				pause_from_retry(bindings, desk)
				local pending = bindings.pending_bindings()
				helpers.assert_not_nil(pending.tap_keys)
				helpers.assert_not_nil(pending[WRAP])
			end)
		end)
	end

	helpers.it("retries nothing on a stopped layer whose admission is open again", function()
		both_refused("nil", function(bindings, desk)
			pause_from_retry(bindings, desk)
			bindings.release_pause_admission()
			Desk.take(desk)
			helpers.assert_eq(bindings.bind_pending(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("retries nothing while a pause is settling the children", function()
		both_refused("nil", function(bindings, desk)
			local retried
			once(desk, "text.pause", function()
				Desk.take(desk)
				bindings.bind_pending()
				retried = Desk.take(desk)
			end)
			bindings.pause()
			helpers.assert_eq(retried, "")
		end)
	end)

	helpers.it("drops a refusal left behind when the next start no longer wants that hotkey", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			desk.answers[TAP_FACTORY] = "nil"
			bindings.start()
			pause_from_retry(bindings, desk)
			desk.assigned = false
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(next(bindings.pending_bindings()), nil)
		end)
	end)

	helpers.it("reads the assignments again before a retried tap dispatcher starts", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			desk.answers[TAP_FACTORY] = "nil"
			bindings.start()
			desk.answers[TAP_FACTORY] = nil
			desk.loaded_with = nil
			local loaded
			desk.hooks[TAP_FACTORY] = function() loaded = desk.loaded_with end
			helpers.assert_eq(bindings.bind_pending(), true)
			helpers.assert_eq(loaded, desk.is_assignable)
		end)
	end)

	helpers.it("rejects a start paused while the assignments are read, with its reason", function()
		Desk.with_bindings(nil, function(bindings, desk)
			once(desk, "tap_keys.has_assignments", function() bindings.pause() end)
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(Desk.logged(desk.errors, "lifecycle changed before final commit"), true,
				table.concat(desk.errors, "\n"))
		end)
	end)
end)
