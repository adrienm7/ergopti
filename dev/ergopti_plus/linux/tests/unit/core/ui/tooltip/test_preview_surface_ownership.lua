--- tests/unit/core/ui/tooltip/test_preview_surface_ownership.lua

--- ==============================================================================
--- MODULE: Preview Surface Ownership (Linux)
--- DESCRIPTION:
--- The window is shared, and a native call may fail or call back. A surface that
--- could not be hidden stays owed by the preview that drew on it: nothing else
--- draws, initialises or tears down until that owner has hidden it, and a call
--- that arrives in the middle of another one never undoes the newer preview.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.preview_fixture")

local candidate = Fixture.candidate
local PREVIEW = "core.ui.ui.tooltip.preview"
local RENDERER = "core.ui.adapters.graphics_renderer"

local show, owe = Fixture.show, Fixture.owe





-- =========================================
-- =========================================
-- ======= 1/ The Owner Of A Surface =======
-- =========================================
-- =========================================

helpers.describe("preview surface: when it may be used", function()
	helpers.it("is refused to every call while another one works on it", function()
		for _, flag in ipairs({ "cleanup_busy", "render_busy" }) do
			Fixture.run(nil, function(preview, state)
				show(preview, state, "one")
				preview.request({ candidate("two") }, "star")
				local revision = preview.render_revision()
				state.guard[flag] = true
				helpers.assert_eq({ preview.render_ready(), preview.retry_render_cleanup(), preview.hide(), preview.redraw(),
					preview.note_covered(), preview.destroy(), show(preview, state, "three"), preview.init({}) },
					{ false, false, false, false, false, false, false, false }, flag)
				helpers.assert_eq({ #state.shows, state.hides, state.destroys, preview.render_revision() },
					{ 1, 0, 0, revision }, flag)
				state.guard[flag] = false
				helpers.assert_eq({ preview.render_ready(), preview.retry_render_cleanup(), preview.redraw() },
					{ true, true, true }, flag .. ": the refused init kept the style, and the rows are still shown")
			end)
		end
	end)

	helpers.it("belongs to the loaded preview only", function()
		Fixture.run(nil, function(preview, state)
			package.loaded[PREVIEW] = {}
			helpers.assert_eq({ preview.render_ready(), preview.retry_render_cleanup(), show(preview, state, "one") },
				{ false, false, false })
			helpers.assert_eq(#state.shows, 0)
		end)
	end)

	helpers.it("counts one generation per preview shown, hidden or covered", function()
		Fixture.run(nil, function(preview, state)
			local start = preview.render_revision()
			show(preview, state, "one")
			helpers.assert_eq(preview.render_revision(), start + 1)
			preview.redraw()
			helpers.assert_eq(preview.render_revision(), start + 1, "the same rows are the same generation")
			preview.hide()
			helpers.assert_eq(preview.render_revision(), start + 2)
			preview.note_covered()
			helpers.assert_eq(preview.render_revision(), start + 3)
		end)
	end)

	helpers.it("is neither drawn on nor destroyed while a debt cannot be settled", function()
		Fixture.run(nil, function(preview, state)
			owe(preview, state)
			local revision = preview.render_revision()
			helpers.assert_eq({ preview.render_ready(), preview.init({}), show(preview, state, "two"), preview.redraw(),
				preview.note_covered(), preview.destroy() }, { false, false, false, false, false, false })
			helpers.assert_eq({ #state.shows, state.destroys, preview.render_revision() }, { 1, 0, revision })
			helpers.assert_eq(state.hides, 5, "each of the four that need the surface tried to settle first")
			state.hide = function() return true end
			helpers.assert_eq(preview.hide(), true)
			helpers.assert_eq({ preview.render_ready(), preview.render_revision() }, { true, revision })
			helpers.assert_eq(show(preview, state, "two"), true, "the refused init kept the style")
		end)
	end)
end)

helpers.describe("preview surface: how a debt is settled", function()
	helpers.it("settles a debt on an exact acknowledgement only", function()
		for name, answer in pairs({ ["false"] = function() return false end, ["one"] = function() return 1 end,
			raised = function() error(true, 0) end }) do
			local hidden, busy = 0, nil
			Fixture.run({ init = { on_hidden = function() hidden = hidden + 1 end } }, function(preview, state)
				owe(preview, state)
				state.hide = answer
				state.hooks.hide = function() busy = state.guard.cleanup_busy end
				helpers.assert_eq(preview.retry_render_cleanup(), false, name)
				helpers.assert_eq(busy, true, name .. ": the surface is busy inside the native call")
				helpers.assert_eq({ hidden, state.guard.cleanup_busy, state.guard.debt ~= nil }, { 0, false, true }, name)
				state.hide = function() return true end
				helpers.assert_eq(preview.retry_render_cleanup(), true, name)
				helpers.assert_eq({ hidden, state.hides }, { 1, 3 }, name)
				helpers.assert_nil(state.guard.debt)
			end)
		end
	end)

	helpers.it("settles only its own debt, over the renderer that made it", function()
		local replaced = 0
		--- A hide that does not belong to the debt.
		local function other_hide() replaced = replaced + 1; return true end
		for name, change in pairs({
			["another owner"] = function(state) state.guard.debt.owner = {} end,
			["another renderer loaded"] = function() package.loaded[RENDERER] = { hide = other_hide } end,
			["another hide"] = function(state) state.renderer.hide = other_hide end,
			["a hide that is no function"] = function(state)
				state.renderer.hide = setmetatable({}, { __call = other_hide })
				state.guard.debt.hide = state.renderer.hide
			end,
			["a cleanup already running"] = function(state) state.guard.cleanup_busy = true end,
			["a draw already running"] = function(state) state.guard.render_busy = true end,
			["another preview loaded"] = function() package.loaded[PREVIEW] = {} end,
		}) do
			Fixture.run(nil, function(preview, state)
				owe(preview, state)
				state.hide = function() return true end
				change(state)
				helpers.assert_eq(preview.retry_render_cleanup(), false, name)
				helpers.assert_eq({ state.hides, replaced, state.guard.debt ~= nil }, { 1, 0, true }, name)
			end)
		end
	end)

	helpers.it("keeps a debt that replaced its own while it was hiding", function()
		Fixture.run(nil, function(preview, state)
			local foreign = { owner = {} }
			owe(preview, state)
			state.hide = function() return true end
			state.hooks.hide = function() state.guard.debt = foreign end
			helpers.assert_eq(preview.retry_render_cleanup(), false)
			helpers.assert_true(rawequal(state.guard.debt, foreign))
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Draws That Fail =======
-- ==================================
-- ==================================

--- A first show and a redraw, the two calls that draw.
local DRAWS = {
	show = function(preview, state) return show(preview, state, "two") end,
	redraw = function(preview) return preview.redraw() end,
}

helpers.describe("preview surface: a draw that did not finish", function()
	helpers.it("is hidden, forgotten and reported", function()
		for name, draw in pairs(DRAWS) do
			for _, answer in ipairs({ function() return false end, function() return 1 end, function() error(true, 0) end }) do
				local failed, showing = 0, nil
				local observed = nil
				Fixture.run({ init = { on_render_failed = function() failed = failed + 1; showing = observed.is_showing() end } },
					function(preview, state)
						observed = preview
						show(preview, state, "one")
						state.show = answer
						helpers.assert_eq(draw(preview, state), false, name)
						helpers.assert_eq({ failed, showing, state.hides }, { 1, false, 1 }, name)
						helpers.assert_eq({ preview.is_showing(), preview.render_ready() }, { false, true }, name)
						helpers.assert_eq(state.cancels, { state.timers[1] }, name .. ": the lifetime of the lost rows ends")
						state.show = function() return true end
						helpers.assert_eq(show(preview, state, "three"), true, name)
					end)
			end
		end
	end)

	helpers.it("ignores a failure observer that is no function, or that raises", function()
		local called = 0
		local observer = setmetatable({}, { __call = function() called = called + 1 end })
		for _, value in ipairs({ observer, function() error("observer", 0) end }) do
			Fixture.run({ init = { on_render_failed = value, on_hidden = value } }, function(preview, state)
				state.show = function() return false end
				helpers.assert_eq(show(preview, state, "one"), false)
				helpers.assert_eq({ called, state.hides, preview.render_ready() }, { 0, 1, true })
			end)
		end
	end)

	helpers.it("leaves alone the preview its observer showed instead", function()
		for name, draw in pairs(DRAWS) do
			local replace = nil
			Fixture.run({ init = { on_render_failed = function() replace() end } }, function(preview, state)
				show(preview, state, "one")
				state.show = function() return false end
				replace = function()
					state.show = function() return true end
					helpers.assert_eq(show(preview, state, "newer"), true)
				end
				helpers.assert_eq(draw(preview, state), false, name)
				helpers.assert_eq({ preview.is_showing(), preview.showing_rows()[1].text }, { true, "newer" }, name)
				local newest = state.timers[#state.timers]
				helpers.assert_eq({ newest.armed, state.hides }, { true, 1 }, name .. ": its lifetime still runs")
			end)
		end
	end)
end)

helpers.describe("preview surface: the native call itself", function()
	helpers.it("does not settle again for a newer draw that failed while its timer was cancelled", function()
		Fixture.run(nil, function(preview, state)
			show(preview, state, "one")
			state.show = function() return false end
			-- The first hide settles the redraw's own debt, the newer draw's is refused.
			state.hide = function() return state.hides == 1 end
			state.hooks.cancel = function() helpers.assert_eq(show(preview, state, "newer"), false) end
			helpers.assert_eq(preview.redraw(), false)
			helpers.assert_eq({ #state.shows, state.hides }, { 3, 2 })
		end)
	end)

	helpers.it("marks the surface busy for the native call alone, and draws the same rows again", function()
		Fixture.run(nil, function(preview, state)
			local busy = {}
			--- Keeps whether the surface is busy inside the native call.
			local function watch() busy[#busy + 1] = state.guard.render_busy end
			state.hooks.show = watch
			show(preview, state, "one")
			busy[#busy + 1] = state.guard.render_busy
			state.hooks.show = watch
			helpers.assert_eq(preview.redraw(), true)
			busy[#busy + 1] = state.guard.render_busy
			helpers.assert_eq(busy, { true, false, true, false })
			helpers.assert_true(rawequal(state.shows[1].rows, state.shows[2].rows))
			helpers.assert_true(rawequal(state.shows[1].opts, state.shows[2].opts))
			helpers.assert_eq({ #state.timers, #state.cancels }, { 1, 0 }, "a redraw does not touch the lifetime")
		end)
	end)

	helpers.it("owes the surface when its module was replaced during the draw", function()
		for name, draw in pairs(DRAWS) do
			for _, kept in ipairs({ false, { owner = {} } }) do
				Fixture.run(nil, function(preview, state)
					show(preview, state, "one")
					state.hooks.show = function()
						package.loaded[PREVIEW] = {}
						state.guard.debt = kept or nil
					end
					helpers.assert_eq(draw(preview, state), false, name)
					local debt = state.guard.debt
					if kept then
						helpers.assert_true(rawequal(debt, kept), name .. ": an earlier debt is kept")
					else
						helpers.assert_true(rawequal(debt.owner, preview) and rawequal(debt.renderer, state.renderer)
							and rawequal(debt.hide, state.renderer.hide), name)
						package.loaded[PREVIEW] = preview
						helpers.assert_eq({ preview.retry_render_cleanup(), state.hides }, { true, 1 }, name)
					end
				end)
			end
		end
	end)
end)





-- ==================================================
-- ==================================================
-- ======= 3/ Hiding, Covering And Destroying =======
-- ==================================================
-- ==================================================

helpers.describe("preview surface: how a preview leaves", function()
	helpers.it("hides what it drew and nothing else", function()
		local hidden = 0
		Fixture.run({ init = { on_hidden = function() hidden = hidden + 1 end } }, function(preview, state)
			helpers.assert_eq(preview.hide(), true)
			helpers.assert_eq({ state.hides, hidden, #state.cancels }, { 0, 0, 0 })
			show(preview, state, "one")
			helpers.assert_eq(preview.hide(), true)
			helpers.assert_eq({ state.hides, hidden, preview.is_showing() }, { 1, 1, false })
			helpers.assert_eq(state.cancels, { state.timers[1] })
			helpers.assert_eq(preview.redraw(), false, "nothing is left to draw again")
			helpers.assert_eq({ preview.hide(), state.hides, #state.shows }, { true, 1, 1 })
		end)
	end)

	helpers.it("answers what is on screen and what is on offer", function()
		Fixture.run(nil, function(preview, state)
			helpers.assert_eq({ preview.is_offered(), preview.is_showing(), preview.is_visible() }, { false, false, false })
			helpers.assert_nil(preview.showing_rows())
			state.visible = true
			helpers.assert_eq({ preview.is_showing(), preview.is_visible() }, { false, true })
			preview.request({ candidate("one"), candidate("two") }, "star")
			helpers.assert_eq({ preview.is_offered(), preview.is_showing() }, { true, false })
			state.timers[1].fn()
			helpers.assert_eq({ preview.is_offered(), preview.is_showing() }, { true, true })
			local rows = preview.showing_rows()
			helpers.assert_eq({ #rows, rows[1].text, rows[2].text }, { 2, "one", "two" })
			rows[1] = nil
			helpers.assert_eq(#preview.showing_rows(), 2, "a caller may change its copy")
		end)
	end)

	helpers.it("forgets its rows without hiding the window once covered", function()
		Fixture.run(nil, function(preview, state)
			show(preview, state, "one")
			preview.request({ candidate("two") }, "star")
			preview.note_covered()
			helpers.assert_eq({ preview.is_offered(), preview.is_showing(), state.hides }, { false, false, 0 })
			helpers.assert_eq(state.cancels, { state.timers[2], state.timers[1] }, "the waiting draw, then the lifetime")
		end)
	end)

	helpers.it("drops the waiting draw even when the surface is owed", function()
		for _, leave in ipairs({ "hide", "note_covered", "destroy" }) do
			Fixture.run(nil, function(preview, state)
				preview.request({ candidate("one") }, "star")
				state.guard.debt = { owner = {} }
				helpers.assert_eq(preview[leave](), false, leave)
				helpers.assert_eq({ preview.is_offered(), #state.cancels }, { false, 1 }, leave)
			end)
		end
	end)

	helpers.it("survives a scheduler that raises on cancel", function()
		Fixture.run(nil, function(preview, state)
			show(preview, state, "one")
			preview.request({ candidate("two") }, "star")
			state.cancel_error = "cancel"
			helpers.assert_eq(preview.hide(), true)
			helpers.assert_eq({ preview.is_offered(), state.hides, #state.cancels }, { false, 1, 2 })
		end)
	end)
end)

helpers.describe("preview surface: an expiry reported late", function()
	helpers.it("reports the expiry of a preview hidden late, for the same preview and observer only", function()
		local others = 0
		for name, case in pairs({
			same = { 1, function() end },
			["a newer preview"] = { 0, function(preview, state) show(preview, state, "newer") end },
			["another observer"] = { 0, function(preview, state)
				preview.init({ style = Fixture.STYLE, config = state.config, on_expire = function() others = others + 1 end })
			end },
		}) do
			local expired, hidden = 0, nil
			Fixture.run({ init = { on_expire = function() expired = expired + 1 end, on_hidden = function() hidden() end } },
				function(preview, state)
					hidden = function() case[2](preview, state) end
					show(preview, state, "one")
					state.hide = function() return false end
					state.timers[1].fn()
					helpers.assert_eq(expired, 0, name .. ": it is still on screen")
					state.hide = function() return true end
					helpers.assert_eq(preview.retry_render_cleanup(), true, name)
					helpers.assert_eq({ expired, others }, { case[1], 0 }, name)
				end)
		end
	end)

	helpers.it("does not report as expired a preview the user hid, or one whose observer raises", function()
		local expired = 0
		Fixture.run({ init = { on_expire = function() expired = expired + 1; error("observer", 0) end } }, function(preview, state)
			owe(preview, state)
			state.hide = function() return true end
			helpers.assert_eq(preview.retry_render_cleanup(), true)
			helpers.assert_eq(expired, 0)
			state.hide = function() return false end
			show(preview, state, "two")
			state.timers[2].fn()
			state.hide = function() return true end
			helpers.assert_eq({ preview.retry_render_cleanup(), expired }, { true, 1 })
		end)
	end)

	helpers.it("records an expiry on its own debt only", function()
		for name, debt in pairs({ foreign = { owner = {} }, none = false }) do
			Fixture.run({ init = { on_expire = function() end } }, function(preview, state)
				show(preview, state, "one")
				state.hooks.hide = function() state.guard.debt = debt or nil end
				state.timers[1].fn()
				helpers.assert_true(rawequal(state.guard.debt, debt or nil), name)
				helpers.assert_nil((debt or {}).expiry, name)
				helpers.assert_eq(state.hides, 1)
			end)
		end
	end)
end)

helpers.describe("preview surface: destruction", function()
	helpers.it("destroys the window once and forgets its observers", function()
		local calls = 0
		--- Counts any observer call.
		local function observe() calls = calls + 1 end
		Fixture.run({ init = { on_expire = observe, on_hidden = observe, on_render_failed = observe } }, function(preview, state)
			show(preview, state, "one")
			helpers.assert_eq(preview.destroy(), true)
			helpers.assert_eq({ state.destroys, preview.is_showing(), state.timers[1].armed }, { 1, false, false })
			show(preview, state, "two")
			state.timers[2].fn()
			state.show = function() return false end
			show(preview, state, "three")
			helpers.assert_eq(calls, 0)
		end)
	end)

	helpers.it("keeps its observers until the window is really destroyed", function()
		for name, answer in pairs({ ["false"] = function() return false end, one = function() return 1 end,
			raised = function() error(true, 0) end }) do
			local expired = 0
			Fixture.run({ init = { on_expire = function() expired = expired + 1 end } }, function(preview, state)
				state.destroy = answer
				helpers.assert_eq({ preview.destroy(), state.destroys }, { false, 1 }, name)
				show(preview, state, "one")
				state.timers[1].fn()
				helpers.assert_eq(expired, 1, name)
			end)
		end
	end)
end)

