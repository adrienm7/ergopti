--- tests/unit/core/ui/tooltip/test_preview_render_throttle.lua

--- ==============================================================================
--- MODULE: Regression — the preview is drawn at most once per throttle window
---         and never hidden while the word continues (preview-render-throttle)
--- DESCRIPTION:
--- Each character hid the bubble, then drew it again inside the keystroke's own
--- handling: the anchor lookup (xdotool, gdbus child processes) and the cairo
--- draw ran once per key. Windows draws at most once per 30 ms, off the
--- keyboard callback, over the pixels already on screen (2026-12-12).
---
--- ROOT CAUSE ENCODED: the keyboard path requests a preview; the request arms
--- one draw [tooltip] preview_render_throttle_ms later, a request inside that
--- window replaces what it draws, and the rows on screen are never hidden
--- between two draws. A hide still drops a draw that has not happened yet.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")

local THROTTLE_MS = require("core.timing.engine.timings").ms("tooltip", "preview_render_throttle_ms")
local THROTTLE_SEC = THROTTLE_MS / 1000

--- One candidate whose replacement names the buffer it was offered for.
--- @param text string
--- @return table
local function candidates(text)
	return { { trigger = text, replacement = text .. " (expanded)", group = "autocorrection", fires = true } }
end

--- Loads the real preview over a recording renderer and a fake clock.
--- @return table preview, table renderer_calls, table scheduler, function restore
local function load_preview()
	local names = { "core.ui.adapters.graphics_renderer", "core.events.timer_scheduler",
		"core.ui.ui.tooltip.preview" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = { value = package.loaded[name] } end
	local calls = { shows = {}, hides = 0, destroys = 0 }
	local visible = false
	package.loaded["core.ui.adapters.graphics_renderer"] = {
		is_available = function() return true end,
		show = function(rows)
			calls.shows[#calls.shows + 1] = rows
			visible = true
			return true
		end,
		hide = function() calls.hides = calls.hides + 1; visible = false; return true end,
		is_visible = function() return visible end,
		destroy = function() calls.destroys = calls.destroys + 1; return true end,
	}
	local scheduler = Fakes.timer_scheduler()
	package.loaded["core.events.timer_scheduler"] = scheduler
	package.loaded["core.ui.ui.tooltip.preview"] = nil
	local P = require("core.ui.ui.tooltip.preview")
	P.init({
		style = { positioning = { window_bottom_inset = 0 } },
		config = { resolve = function() return { show_tooltip = true, delay = 0, color = "#1e88e5" } end },
	})
	-- The anchor cascade spawns xdotool and gdbus; what is drawn is the question here.
	P.resolve_anchor = function() return nil end
	P.screen_frame = function() return { x = 0, y = 0, w = 1920, h = 1080 } end
	local function restore()
		for _, name in ipairs(names) do package.loaded[name] = saved[name].value end
	end
	return P, calls, scheduler, restore
end

--- Counts the armed one-shot timers due on the loop's next turn.
--- @param scheduler table
--- @return integer
local function armed_draws(scheduler)
	local count = 0
	for _, handle in pairs(scheduler.pending) do
		if not handle.repeating and handle.at <= scheduler.now then
			count = count + 1
		end
	end
	return count
end

--- Whether a drawn row names the given text.
--- @param rows table
--- @param text string
--- @return boolean
local function drew(rows, text)
	for _, row in ipairs(rows or {}) do
		if tostring(row.text or ""):find(text, 1, true) then return true end
	end
	return false
end





-- ==================================================================
-- ==================================================================
-- ======= 1/ A burst of requests draws once, the latest rows =======
-- ==================================================================
-- ==================================================================

helpers.describe("linux preview: draws are throttled (preview-render-throttle)", function()
	helpers.it("folds three keystrokes into one draw of the latest rows", function()
		local P, calls, scheduler, restore = load_preview()
		local ok, err = pcall(function()
			local drawn = {}
			for _, text in ipairs({ "b", "bt", "btw" }) do
				helpers.assert_eq(P.request(candidates(text), "autocorrect", function(c)
					drawn[#drawn + 1] = c[1].trigger
				end), true, "a request with rows is offered")
			end
			helpers.assert_eq(#calls.shows, 0, "nothing is drawn inside the keystroke's handling")
			helpers.assert_eq(armed_draws(scheduler), 1,
				"three keystrokes before the next turn arm a single draw, not one per key")
			helpers.assert_true(P.is_offered(), "the keyboard path sees the requested preview at once")
			helpers.assert_eq(THROTTLE_MS, 30, "the window is 30 ms (maintainer decision 2026-12-12)")

			scheduler.test.advance(0)
			helpers.assert_eq(#calls.shows, 1, "the first preview is drawn at once, exactly once (preview-draw-at-once)")
			helpers.assert_true(drew(calls.shows[1], "btw (expanded)"), "and it draws the latest rows")
			helpers.assert_eq(#drawn, 1, "only the drawn offer reaches the observer")
			helpers.assert_eq(drawn[1], "btw", "the observer receives the rows that were drawn")
		end)
		restore()
		if not ok then error(err, 0) end
	end)
end)





-- ==============================================================
-- ==============================================================
-- ======= 2/ The rows on screen stay until the next draw =======
-- ==============================================================
-- ==============================================================

helpers.describe("linux preview: no hide while the word continues (preview-render-throttle)", function()
	helpers.it("draws the next rows over the visible ones without hiding them", function()
		local P, calls, scheduler, restore = load_preview()
		local ok, err = pcall(function()
			P.request(candidates("bt"), "autocorrect")
			scheduler.test.advance(THROTTLE_SEC)
			helpers.assert_eq(#calls.shows, 1, "sanity: the first preview is drawn")

			P.request(candidates("btw"), "autocorrect")
			helpers.assert_true(P.is_showing(), "the previous rows stay on screen until the next draw")
			scheduler.test.advance(THROTTLE_SEC)
			helpers.assert_eq(#calls.shows, 2, "the next draw replaces them")
			helpers.assert_eq(calls.hides, 0, "the bubble is never hidden between two draws")
			helpers.assert_eq(calls.destroys, 0, "nor is its window destroyed")
		end)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("a hide drops the draw still waiting for its window", function()
		local P, calls, scheduler, restore = load_preview()
		local ok, err = pcall(function()
			P.request(candidates("btw"), "autocorrect")
			P.hide()
			helpers.assert_true(not P.is_offered(), "a hidden preview is no longer on offer")
			scheduler.test.advance(THROTTLE_SEC)
			helpers.assert_eq(#calls.shows, 0,
				"a draw requested before the hide must not put the bubble back afterwards")
		end)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("a request with nothing to show hides the rows at once", function()
		local P, calls, scheduler, restore = load_preview()
		local ok, err = pcall(function()
			P.request(candidates("btw"), "autocorrect")
			scheduler.test.advance(THROTTLE_SEC)
			helpers.assert_eq(P.request({}, "autocorrect"), false, "no rows, no offer")
			helpers.assert_eq(calls.hides, 1, "the stale rows go at once")
			helpers.assert_true(not P.is_offered(), "and nothing is on offer")
		end)
		restore()
		if not ok then error(err, 0) end
	end)
end)





-- ========================================================================
-- ========================================================================
-- ======= 3/ The keystroke path requests, it does not draw or hide =======
-- ========================================================================
-- ========================================================================

helpers.describe("linux daemon: a typed character requests the preview (preview-render-throttle)", function()
	helpers.it("handle_char neither hides the bubble up front nor draws it itself", function()
		local src, err = helpers.read_module_source("ergopti_hotstrings")
		helpers.assert_true(src ~= nil, "the daemon source must be readable: " .. tostring(err))
		local code = src:gsub("%-%-[^\n]*", "")
		local start = code:find("local function handle_char(", 1, true)
		helpers.assert_true(start ~= nil, "handle_char must remain locatable")
		local request_at = code:find("tooltip_preview.request(", start, true)
		helpers.assert_true(request_at ~= nil,
			"the character's preview goes through the throttled request, off the keystroke")
		local body = code:sub(start, request_at)
		helpers.assert_true(body:find("tooltip_preview.show(", 1, true) == nil,
			"handle_char must not draw the bubble inside the keystroke's own handling")
		-- The hide left before the request ends the preview: no candidate is left, as
		-- after an expansion that no longer hotstring can take back.
		local hides = 0
		for _ in body:gmatch("tooltip_preview%.hide%(%)") do hides = hides + 1 end
		helpers.assert_eq(hides, 1,
			"no hide may run before the engine re-evaluates: the bubble was hidden and drawn "
				.. "again on every character of a word")
		helpers.assert_true(body:find("if result then for index = #candidates, over + 1, -1 do", 1, true) ~= nil,
			"a fired expansion keeps only the longer hotstring that can take its text back")
	end)
end)
