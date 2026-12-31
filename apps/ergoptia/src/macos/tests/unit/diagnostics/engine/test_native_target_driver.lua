--- tests/unit/diagnostics/engine/test_native_target_driver.lua

--- The capture proof drives its own target window: an answer from another
--- process, window or request must fail the run instead of advancing it.
local helpers = require("tests.helpers")

local TIMEOUT_NS = 2000000000
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/hs274/target/hs274-target.lua")
local CONFIG = { target_request = "/private/request.json", target_response = "/private/response.json", target_pid = 42 }

local function native(state)
	return {
		json = {
			write = function(value, path, pretty, replace)
				state.writes[#state.writes + 1] = { value = value, path = path, pretty = pretty, replace = replace }
				return not state.write_refused
			end,
			read = function() return state.response end,
		},
		fs = { attributes = function() return state.response ~= nil and {} or nil end },
		window = { get = function(id)
			state.asked = id
			return { application = function() return { pid = function() return state.window_pid end } end, id = id }
		end },
		timer = {
			absoluteTime = function() return state.now end,
			doEvery = function(interval, fn)
				if state.no_timer then return nil end
				local timer = { interval = interval, fire = fn, stops = 0 }
				function timer:stop()
					self.stops = self.stops + 1
					if state.stop_refused then return false end
					return self
				end
				state.timers[#state.timers + 1] = timer
				return timer
			end,
		},
	}
end

local function scope(callback)
	local previous_hs, rename = rawget(_G, "hs"), os.rename
	local state = { now = 5, writes = {}, renames = {}, timers = {}, errors = {}, window_pid = 42 }
	_G.hs = native(state)
	os.rename = function(from, to)
		state.renames[#state.renames + 1] = { from, to }
		if state.rename_refused then return nil, "independent rename refusal" end
		return true
	end
	local ok, failure = xpcall(function()
		local target = assert(loadfile(FIXTURE))().new(CONFIG, function(err) state.errors[#state.errors + 1] = err end)
		state.answered = 0
		callback(target, state, function() state.answered = state.answered + 1 end)
	end, debug.traceback)
	_G.hs, os.rename = previous_hs, rename
	assert(ok, failure)
end

local function respond(state, fields)
	local answer = { sequence = state.writes[#state.writes].value.sequence, phase = "public", pid = 42, window_id = 9 }
	for key, value in pairs(fields or {}) do
		if value == "absent" then answer[key] = nil else answer[key] = value end
	end
	state.response = answer
	state.timers[#state.timers].fire()
end

local function raises(action, fragment)
	local ok, detail = pcall(action)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(detail):find(fragment, 1, true) ~= nil, tostring(detail))
end

helpers.describe("native capture target requests", function()
	helpers.it("publishes a numbered command and answers once on the matching receipt", function()
		scope(function(target, state, done)
			helpers.assert_eq(target:hswindow(), nil)
			target:request("public", done)
			helpers.assert_eq(state.writes[1], { value = { sequence = 1, phase = "public" },
				path = CONFIG.target_request .. ".pending", pretty = true, replace = true })
			helpers.assert_eq(state.renames[1], { CONFIG.target_request .. ".pending", CONFIG.target_request })
			helpers.assert_eq(state.timers[1].interval, 0.02)
			state.timers[1].fire()
			helpers.assert_eq(state.answered, 0)
			respond(state)
			helpers.assert_eq(state.answered, 1)
			helpers.assert_eq(state.timers[1].stops, 1)
			helpers.assert_eq(state.errors, {})
			helpers.assert_eq(target:hswindow().id, 9)
			state.timers[1].fire()
			helpers.assert_eq(state.answered, 1)
			target:request("secure", done)
			helpers.assert_eq(state.writes[2].value, { sequence = 2, phase = "secure" })
		end)
	end)

	helpers.it("waits past the answer of an earlier request", function()
		scope(function(target, state, done)
			target:request("public", done)
			respond(state)
			target:request("public", done)
			respond(state, { sequence = 1 })
			helpers.assert_eq(state.answered, 1)
			helpers.assert_eq(state.errors, {})
			respond(state)
			helpers.assert_eq(state.answered, 2)
		end)
	end)

	helpers.it("accepts an answer at two seconds and fails after", function()
		scope(function(target, state, done)
			target:request("public", done)
			state.now = 5 + TIMEOUT_NS
			respond(state)
			helpers.assert_eq(state.answered, 1)
			target:request("public", done)
			state.now = state.now + TIMEOUT_NS + 1
			respond(state)
			helpers.assert_eq(state.answered, 1)
			helpers.assert_true(state.errors[1]:find("response timed out", 1, true) ~= nil)
		end)
	end)

	helpers.it("fails on any answer that is not this request's from its target", function()
		for _, case in ipairs({
			{ { sequence = 2 }, "identity mismatch" },
			{ { phase = "secure" }, "identity mismatch" },
			{ { pid = 43 }, "identity mismatch" },
			{ { window_id = "9" }, "Missing native target window" },
			{ { window_id = 0 }, "Missing native target window" },
			{ { window_id = "absent" }, "Missing native target window" },
		}) do
			scope(function(target, state, done)
				target:request("public", done)
				respond(state, case[1])
				helpers.assert_eq(state.answered, 0)
				helpers.assert_eq(#state.errors, 1)
				helpers.assert_true(state.errors[1]:find(case[2], 1, true) ~= nil, state.errors[1])
				helpers.assert_eq(state.timers[1].stops, 1)
				helpers.assert_eq(state.writes[#state.writes].value.phase, "close")
				state.timers[1].fire()
				helpers.assert_eq(#state.errors, 1)
			end)
		end
	end)
end)

helpers.describe("native capture target identity", function()
	helpers.it("accepts the smallest window identifier", function()
		scope(function(target, state, done)
			target:request("public", done)
			respond(state, { window_id = 1 })
			helpers.assert_eq(state.answered, 1)
		end)
	end)

	helpers.it("fails on an unreadable receipt and on a replaced window", function()
		scope(function(target, state, done)
			target:request("public", done)
			state.response = false
			state.timers[1].fire()
			helpers.assert_true(state.errors[1]:find("Malformed native target receipt", 1, true) ~= nil)
		end)
		scope(function(target, state, done)
			target:request("public", done)
			respond(state)
			target:request("public", done)
			respond(state, { window_id = 10 })
			helpers.assert_true(state.errors[1]:find("replaced its window", 1, true) ~= nil)
			helpers.assert_eq(state.answered, 1)
		end)
	end)

	helpers.it("refuses a window that now belongs to another process", function()
		scope(function(target, state, done)
			target:request("public", done)
			respond(state)
			state.window_pid = 43
			raises(function() return target:hswindow() end, "window identity changed")
		end)
	end)

	helpers.it("keeps the cause when closing after a failure is refused too", function()
		scope(function(target, state, done)
			target:request("public", done)
			state.stop_refused = true
			respond(state, { pid = 43 })
			local reason = state.errors[1]
			helpers.assert_true(reason:find("identity mismatch", 1, true) ~= nil)
			helpers.assert_true(reason:find("\n[^\n\t]*:%d+: Native target timer did not stop") ~= nil, reason)
		end)
		scope(function(target, state, done)
			target:request("public", done)
			respond(state, { pid = 43 })
			local reason = state.errors[1]
			helpers.assert_true(reason:find("\nnil$") == nil and reason:find("\ntrue$") == nil, reason)
		end)
	end)

	helpers.it("fails when the matched timer refuses to stop", function()
		scope(function(target, state, done)
			target:request("public", done)
			state.stop_refused = true
			respond(state)
			helpers.assert_eq(state.answered, 0)
			helpers.assert_true(state.errors[1]:find("^[^\n]*Native target timer did not stop") ~= nil, state.errors[1])
		end)
	end)
end)

helpers.describe("native capture target ownership", function()
	helpers.it("refuses a command it cannot write, publish or time", function()
		for flag, fragment in pairs({ write_refused = "Cannot write target command",
			rename_refused = "Cannot publish target command", no_timer = "Native target timer was refused" }) do
			scope(function(target, state, done)
				state[flag] = true
				raises(function() target:request("public", done) end, fragment)
			end)
		end
	end)

	helpers.it("refuses overlapping requests and requests after close", function()
		scope(function(target, state, done)
			target:request("public", done)
			raises(function() target:request("secure", done) end, "overlaps or follows stop")
			helpers.assert_eq(#state.writes, 1)
		end)
		scope(function(target, state, done)
			helpers.assert_eq(target:delete(), true)
			raises(function() target:request("public", done) end, "overlaps or follows stop")
			helpers.assert_eq(#state.writes, 1)
		end)
	end)

	helpers.it("closes once, stopping its pending timer", function()
		scope(function(target, state, done)
			target:request("public", done)
			helpers.assert_eq(target:delete(), true)
			helpers.assert_eq(state.timers[1].stops, 1)
			helpers.assert_eq(state.writes[2].value, { sequence = 2, phase = "close" })
			helpers.assert_eq(target:delete(), true)
			helpers.assert_eq(#state.writes, 2)
			helpers.assert_eq(state.timers[1].stops, 1)
			respond(state)
			helpers.assert_eq(state.answered, 0)
		end)
	end)

	helpers.it("reports a refused stop instead of closing", function()
		scope(function(target, state, done)
			target:request("public", done)
			state.stop_refused = true
			raises(function() target:delete() end, "Native target timer did not stop")
			helpers.assert_eq(#state.writes, 1)
		end)
	end)
end)
