--- tests/unit/gestures/adapters/test_switcher_action_admission.lua

--- ==============================================================================
--- MODULE: Native Switcher Action Admission
--- DESCRIPTION:
--- The per-parent lifecycle over recording facade, input and runtime doubles:
--- the start-up chain and its retries, each refused publication, the source
--- checks, completion, and pause and resume of one parent only.
--- ==============================================================================

local helpers = require("tests.helpers")
local eq = helpers.assert_eq

local NAMES = { "gestures.adapters.native_app_switcher_action", "gestures.adapters.native_app_switcher",
	"platform.input.synthetic_input", "keyboard.adapters.system_switcher_runtime",
	"core.timing.engine.timings", "core.logger.engine.logger" }

local function with_action(body)
	helpers.with_fresh_modules(NAMES, function()
		local f = { descriptor = {}, input_ok = true, facade_ok = true, resume_ok = true, admit = true,
			cap = {}, cancel_ok = true, input_inits = {}, facade_inits = {}, resumes = 0, requests = {},
			pauses = 0, cancels = {}, errors = {}, debugs = {}, timings = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(module_name, message) f.errors[#f.errors + 1] = module_name .. ": " .. message end
		logger.debug = function(module_name, message, ...)
			f.debugs[#f.debugs + 1] = module_name .. ": " .. string.format(message, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			f.timings[#f.timings + 1] = section .. "." .. key
			return key == "native_switcher_deadline_ms" and 8 or 0.02
		end }
		package.loaded["keyboard.adapters.system_switcher_runtime"] = {
			descriptor = function() return f.descriptor end }
		package.loaded["platform.input.synthetic_input"] = { init_system_switcher = function(descriptor, policy)
			f.input_inits[#f.input_inits + 1] = { descriptor = descriptor, policy = policy }
			return f.input_ok
		end }
		package.loaded["gestures.adapters.native_app_switcher"] = {
			init = function(policy) f.facade_inits[#f.facade_inits + 1] = policy; return f.facade_ok end,
			resume = function() f.resumes = f.resumes + 1; return f.resume_ok end,
			request = function(publication, complete)
				f.requests[#f.requests + 1] = { publication = publication, complete = complete }
				if f.during_request then f.during_request(complete) end
				return f.cap, f.admit
			end,
			pause = function() f.pauses = f.pauses + 1 end,
			cancel = function(cap) f.cancels[#f.cancels + 1] = cap; return f.cancel_ok end,
		}
		f.action = require("gestures.adapters.native_app_switcher_action")
		body(f)
	end)
end

local function publication(f)
	f.source = true
	return { current = function() return f.source end, cached = function() return f.source end }
end

local UNAVAILABLE = "gestures.native_app_switcher: Native switcher prerequisites or exact retirement are unavailable."

helpers.describe("native switcher action start-up", function()
	helpers.it("initializes once with the shared deadline and poll period", function()
		with_action(function(f)
			eq(f.action.request("gestures", publication(f)), true)
			f.requests[1].complete(f.cap, "switched")
			eq(f.action.request("gestures", publication(f)), true)
			eq(#f.input_inits, 1)
			eq(#f.facade_inits, 1)
			eq(f.resumes, 2)
			helpers.assert_true(rawequal(f.input_inits[1].descriptor, f.descriptor))
			eq(f.input_inits[1].policy, { deadline_sec = 8, poll_sec = 0.02 })
			helpers.assert_true(rawequal(f.input_inits[1].policy, f.facade_inits[1]))
			eq(f.timings, { "gestures.native_switcher_deadline_ms", "gestures.native_switcher_poll_ms" })
		end)
	end)

	helpers.it("says why it cannot start and asks no switch", function()
		for _, case in ipairs({
			function(f) f.descriptor = nil end,
			function(f) f.input_ok = false end,
			function(f) f.facade_ok = false end,
			function(f) f.resume_ok = false end,
		}) do
			with_action(function(f)
				case(f)
				eq(f.action.request("gestures", publication(f)), false)
				eq(#f.requests, 0)
				eq(f.errors, { UNAVAILABLE })
				eq(f.action.has_pending("gestures"), false)
			end)
		end
	end)

	helpers.it("retries only the step that failed", function()
		with_action(function(f)
			f.descriptor = nil
			eq(f.action.request("gestures", publication(f)), false)
			eq(#f.input_inits, 0, "no runtime descriptor, no input initialization")
			f.descriptor, f.input_ok = {}, false
			eq(f.action.request("gestures", publication(f)), false)
			eq(#f.facade_inits, 0)
			f.input_ok, f.facade_ok = true, false
			eq(f.action.request("gestures", publication(f)), false)
			f.facade_ok = true
			eq(f.action.request("gestures", publication(f)), true)
			eq(#f.input_inits, 2, "the accepted input initialization is not repeated")
			eq(#f.facade_inits, 2)
		end)
	end)
end)

helpers.describe("native switcher action admission", function()
	helpers.it("refuses an unusable parent everywhere", function()
		with_action(function(f)
			for _, parent in ipairs({ "", 3, false }) do
				eq(f.action.request(parent, publication(f)), false)
				eq(f.action.pause(parent), false)
				eq(f.action.resume(parent), false)
				eq(f.action.is_paused(parent), false)
				eq(f.action.has_pending(parent), false)
			end
			eq(f.action.request(nil, publication(f)), false)
			eq(f.action.pause(nil), false)
			eq(#f.input_inits, 0)
		end)
	end)

	helpers.it("refuses a publication that is not a plain pair of functions", function()
		with_action(function(f)
			local noop = function() return true end
			for _, bad in ipairs({ "publication", setmetatable({ current = noop, cached = noop }, {}),
					{ current = noop }, { cached = noop }, { current = 1, cached = noop },
					{ current = noop, cached = 1 } }) do
				eq(f.action.request("gestures", bad), false)
			end
			eq(f.action.request("gestures", nil), false)
			eq(#f.input_inits, 0)
			eq(f.errors, {})
		end)
	end)

	helpers.it("admits one operation at a time until its own completion", function()
		with_action(function(f)
			eq(f.action.request("gestures", publication(f)), true)
			eq(f.action.has_pending("gestures"), true)
			eq(f.action.has_pending("shortcuts"), false)
			eq(f.action.request("shortcuts", publication(f)), false)
			eq(#f.requests, 1)
			f.requests[1].complete(f.cap, "switched")
			eq(f.action.has_pending("gestures"), false)
			eq(f.debugs, { "gestures.native_app_switcher: Native switcher completed: switched." })
			eq(f.action.request("shortcuts", publication(f)), true)
			f.requests[1].complete(f.cap, "late")
			eq(f.action.has_pending("shortcuts"), true, "a stale completion retires nothing")
			eq(#f.debugs, 1)
		end)
	end)

	helpers.it("answers only a true admission and frees a refused one", function()
		with_action(function(f)
			f.cap, f.admit = nil, false
			eq(f.action.request("gestures", publication(f)), false)
			eq(f.action.has_pending("gestures"), false)
			f.cap, f.admit = {}, "yes"
			eq(f.action.request("gestures", publication(f)), false)
			eq(f.action.has_pending("gestures"), true, "its capability is still owned")
		end)
	end)
end)

helpers.describe("native switcher action source checks", function()
	for _, side in ipairs({ "current", "cached" }) do
		--- Starts one operation and returns its guarded check and publication.
		local function guarded(f, answer)
			local source = publication(f)
			if answer then source[side] = answer(source) end
			eq(f.action.request("gestures", source), true)
			return f.requests[#f.requests].publication[side], source
		end

		helpers.it(side .. ": follows a true answer only", function()
			with_action(function(f)
				local check = guarded(f)
				eq(check(), true)
				f.source = 1
				eq(check(), false)
				f.source = false
				eq(check(), false)
			end)
		end)

		helpers.it(side .. ": is revoked, unasked, by a changed publication or completion", function()
			for _, change in ipairs({
				function(_, p) p.current = function() return true end end,
				function(_, p) p.cached = function() return true end end,
				function(_, p) setmetatable(p, {}) end,
				function(f) f.requests[1].complete(f.cap, "switched") end,
				function(f) f.action.pause("gestures") end,
			}) do
				with_action(function(f)
					local asked = 0
					local check, source = guarded(f, function()
						return function() asked = asked + 1; return true end
					end)
					change(f, source)
					eq(check(), false)
					eq(asked, 0)
				end)
			end
		end)

		helpers.it(side .. ": refuses a revocation during its own answer", function()
			with_action(function(f)
				local check = guarded(f, function(source)
					return function() setmetatable(source, {}); return true end
				end)
				eq(check(), false)
			end)
		end)
	end
end)

helpers.describe("native switcher action pause and resume", function()
	helpers.it("pauses a parent without an operation and reopens it", function()
		with_action(function(f)
			eq(f.action.is_paused("gestures"), false)
			eq(f.action.pause("gestures"), true)
			eq(f.action.is_paused("gestures"), true)
			eq(f.action.is_paused("shortcuts"), false)
			eq(f.action.request("gestures", publication(f)), false)
			eq(#f.input_inits, 0)
			eq(f.action.resume("gestures"), true)
			eq(f.action.is_paused("gestures"), false)
			eq(f.action.request("gestures", publication(f)), true)
		end)
	end)

	helpers.it("cancels exactly its own capability and waits for its retirement", function()
		with_action(function(f)
			eq(f.action.request("gestures", publication(f)), true)
			eq(f.action.pause("shortcuts"), true, "another parent cancels nothing")
			eq(#f.cancels, 0)
			f.cancel_ok = false
			eq(f.action.pause("gestures"), false)
			helpers.assert_true(rawequal(f.cancels[1], f.cap))
			eq(f.action.resume("gestures"), false)
			eq(f.action.is_paused("gestures"), true)
			f.cancel_ok = true
			eq(f.action.pause("gestures"), true)
			f.requests[1].complete(f.cap, "cancelled")
			eq(f.action.resume("gestures"), true)
			eq(f.pauses, 0)
		end)
	end)

	helpers.it("pauses the facade while the acquisition has no capability yet", function()
		with_action(function(f)
			local answer
			f.during_request = function() answer = f.action.pause("gestures") end
			eq(f.action.request("gestures", publication(f)), true)
			eq(answer, false)
			eq(f.pauses, 1)
			eq(#f.cancels, 0)
			f.during_request = nil
			eq(f.action.pause("gestures"), true, "the capability is cancellable afterwards")
			eq(#f.cancels, 1)
		end)
	end)
end)
