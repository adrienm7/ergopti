--- tests/unit/metrics/engine/keystats/test_keystats_open_sessions.lua

--- ==============================================================================
--- MODULE: Keystats Open Sessions (Linux)
--- DESCRIPTION:
--- The session and burst still open when the daemon dies are recorded with
--- each write. The next daemon must credit exactly what a clean stop would
--- have, and a damaged record must credit nothing at all. Also: the filters
--- turned back on must drop the time of what is in front.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Json = require("core.text.engine.json")

local APP = "editor"

--- Every committed session and burst row, in a stable order, as text.
local function rows_of(w)
	local found = {}
	for _, kind in ipairs({ "session", "burst" }) do
		for _, args in ipairs(w.upserts(kind)) do
			local row = args[1]
			local keys = {}
			for key in pairs(row) do keys[#keys + 1] = key end
			table.sort(keys)
			local parts = { kind }
			for _, key in ipairs(keys) do
				local value = row[key]
				parts[#parts + 1] = key .. "=" .. (type(value) == "table" and Json.encode(value) or tostring(value))
			end
			found[#found + 1] = table.concat(parts, " ")
		end
	end
	table.sort(found)
	return found
end

--- Fast typing in two applications, with uneven gaps so that no sum is trivial.
local function typing(w)
	for _, gap in ipairs({ 100, 90, 210, 130, 80, 170, 60 }) do w.kl.on_keydown("a", w.advance(gap), "zed") end
	for _, gap in ipairs({ 100, 40, 310, 20, 55, 95 }) do w.kl.on_keydown("b", w.advance(gap), "abc") end
end

helpers.describe("keystats hands an open session to the next daemon", function()
	Home.it("credits after a crash what a clean stop would have credited", function()
		local record, stopped, recovered
		World.run(function(w)
			typing(w)
			w.kl.flush()
			record = w.upserts("open_walk")[1][1]
			helpers.assert_eq(#rows_of(w), 0, "nothing is credited while it is open")
		end)
		World.run(function(w)
			typing(w)
			w.kl.stop()
			stopped = rows_of(w)
		end)
		World.run(function(w)
			w.kl.flush()
			recovered = rows_of(w)
		end, { open_walk = record })
		helpers.assert_true(#stopped > 0, "a stop credits the open session")
		helpers.assert_eq(recovered, stopped)
		helpers.assert_true(record:find('"app":"abc"', 1, true) < record:find('"app":"zed"', 1, true), record)
		helpers.assert_eq(#Json.decode(record), 2, record)
	end)

	local good = '{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null}'
	for index, bad in ipairs({
		'{"date":"2026-03-09","app":"x","session":["40",60000]}',
		'{"date":"2026-03-09","app":"x","session":[40,-1]}',
		'{"date":"2026-03-09","app":"x","burst":[1,2]}',
		'{"date":"2026-03-09","app":7,"session":[40,60000]}',
		'{"date":"2026-3-9","app":"x","session":[40,60000]}',
		'7',
	}) do
		World.it("credits no record of a list holding a damaged one, " .. index, function(w)
			w.kl.flush()
			helpers.assert_eq(rows_of(w), {})
		end, { open_walk = "[" .. good .. "," .. bad .. "]" })
	end

	World.it("credits a record whose figures are zero", function(w)
		w.kl.flush()
		helpers.assert_eq(w.upserts("open_walk")[1][1], "[]")
	end, { open_walk = '[{"date":"2026-03-09","app":"mail","session":[0,0],"burst":[0,0,0,0]}]' })
end)

helpers.describe("keystats drops the front application's time when a filter closes on it", function()
	--- Focuses, changes a setting, waits and writes.
	local function after(w, app, setting)
		w.kl.observe_hold_focus(app)
		w.kl.set_window_title(app, "t", w.advance(0))
		w.kl.on_app_focus(app, w.now)
		w.advance(1000)
		setting()
		w.advance(60000)
		w.kl.flush()
		return w.app_day(app).app_time_ms or 0
	end

	World.it("at an exclusion of that application", function(w)
		helpers.assert_eq(after(w, "bank", function() w.kl.set_disabled_apps({ "bank" }) end), 0)
		helpers.assert_eq(#w.upserts("title"), 0)
	end)

	World.it("at the password-manager filter turned back on", function(w)
		w.kl.set_secure_filter_enabled(false)
		helpers.assert_eq(after(w, "keepassxc", function() w.kl.set_secure_filter_enabled(true) end), 0)
	end)

	World.it("at the system prompt filter turned back on", function(w)
		w.kl.set_system_auth_filter_enabled(false)
		helpers.assert_eq(after(w, "sudo", function() w.kl.set_system_auth_filter_enabled(true) end), 0)
	end)

	World.it("at a restored configuration that excludes it", function(w)
		local configuration = w.kl.configuration_snapshot()
		configuration.disabled_apps = { "bank" }
		helpers.assert_eq(after(w, "bank", function() w.kl.apply_configuration(configuration) end), 0)
	end)

	World.it("replaces a restored list whole and refuses it once stopping", function(w)
		local configuration = w.kl.configuration_snapshot()
		configuration.disabled_apps = { "a", "b", "c" }
		w.kl.apply_configuration(configuration)
		configuration.disabled_apps = { "d" }
		w.kl.apply_configuration(configuration)
		helpers.assert_eq(w.kl.get_disabled_apps(), { "d" })
		helpers.assert_eq(w.kl.is_app_excluded("a"), false)
		w.kl.stop()
		helpers.assert_eq(w.kl.apply_configuration(configuration), false)
	end)
end)
