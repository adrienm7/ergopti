--- tests/support/onboarding/accessibility_wait_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Accessibility Wait Harness
--- DESCRIPTION:
--- A fresh boot wait over recording ports: every effect lands in the harness in
--- order, beside the diagnostic lines of the wait.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local IDENTITY = "install-2"
local BUNDLE = "org.example.runtime"
local MODULES = { "core.logger.engine.logger", "onboarding.engine.accessibility_wait" }

--- Runs a case against a fresh wait over recording ports.
--- @param fn function Receives the harness.
local function with_wait(fn)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local h = { lines = lines, events = {}, queries = 0, trusted = false, cancel_result = true,
			defer_result = true, set_result = true, reset_result = true, prompt_result = { true },
			settings_result = true, copies = {} }
		local function event(text) h.events[#h.events + 1] = text end
		h.wait = require("onboarding.engine.accessibility_wait")
		h.permission = {
			is_trusted = function() h.queries = h.queries + 1; return h.trusted, h.trust_detail end,
			request_prompt = function() event("prompt"); return table.unpack(h.prompt_result) end,
			bundle_id = function()
				if h.no_bundle then return nil, h.no_bundle end
				return BUNDLE
			end,
			reset_grant = function(bundle_id, done)
				event("reset:" .. bundle_id)
				h.reset_done = done
				return h.reset_result
			end,
			open_settings = function() event("settings"); return h.settings_result end,
			other_copies = function(done)
				event("copies")
				h.copies_done = done
				if not h.hold_copies then done(h.copies) end
				return true
			end,
		}
		h.opts = {
			permission = h.permission,
			every = function(seconds, tick)
				event("every:" .. tostring(seconds))
				h.tick = tick
				return "poll", true
			end,
			cancel = function(handle) event("cancel:" .. tostring(handle)); return h.cancel_result end,
			defer = function(continuation) event("defer"); h.deferred = continuation; return h.defer_result end,
			watch_reopen = function(on_reopen)
				h.reopen = on_reopen
				return function() event("unwatch") end
			end,
			show_guide = function(copies)
				h.guides = (h.guides or 0) + 1
				local n = h.guides
				h.guided_copies = copies
				event("guide:" .. table.concat(copies, ","))
				return function() event("close_guide:" .. n) end
			end,
			on_trusted = function() event("trusted") end,
			install_identity = IDENTITY,
			reset_memory = {
				get = function() return h.remembered end,
				set = function(identity) event("remember:" .. identity); return h.set_result end,
			},
		}
		--- Forgets the recorded events and lines.
		function h.clear()
			for i = #h.events, 1, -1 do h.events[i] = nil end
			for i = #h.lines, 1, -1 do h.lines[i] = nil end
		end
		fn(h)
	end)
end

return { with_wait = with_wait, IDENTITY = IDENTITY, BUNDLE = BUNDLE }
