--- tests/unit/core/ui/tooltip/test_preview_draw_schedule.lua

--- ==============================================================================
--- MODULE: Preview Draw Schedule And Lifetime (Linux)
--- DESCRIPTION:
--- When a requested preview is drawn, when a drawn one hides itself, and what
--- happens when a timer cannot be armed, fires late or finds a newer preview.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.preview_fixture")
local Config = require("core.ui.ui.tooltip.config")
local Timings = require("core.timing.engine.timings")

local candidate = Fixture.candidate
local WINDOW_MS = Timings.ms("tooltip", "preview_render_throttle_ms")

--- The answers of a scheduler that armed nothing. The last one is an error
--- whose value looks like an armed timer.
local REFUSALS = {
	["no timer"] = function() return nil end,
	["a number"] = function() return 7 end,
	["an idle timer"] = function(handle) handle.armed = false; return handle end,
	["an error"] = function() error({ armed = true }, 0) end,
}





-- =======================================
-- =======================================
-- ======= 1/ From Request To Draw =======
-- =======================================
-- =======================================

helpers.describe("preview request", function()
	helpers.it("draws at once, then no sooner than one window after the last draw", function()
		Fixture.run(nil, function(preview, state)
			preview.request({ candidate("one") }, "star")
			helpers.assert_eq(state.timers[1].delay, 0)
			state.timers[1].fn()
			helpers.assert_eq(#state.shows, 1)
			state.now = state.now + 10
			preview.request({ candidate("two") }, "star")
			helpers.assert_eq(#state.timers, 2, "the draw that happened no longer holds the next one")
			helpers.assert_eq(state.timers[2].delay, (WINDOW_MS - 10) / 1000)
			state.timers[2].fn()
			state.now = state.now + WINDOW_MS
			preview.request({ candidate("three") }, "star")
			helpers.assert_eq(state.timers[3].delay, 0)
		end)
	end)

	helpers.it("tells the observer of the candidates drawn, and of nothing else", function()
		Fixture.run(nil, function(preview, state)
			local drawn = {}
			--- Keeps what the observer receives.
			local function observe(candidates) drawn[#drawn + 1] = candidates end
			local first = { candidate("one") }
			preview.request(first, "star", observe)
			state.timers[1].fn()
			helpers.assert_eq(#drawn, 1)
			helpers.assert_true(rawequal(drawn[1], first))
			helpers.assert_eq(Fixture.logged(state, "warn"), 0)
			state.timers[1].fn()
			helpers.assert_eq({ #drawn, #state.shows }, { 1, 1 }, "a timer that fires again has nothing left to draw")
			state.show = function() return false end
			preview.request({ candidate("two") }, "star", observe)
			state.timers[2].fn()
			helpers.assert_eq({ #drawn, #state.shows }, { 1, 2 }, "a failed draw is not reported as drawn")
			helpers.assert_eq(preview.is_offered(), false)
		end)
	end)

	helpers.it("warns about an observer that raises and keeps the preview", function()
		Fixture.run(nil, function(preview, state)
			preview.request({ candidate("one") }, "star", function() error("observer", 0) end)
			state.timers[1].fn()
			helpers.assert_eq(Fixture.logged(state, "warn"), 1)
			helpers.assert_eq(preview.is_showing(), true)
			preview.request({ candidate("two") }, "star")
			state.timers[2].fn()
			helpers.assert_eq(Fixture.logged(state, "warn"), 1, "a request without an observer has none to call")
		end)
	end)

	helpers.it("draws nothing when a dropped timer fires all the same, and leaves the window free", function()
		Fixture.run(nil, function(preview, state)
			preview.request({ candidate("one") }, "star")
			preview.hide()
			helpers.assert_eq(state.cancels, { state.timers[1] })
			state.timers[1].fn()
			helpers.assert_eq(#state.shows, 0)
			preview.request({ candidate("two") }, "star")
			helpers.assert_eq(state.timers[2].delay, 0, "a draw that did not happen opens no window")
		end)
	end)
end)

helpers.describe("preview request that cannot be met", function()
	helpers.it("hides the rows on screen when it cannot offer the new ones", function()
		for name, change in pairs({
			["a kind turned off"] = function(preview) preview.set_enabled("star", false) end,
			["no renderer"] = function(_, state) state.available = false end,
			["no style"] = function(preview, state) preview.init({ config = state.config }) end,
			["a silenced section"] = function(_, state) state.answer = function() return { show_tooltip = false } end end,
		}) do
			Fixture.run(nil, function(preview, state)
				preview.show({ candidate("one") }, "star")
				change(preview, state)
				helpers.assert_eq(preview.request({ candidate("two") }, "star"), false, name)
				helpers.assert_eq({ state.hides, #state.timers }, { 1, 0 }, name)
				helpers.assert_eq(preview.is_offered(), false, name)
			end)
		end
	end)

	helpers.it("hides the rows on screen and reports it when the draw cannot be scheduled", function()
		for name, after in pairs(REFUSALS) do
			Fixture.run(nil, function(preview, state)
				preview.show({ candidate("one") }, "star")
				state.after = after
				helpers.assert_eq(preview.request({ candidate("two") }, "star"), false, name)
				helpers.assert_eq({ state.hides, Fixture.logged(state, "error") }, { 1, 1 }, name)
				helpers.assert_eq(preview.is_offered(), false, name)
				state.after = function(handle) return handle end
				helpers.assert_eq(preview.request({ candidate("three") }, "star"), true, name)
				helpers.assert_eq(#state.timers, 2, name .. ": the next request arms its own timer")
			end)
		end
	end)
end)





-- =========================================
-- =========================================
-- ======= 2/ A Preview Hides Itself =======
-- =========================================
-- =========================================

helpers.describe("preview expiry", function()
	helpers.it("lasts the trigger's delay as the shared rules shorten it", function()
		for _, case in ipairs({ { 1, Config.effective_delay(1) }, { "2", Config.effective_delay(2) },
			{ 0, Config.safety_timeout_seconds() }, { -1, Config.safety_timeout_seconds() } }) do
			Fixture.run(nil, function(preview, state)
				state.delay = case[1]
				helpers.assert_eq(preview.show({ candidate("one") }, "star"), true)
				helpers.assert_eq({ #state.timers, state.timers[1].delay }, { 1, case[2] }, tostring(case[1]))
			end)
		end
	end)

	helpers.it("arms nothing when the lifetime cannot be read, and keeps the preview", function()
		for name, answer in pairs({
			["no delay"] = function() return {} end,
			["a delay that is no number"] = function() return { delay = "soon" } end,
			["a result that is no table"] = function() return 5 end,
			["an error"] = function() error({ delay = 5 }, 0) end,
		}) do
			Fixture.run(nil, function(preview, state)
				state.hooks.show = function() state.answer = answer end
				helpers.assert_eq(preview.show({ candidate("one") }, "star"), true, name)
				helpers.assert_eq({ #state.timers, state.hides }, { 0, 0 }, name)
			end)
		end
	end)

	helpers.it("arms nothing when the settings are withdrawn while the policy is read", function()
		local calls = 0
		local resolver = setmetatable({}, { __call = function() calls = calls + 1; return { delay = 5 } end })
		for name, config in pairs({ none = false, ["no function"] = { resolve = resolver } }) do
			Fixture.run(nil, function(preview, state)
				state.delay = 5
				preview.set_enabled("colored", false)
				preview.set_enabled("glyphs", false)
				state.hooks.resolve = function() preview.init({ style = Fixture.STYLE, config = config or nil }) end
				helpers.assert_eq(preview.show({ candidate("one") }, "star"), true, name)
				helpers.assert_eq({ #state.timers, calls }, { 0, 0 }, name)
			end)
		end
	end)

	helpers.it("hides the preview once and tells the observer once", function()
		local expired = 0
		Fixture.run({ init = { on_expire = function() expired = expired + 1 end } }, function(preview, state)
			state.delay = 1
			preview.show({ candidate("one") }, "star")
			state.timers[1].fn()
			helpers.assert_eq({ state.hides, expired, preview.is_showing() }, { 1, 1, false })
			helpers.assert_eq(state.cancels, {}, "a timer that fired is not cancelled")
			state.timers[1].fn()
			helpers.assert_eq({ state.hides, expired }, { 1, 1 })
		end)
	end)

	helpers.it("needs no observer, and warns about one that raises", function()
		for _, case in ipairs({ { nil, 0 }, { "not a function", 0 }, { function() end, 0 }, { function() error("observer", 0) end, 1 } }) do
			Fixture.run({ init = { on_expire = case[1] } }, function(preview, state)
				state.delay = 1
				preview.show({ candidate("one") }, "star")
				state.timers[1].fn()
				helpers.assert_eq({ state.hides, Fixture.logged(state, "warn") }, { 1, case[2] })
			end)
		end
	end)
end)

helpers.describe("preview expiry: a timer that comes too late or not at all", function()
	helpers.it("never lets an old timer hide the preview that replaced its own", function()
		Fixture.run(nil, function(preview, state)
			state.delay = 1
			preview.show({ candidate("one") }, "star")
			preview.show({ candidate("two") }, "star")
			helpers.assert_eq(state.cancels, { state.timers[1] })
			state.timers[1].fn()
			helpers.assert_eq({ state.hides, preview.is_showing() }, { 0, true })
			state.timers[2].fn()
			helpers.assert_eq({ state.hides, preview.is_showing() }, { 1, false })
		end)
	end)

	helpers.it("does not report as expired a preview replaced while it was being hidden", function()
		local expired = 0
		local again = nil
		Fixture.run({ init = { on_expire = function() expired = expired + 1 end, on_hidden = function() again() end } },
			function(preview, state)
				state.delay = 1
				again = function() preview.show({ candidate("two") }, "star") end
				preview.show({ candidate("one") }, "star")
				state.timers[1].fn()
				helpers.assert_eq({ expired, #state.shows, preview.is_showing() }, { 0, 2, true })
			end)
	end)

	helpers.it("hides the preview at once when its timer cannot be armed", function()
		for name, after in pairs(REFUSALS) do
			Fixture.run(nil, function(preview, state)
				state.delay = 1
				state.after = after
				helpers.assert_eq(preview.show({ candidate("one") }, "star"), false, name)
				helpers.assert_eq({ state.hides, Fixture.logged(state, "warn") }, { 1, 1 }, name)
				helpers.assert_eq(preview.is_showing(), false, name)
			end)
		end
	end)

	helpers.it("drops the timer of a preview hidden while it was being armed", function()
		for name, after in pairs({ armed = function(handle) return handle end, refused = function() return nil end }) do
			Fixture.run(nil, function(preview, state)
				state.delay = 1
				state.after = after
				state.hooks.after = function() preview.hide() end
				state.cancel_error = "cancel"
				helpers.assert_eq(preview.show({ candidate("one") }, "star"), false, name)
				helpers.assert_eq(state.cancels, name == "armed" and { state.timers[1] } or {}, name)
				helpers.assert_eq({ state.hides, Fixture.logged(state, "warn") }, { 1, 0 }, name)
			end)
		end
	end)

	helpers.it("arms no timer for a preview hidden while its lifetime was read", function()
		Fixture.run(nil, function(preview, state)
			state.delay = 1
			state.hooks.show = function() state.hooks.resolve = function() preview.hide() end end
			helpers.assert_eq(preview.show({ candidate("one") }, "star"), false)
			helpers.assert_eq({ #state.timers, state.hides }, { 0, 1 })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 3/ Prewarm =======
-- ==========================
-- ==========================

helpers.describe("preview prewarm request", function()
	helpers.it("paints the samples in the preview's style, then creates the window", function()
		Fixture.run(nil, function(preview, state)
			helpers.assert_eq(preview.prewarm(), true)
			helpers.assert_eq({ #state.prewarm, #state.painted, state.realized }, { 2, 0, 0 })
			state.prewarm[1]()
			helpers.assert_eq(state.painted, { { rows = { { text = "Aa" } }, opts = { style = Fixture.STYLE } } })
			state.prewarm[2]()
			helpers.assert_eq({ #state.painted, state.realized }, { 1, 1 })
		end)
	end)

	helpers.it("runs for any one kind of preview, and for none does nothing", function()
		for _, kept in ipairs({ "star", "autocorrect", "ai", "none" }) do
			Fixture.run(nil, function(preview, state)
				for _, name in ipairs({ "star", "autocorrect", "ai" }) do preview.set_enabled(name, name == kept) end
				helpers.assert_eq(preview.prewarm(), kept ~= "none", kept)
				helpers.assert_eq(state.prewarm ~= nil, kept ~= "none", kept)
			end)
		end
	end)

	helpers.it("does nothing without a style or a renderer", function()
		Fixture.run({ init = false }, function(preview, state)
			helpers.assert_eq(preview.prewarm(), false)
			helpers.assert_nil(state.prewarm)
		end)
		Fixture.run(nil, function(preview, state)
			state.available = false
			helpers.assert_eq(preview.prewarm(), false)
			helpers.assert_nil(state.prewarm)
		end)
	end)
end)
