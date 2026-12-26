--- tests/unit/layouts/engine/emulation/test_number_row_live_ports.lua

--- ==============================================================================
--- MODULE: Number Row Options, Exact Answers (Linux)
--- DESCRIPTION:
--- test_number_row_live.lua replays the menu's choices. These cases state what
--- a caller is handed: the five values of each outcome, the layout manager's
--- own collaborators passed on unchanged, and a choice that is stored even when
--- nobody waits for its effect. Without collaborators the daemon's own modules
--- answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")
local Live, logged = Logged.load("layouts.engine.emulation.number_row_live")

local ROWS = { order = "digits", edges = true }

--- Collaborators that write down each call to the layout manager.
--- @param options table { path, installed, outcome, dispatched, stored }
--- @return table deps
--- @return table calls
local function collaborators(options)
	local calls, registry_deps = {}, { marker = "the registry's own" }
	local function note(name, passed) calls[#calls + 1] = name; helpers.assert_true(passed == registry_deps, name) end
	return {
		registry_deps = registry_deps,
		preferences = { settings = function() return ROWS end, set = function() return options.stored end },
		registry = {
			live_path = function(passed) note("live_path", passed); return options.path, "wayland" end,
			snapshot = function(passed) note("snapshot", passed); return { installed = options.installed } end,
			apply_rows = function(id, rows, done, passed)
				note("apply_rows", passed)
				helpers.assert_eq({ id == nil, rows }, { true, ROWS }, "the layout manager picks the layout")
				local outcome = options.outcome
				if outcome then done(outcome[1], outcome[2], outcome[3], outcome[4], outcome[5]) end
				return options.dispatched
			end,
		},
	}, calls
end

--- Every value a callback got, with its count, so a trailing nil is seen.
local function capture()
	local got = {}
	return got, function(...) got.n = select("#", ...); for index = 1, got.n do got[index] = (select(index, ...)) end end
end

helpers.describe("number row options: exact answers", function()
	helpers.it("names the session and says why the options cannot be applied", function()
		for _, case in ipairs({
			{ { path = "x11", installed = { ergol = {} } }, true, nil },
			{ { path = nil, installed = { ergol = {} } }, false, "session_unsupported" },
			{ { path = "x11", installed = {} }, false, "no_source_layout" },
			{ { path = "x11", installed = nil }, false, "no_source_layout" },
		}) do
			local deps = collaborators(case[1])
			helpers.assert_eq({ Live.session_supports_live(deps) }, { case[1].path ~= nil, "wayland" })
			local available, reason = Live.available(deps)
			helpers.assert_eq(available, case[2])
			helpers.assert_eq(reason, case[3])
		end
	end)

	helpers.it("hands on the applied rows, or the code, detail and live code of a refusal", function()
		local applied, on_applied = capture()
		local deps = collaborators({ dispatched = true, outcome = { true, { id = "ergol", rows = { order = "digits" } }, "extra" } })
		helpers.assert_eq(Live.apply_stored(on_applied, deps), true)
		helpers.assert_eq(applied, { true, nil, nil, nil, { order = "digits" }, n = 5 })
		helpers.assert_eq(#logged.info, 1, "a field report counts one line per live apply")
		helpers.assert_contains(logged.info[1], "digits")
		helpers.assert_contains(logged.info[1], "true")
		local refused, on_refused = capture()
		deps = collaborators({ dispatched = false, outcome = { false, "live_apply_failed", "why", "message", "stale_keymap" } })
		helpers.assert_eq(Live.apply_stored(on_refused, deps), false, "the caller learns nothing was dispatched")
		helpers.assert_eq(#logged.info, 1)
		helpers.assert_eq(refused, { false, "live_apply_failed", "why", "stale_keymap", nil, n = 5 })
	end)

	helpers.it("stores a choice nobody waits for, and applies it only where it can", function()
		for _, case in ipairs({ { "x11", { "live_path", "snapshot", "apply_rows" } }, { nil, { "live_path" } } }) do
			local deps, calls = collaborators({ path = case[1], installed = { ergol = {} }, stored = true,
				outcome = { true, { rows = {} } } })
			helpers.assert_eq(Live.set("order", "digits", nil, deps), true)
			helpers.assert_eq(calls, case[2])
		end
		local deps, calls = collaborators({ path = "x11", stored = "maybe" })
		helpers.assert_eq(Live.set("order", "digits", nil, deps), false, "only an exact yes is a stored choice")
		helpers.assert_eq(calls, {})
		local got, on_done = capture()
		deps = collaborators({ path = nil, stored = true })
		Live.set("order", "digits", on_done, deps)
		helpers.assert_eq(got, { false, "session_unsupported", nil, nil, nil, n = 5 })
	end)

	helpers.it("asks the daemon's own preferences and layout manager by default", function()
		Logged.with({
			["layouts.engine.emulation.number_row_preferences"] = { settings = function() return ROWS end },
			["layouts.engine.registry.registry"] = { live_path = function(passed) return passed == nil and "x11" or nil, "x11" end },
		}, function()
			helpers.assert_eq(Live.stored(), ROWS)
			helpers.assert_eq({ Live.session_supports_live() }, { true, "x11" })
		end)
	end)
end)
