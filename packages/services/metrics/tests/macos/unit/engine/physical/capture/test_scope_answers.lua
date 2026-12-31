--- tests/unit/metrics/engine/physical/capture/test_scope_answers.lua

--- ==============================================================================
--- MODULE: What The History May Read Of The Native Capture (macOS)
--- DESCRIPTION:
--- The history reads the capture through one scope. It must learn why it cannot
--- have it, read nothing with a token that is not its own, never take a busy
--- capture for a finished one, and date a key only with a valid native clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local CLOCK = "metrics.engine.capture.physical_clock"
local NO_SESSION = { false, "No available physical capture session" }

--- Starts a session and binds one scope: returns the scope, its token and its owner.
local function bound(capture, controls)
	capture.init(controls.dependencies)
	capture.start(controls.options)
	local owner = {}
	local accepted, scope = capture.bind_history_scope(owner)
	helpers.assert_eq(accepted, true)
	return scope, scope.identity(), owner
end

--- Runs `callback(ask, scope, token)` where `ask` converts through a clock that is `convert`.
local function with_clock(convert, callback)
	helpers.with_stub_scope({ CLOCK }, function()
		package.loaded[CLOCK] = { new = function() return convert end }
		with_capture(function(capture, _, controls)
			local scope, token = bound(capture, controls)
			controls.verified()
			controls.clocked()
			local _, ask = scope.clock(token)
			callback(ask, scope, token, capture)
		end)
	end)
end

helpers.describe("a scope asked of a capture that cannot give it", function()
	helpers.it("is refused with its reason", function()
		local cases = {
			acquiring = function(capture, observed, controls)
				local answer
				controls.on_spawn = function()
					if #observed.tasks == 2 then answer = { capture.bind_history_scope({}) } end
				end
				capture.start(controls.options)
				controls.verified()
				return answer
			end,
			stopping = function(capture, _, controls)
				capture.start(controls.options)
				capture.stop()
				return { capture.bind_history_scope({}) }
			end,
			failed = function(capture, observed, controls)
				capture.start(controls.options)
				observed.tasks[1].done(1)
				observed.tasks[1].settle()
				return { capture.bind_history_scope({}) }
			end,
			absent = function(capture) return { capture.bind_history_scope({}) } end,
		}
		for name, ask in pairs(cases) do
			with_capture(function(capture, observed, controls)
				capture.init(controls.dependencies)
				helpers.assert_eq(ask(capture, observed, controls), NO_SESSION, name)
			end)
		end
	end)
end)

helpers.describe("the native clock of a scope", function()
	helpers.it("is handed over only once it is known, and only to its own token", function()
		with_capture(function(capture, _, controls)
			local scope, token = bound(capture, controls)
			helpers.assert_eq({ scope.clock(token) }, {})
			controls.verified()
			controls.clocked()
			helpers.assert_eq({ scope.clock({}) }, {})
			local information, convert = scope.clock(token)
			helpers.assert_eq({ information.numer, information.denom, convert("0") }, { 125, 3, 0 })
			helpers.assert_eq(scope.current(token), true)
		end)
	end)

	helpers.it("names a conversion asked after the capture stopped, without doing it", function()
		local converted = 0
		with_clock(function() converted = converted + 1; return 5 end, function(ask, _, _, capture)
			capture.stop()
			local ok, message = pcall(ask, "3")
			helpers.assert_eq({ ok, converted }, { false, 0 })
			helpers.assert_true(tostring(message):find("Physical history clock scope is revoked", 1, true) ~= nil,
				tostring(message))
		end)
	end)

	helpers.it("names an invalid conversion at the line that asked for it", function()
		with_clock(function() return -1 end, function(ask, scope, token)
			local function reader()
				local value = ask("3")
				return value
			end
			local ok, message = pcall(reader)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find(
				"test_scope_answers%.lua:%d+: Physical history clock conversion was revoked or invalid$") ~= nil,
				tostring(message))
			helpers.assert_eq(scope.current(token), false)
		end)
	end)

	helpers.it("raises the error of the clock as it was raised", function()
		with_clock(function() error("clock broke", 0) end, function(ask)
			helpers.assert_eq({ pcall(ask, "3") }, { false, "clock broke" })
		end)
	end)
end)

helpers.describe("a scope asked whether the capture is over", function()
	helpers.it("does not say so from inside a question that is still open", function()
		with_capture(function(capture, observed, controls)
			local scope, token, owner = bound(capture, controls)
			controls.verified()
			controls.open()
			local admitted, inside = controls.mode.admitted_capture, nil
			controls.mode.admitted_capture = function()
				controls.mode.admitted_capture = admitted
				capture.stop()
				observed.tasks[3].settle()
				inside = { capture.status().state, scope.settled(token), scope.release(owner, token) }
				return admitted()
			end
			helpers.assert_nil(scope.admitted(token))
			helpers.assert_eq(inside, { "stopped", false, false })
			helpers.assert_eq({ scope.settled(token), scope.release(owner, token) }, { true, true })
		end)
	end)

	helpers.it("does not say so before the observer of the stop has ended", function()
		with_capture(function(capture, observed, controls)
			capture.init(controls.dependencies)
			local owner, reader = {}, {}
			local source = capture.bind_managed_source(owner)
			local lease = source.identity(owner)
			source.start(owner, lease, controls.options)
			local _, scope = capture.bind_history_scope(reader)
			local token, inside = scope.identity(), nil
			source.stop_lease(owner, lease, function()
				inside = { scope.settled(token), scope.release(reader, token) }
			end)
			observed.tasks[1].settle()
			helpers.assert_eq(inside, { false, false })
			helpers.assert_eq({ scope.settled(token), scope.release(reader, token) }, { true, true })
		end)
	end)
end)
