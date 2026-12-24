--- tests/unit/core/ui/tooltip/test_llm_overlay_preview_changes.lua

--- ==============================================================================
--- MODULE: A Hotstring Preview That Changes Under The AI Overlay
--- DESCRIPTION:
--- The preview the overlay shares its window with can be unready, move to a new
--- revision, or answer nothing usable about who holds the window. The overlay
--- then drops or keeps its offer, and never hides, covers or destroys the window
--- on a guess. Crossing draws are test_llm_overlay_ownership.lua's.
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





-- ==========================================
-- ==========================================
-- ======= 1/ A preview that changes ========
-- ==========================================
-- ==========================================

helpers.describe("AI overlay: a preview that is not ready", function()
	helpers.it("revokes the offer it cannot vouch for, and only a real one", function()
		for name, ready in pairs({ no = function() return false end, vague = function() return "yes" end,
			throwing = function() error("gone") end }) do
			local companion = { ready = function() return true end, prepare = function() return true end }
			with_shared(companion, function(overlay, scene)
				overlay.show(offer("a"), {})
				local previous = companion.ready
				companion.ready = ready
				helpers.assert_eq(overlay.is_showing(), false, name)
				helpers.assert_eq(overlay.show(offer("b")), false, name .. ": the call that found out is refused")
				helpers.assert_eq(#scene.draws, 1, name)
				companion.ready = previous
				helpers.assert_eq(overlay.is_showing(), false, name .. ": the offer is gone, not suspended")
				companion.ready = ready
				helpers.assert_eq(overlay.show(offer("c")), true, name .. ": nothing was left to revoke")
			end)
		end
	end)

	helpers.it("keeps the offer of a ready preview through every call", function()
		with_shared({ ready = function() return true end, prepare = function() return true end }, function(overlay)
			overlay.show(offer("a", "b"))
			helpers.assert_eq({ overlay.redraw(), overlay.select(2), overlay.move(1), overlay.show(offer("c")) },
				{ true, true, true, true })
		end)
	end)

	helpers.it("leaves the window alone in the call that revokes the offer", function()
		for _, call in ipairs({ "redraw", "hide" }) do
			local ready = true
			with_shared({ ready = function() return ready end, prepare = function() return true end,
				showing = function() return false end }, function(overlay, scene)
				overlay.show(offer("a"))
				ready = false
				helpers.assert_eq(overlay[call](), false, call)
				helpers.assert_eq({ #scene.draws, scene.hides }, { 1, 0 }, call)
			end)
		end
	end)

	helpers.it("forgets the selection with the offer", function()
		local ready = true
		with_shared({ ready = function() return ready end, prepare = function() return true end }, function(overlay)
			overlay.show(offer("a", "b"), { active_index = 2 })
			ready = false
			helpers.assert_eq(overlay.select(1), false)
			helpers.assert_eq(overlay.active_index(), 1)
		end)
	end)

	helpers.it("counts a revocation against the draw it interrupts", function()
		local ready, companion = true, nil
		companion = { ready = function() return ready end, prepare = function() return ready end }
		with_shared(companion, function(overlay, scene)
			scene.on_show = function(count)
				if count == 1 then
					overlay.redraw()
					ready = false
					overlay.redraw()
					ready = true
				end
				return true
			end
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq(overlay.is_showing(), false)
		end)
	end)

	helpers.it("keeps the offer of a preview that never says whether it is ready", function()
		with_shared({ prepare = function() return true end }, function(overlay)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.show(offer("b")), true)
			helpers.assert_eq(overlay.is_showing(), true)
		end)
	end)

	helpers.it("visible means the preview is ready too", function()
		local ready = true
		with_shared({ ready = function() return ready end }, function(overlay, scene)
			scene.renderer.is_visible = function() return true end
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.is_visible(), true)
			ready = "yes"
			helpers.assert_eq({ overlay.is_visible(), overlay.is_showing() }, { false, false })
		end)
	end)

	helpers.it("starts nothing when the preview refuses to settle", function()
		for name, prepare in pairs({ no = function() return false end, vague = function() return 1 end,
			throwing = function() error("gone") end }) do
			local companion = {}
			with_shared(companion, function(overlay, scene)
				overlay.show(offer("a", "b"))
				companion.prepare = prepare
				local answers = { overlay.show(offer("c")), overlay.select(2), overlay.move(1), overlay.redraw(),
					overlay.hide(), overlay.destroy() }
				helpers.assert_eq(answers, { false, false, false, false, false, false }, name)
				helpers.assert_eq({ #scene.draws, scene.hides, overlay.active_index() }, { 1, 0, 1 }, name)
			end)
		end
	end)
end)

helpers.describe("AI overlay: a preview whose revision moves", function()
	helpers.it("starts nothing when the preview moved while settling", function()
		local revision, moving = 1, false
		local companion = { revision = function() return revision end,
			prepare = function() if moving then revision = revision + 1 end; return true end }
		with_shared(companion, function(overlay, scene)
			helpers.assert_eq(overlay.show(offer("a")), true, "a stable preview")
			moving = true
			helpers.assert_eq(overlay.redraw(), false)
			helpers.assert_eq(#scene.draws, 1)
		end)
	end)

	helpers.it("drops the offer without drawing when the preview moved before the native call", function()
		for name, move in pairs({
			moved = function(state) state.revision = 2 end,
			unreadable = function(state) state.broken = true end,
		}) do
			local state = { revision = 1 }
			with_shared({ revision = function()
				if state.broken then error("gone") end
				return state.revision
			end }, function(overlay, scene)
				overlay.show(offer("a", "b"))
				scene.on_anchor = function() move(state) end
				helpers.assert_eq(overlay.select(2), false, name)
				helpers.assert_eq({ #scene.draws, scene.hides, overlay.active_index() }, { 1, 0, 1 }, name)
				helpers.assert_eq(overlay.is_showing(), false, name)
				state.broken, scene.on_anchor = false, nil
				helpers.assert_eq(overlay.init(scene.options), true, name .. ": no draw is left pending")
				helpers.assert_eq(overlay.show(offer("c")), true, name)
				state.broken = true
				local anchors = scene.anchors
				helpers.assert_eq(overlay.redraw(), false, name .. ": unreadable from the start")
				helpers.assert_eq(scene.anchors, anchors, name .. ": no place is looked for")
				helpers.assert_eq({ #scene.draws, scene.hides, overlay.active_index() }, { 2, 0, 1 }, name)
				helpers.assert_eq(overlay.init(scene.options), true, name)
			end)
		end
	end)

	helpers.it("settles the window when the preview moved during the native call", function()
		for name, move in pairs({
			moved = function(state) state.revision = 2 end,
			unreadable = function(state) state.broken = true end,
		}) do
			local state = { revision = 1 }
			with_shared({ revision = function()
				if state.broken then error("gone") end
				return state.revision
			end }, function(overlay, scene)
				scene.on_show = function() move(state); return true end
				helpers.assert_eq(overlay.show(offer("a", "b"), { active_index = 2 }), false, name)
				helpers.assert_eq({ scene.hides, overlay.active_index(), overlay.is_showing() }, { 1, 1, false }, name)
			end)
		end
	end)

	helpers.it("a preview that stops counting revisions during the draw does not undo it", function()
		local companion = { revision = function() return 1 end }
		with_shared(companion, function(overlay, scene)
			scene.on_show = function() companion.revision = nil; return true end
			helpers.assert_eq(overlay.show(offer("a")), true)
			helpers.assert_eq(scene.hides, 0)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Hiding under a preview ========
-- ==========================================
-- ==========================================

helpers.describe("AI overlay: hiding asks who holds the window", function()
	helpers.it("hides only on a clear and unchanged answer", function()
		local companion, overlay_ref, scene_ref = nil, nil, nil
		local revision = 1
		local cases = {
			{ name = "absent", showing = function() return false end, hidden = true, hides = 1 },
			{ name = "present", showing = function() return true end, hidden = true, hides = 0 },
			{ name = "vague", showing = function() return "yes" end, hidden = false, hides = 0 },
			{ name = "unable to tell", showing = nil, hidden = false, hides = 0 },
			{ name = "throwing", showing = function() error("gone") end, hidden = false, hides = 0 },
			{ name = "stable revision", revision = true, showing = function() return false end, hidden = true, hides = 1 },
			{ name = "moving revision", revision = true, hidden = false, hides = 0,
				showing = function() revision = revision + 1; return false end },
			{ name = "vanishing revision", revision = true, hidden = false, hides = 0,
				showing = function() companion.revision = nil; return false end },
			{ name = "offer revoked meanwhile", hidden = false, hides = 0,
				showing = function() overlay_ref.revoke_presentation(); return false end },
			{ name = "replaced meanwhile", hidden = false, hides = 0, showing = function()
				overlay_ref.init({ style = {}, renderer = scene_ref.renderer, companion = {} })
				return false
			end },
		}
		for _, case in ipairs(cases) do
			companion = { revision = case.revision and function() return revision end or nil }
			with_shared(companion, function(overlay, scene)
				overlay_ref, scene_ref = overlay, scene
				overlay.show(offer("a"))
				companion.showing = case.showing
				helpers.assert_eq(overlay.hide(), case.hidden, case.name)
				helpers.assert_eq(scene.hides, case.hides, case.name)
			end)
		end
	end)

	helpers.it("refuses, without raising, when the preview goes while its rows are read", function()
		local leaving, overlay_ref, scene_ref = false, nil, nil
		with_shared({ showing = function() return true end, redraw = function() return true end, rows = function()
			if leaving then overlay_ref.init({ style = {}, renderer = scene_ref.renderer }) end
			return { { text = "one" } }
		end }, function(overlay, scene)
			overlay_ref, scene_ref = overlay, scene
			overlay.show(offer("a"))
			leaving = true
			helpers.assert_eq(overlay.hide(), false)
			helpers.assert_eq({ overlay.is_showing(), scene.hides }, { false, 0 })
		end)
	end)

	helpers.it("destroys nothing once the preview changes its answer after the hide", function()
		for _, case in ipairs({ { "yes", false }, { true, true } }) do
			local asked = 0
			local companion = { showing = function()
				asked = asked + 1
				if asked == 1 then return false end
				return case[1]
			end }
			with_shared(companion, function(overlay, scene)
				helpers.assert_eq(overlay.destroy(), case[2], tostring(case[1]))
				helpers.assert_eq(scene.destroyed, nil, tostring(case[1]))
				helpers.assert_eq(overlay.show(offer("a")), not case[2], "released to the preview, or still owned")
			end)
		end
	end)

	helpers.it("destroys nothing when the preview stops settling after the hide", function()
		local answers = { true, false }
		with_shared({ showing = function() return false end, prepare = function() return table.remove(answers, 1) end },
			function(overlay, scene)
				helpers.assert_eq(overlay.destroy(), false)
				helpers.assert_eq({ scene.hides, scene.destroyed }, { 1, nil })
			end)
	end)

	helpers.it("redraws a deferred offer only for a preview that is surely absent", function()
		for name, case in pairs({
			absent = { showing = function() return false end, drawn = true },
			present = { showing = function() return true end, drawn = false },
			vague = { showing = function() return nil end, drawn = false },
			replaced = { showing = function() package.loaded[OVERLAY] = {}; return false end, drawn = false },
			unable = { drawn = false },
		}) do
			local companion = {}
			with_shared(companion, function(overlay, scene)
				overlay.show(offer("a"))
				companion.showing = case.showing
				helpers.assert_eq(overlay.redraw_if_preview_hidden(), case.drawn, name)
				helpers.assert_eq(#scene.draws, case.drawn and 2 or 1, name)
			end)
		end
		with_shared(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.redraw_if_preview_hidden(), false, "no preview at all")
			helpers.assert_eq(#scene.draws, 1)
		end)
	end)
end)
