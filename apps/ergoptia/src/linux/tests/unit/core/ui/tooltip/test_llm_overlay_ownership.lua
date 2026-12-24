--- tests/unit/core/ui/tooltip/test_llm_overlay_ownership.lua

--- ==============================================================================
--- MODULE: Who Owns The Shared Window When Calls Cross
--- DESCRIPTION:
--- The AI overlay and the hotstring preview draw into one window, and a native
--- call can run other code before it returns. These cases pin that a stale draw
--- never counts as an offer, that a half-drawn window is settled before the next
--- draw, and that the preview's rows and the suggestions stack and part cleanly.
--- A preview that changes meanwhile is test_llm_overlay_preview_changes.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local OVERLAY = "core.ui.ui.tooltip.llm"

--- Candidates typing the given texts.
--- @param ... string
--- @return table
local function offer(...)
	local candidates = {}
	for index, text in ipairs({ ... }) do candidates[index] = { to_type = text } end
	return candidates
end

--- Runs a body over an initialised overlay sharing its window with a companion.
--- @param companion table|nil The hotstring preview's stand-in.
--- @param body function Receives (overlay, scene): scene.draws holds the rows of each
---   draw, scene.on_show(count) and scene.on_hide(count) answer for the renderer when set,
---   scene.on_anchor(count) runs while the overlay asks where to draw.
local function with_shared(companion, body)
	local restore = helpers.keep_loaded({ OVERLAY, "core.logger.engine.shim" })
	local scene = { draws = {}, hides = 0, anchors = 0, warnings = {} }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, text, ...) scene.warnings[#scene.warnings + 1] = string.format(text, ...) end
	scene.renderer = {
		show = function(rows)
			scene.draws[#scene.draws + 1] = rows
			if scene.on_show then return scene.on_show(#scene.draws) end
			return true
		end,
		hide = function()
			scene.hides = scene.hides + 1
			if scene.on_hide then return scene.on_hide(scene.hides) end
			return true
		end,
		destroy = function() scene.destroyed = true; return true end,
	}
	scene.options = { style = {}, renderer = scene.renderer, companion = companion, anchor_provider = function()
		scene.anchors = scene.anchors + 1
		if scene.on_anchor then scene.on_anchor(scene.anchors) end
		return nil
	end }
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[OVERLAY] = nil
		scene.overlay = require(OVERLAY)
		assert(scene.overlay.init(scene.options) == true, "the fixture's overlay starts")
		body(scene.overlay, scene)
	end)
	restore()
	if not ok then error(err, 0) end
end

--- The first piece of text of each row of a draw.
--- @param rows table
--- @return table
local function texts(rows)
	local found = {}
	for index, row in ipairs(rows) do found[index] = row.text or row.segments[1].text end
	return found
end





-- ==========================================
-- ==========================================
-- ======= 1/ Calls inside a draw ===========
-- ==========================================
-- ==========================================

helpers.describe("AI overlay: a draw overtaken by another call", function()
	helpers.it("is never an offer once two calls crossed it, whatever they were", function()
		-- Two crossing calls, so the outer draw cannot mistake the state after
		-- them for its own.
		local calls = {
			show = function(overlay) overlay.show(offer("c", "d")) end,
			select = function(overlay) overlay.select(2) end,
			move = function(overlay) overlay.move(1) end,
			redraw = function(overlay) overlay.redraw() end,
			hide = function(overlay) overlay.hide() end,
		}
		for name, call in pairs(calls) do
			with_shared(nil, function(overlay, scene)
				scene.on_show = function(count)
					if count == 1 then call(overlay); overlay.revoke_presentation() end
					return true
				end
				local hides_before = name == "hide" and 1 or 0
				helpers.assert_eq(overlay.show(offer("a", "b")), false, name)
				helpers.assert_eq(overlay.is_showing(), false, name)
				helpers.assert_eq(scene.hides, hides_before + 1, name .. ": the stale rows leave the window")
				helpers.assert_eq(overlay.destroy(), true, name)
			end)
		end
	end)

	helpers.it("draws the newer offer again when the stale draw lands on it", function()
		with_shared(nil, function(overlay, scene)
			local newer = offer("new")
			scene.on_show = function(count)
				if count == 1 then overlay.show(newer) end
				return true
			end
			helpers.assert_eq(overlay.show(offer("old")), false)
			helpers.assert_eq(#scene.draws, 3)
			helpers.assert_eq(texts(scene.draws[3]), { "new" })
			helpers.assert_eq(overlay.shows(newer), true)
			helpers.assert_eq(scene.hides, 0)
		end)
	end)

	helpers.it("settles a nested draw that failed", function()
		with_shared(nil, function(overlay, scene)
			scene.on_show = function(count)
				if count == 1 then overlay.show(offer("nested")); return true end
				return false
			end
			scene.on_hide = function(count) return count > 1 end
			helpers.assert_eq(overlay.show(offer("outer")), false)
			helpers.assert_eq(scene.hides, 2, "the refused cleanup is tried again")
			helpers.assert_eq(overlay.is_showing(), false)
			scene.on_show = nil
			helpers.assert_eq(overlay.show(offer("later")), true)
			helpers.assert_eq(scene.hides, 2, "nothing is left to settle")
		end)
	end)

	helpers.it("settles the newest renderer when a nested offer failed on it", function()
		with_shared(nil, function(overlay, scene)
			local newest = { hides = 0, show = function() return false end }
			newest.hide = function() newest.hides = newest.hides + 1; return newest.hides > 1 end
			scene.on_show = function(count)
				if count == 1 then
					overlay.show(offer("nested"))
					helpers.assert_eq(overlay.init({ style = {}, renderer = newest }), true)
					overlay.show(offer("on the newest"))
				end
				return true
			end
			helpers.assert_eq(overlay.show(offer("outer")), false)
			helpers.assert_eq({ newest.hides, scene.hides }, { 2, 0 }, "the half-drawn window is the newest one's")
		end)
	end)

	helpers.it("does not reach the window when overtaken before its native call", function()
		with_shared(nil, function(overlay, scene)
			scene.on_anchor = function(count) if count == 1 then overlay.revoke_presentation() end end
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq({ #scene.draws, scene.hides }, { 0, 0 })
			helpers.assert_eq(overlay.destroy(), true, "no draw is left pending")
		end)
	end)

	helpers.it("a failure of an overtaken draw spares the offer that replaced it", function()
		with_shared(nil, function(overlay, scene)
			local newer = offer("new")
			scene.on_anchor = function(count)
				if count == 1 then overlay.show(newer); error("anchor lost") end
			end
			helpers.assert_eq(overlay.show(offer("old")), false)
			helpers.assert_eq(overlay.shows(newer), true)
			helpers.assert_eq({ #scene.draws, scene.hides }, { 1, 0 })
		end)
	end)

	helpers.it("a failure before the native call ends the offer and frees the overlay", function()
		with_shared(nil, function(overlay, scene)
			overlay.show(offer("a", "b"))
			scene.on_anchor = function() error("anchor lost") end
			helpers.assert_eq(overlay.select(2), false)
			helpers.assert_eq({ overlay.is_showing(), overlay.active_index(), scene.hides }, { false, 1, 1 })
			helpers.assert_eq(overlay.init(scene.options), true)
			helpers.assert_eq(overlay.destroy(), true)
		end)
	end)

	helpers.it("touches nothing after its module was replaced", function()
		local covered = 0
		with_shared({ showing = function() return true end, covered = function() covered = covered + 1 end },
			function(overlay, scene)
				scene.on_show = function() package.loaded[OVERLAY] = {}; return false end
				helpers.assert_eq(overlay.show(offer("a")), false)
				helpers.assert_eq({ covered, scene.hides }, { 0, 0 }, "the new module owns the window")
				scene.on_show = function() return true end
				helpers.assert_eq(overlay.show(offer("a")), false)
				helpers.assert_eq(covered, 0)
			end)
	end)

	helpers.it("a renderer lost under an offer leaves nothing to settle", function()
		with_shared(nil, function(overlay, scene)
			overlay.show(offer("a", "b"))
			local restore = helpers.keep_loaded({ "core.ui.adapters.graphics_renderer" })
			local preload = package.preload["core.ui.adapters.graphics_renderer"]
			package.loaded["core.ui.adapters.graphics_renderer"] = nil
			package.preload["core.ui.adapters.graphics_renderer"] = function() error("no GTK") end
			local started = overlay.init({ style = {} })
			package.preload["core.ui.adapters.graphics_renderer"] = preload
			restore()
			helpers.assert_eq(started, false)
			helpers.assert_eq(overlay.select(2), false)
			helpers.assert_eq({ overlay.is_showing(), overlay.active_index() }, { false, 1 })
			helpers.assert_eq(overlay.init(scene.options), true)
			helpers.assert_eq(overlay.show(offer("b")), true)
		end)
	end)

	helpers.it("looks for no place to draw without a renderer that can draw", function()
		with_shared(nil, function(overlay, scene)
			overlay.show(offer("a", "b"))
			local anchors = scene.anchors
			scene.options.renderer = { hide = function() return true end }
			helpers.assert_eq(overlay.init(scene.options), true)
			helpers.assert_eq(overlay.select(2), false)
			helpers.assert_eq(scene.anchors, anchors)
			helpers.assert_eq(overlay.is_showing(), false)
		end)
	end)

	helpers.it("only an exact true from the renderer is a draw", function()
		with_shared(nil, function(overlay, scene)
			scene.on_show = function() return "drawn" end
			helpers.assert_eq(overlay.show(offer("a", "b"), { active_index = 2 }), false)
			helpers.assert_eq({ overlay.is_showing(), overlay.active_index(), scene.hides }, { false, 1, 1 })
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Settling a partial draw =======
-- ==========================================
-- ==========================================

helpers.describe("AI overlay: a half-drawn window", function()
	helpers.it("accepts no draw while it is being settled", function()
		with_shared(nil, function(overlay, scene)
			local nested
			scene.on_show = function(count) return count > 1 end
			scene.on_hide = function() nested = nested or { overlay.show(offer("during")) }; return true end
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq(nested, { false })
			helpers.assert_eq({ #scene.draws, scene.hides }, { 1, 1 })
			helpers.assert_eq(overlay.show(offer("b")), true, "the settled window takes the next offer")
		end)
	end)

	helpers.it("stays unsettled while its renderer cannot hide it", function()
		for name, hide in pairs({ missing = false, throwing = function() error("gtk") end,
			vague = function() return "hidden" end }) do
			with_shared(nil, function(overlay, scene)
				scene.on_show = function() return false end
				scene.renderer.hide = hide or nil
				helpers.assert_eq(overlay.show(offer("a")), false, name)
				scene.on_show = nil
				helpers.assert_eq(overlay.show(offer("b")), false, name)
				helpers.assert_eq(#scene.draws, 1, name)
				helpers.assert_eq(overlay.init(scene.options), false, name)
				scene.renderer.hide = function() return true end
				helpers.assert_eq(overlay.show(offer("b")), true, name)
			end)
		end
	end)

	helpers.it("waits for the preview to settle its own draw first", function()
		local answers, companion = {}, {}
		companion.prepare = function() return table.remove(answers, 1) end
		with_shared(companion, function(overlay, scene)
			scene.on_show = function(count) return count > 1 end
			answers = { true, false }
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq(scene.hides, 0, "the preview is not ready, the window is left alone")
			answers = { true, false }
			helpers.assert_eq(overlay.show(offer("b")), false)
			helpers.assert_eq({ #scene.draws, scene.hides }, { 1, 0 })
			answers = { true, true }
			helpers.assert_eq(overlay.show(offer("c")), true)
			helpers.assert_eq({ #scene.draws, scene.hides }, { 2, 1 })
		end)
	end)

	helpers.it("is hidden when the preview is absent and redrawn by it otherwise", function()
		for _, case in ipairs({ { false, 1, 0 }, { true, 0, 1 }, { "yes", 1, 0 } }) do
			local redraws = 0
			with_shared({ showing = function() return case[1] end,
				redraw = function() redraws = redraws + 1; return true end }, function(overlay, scene)
				scene.on_show = function() return false end
				overlay.show(offer("a"))
				helpers.assert_eq({ scene.hides, redraws }, { case[2], case[3] }, "showing " .. tostring(case[1]))
			end)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ The preview's rows ============
-- ==========================================
-- ==========================================

helpers.describe("AI overlay: the hotstring rows above the offer", function()
	helpers.it("keeps the preview's order, all of it above the suggestions", function()
		local covered = 0
		with_shared({ rows = function() return { { text = "one" }, { text = "two" } } end,
			showing = function() return true end, covered = function() covered = covered + 1 end },
			function(overlay, scene)
				helpers.assert_eq(overlay.show(offer("a")), true)
				helpers.assert_eq(texts(scene.draws[1]), { "one", "two", "a" })
				helpers.assert_eq(covered, 0, "drawn together, the preview is not covered")
			end)
	end)

	helpers.it("covers a preview that shows without rows to share", function()
		for name, case in pairs({
			shown = { showing = function() return true end, covered = 1 },
			absent = { showing = function() return false end, covered = 0 },
			vague = { showing = function() return "yes" end, covered = 0 },
			throwing = { showing = function() error("gone") end, covered = 0 },
			silent = { covered = 0 },
		}) do
			local covered = 0
			with_shared({ rows = function() return {} end, showing = case.showing,
				covered = function() covered = covered + 1; error("late") end }, function(overlay, scene)
				helpers.assert_eq(overlay.show(offer("a")), true, name)
				helpers.assert_eq(texts(scene.draws[1]), { "a" }, name)
				helpers.assert_eq(covered, case.covered, name)
			end)
		end
	end)

	helpers.it("an offer dismissed while it covers the preview is not shown", function()
		local overlay_ref
		with_shared({ showing = function() return true end,
			covered = function() overlay_ref.revoke_presentation() end }, function(overlay)
			overlay_ref = overlay
			helpers.assert_eq(overlay.show(offer("a")), false)
		end)
	end)

	helpers.it("draws the offer alone, with a warning, when the rows cannot be read", function()
		with_shared({ rows = function() error("rows gone") end }, function(overlay, scene)
			helpers.assert_eq(overlay.show(offer("a")), true)
			helpers.assert_eq(texts(scene.draws[1]), { "a" })
			helpers.assert_eq(#scene.warnings, 1)
			helpers.assert_contains(scene.warnings[1], "rows gone")
		end)
	end)

	helpers.it("ends together with the preview only when the preview redraws itself", function()
		for name, case in pairs({
			redrawn = { redraw = function() return true end, hidden = true },
			vague = { redraw = function() return "yes" end, hidden = false },
			throwing = { redraw = function() error("gtk") end, hidden = false },
			missing = { hidden = false },
		}) do
			with_shared({ rows = function() return { { text = "one" } } end, showing = function() return true end,
				redraw = case.redraw }, function(overlay, scene)
				overlay.show(offer("a"))
				helpers.assert_eq(overlay.hide(), case.hidden, name)
				helpers.assert_eq(overlay.is_showing(), false, name)
				helpers.assert_eq(scene.hides, 0, name)
			end)
		end
	end)

	helpers.it("asks for no redraw when no offer was drawn or no rows are shared", function()
		for name, rows in pairs({ ["no offer"] = { { text = "one" } }, ["no rows"] = {} }) do
			local redraws = 0
			with_shared({ rows = function() return rows end, showing = function() return true end,
				redraw = function() redraws = redraws + 1; return true end }, function(overlay)
				if name == "no rows" then overlay.show(offer("a")) end
				helpers.assert_eq(overlay.hide(), true, name)
				helpers.assert_eq(redraws, 0, name)
			end)
		end
	end)
end)

