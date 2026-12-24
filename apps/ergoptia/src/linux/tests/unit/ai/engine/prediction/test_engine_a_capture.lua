--- tests/unit/ai/engine/prediction/test_engine_a_capture.lua

--- ==============================================================================
--- MODULE: Screen Captures And Their Reading
--- DESCRIPTION:
--- A screen action from its binding to the transcription: every refusal comes
--- before the capture, the capture is always given back, a superseded one is
--- never sent, and the wait of a provider's access token captures nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")
local Writer = require("core.text.engine.toml_codec.writer")

local PATH = "/nonexistent/screen.png"
local IMAGE = "fake pixels"
local CAPTURE_FAILED = "llm.vision.capture_failed"
local CAPTURED = { status = "ok", scaled = true }

--- Runs one case with a capture surface the case settles.
--- @param name string The case.
--- @param opts table World.run() options.
--- @param body function Receives the world, whose `captures` hold each capture.
local function it(name, opts, body)
	World.it(name, opts, function(w)
		w.captures = {}
		w.image, w.image_status = IMAGE, "ok"
		w.ports.capture_screen = function(mode, edge, on_done)
			local capture = { mode = mode, edge = edge, done = on_done, cancels = 0, discards = 0 }
			capture.handle = { path = PATH, cancel = function() capture.cancels = capture.cancels + 1 end,
				discard = function() capture.discards = capture.discards + 1; return true end }
			w.captures[#w.captures + 1] = capture
			if w.on.capture then return w.on.capture(capture) end
			return capture.handle
		end
		w.engine.init(w.ports)
		w.logs = {}
		local read = Writer.read_classified
		Writer.read_classified = function(path, ...)
			if path == PATH then return w.image, w.image_status end
			return read(path, ...)
		end
		local ok, err = pcall(body, w)
		Writer.read_classified = read
		if not ok then error(err, 0) end
	end)
end

--- Presses the region action.
local function region(w) return w.engine.read_screen("llm_screen_region", "local") end





-- ===================================
-- ===================================
-- =========== 1/ Refusals ===========
-- ===================================
-- ===================================

for reason, opts in pairs({ paused = { world = { paused = true } }, disabled = { disabled = true },
	backend_not_ready = { world = { model = false } } }) do
	it("captures nothing: " .. reason, opts, function(w)
		helpers.assert_eq(region(w), false)
		helpers.assert_eq(w.notices, { w.text("llm.manual_prediction." .. reason) })
		helpers.assert_eq(#w.captures, 0)
		w.assert_logged("info", "Screen reading refused (" .. reason .. ").")
	end)
end

it("captures nothing for a binding it cannot read", {}, function(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "|"), false)
	helpers.assert_eq(w.notices, {})
	w.assert_logged("warn", "Screen reading refused: invalid parameter '|' (invalid backend id).")
	helpers.assert_contains(tostring(helpers.assert_throws(function() w.engine.read_screen("llm_screen_none", "local") end)),
		"unknown screen action 'llm_screen_none'")
end)

it("captures nothing for a backend without a vision model", {}, function(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "nobody"), false)
	helpers.assert_eq(w.notices, { w.text("llm.vision.no_model") })
	w.assert_logged("info", "'nobody' has no default vision model")
	helpers.assert_eq(#w.targets, 0)
end)

it("captures nothing without its configuration", { world = { vision_config = false } }, function(w)
	helpers.assert_eq(region(w), false)
	helpers.assert_eq(#w.captures, 0)
end)

World.it("captures nothing on a driver without a capture surface", {}, function(w)
	helpers.assert_eq(region(w), false)
	helpers.assert_eq(#w.targets, 0)
	w.assert_logged("error", "Screen reading refused: no capture surface was injected.")
end)

it("captures nothing when the target is refused", { world = { vision_target_error = "no API key" } }, function(w)
	w.vision_target = nil
	helpers.assert_eq(region(w), false)
	helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.backend_not_ready") })
	helpers.assert_eq(#w.captures, 0)
	w.assert_logged("warn", "Screen reading refused: no API key.")
end)





-- ======================================
-- ======================================
-- =========== 2/ The Capture ===========
-- ======================================
-- ======================================

it("captures what each action names, with an empty typing context", { world = { buffer = "" } }, function(w)
	local modes = { llm_screen_region = "region", llm_screen_full = "full", llm_screen_error = "region" }
	for action, mode in pairs(modes) do
		helpers.assert_eq(w.engine.read_screen(action, "local|my-model"), true)
		local capture = w.captures[#w.captures]
		helpers.assert_eq({ capture.mode, capture.edge }, { mode, 1568 })
		helpers.assert_eq({ w.targets[#w.targets].backend, w.targets[#w.targets].model }, { "local", "my-model" })
		w.assert_logged("info", "Screen reading requested (action=" .. action .. ", mode=" .. mode .. ", backend=local, model=my-model).")
	end
	helpers.assert_eq({ w.captures[1].cancels, w.captures[1].discards }, { 1, 1 }, "a new action stops the one before")
	w.assert_logged("info", "Screen reading dropped (superseded).", 2)
end)

it("withdraws the prediction pending, running or on offer", {}, function(w)
	w.engine.on_char(" ", w.buffer, { app_id = "kate" })
	region(w)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.engine.predict(w.buffer)
	region(w)
	helpers.assert_eq(w.cancels, { "ollama" })
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	region(w)
	helpers.assert_eq(w.rows(), {})
end)

for name, answer in pairs({
	["raises"] = function() error("no portal") end,
	["answers no handle"] = function() return nil, "no portal" end,
}) do
	it("tells the user when the capture " .. name, {}, function(w)
		w.on.capture = answer
		helpers.assert_eq(region(w), false)
		helpers.assert_eq(w.notices, { w.text(CAPTURE_FAILED) })
		w.assert_logged("error", "Screen capture could not start: ")
		w.assert_logged("error", "no portal")
		w.engine.drop_vision("test")
		w.assert_logged("info", "Screen reading dropped", 0)
	end)
end

for name, change in pairs({ ["cannot be stopped"] = { cancel = false }, ["cannot be given back"] = { discard = false },
	["has no file"] = { path = false }, ["has an empty path"] = { path = "" } }) do
	it("refuses a capture that " .. name, {}, function(w)
		w.on.capture = function(capture)
			for key, value in pairs(change) do capture.handle[key] = value or nil end
			return capture.handle
		end
		helpers.assert_eq(region(w), false)
		helpers.assert_eq(w.captures[1].cancels, change.cancel == false and 0 or 1)
		helpers.assert_eq(w.notices, { w.text(CAPTURE_FAILED) })
		w.assert_logged("error", "Screen capture returned no cleanup owner.")
		w.engine.drop_vision("test")
		w.assert_logged("info", "Screen reading dropped", 0)
	end)
end

it("takes a capture that ends before its handle comes back", {}, function(w)
	w.on.capture = function(capture) capture.done(CAPTURED); return capture.handle end
	helpers.assert_eq(region(w), true)
	helpers.assert_eq(#w.vision_sends, 1)
	helpers.assert_eq(w.captures[1].discards, 1)
end)





-- =========================================
-- =========================================
-- ============ 3/ What Is Sent ============
-- =========================================
-- =========================================

it("sends the image once, gives the file back and shows the wait", {}, function(w)
	region(w)
	w.captures[1].done(CAPTURED)
	helpers.assert_eq(w.captures[1].discards, 1)
	helpers.assert_eq(#w.vision_sends, 1)
	local config = require("ai.engine.prediction.vision_request").config()
	local model = config.default_models["local"]
	local sent = w.vision_sends[1]
	helpers.assert_true(rawequal(sent.target, w.vision_target))
	helpers.assert_eq(sent.body, { model = model, stream = false, think = "think-" .. model,
		messages = { { role = "system", content = config.read_prompt },
			{ role = "user", content = "Transcribe this screenshot.",
				images = { require("core.lifecycle.engine.compat.base64").encode(IMAGE) } } },
		options = { num_predict = config.read_max_tokens } })
	helpers.assert_eq(w.shows[#w.shows], { rows = {}, loading = true, model = model,
		profile = w.text("sg_actions.llm_screen_region"),
		modifiers = require("ai.engine.settings.navigation_settings").get() })
	w.assert_logged("info", "Screen captured (" .. #IMAGE .. " byte(s)); sending it to local.")
	w.assert_logged("info", "install ImageMagick", 0)
	w.captures[1].done(CAPTURED)
	helpers.assert_eq(#w.vision_sends, 1)
end)

it("sends a provider's own request format", { world = { vision_target = { format = "openai", url = "u" } } }, function(w)
	w.engine.read_screen("llm_screen_full", "openai")
	w.captures[1].done(CAPTURED)
	local body = w.vision_sends[1].body
	helpers.assert_nil(body.think)
	helpers.assert_contains(body.messages[2].content[2].image_url.url, "data:image/png;base64,")
end)

it("says once per session that screenshots go out unscaled", {}, function(w)
	for _ = 1, 2 do
		region(w)
		w.captures[#w.captures].done({ status = "ok", scaled = false })
	end
	helpers.assert_eq(#w.vision_sends, 2)
	w.assert_logged("info", "Screenshots are sent at their full size: install ImageMagick to downscale them.")
end)

it("stays silent when the user cancels the selection of a region", {}, function(w)
	region(w)
	w.captures[1].done({ status = "cancelled" })
	helpers.assert_eq(w.notices, {})
	helpers.assert_eq(w.captures[1].discards, 1)
	w.assert_logged("info", "Screen reading cancelled: no region was captured.")
	w.engine.drop_vision("test")
	w.assert_logged("info", "Screen reading dropped", 0)
end)

for name, case in pairs({
	["with its reason"] = { { status = "failed", reason = "exit 3" }, "Screen capture failed: exit 3" },
	["with its detail"] = { { status = "failed", reason = "exit 3", detail = "no display" }, "exit 3 (no display)" },
	["without an outcome"] = { "gone", "Screen capture failed: gone" },
}) do
	it("tells the user a capture failed, " .. name .. " in the log", {}, function(w)
		region(w)
		w.captures[1].done(case[1])
		helpers.assert_eq(w.notices, { w.text(CAPTURE_FAILED) })
		helpers.assert_eq({ w.captures[1].discards, #w.vision_sends }, { 1, 0 })
		w.assert_logged("warn", case[2])
		local line = w.logs[#w.logs].text
		helpers.assert_eq(line:sub(-#case[2]), case[2], "nothing follows the reason")
	end)
end

for name, image in pairs({ ["missing"] = { IMAGE, "missing" }, ["empty"] = { "", "ok" }, ["not read"] = { false, "ok" } }) do
	it("tells the user when the image is " .. name, {}, function(w)
		w.image, w.image_status = image[1], image[2]
		region(w)
		w.captures[1].done(CAPTURED)
		helpers.assert_eq(w.notices, { w.text(CAPTURE_FAILED) })
		helpers.assert_eq({ w.captures[1].discards, #w.vision_sends }, { 1, 0 })
		w.assert_logged("error", "Screen capture reported success but its image is unreadable.")
		w.engine.drop_vision("test")
		w.assert_logged("info", "Screen reading dropped", 0)
	end)
end

it("sends nothing once Ergoptia is paused", {}, function(w)
	region(w)
	w.paused = true
	w.captures[1].done(CAPTURED)
	helpers.assert_eq({ w.captures[1].discards, #w.vision_sends, #w.notices }, { 1, 0, 0 })
	w.assert_logged("info", "Screen capture dropped: the AI was paused or switched off meanwhile.")
	w.engine.drop_vision("test")
	w.assert_logged("info", "Screen reading dropped", 0)
end)





-- ===========================================
-- ===========================================
-- ======= 4/ Superseded And Withdrawn =======
-- ===========================================
-- ===========================================

for name, change in pairs({ ["was dropped"] = function(w) w.engine.drop_vision("typing") end,
	["outlived the engine"] = function(w) w.close() end, ["met a settings transaction"] = function(w) w.take_scope() end }) do
	it("gives back a capture that " .. name .. ", and sends nothing", {}, function(w)
		region(w)
		change(w)
		local discards = w.captures[1].discards
		w.captures[1].done(CAPTURED)
		helpers.assert_eq(#w.vision_sends, 0)
		helpers.assert_eq(w.captures[1].discards, discards + 1)
		w.assert_logged("info", "Screen capture ignored: a newer action or an edit superseded it.")
	end)
end

it("logs what a dropped capture left behind", {}, function(w)
	region(w)
	w.captures[1].handle.cancel = function() error("no such process") end
	w.captures[1].handle.discard = function() return false end
	w.engine.drop_vision("typing")
	w.assert_logged("error", "The screen capture could not be stopped: ")
	w.assert_logged("error", "Screenshot cleanup could not be registered.")
	region(w)
	w.captures[2].handle.discard = function() error("disk") end
	w.engine.drop_vision("typing")
	w.assert_logged("error", "Screenshot cleanup could not be registered.", 2)
	region(w)
	w.captures[3].handle.discard = nil
	w.engine.drop_vision("typing")
	w.assert_logged("error", "Screenshot cleanup owner is unavailable.")
	w.assert_logged("info", "Screen reading dropped (typing).", 3)
end)

it("withdraws the vision request and its wait", {}, function(w)
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.vision_cancels, 0)
	region(w)
	w.captures[1].done(CAPTURED)
	helpers.assert_eq(w.visible, true)
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.vision_cancels, 1)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.logged("error", ""), 0)
	region(w)
	w.captures[2].done(CAPTURED)
	w.vision_cancel_result = false
	w.engine.drop_vision("typing")
	w.assert_logged("error", "The vision request could not be withdrawn.")
end)

it("hides nothing when only a capture was running", {}, function(w)
	region(w)
	local hides = w.hides
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.hides, hides)
	helpers.assert_eq(w.vision_cancels, 0)
end)
