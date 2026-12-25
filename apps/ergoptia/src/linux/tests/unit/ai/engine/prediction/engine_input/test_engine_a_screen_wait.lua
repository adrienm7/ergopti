--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_screen_wait.lua

--- ==============================================================================
--- MODULE: A Screen Action Waiting For Its Access Token
--- DESCRIPTION:
--- A provider that exchanges its key has no address until the token arrives:
--- the action waits, a later one replaces it, and a token that arrives late
--- never disturbs the action that took its place. A refusal the desktop did
--- not show is named in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local DEFERRED = { world = { defer_target = true } }
local TARGET = { format = "ollama", url = "vision" }

--- Runs one case with a capture surface the case settles.
--- @param name string The case.
--- @param opts table World.it() options.
--- @param body function Receives the world, whose `captures` hold each capture.
local function it(name, opts, body)
	World.it(name, opts, function(w)
		w.captures = {}
		w.ports.capture_screen = function(_, _, on_done)
			local capture = { done = on_done, cancels = 0 }
			capture.handle = { path = "/nonexistent/screen.png",
				cancel = function() capture.cancels = capture.cancels + 1 end, discard = function() return true end }
			w.captures[#w.captures + 1] = capture
			if w.on.capture then return w.on.capture(capture) end
			return capture.handle
		end
		w.engine.init(w.ports)
		w.logs = {}
		body(w)
	end)
end

--- Presses the region action.
local function region(w) return w.engine.read_screen("llm_screen_region", "local") end

it("leaves nothing to drop when the token is refused", DEFERRED, function(w)
	region(w)
	w.targets[1].settle(nil, "token refused")
	w.assert_logged("warn", "Screen reading refused: token refused.")
	helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.backend_not_ready") })
	w.engine.drop_vision("typing")
	w.assert_logged("info", "Screen reading dropped", 0)
end)

it("starts the capture of the action that waited, without replacing itself", DEFERRED, function(w)
	region(w)
	w.targets[1].settle(TARGET)
	helpers.assert_eq(#w.captures, 1)
	w.assert_logged("info", "Screen reading dropped", 0)
end)

it("keeps the newer action when an older token arrives late", DEFERRED, function(w)
	region(w)
	region(w)
	w.targets[1].settle(TARGET)
	w.assert_logged("info", "Screen reading's access token arrived after the action was dropped.")
	w.engine.drop_vision("typing")
	w.assert_logged("info", "Screen reading dropped (typing).")
end)

it("stops the running capture as soon as a new action waits", {}, function(w)
	region(w)
	helpers.assert_eq(w.captures[1].cancels, 0)
	w.defer_target = true
	region(w)
	helpers.assert_eq(w.captures[1].cancels, 1)
	w.assert_logged("info", "Screen reading dropped (superseded).")
end)

it("withdraws nothing when a waiting action finds nothing on offer", DEFERRED, function(w)
	local hides = w.hides
	region(w)
	helpers.assert_eq(w.hides, hides)
end)

for name, fail in pairs({
	["raises"] = function() error("no portal") end,
	["answers no cleanup owner"] = function() return {} end,
}) do
	it("keeps a newer action when an older capture " .. name, {}, function(w)
		w.on.capture = function()
			w.on.capture = nil
			region(w)
			return fail()
		end
		helpers.assert_eq(region(w), false)
		w.logs = {}
		w.engine.drop_vision("typing")
		w.assert_logged("info", "Screen reading dropped (typing).")
	end)
end

local UNSEEN = {
	{ name = "no vision model", reason = "no_model",
		act = function(w) w.engine.read_screen("llm_screen_region", "nobody") end },
	{ name = "a refused token", reason = "backend_not_ready",
		act = function(w) w.vision_target, w.vision_target_error = nil, "refused"; region(w) end },
	{ name = "a capture that raises", reason = "capture_failed",
		act = function(w) w.on.capture = function() error("no portal") end; region(w) end },
	{ name = "a capture with no cleanup owner", reason = "capture_failed",
		act = function(w) w.on.capture = function() return {} end; region(w) end },
}

for _, case in ipairs(UNSEEN) do
	it("names the refusal nobody saw: " .. case.name, { world = { notice_shown = false } }, function(w)
		case.act(w)
		w.assert_logged("warn", "The '" .. case.reason .. "' refusal notice was not shown.")
	end)
end
