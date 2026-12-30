--- tests/unit/diagnostics/engine/test_native_delayed_timer_proof.lua

--- The delayed-timer proof records what a packaged Hammerspoon does for an
--- external judge: a failed write or a stuck timer must never look like a pass.
local helpers = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local NONCE = "0123456789abcdef0123456789abcdef"
local KEY = "__ergopti_native_delayed_timer_probe"
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_delayed_timer_native.lua")

local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

--- A delayed timer that records each request and answers as the options ask.
local function delayed_timer(state, delay, callback)
	local timer = { delay = delay, fire = callback, starts = {}, stops = 0, live = false }
	local function answer(self) return state.answers_self and self or {} end
	function timer:running() return self.live end
	function timer:nextTrigger()
		if not self.live then return nil end
		state.trigger = state.trigger + 1
		return state.trigger
	end
	function timer:setDelay(value)
		self.delays = self.delays or {}
		self.delays[#self.delays + 1] = value
		return answer(self)
	end
	function timer:start(value)
		self.live = true
		self.starts[#self.starts + 1] = value or "default"
		return answer(self)
	end
	function timer:stop()
		self.stops = self.stops + 1
		self.live = false
		if state.faulty and state.stop_error then error("independent stop exception") end
		if state.faulty and state.stop_answer ~= nil then
			if state.stop_answer == "nil" then return nil end
			return state.stop_answer
		end
		return answer(self)
	end
	state.delayed[#state.delayed + 1] = timer
	return timer
end

local function native(state)
	return {
		processInfo = { processID = 7001, executablePath = "/private/Hammerspoon",
			bundleID = "org.hammerspoon.Hammerspoon", version = "1.1.1" },
		json = { encode = function(value) state.encoded = value; return "{\"complete\":" .. tostring(value.complete) .. "}" end },
		timer = {
			delayed = { new = function(delay, callback) return delayed_timer(state, delay, callback) end },
			doAfter = function(delay, callback)
				local timer = { delay = delay, fire = callback, stops = 0 }
				function timer:stop() self.stops = self.stops + 1; return self end
				state.after[#state.after + 1] = timer
				return timer
			end,
		},
	}
end

local function scope(options, callback)
	local receipt = os.tmpname()
	os.remove(receipt)
	local previous_hs, open, rename = rawget(_G, "hs"), io.open, os.rename
	local state = { delayed = {}, after = {}, trigger = 100, answers_self = true }
	for key, value in pairs(options) do state[key] = value end
	_G.hs = native(state)
	_G[KEY] = nil
	local ok, failure = xpcall(function()
		local probe = assert(loadfile(FIXTURE))()
		callback(probe, state, receipt)
	end, debug.traceback)
	io.open, os.rename, _G.hs, _G[KEY] = open, rename, previous_hs, nil
	os.remove(receipt)
	os.remove(receipt .. ".pending")
	assert(ok, failure)
end

--- Delivers the two repeating callbacks and the zero-delay one, then settles.
local function deliver(state)
	local rearm, zero = state.delayed[2], state.delayed[3]
	rearm.fire()
	zero.fire()
	rearm.fire()
	if state.after[2] then state.after[2].fire() end
end

helpers.describe("native delayed-timer proof receipt", function()
	helpers.it("records the native answers and commits a complete receipt", function()
		scope({}, function(probe, state, receipt)
			helpers.assert_eq(probe.run(receipt, NONCE), NONCE)
			local rearm, zero = state.delayed[2], state.delayed[3]
			helpers.assert_eq({ state.delayed[1].delay, rearm.delay, zero.delay }, { 10, 1, 0 })
			helpers.assert_eq(state.delayed[1].starts, { 1, "default" })
			helpers.assert_eq(rearm.starts, { 0.05 })
			helpers.assert_eq(zero.starts, { "default" })
			helpers.assert_eq(state.after[1].delay, 10)
			deliver(state)
			helpers.assert_eq(rearm.starts, { 0.05, 0.05 })
			helpers.assert_eq(state.after[2].delay, 0)
			local result = state.encoded
			helpers.assert_eq(result.schema_version, 1)
			helpers.assert_eq(result.contract, "hs.timer.delayed")
			helpers.assert_eq(result.nonce, NONCE)
			helpers.assert_eq({ result.pid, result.executable, result.bundle_id, result.version },
				{ 7001, "/private/Hammerspoon", "org.hammerspoon.Hammerspoon", "1.1.1" })
			helpers.assert_eq(result.complete, true)
			helpers.assert_eq(result.errors, {})
			helpers.assert_eq(result.deliveries, { rearm = 2, zero = 1 })
			helpers.assert_eq(result.observations, {
				idle_running = false, idle_next_trigger_nil = true, idle_set_delay_returns_self = true,
				idle_set_delay_keeps_idle = true, override_start_returns_self = true, override_remaining = 101,
				default_start_returns_self = true, default_remaining = 102,
				active_set_delay_returns_self = true, active_configured_remaining = 103,
				stop_returns_self = true, stopped_running = false, stopped_next_trigger_nil = true,
				zero_running = true, zero_next_trigger_nil = false, rearm_returns_self = true,
			})
			helpers.assert_eq(SourceFile.read(receipt), "{\"complete\":true}\n")
			helpers.assert_eq(exists(receipt .. ".pending"), false)
			helpers.assert_eq(state.delayed[1].delays, { 5, 3 })
			-- The method probe is stopped by the probe itself, then by cleanup.
			helpers.assert_eq({ state.delayed[1].stops, rearm.stops, zero.stops }, { 2, 1, 1 })
			helpers.assert_eq({ state.after[1].stops, state.after[2].stops }, { 1, 1 })
			helpers.assert_eq(probe.cleanup(NONCE), NONCE)
			helpers.assert_eq(_G[KEY], nil)
		end)
	end)

	helpers.it("records native answers that are not the timer itself", function()
		scope({ answers_self = false }, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			deliver(state)
			local observed = state.encoded.observations
			for _, key in ipairs({ "idle_set_delay_returns_self", "override_start_returns_self",
				"default_start_returns_self", "active_set_delay_returns_self", "stop_returns_self",
				"rearm_returns_self" }) do
				helpers.assert_eq(observed[key], false, key)
			end
		end)
	end)

	helpers.it("settles when the zero-delay callback comes last", function()
		scope({}, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			state.delayed[2].fire()
			state.delayed[2].fire()
			state.delayed[3].fire()
			state.after[2].fire()
			helpers.assert_eq(state.encoded.complete, true)
		end)
	end)
end)

helpers.describe("native delayed-timer proof settlement", function()
	helpers.it("waits for both kinds of delivery before settling", function()
		scope({}, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			state.delayed[2].fire()
			state.delayed[2].fire()
			helpers.assert_eq(#state.after, 1)
			helpers.assert_eq(exists(receipt), false)
		end)
		scope({}, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			state.delayed[2].fire()
			state.delayed[3].fire()
			helpers.assert_eq(#state.after, 1)
		end)
	end)
end)

local function incomplete(state, fragment)
	helpers.assert_eq(state.encoded.complete, false)
	helpers.assert_true(state.encoded.errors[1]:find(fragment, 1, true) ~= nil, state.encoded.errors[1])
end

helpers.describe("native delayed-timer proof refusals", function()
	helpers.it("refuses a stopped timer that fires, a third delivery and a silent watchdog", function()
		for fragment, act in pairs({
			["stopped method-probe timer unexpectedly fired"] = function(state) state.delayed[1].fire() end,
			["unexpected third callback"] = function(state)
				state.delayed[2].fire(); state.delayed[2].fire(); state.delayed[2].fire()
			end,
			["did not complete before the watchdog"] = function(state) state.after[1].fire() end,
		}) do
			scope({}, function(probe, state, receipt)
				probe.run(receipt, NONCE)
				act(state)
				incomplete(state, fragment)
				helpers.assert_eq(state.after[1].stops, 1, "The watchdog must not outlive the receipt")
				helpers.assert_true(exists(receipt))
			end)
		end
	end)

	helpers.it("refuses a receipt after a callback exception", function()
		scope({}, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			state.delayed[2].start = function() error("independent rearm exception") end
			state.delayed[2].fire()
			incomplete(state, "independent rearm exception")
		end)
	end)

	helpers.it("settles only once", function()
		scope({}, function(probe, state, receipt)
			probe.run(receipt, NONCE)
			state.after[1].fire()
			local first = state.encoded
			state.encoded = nil
			deliver(state)
			helpers.assert_eq(state.encoded, nil)
			helpers.assert_eq(first.complete, false)
		end)
	end)

	helpers.it("is incomplete when a timer refuses to stop", function()
		for _, broken in ipairs({ { stop_answer = false }, { stop_answer = "nil" }, { stop_error = true } }) do
			scope(broken, function(probe, state, receipt)
				probe.run(receipt, NONCE)
				state.faulty = true
				deliver(state)
				helpers.assert_eq(state.encoded.complete, false)
				helpers.assert_true(state.encoded.errors[1]:find("Native timer stop refused", 1, true) ~= nil)
				local ok, detail = pcall(probe.cleanup, NONCE)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(detail):find("did not acknowledge every stop", 1, true) ~= nil)
				helpers.assert_eq(_G[KEY], nil)
			end)
		end
	end)
end)

helpers.describe("native delayed-timer proof publication", function()
	helpers.it("commits nothing when the receipt cannot be written", function()
		local faults = {
			open = function() io.open = function() return nil, "independent open refusal" end end,
			write = function(open)
				io.open = function(path, mode)
					local file = assert(open(path, mode))
					return { write = function() return nil, "independent write refusal" end,
						close = function() return file:close() end }
				end
			end,
			close = function(open)
				io.open = function(path, mode)
					local file = assert(open(path, mode))
					return { write = function(_, data) return file:write(data) end,
						close = function() file:close(); return nil, "independent close refusal" end }
				end
			end,
			rename = function() os.rename = function() return nil, "independent rename refusal" end end,
		}
		local reasons = {
			open = "Native receipt could not be opened: independent open refusal",
			write = "Native receipt write refused: independent write refusal",
			close = "Native receipt write refused: independent close refusal",
			rename = "Native receipt commit refused: independent rename refusal",
		}
		for name, install in pairs(faults) do
			scope({}, function(probe, state, receipt)
				probe.run(receipt, NONCE)
				local open = io.open
				install(open)
				deliver(state)
				io.open = open
				helpers.assert_eq(exists(receipt), false, name)
				helpers.assert_true(state.encoded.errors[1]:find(reasons[name], 1, true) ~= nil, state.encoded.errors[1])
				helpers.assert_eq(pcall(probe.cleanup, NONCE), false, name)
			end)
		end
	end)

	helpers.it("never shares or releases another probe's callbacks", function()
		scope({}, function(probe, state, receipt)
			local ok, detail = pcall(probe.cleanup, NONCE)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("owner is missing", 1, true) ~= nil)
			probe.run(receipt, NONCE)
			local again, refusal = pcall(probe.run, receipt, NONCE)
			helpers.assert_eq(again, false)
			helpers.assert_true(tostring(refusal):find("already owns its callbacks", 1, true) ~= nil)
			helpers.assert_eq(#state.delayed, 3)
			local foreign, reason = pcall(probe.cleanup, string.rep("f", 32))
			helpers.assert_eq(foreign, false)
			helpers.assert_true(tostring(reason):find("different native delayed-timer probe", 1, true) ~= nil)
			helpers.assert_eq(state.delayed[2].stops, 0)
		end)
	end)
end)
