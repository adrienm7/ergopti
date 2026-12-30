--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_surface.lua

--- ==============================================================================
--- MODULE: Hotstring Tooltip Surface
--- DESCRIPTION:
--- Proves what the hotstring tooltip draws for a single text or a loading text,
--- and what it answers when a drawing or a hide is refused.
---
--- WHY:
--- Two canvases can hold a hotstring tooltip. Each path that starts one must
--- leave the other hidden, and "not visible" may be said only once both are.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

local TAG = "tooltip_hotstring"

--- Runs a scenario on a fresh owner.
local function with_owner(callback) World.run(World.HOTSTRING, callback) end

--- A styled text that is userdata, as hs.styledtext makes them.
local function native_text()
	local cell = {}
	return debug.upvalueid(function() return cell end, 1)
end

local FONT_PLAIN = { name = "Main", size = 14, traits = {} }
local FONT_ITALIC = { name = "Main", size = 14, traits = { italic = true } }
local TINT = { red = 1 }

helpers.describe("hotstring tooltip surface: a single text", function()
	helpers.it("draws a hotstring upright and white, a model's text italic and grey", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.show("text", false, true, TINT), true)
			helpers.assert_eq(world.drawn.pieces, { { "text", { font = FONT_PLAIN, color = { white = 1, alpha = 1 } } } })
			helpers.assert_eq(world.drawn_state.bg_color, TINT)
			helpers.assert_eq(world.take(), { "hide_stacked", "render" })
			helpers.assert_eq(owner.show("text", true, true), true)
			helpers.assert_eq(world.drawn.pieces, { { "text", { font = FONT_ITALIC, color = { white = 0.8, alpha = 1 } } } })
			helpers.assert_nil(world.drawn_state.bg_color)
			helpers.assert_eq(owner.show(42, false, true, "red"), true)
			helpers.assert_eq(world.drawn.pieces[1][1], "42")
			helpers.assert_nil(world.drawn_state.bg_color)
		end)
	end)

	helpers.it("draws the loading text italic in its own colour, with no watcher and no deadline", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.show_loading("wait", true, TINT), true)
			helpers.assert_eq(world.drawn.pieces, { { "wait", { font = FONT_ITALIC, color = { white = 0.81 } } } })
			helpers.assert_eq(world.drawn_state.bg_color, TINT)
			helpers.assert_eq({ #world.taps, #world.timers, owner.is_visible() }, { 0, 0, true })
			helpers.assert_eq(world.take(), { "hide_stacked", "render" })
			owner.show("text", false, true)
			helpers.assert_eq(owner.show_loading(43, true, "red"), true)
			helpers.assert_eq({ #world.listening(), #world.armed() }, { 0, 0 }, "a preview's watchers end with it")
			helpers.assert_eq(world.drawn.pieces[1][1], "43")
			helpers.assert_nil(world.drawn_state.bg_color)
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: a single text (2)", function()
	for _, method in ipairs({ "show", "show_loading" }) do
		local function draw(owner, content, enabled, tint)
			if method == "show" then return owner.show(content, false, enabled, tint) end
			return owner.show_loading(content, enabled, tint)
		end

		helpers.it(method .. " draws a native styled text as it is, untinted while colours are off", function()
			with_owner(function(owner, world)
				local text = native_text()
				world.config.settings.colorization_enabled = false
				helpers.assert_eq(draw(owner, text, true, TINT), true)
				helpers.assert_true(rawequal(world.drawn, text))
				helpers.assert_nil(world.drawn_state.bg_color)
			end)
		end)

		helpers.it(method .. " does nothing when disabled, and hides for no text", function()
			with_owner(function(owner, world)
				owner.show("first", false, true)
				world.take()
				helpers.assert_eq(draw(owner, "text", false), false)
				helpers.assert_eq({ #world.take(), owner.is_visible() }, { 0, true })
				for _, content in ipairs({ "", false }) do
					owner.show("first", false, true)
					world.take()
					helpers.assert_eq(draw(owner, content or nil, true), false)
					helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
					helpers.assert_eq(owner.is_visible(), false)
				end
				helpers.assert_eq(world.logs, {})
			end)
		end)

		helpers.it(method .. " hides everything when the drawing is refused, unproven or raises", function()
			local failures = {
				{ prepare = function(world) world.answers.render = false end },
				{ prepare = function(world) world.answers.render = 1 end },
				{ prepare = function(world) world.skip_callback = true end },
				{ prepare = function(world) world.answers.hide_stacked = false end, stuck = true },
				{ prepare = function(world) world.hooks.render = function() error("no canvas") end end, errors = 1 },
			}
			for _, failure in ipairs(failures) do
				with_owner(function(owner, world)
					failure.prepare(world)
					helpers.assert_eq(draw(owner, "text", true), false)
					local events = world.take()
					helpers.assert_eq({ events[#events - 1], events[#events] }, { "hide", "hide_stacked" })
					helpers.assert_eq(owner.is_visible(), false)
					local errors = world.logged("error")
					helpers.assert_eq(#errors, failure.errors or 0)
					if failure.errors then helpers.assert_eq(errors[1].tag, TAG) end
					helpers.assert_eq({ #world.listening(), #world.armed() }, { 0, 0 })
				end)
			end
		end)

		helpers.it(method .. " does not draw beside a row canvas that would not hide", function()
			with_owner(function(owner, world)
				world.answers.hide_stacked = false
				draw(owner, "text", true)
				helpers.assert_eq(world.take(), { "hide_stacked", "hide", "hide_stacked" })
			end)
		end)

		helpers.it(method .. " replaces the rows on screen", function()
			with_owner(function(owner, world)
				owner.show_stacked({ { text = "a", duration = 1, lease_token = "a" }, { text = "b", duration = 2 } }, true)
				helpers.assert_eq(owner.has_visible_lease("a"), true)
				helpers.assert_eq(draw(owner, "text", true), true)
				helpers.assert_eq({ owner.has_visible_lease("a"), owner.has_visible_rows(), owner.is_visible() },
					{ false, false, true })
				helpers.assert_eq(owner.hide(), true, "no row deadline guards the new text")
			end)
		end)
	end
end)

helpers.describe("hotstring tooltip surface: a single text (3)", function()
	helpers.it("draws nothing while a row deadline cannot be stopped", function()
		for _, method in ipairs({ "show", "show_loading", "show_stacked", "show_timed" }) do
			with_owner(function(owner, world)
				owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true)
				local timer = world.timers[#world.timers]
				timer.stop = function() end
				world.take()
				local shown
				if method == "show" then shown = owner.show("text", false, true)
				elseif method == "show_loading" then shown = owner.show_loading("text", true)
				elseif method == "show_stacked" then shown = owner.show_stacked({ { text = "c", duration = 1 } }, true)
				else shown = owner.show_stacked({ { text = "c", duration = 1 }, { text = "d", duration = 2 } }, true) end
				helpers.assert_eq(shown, false)
				helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
				local errors = world.logged("error")
				helpers.assert_eq(errors[1][1], "tooltip dequeue timer")
			end)
		end
	end)

	helpers.it("draws a rebuild, then hides it when the old row deadline cannot be stopped", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", expire_at = 105 }, { text = "b", expire_at = 106 } }
			owner.show_stacked(rows, true)
			world.timers[1].stop = function() end
			world.take()
			helpers.assert_eq(owner.show_stacked(rows, true), false)
			helpers.assert_eq(world.take(), { "render_stacked", "hide", "hide_stacked" })
			helpers.assert_eq(#world.timers, 1, "no second deadline beside an owed one")
		end)
	end)

	helpers.it("draws no loading text while a watcher is owed", function()
		with_owner(function(owner, world)
			owner.show("text", false, true)
			world.taps[1].stop = function() end
			world.take()
			helpers.assert_eq(owner.show_loading("wait", true), false)
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: hiding", function()
	helpers.it("stays visible until both canvases report hidden", function()
		for _, refused in ipairs({ "hide", "hide_stacked" }) do
			for _, answer in ipairs({ false, 1 }) do
				with_owner(function(owner, world)
					owner.show_stacked({ { text = "a", lease_token = "a" } }, true)
					world.answers[refused] = answer
					helpers.assert_eq(owner.hide_forced(), false)
					helpers.assert_eq({ owner.is_visible(), owner.has_visible_rows(), owner.has_visible_lease("a") },
						{ true, true, true })
					world.answers[refused] = nil
					helpers.assert_eq(owner.hide_forced(), true)
					helpers.assert_eq({ owner.is_visible(), owner.has_visible_rows(), owner.has_visible_lease("a") },
						{ false, false, false })
				end)
			end
		end
	end)

	helpers.it("still hides the other canvas when one raises, and reports it", function()
		for raising, label in pairs({ hide = "Standard tooltip canvas teardown", hide_stacked = "Stacked tooltip canvas teardown" }) do
			with_owner(function(owner, world)
				owner.show("text", false, true)
				world.take()
				world.hooks[raising] = function() error("native") end
				helpers.assert_eq(owner.hide_forced(), false)
				helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
				local errors = world.logged("error")
				helpers.assert_eq({ #errors, errors[1][1] }, { 1, label })
				helpers.assert_eq(owner.is_visible(), true)
			end)
		end
	end)

	helpers.it("still hides the canvases when the watcher teardown itself raises", function()
		for _, case in ipairs({
			{ "hide_forced", { "hide", "hide_stacked" }, { "Hotstring tooltip watcher teardown" } },
			{ "dismiss_silent", { "hide_stacked", "hide", "hide_stacked" },
				{ "Hotstring tooltip transition watcher teardown", "Hotstring tooltip watcher teardown" } },
		}) do
			with_owner(function(owner, world)
				owner.show("text", false, true)
				world.take()
				-- A tap that raises on any read defeats the stop loop itself.
				world.taps[1].stop = nil
				setmetatable(world.taps[1], { __index = function() error("dead tap") end })
				helpers.assert_eq(owner[case[1]](), false)
				helpers.assert_eq(world.take(), case[2])
				local labels = {}
				for index, record in ipairs(world.logged("error")) do labels[index] = record[1] end
				helpers.assert_eq(labels, case[3])
				helpers.assert_eq(owner.is_visible(), false)
			end)
		end
	end)

	helpers.it("reports a row canvas that raises while it hands over", function()
		with_owner(function(owner, world)
			owner.show("text", false, true)
			World.once(world, "hide_stacked", function() error("native") end)
			helpers.assert_eq(owner.dismiss_silent(), false)
			local errors = world.logged("error")
			helpers.assert_eq({ #errors, errors[1][1] }, { 1, "Stacked tooltip transition teardown" })
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: hiding (2)", function()
	helpers.it("leaves the standard canvas to the suggestions that own it", function()
		with_owner(function(owner, world)
			local owned = true
			owner.set_standard_canvas_owner(function() return owned end)
			owner.show_stacked({ { text = "a" } }, true)
			world.take()
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq(world.take(), { "hide_stacked" })
			helpers.assert_eq(owner.is_visible(), false)
			owned = false
			owner.hide()
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			owned = true
			owner.set_standard_canvas_owner("owner")
			owner.hide()
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" }, "only a function owns the canvas")
		end)
	end)

	helpers.it("dismiss_silent keeps the standard canvas and lets everything else go", function()
		with_owner(function(owner, world)
			owner.show("text", false, true, { red = 1 })
			world.take()
			helpers.assert_eq(owner.dismiss_silent(), true)
			helpers.assert_eq(world.take(), { "hide_stacked" })
			helpers.assert_eq({ owner.is_visible(), #world.listening(), #world.armed() }, { false, 0, 0 })
			helpers.assert_nil(world.drawn_state.bg_color)
			owner.show_stacked({ { text = "a", lease_token = "a" } }, true)
			helpers.assert_eq(owner.dismiss_silent(), true)
			helpers.assert_eq({ owner.has_visible_rows(), owner.has_visible_lease("a") }, { false, false })
		end)
	end)

	helpers.it("dismiss_silent hides everything when it cannot hand over cleanly", function()
		for _, failure in ipairs({
			function(world) World.once(world, "hide_stacked", function() return false end) end,
			function(world)
				local tap = world.taps[1]
				local stop = tap.stop
				tap.stop = function() tap.stop = stop end
			end,
		}) do
			with_owner(function(owner, world)
				owner.show("text", false, true)
				failure(world)
				world.take()
				helpers.assert_eq(owner.dismiss_silent(), false)
				helpers.assert_eq(world.take(), { "hide_stacked", "hide", "hide_stacked" })
				helpers.assert_eq(owner.is_visible(), false)
			end)
		end
	end)

	helpers.it("clears the tint with the pixels", function()
		with_owner(function(owner, world)
			owner.show("text", false, true, { red = 1 })
			owner.hide()
			helpers.assert_nil(world.drawn_state.bg_color)
		end)
	end)
end)

return true
