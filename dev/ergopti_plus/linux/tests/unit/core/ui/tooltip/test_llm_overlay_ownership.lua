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
local Fixture = require("tests.support.core.ui.llm_overlay_fixture")

local OVERLAY = "core.ui.ui.tooltip.llm"

local offer, with_shared = Fixture.offer, Fixture.with_shared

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
end)

helpers.describe("AI overlay: a draw that fails or is overtaken early", function()
	helpers.it("is no offer either after a single call crossed it", function()
		-- The newer state is what the window ends on: drawn again, or cleared.
		for name, case in pairs({
			select = { call = function(overlay) return overlay.select(2) end, draws = 3, hides = 0, active = 2 },
			move = { call = function(overlay) return overlay.move(-1) end, draws = 3, hides = 0, active = 2 },
			redraw = { call = function(overlay) return overlay.redraw() end, draws = 3, hides = 0, active = 1 },
			hide = { call = function(overlay) return overlay.hide() end, draws = 1, hides = 2, active = 1 },
		}) do
			with_shared(nil, function(overlay, scene)
				local crossed
				scene.on_show = function(count)
					if count == 1 then crossed = case.call(overlay) end
					return true
				end
				helpers.assert_eq(overlay.show(offer("a", "b")), false, name)
				helpers.assert_eq(crossed, true, name)
				helpers.assert_eq({ #scene.draws, scene.hides, overlay.active_index() },
					{ case.draws, case.hides, case.active }, name)
			end)
		end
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
end)

helpers.describe("AI overlay: a draw without its owner", function()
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

	helpers.it("hides nothing of the module that replaced it", function()
		with_shared(nil, function(overlay, scene)
			scene.on_show = function() package.loaded[OVERLAY] = {}; return false end
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq(scene.hides, 0)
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

	helpers.it("is not hidden by a dismissal that could not settle it", function()
		with_shared(nil, function(overlay, scene)
			scene.on_show = function() return false end
			scene.on_hide = function(count) return count > 2 end
			helpers.assert_eq(overlay.show(offer("a")), false)
			helpers.assert_eq(overlay.hide(), false)
			helpers.assert_eq(scene.hides, 2, "the refused settlement is not followed by another call")
			helpers.assert_eq(overlay.hide(), true)
		end)
	end)
end)

helpers.describe("AI overlay: a half-drawn window that will not settle", function()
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

	helpers.it("is not hidden before the preview settled its own draw", function()
		local settled = true
		with_shared({ prepare = function() return settled end, showing = function() return false end }, function(overlay, scene)
			helpers.assert_eq(overlay.show(offer("a")), true)
			settled = false
			helpers.assert_eq({ overlay.hide(), scene.hides }, { false, 0 })
			settled = true
			helpers.assert_eq({ overlay.hide(), scene.hides }, { true, 1 })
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

	helpers.it("is an offer already when the preview learns it is covered", function()
		local overlay_ref, seen
		with_shared({ showing = function() return true end, covered = function() seen = overlay_ref.is_showing() end },
			function(overlay)
				overlay_ref = overlay
				helpers.assert_eq(overlay.show(offer("a")), true)
				helpers.assert_eq(seen, true)
			end)
	end)
end)

helpers.describe("AI overlay: a preview it covers or ends with", function()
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

