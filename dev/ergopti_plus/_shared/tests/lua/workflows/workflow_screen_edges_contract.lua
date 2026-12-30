--- _shared/tests/lua/workflows/workflow_screen_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Screen Steps Edges Contract
--- DESCRIPTION:
--- What the shared screen steps answer when the screen service refuses at any
--- stage, when a step is canceled between two stages, at the exact timeout of
--- a wait, and when a port is missing, on the macOS and Linux runtimes.
---
--- ROOT CAUSE ENCODED:
--- A late answer after Escape that still clicks, or a refusal shown as « not
--- found », would act on the screen against what the user asked.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Screen = require("shortcuts.engine.workflows.screen")

local M = {}

local PNG_BYTES = "\137PNG fake"
local PNG_BASE64 = "iVBORyBmYWtl"
local FRAME = { x = 100, y = 200, width = 50, height = 50 }
local WORKFLOW = { id = "wf_1", images = { send = PNG_BASE64 } }
local IMAGE = { type = "image", image = "send" }
local TEXT = { type = "text", text = "OK" }
local PORTS = { "window_image", "capture", "template", "match", "recognize", "save", "click", "click_point",
	"find_text", "after", "now_ms" }

--- A vision adapter that holds every answer until the test gives it.
--- @return table vision, table world
local function held_vision()
	local world = { calls = {}, timers = {}, clicks = {}, now = 0, canceled = 0 }
	--- A port whose callback waits under its name.
	local function held(name, at)
		return function(...)
			local args = { ... }
			local call = { name = name, args = args, done = args[at] }
			world.calls[#world.calls + 1] = call
		end
	end
	local vision = {
		window_image = held("window_image", 1), capture = held("capture", 2), template = held("template", 3),
		match = held("match", 3), recognize = held("recognize", 2), save = held("save", 2),
		click = held("click", 4),
		click_point = function(frame, scale, hit) return frame.x + hit.x / scale, frame.y + hit.y / scale end,
		find_text = function(words, targets) world.targets = targets; return words end,
		after = function(ms, fn)
			local timer = { ms = ms, fn = fn, live = true }
			world.timers[#world.timers + 1] = timer
			return function() timer.live = false; world.canceled = world.canceled + 1 end
		end,
		now_ms = function() return world.now end,
	}
	--- The last call of one port.
	function world.last(name)
		for index = #world.calls, 1, -1 do
			if world.calls[index].name == name then return world.calls[index] end
		end
		error("the port " .. name .. " was not called")
	end
	function world.count(name)
		local count = 0
		for _, call in ipairs(world.calls) do if call.name == name then count = count + 1 end end
		return count
	end
	function world.answer(name, ...) return world.last(name).done(...) end
	function world.window() world.answer("window_image", { frame = FRAME, scale = 2 }) end
	return vision, world
end

--- The shared fixtures over one catalogue.
--- @param helpers table
--- @param catalogue table
--- @return table fixture
local function fixture_of(helpers, catalogue)
	local options = { catalogue = catalogue, poll_ms = 250, text_max_distance = 2, threshold = 0.9 }
	local fixture = { catalogue = catalogue, options = options }

	--- Starts one screen step over a held adapter.
	--- @return table state { world, results, cancel }
	function fixture.start(step, effect, workflow)
		local vision, world = held_vision()
		local screen = Screen.new(vision, options)
		local results = {}
		local cancel = screen[step](effect, function(result) results[#results + 1] = result end, workflow or WORKFLOW)
		return { world = world, results = results, cancel = cancel }
	end

	function fixture.visible(target) return fixture.start("visible", { condition = { target = target } }) end

	function fixture.reason_of(state)
		helpers.assert_eq(#state.results, 1)
		helpers.assert_eq(state.results[1].ok, false)
		return state.results[1].reason
	end

	return fixture
end

--- @param helpers table
--- @param fixture table
local function register_ports(helpers, fixture)
	local catalogue, options = fixture.catalogue, fixture.options

	helpers.describe("workflow screen steps: ports", function()
		helpers.it("workflows: the steps need every port of the adapter, the catalogue and a poll interval", function()
			local function refused(vision, opts, text)
				local ok, err = pcall(Screen.new, vision, opts)
				helpers.assert_eq(ok, false, text)
				helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, tostring(err))
			end
			refused(nil, options, "workflow screen steps need a vision adapter")
			for _, name in ipairs(PORTS) do
				local vision = held_vision()
				vision[name] = nil
				refused(vision, options, "workflow screen steps need vision." .. name)
			end
			local vision = held_vision()
			refused(vision, nil, "workflow screen steps need the catalogue")
			refused(vision, { poll_ms = 1 }, "workflow screen steps need the catalogue")
			for _, poll in ipairs({ 0, -1, "5", false }) do
				refused(vision, { catalogue = catalogue, poll_ms = poll }, "workflow screen steps need a poll interval")
			end
			helpers.assert_true(Screen.new(vision, { catalogue = catalogue, poll_ms = 1 }).ocr ~= nil)
		end)

		helpers.it("workflows: no words read is an empty text", function()
			helpers.assert_eq(Screen.words_text({}), "")
			helpers.assert_eq(Screen.words_text({ { text = "a", line = 2 } }), "a")
			helpers.assert_eq(Screen.words_text({ { text = "a", line = 2 }, { text = "b", line = 3 },
				{ text = "c", line = 3 } }), "a\nb c")
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_images(helpers, fixture)
	local start = fixture.start
	local visible = fixture.visible
	local reason_of = fixture.reason_of

	helpers.describe("workflow screen steps: image targets", function()
		helpers.it("workflows: the template takes the image threshold, or the shared one, and matches by its id", function()
			for _, own in ipairs({ false, 0.5 }) do
				local state = visible(IMAGE)
				state.world.window()
				helpers.assert_eq(state.world.last("template").args[1], PNG_BYTES)
				state.world.answer("template", { threshold = own or nil })
				local match = state.world.last("match")
				helpers.assert_eq(match.args[2][1].threshold, own or 0.9)
				helpers.assert_eq(match.args[2][1].id, "workflow_image")
			end
		end)

		helpers.it("workflows: a hit is visible, and a refused match is that refusal", function()
			local state = visible(IMAGE)
			state.world.window(); state.world.answer("template", {})
			state.world.answer("match", { { x = 1, y = 2 } }, nil)
			helpers.assert_eq(state.results[1], { ok = true, value = true })
			state = visible(IMAGE)
			state.world.window(); state.world.answer("template", {})
			state.world.answer("match", nil, { workflow_image = "template_uniform" })
			helpers.assert_eq(reason_of(state), "screen_read_failed")
			state = visible(IMAGE)
			state.world.window(); state.world.answer("template", {})
			state.world.answer("match", {}, nil)
			helpers.assert_eq(state.results[1], { ok = true, value = false })
		end)

		helpers.it("workflows: a refused window or template is shown as its reason", function()
			local state = visible(IMAGE)
			state.world.answer("window_image", nil, "capture_permission_missing")
			helpers.assert_eq(reason_of(state), "screen_permission_missing")
			state = visible(IMAGE)
			state.world.window()
			state.world.answer("template", nil, "ocr_engine_missing")
			helpers.assert_eq(reason_of(state), "ocr_unavailable")
			helpers.assert_eq(state.world.count("match"), 0)
		end)

		helpers.it("workflows: an image that is no base64 is unreadable", function()
			local state = start("visible", { condition = { target = IMAGE } }, { id = "wf_1", images = { send = "!!!!" } })
			state.world.window()
			helpers.assert_eq(reason_of(state), "screen_read_failed")
			helpers.assert_eq(state.world.count("template"), 0)
		end)

		helpers.it("workflows: an unreadable image takes the reason the catalogue gives it", function()
			local catalogue = { screen_reasons = { template_unreadable = "ocr_unavailable" },
				screen_reason_other = "step_failed" }
			local vision, world = held_vision()
			local screen = Screen.new(vision, { catalogue = catalogue, poll_ms = 1 })
			local results = {}
			screen.visible({ condition = { target = IMAGE } }, function(r) results[#results + 1] = r end,
				{ id = "wf_1", images = { send = "!!!!" } })
			world.window()
			helpers.assert_eq(results, { { ok = false, reason = "ocr_unavailable" } })
		end)

		helpers.it("workflows: an image the workflow does not hold is an error", function()
			for _, workflow in ipairs({ { id = "wf_1" }, { id = "wf_1", images = {} } }) do
				local state = start("visible", { condition = { target = IMAGE } }, workflow)
				local ok, err = pcall(state.world.window)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("a validated workflow names only its own images", 1, true) ~= nil,
					tostring(err))
			end
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_texts(helpers, fixture)
	local visible = fixture.visible
	local reason_of = fixture.reason_of

	helpers.describe("workflow screen steps: text targets", function()
		helpers.it("workflows: a text is searched as sparse text with the shared distance", function()
			local state = visible(TEXT)
			state.world.window()
			local call = state.world.last("recognize")
			helpers.assert_eq(call.args[1].layout, "sparse")
			helpers.assert_eq(call.args[1].image.frame, FRAME)
			state.world.answer("recognize", { { x = 2, y = 4 } })
			helpers.assert_eq(state.world.targets,
				{ { id = "workflow_text", variants = { "OK" }, max_distance = 2 } })
			helpers.assert_eq(state.results[1], { ok = true, value = true })
		end)

		helpers.it("workflows: a word without text adds no trailing line", function()
			helpers.assert_eq(Screen.words_text({ { text = "a", line = 1 }, { line = 2 } }), "a")
		end)

		helpers.it("workflows: a refused recognition is its reason, not an absence", function()
			local state = visible(TEXT)
			state.world.window()
			state.world.answer("recognize", nil, "ocr_timeout")
			helpers.assert_eq(reason_of(state), "screen_read_failed")
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_clicks(helpers, fixture)
	local start = fixture.start
	local reason_of = fixture.reason_of

	helpers.describe("workflow screen steps: clicks", function()
		--- Finds the text at x 2, y 4 for a click step.
		local function found(button)
			local state = start("click_target", { target = TEXT, button = button })
			state.world.window()
			state.world.answer("recognize", { { x = 2, y = 4 } })
			return state
		end

		helpers.it("workflows: the click uses the step's button and answers its success", function()
			for _, button in ipairs({ false, "middle" }) do
				local state = found(button or nil)
				local click = state.world.last("click")
				helpers.assert_eq({ click.args[1], click.args[2], click.args[3] }, { 101, 202, button or "left" })
				state.world.answer("click", true)
				helpers.assert_eq(state.results[1], { ok = true })
			end
		end)

		helpers.it("workflows: a refused click fails the step, answered once", function()
			local state = found()
			state.world.answer("click", false)
			state.world.answer("click", true)
			helpers.assert_eq(reason_of(state), "step_failed")
		end)

		helpers.it("workflows: an absent text is not found, and a refusal keeps its reason", function()
			local state = start("click_target", { target = TEXT })
			state.world.window()
			state.world.answer("recognize", {})
			helpers.assert_eq(reason_of(state), "text_not_found")
			state = start("click_target", { target = TEXT })
			state.world.answer("window_image", nil, "no_foreground_window")
			helpers.assert_eq(reason_of(state), "screen_capture_refused")
			helpers.assert_eq(state.world.count("click"), 0)
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_waits(helpers, fixture)
	local options = fixture.options
	local start = fixture.start
	local reason_of = fixture.reason_of

	helpers.describe("workflow screen steps: waits", function()
		helpers.it("workflows: a wait looks one last time exactly at its timeout", function()
			local state = start("wait_for", { target = TEXT, timeout_ms = 500 })
			local looks = 0
			while #state.results == 0 do
				looks = looks + 1
				state.world.window(); state.world.answer("recognize", {})
				if #state.results == 0 then
					local timer = state.world.timers[#state.world.timers]
					helpers.assert_eq(timer.ms, 250)
					state.world.now = state.world.now + timer.ms
					timer.fn()
				end
			end
			helpers.assert_eq(looks, 3, "looks at 0, 250 and 500 ms")
			helpers.assert_eq(reason_of(state), "text_not_found")
		end)

		helpers.it("workflows: a wait counts its timeout from its own start", function()
			local vision, world = held_vision()
			local screen = Screen.new(vision, options)
			world.now = 10000
			local results = {}
			screen.wait_for({ target = IMAGE, timeout_ms = 250 }, function(r) results[#results + 1] = r end, WORKFLOW)
			world.window(); world.answer("template", {}); world.answer("match", {}, {})
			helpers.assert_eq(#results, 0)
			world.now = 10250
			world.timers[1].fn()
			world.window(); world.answer("template", {}); world.answer("match", {}, {})
			helpers.assert_eq(results, { { ok = false, reason = "image_not_found" } })
		end)

		helpers.it("workflows: a refusal stops the wait at once", function()
			local state = start("wait_for", { target = TEXT, timeout_ms = 5000 })
			state.world.answer("window_image", nil, "capture_refused")
			helpers.assert_eq(reason_of(state), "screen_capture_refused")
			helpers.assert_eq(#state.world.timers, 0)
		end)

		helpers.it("workflows: a cancel stops the pending poll once, and a late timer looks no more", function()
			local state = start("wait_for", { target = TEXT, timeout_ms = 5000 })
			state.world.window(); state.world.answer("recognize", {})
			state.cancel()
			state.cancel()
			helpers.assert_eq(state.world.canceled, 1)
			state.world.timers[1].fn()
			helpers.assert_eq(state.world.count("window_image"), 1)
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_cancels(helpers, fixture)
	local start = fixture.start

	helpers.describe("workflow screen steps: cancels of a whole step", function()
		helpers.it("workflows: a look answered after the cancel arms no new poll", function()
			local state = start("wait_for", { target = IMAGE, timeout_ms = 5000 })
			state.world.window(); state.world.answer("template", {})
			state.cancel()
			state.world.answer("match", {}, {})
			helpers.assert_eq(#state.world.timers, 0)
		end)

		helpers.it("workflows: a canceled click step never clicks", function()
			local state = start("click_target", { target = TEXT })
			state.world.window()
			state.cancel()
			state.world.answer("recognize", { { x = 2, y = 4 } })
			helpers.assert_eq(state.world.count("click"), 0)
			helpers.assert_eq(#state.results, 0)
		end)
	end)

	helpers.describe("workflow screen steps: cancels between stages", function()
		--- Runs the stages before a cancel, then gives the late answer.
		local function late(step, effect, before, port, answer, following)
			local state = start(step, effect)
			before(state.world)
			state.cancel()
			state.world.answer(port, (table.unpack or unpack)(answer))
			helpers.assert_eq(#state.results, 0, port)
			if following then helpers.assert_eq(state.world.count(following), 0, following) end
		end
		local function nothing() end

		helpers.it("workflows: a canceled look asks nothing more of the screen", function()
			local image = { condition = { target = IMAGE } }
			local text = { condition = { target = TEXT } }
			late("visible", image, nothing, "window_image", { { frame = FRAME, scale = 1 } }, "template")
			late("visible", image, nothing, "window_image", {}, "template")
			late("visible", image, function(w) w.window() end, "template", { {} }, "match")
			late("visible", image, function(w) w.window(); w.answer("template", {}) end, "match",
				{ { { x = 1, y = 1 } }, {} })
			late("visible", text, function(w) w.window() end, "recognize", { { { x = 1, y = 1 } } })
			local state = start("visible", text)
			state.world.window()
			state.cancel()
			state.world.answer("recognize", { { x = 1, y = 1 } })
			helpers.assert_eq(state.world.targets, nil, "the late words are not searched")
		end)

		helpers.it("workflows: a canceled capture or reading saves and answers nothing", function()
			local capture = { image = { frame = FRAME, scale = 1 } }
			late("capture", { mode = "full" }, nothing, "capture", { capture }, "save")
			late("capture", { mode = "full" }, function(w) w.answer("capture", capture) end, "save", { "/p.png" })
			late("ocr", { mode = "full" }, nothing, "capture", { capture }, "recognize")
			late("ocr", { mode = "full" }, function(w) w.answer("capture", capture) end, "recognize",
				{ { { text = "a", line = 1 } } })
		end)
	end)
end

--- @param helpers table
--- @param fixture table
local function register_captures(helpers, fixture)
	local start = fixture.start
	local reason_of = fixture.reason_of

	helpers.describe("workflow screen steps: captures", function()
		local capture = { image = { frame = FRAME, scale = 1 } }

		helpers.it("workflows: a capture saves what it took, and a refusal is its reason", function()
			local state = start("capture", { mode = "window" })
			helpers.assert_eq(state.world.last("capture").args[1], "window")
			state.world.answer("capture", capture)
			helpers.assert_eq(state.world.last("save").args[1], capture)
			state.world.answer("save", "/p.png")
			helpers.assert_eq(state.results[1], { ok = true, value = "/p.png" })
			state = start("capture", { mode = "window" })
			state.world.answer("capture", nil, "capture_empty")
			helpers.assert_eq(reason_of(state), "screen_capture_refused")
			helpers.assert_eq(state.world.count("save"), 0)
			state = start("capture", { mode = "window" })
			state.world.answer("capture", capture)
			state.world.answer("save", nil, "capture_permission_missing")
			helpers.assert_eq(reason_of(state), "screen_permission_missing")
		end)

		helpers.it("workflows: a reading hands the capture to the recognition as a block of text", function()
			local state = start("ocr", { mode = "region" })
			helpers.assert_eq(state.world.last("capture").args[1], "region")
			state.world.answer("capture", capture)
			local read = state.world.last("recognize").args[1]
			helpers.assert_eq(read, capture)
			helpers.assert_eq(read.layout, nil)
			state.world.answer("recognize", { { text = "a", line = 1 } })
			helpers.assert_eq(state.results[1], { ok = true, value = "a" })
			state = start("ocr", { mode = "region" })
			state.world.answer("capture", nil, "capture_unavailable")
			helpers.assert_eq(reason_of(state), "screen_capture_refused")
			helpers.assert_eq(state.world.count("recognize"), 0)
			state = start("ocr", { mode = "region" })
			state.world.answer("capture", capture)
			state.world.answer("recognize", nil, "ocr_language_missing")
			helpers.assert_eq(reason_of(state), "ocr_unavailable")
		end)
	end)
end

--- @param helpers table
--- @param shared_path function
function M.register(helpers, shared_path)
	local file = assert(io.open(shared_path("shortcuts/data/workflows/steps.json"), "rb"))
	local catalogue = assert(Json.decode(assert(file:read("*a")))); file:close()
	local fixture = fixture_of(helpers, catalogue)
	register_ports(helpers, fixture)
	register_images(helpers, fixture)
	register_texts(helpers, fixture)
	register_clicks(helpers, fixture)
	register_waits(helpers, fixture)
	register_cancels(helpers, fixture)
	register_captures(helpers, fixture)
end

return M
