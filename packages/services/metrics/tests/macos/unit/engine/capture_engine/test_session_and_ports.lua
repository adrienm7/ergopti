--- tests/unit/metrics/engine/capture_engine/test_session_and_ports.lua

--- ==============================================================================
--- MODULE: Session Limits, State Names and Saved Read Tests
--- DESCRIPTION:
--- The exact limits of a typing session, the strict preference names and the
--- file ports of the saved dashboard read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("metrics.engine.session_machine")
local StateKeys = require("metrics.engine.state_keys")

local LIMITS = { micro_idle_ms = 100, session_timeout_ms = 1000 }

--- A fresh state and the rows it writes.
local function session()
	local state = { session_start_time = 0, session_last_active = 0, is_micro_idle = false }
	local rows = {}
	return state, rows, function(row) rows[#rows + 1] = row end
end

helpers.describe("session limits", function()
	helpers.it("opens on a keystroke only, then keeps alive on any input", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 5, false)
		helpers.assert_eq({ state.session_start_time, state.session_last_active, #rows }, { 0, 0, 0 })
		Session.input(state, append, LIMITS, 1, true)
		Session.input(state, append, LIMITS, 50, false)
		helpers.assert_eq({ state.session_start_time, state.session_last_active }, { 1, 50 })
		helpers.assert_eq(rows, { { type = "session_start" } })
	end)

	helpers.it("idles strictly after the idle limit and ends strictly after the timeout", function()
		local state, rows, append = session()
		helpers.assert_eq(Session.tick(state, append, LIMITS, 5000), nil)
		Session.input(state, append, LIMITS, 10, true)
		helpers.assert_eq(Session.tick(state, append, LIMITS, 110), nil)
		helpers.assert_eq(Session.tick(state, append, LIMITS, 111), "idle_start")
		helpers.assert_eq(Session.tick(state, append, LIMITS, 112), nil, "once per silence")
		helpers.assert_eq(Session.tick(state, append, LIMITS, 1010), nil)
		helpers.assert_eq(Session.tick(state, append, LIMITS, 1011), "session_end")
		helpers.assert_eq(rows, { { type = "session_start" }, { type = "idle_start" },
			{ type = "session_end", duration_ms = 0 } })
		helpers.assert_eq({ state.session_generation, state.session_start_time, state.session_last_active,
			state.is_micro_idle }, { 1, 0, 0, false })
	end)

	helpers.it("measures the idle span from the idle limit", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 10, true)
		Session.tick(state, append, LIMITS, 300)
		Session.input(state, append, LIMITS, 410, false)
		helpers.assert_eq(rows[3], { type = "idle_end", duration_ms = 300 })
		helpers.assert_eq(state.is_micro_idle, false)
	end)

	helpers.it("keeps a session alive at exactly the timeout and ends a missed one first", function()
		local state, rows, append = session()
		Session.input(state, append, LIMITS, 10, true)
		Session.input(state, append, LIMITS, 1010, true)
		helpers.assert_eq(#rows, 1)
		Session.input(state, append, LIMITS, 2011, true)
		helpers.assert_eq(rows[2], { type = "session_end", duration_ms = 1000 })
		helpers.assert_eq(rows[3], { type = "session_start" })
		helpers.assert_eq(state.session_start_time, 2011)
	end)

	helpers.it("writes no end for a session never opened but still starts a generation", function()
		local state, rows, append = session()
		state.session_generation = 4
		Session.close(state, append)
		helpers.assert_eq({ #rows, state.session_generation }, { 0, 5 })
	end)
end)

helpers.describe("preference names", function()
	helpers.it("are read by name, refuse an unknown one and cannot be changed", function()
		helpers.assert_eq(StateKeys.ENABLED, "keystats_enabled")
		helpers.assert_eq(pcall(function() return StateKeys.NOPE end), false)
		helpers.assert_eq(pcall(function() StateKeys.ENABLED = "x" end), false)
		helpers.assert_eq(pcall(function() StateKeys.NOPE = "x" end), false)
		helpers.assert_eq(getmetatable(StateKeys), false)
		local seen = {}
		for name, value in pairs(StateKeys) do seen[name] = value end
		helpers.assert_eq(seen.DISABLED_APPS, "keystats_disabled_apps")
	end)
end)

helpers.describe("saved dashboard read ports", function()
	--- Runs with a recording file-system owner.
	local function with_fs(fs, scenario)
		helpers.with_stub_scope({ "core.fs.adapters.file_system", "metrics.engine.studio_snapshot",
			"metrics.engine.view.studio_ngrams" }, function()
			package.loaded["core.fs.adapters.file_system"] = fs
			scenario(require("metrics.engine.studio_snapshot"))
		end)
	end

	helpers.it("reads with the status and writes only on a literal success", function()
		local answer
		with_fs({
			read_with_status = function(path) return "content of " .. path, "unreadable" end,
			write = function(path, text) helpers.assert_eq({ path, text }, { "p", "t" }); return answer end,
		}, function(Snapshot)
			local ports = Snapshot.ports()
			helpers.assert_eq({ ports.read("p") }, { "content of p", "unreadable" })
			answer = true
			helpers.assert_eq(ports.write("p", "t"), true)
			answer = "yes"
			helpers.assert_eq(ports.write("p", "t"), false)
		end)
	end)

	helpers.it("retires the store's saved read and nothing without a store", function()
		local calls = {}
		with_fs({ delete = function() end }, function(Snapshot)
			package.loaded["metrics.engine.view.studio_ngrams"] = {
				retire_snapshot = function(path, delete)
					calls[#calls + 1] = { path, type(delete) }
					return false
				end,
			}
			helpers.assert_eq(Snapshot.retire(nil), true)
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(Snapshot.retire("db.sqlite"), false)
			helpers.assert_eq(calls, { { "db.sqlite", "function" } })
		end)
	end)

	helpers.it("counts each time statistics are erased, for who keeps something read from them", function()
		with_fs({ delete = function() end }, function(Snapshot)
			helpers.assert_eq(Snapshot.erasures(), 0)
			Snapshot.retire(nil)
			Snapshot.retire(nil)
			helpers.assert_eq(Snapshot.erasures(), 2)
		end)
	end)
end)
