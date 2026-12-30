--- tests/unit/core/ui/tooltip/test_llm_overlay_offer.lua

--- ==============================================================================
--- MODULE: One AI Offer, From Its First Draw To Its End
--- DESCRIPTION:
--- Which candidate is selected and how the selection moves, what the renderer
--- is handed, when the offer counts as shown or visible, how long it lives, and
--- what hiding and destroying it leave behind. Sharing the window with the
--- hotstring preview is test_llm_overlay_ownership.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.llm_overlay_fixture")

local OVERLAY = "core.ui.ui.tooltip.llm"
local REPLACED = { OVERLAY, "core.events.timer_scheduler", "core.logger.engine.shim" }

local offer = Fixture.offer

--- Runs a body over an initialised overlay whose renderer, scheduler and logger
--- record what reaches them.
--- @param options table|nil Extra init options; a renderer field replaces the recording one.
--- @param body function Receives (overlay, scene): scene.draws holds { rows, options } per
---   draw, scene.timers the armed lifetimes, scene.on_show / on_hide / on_destroy answer
---   for the renderer when set, scene.logged the levels and texts of warnings and errors.
local function with_offer(options, body)
	local restore = helpers.keep_loaded(REPLACED)
	local scene = { draws = {}, hides = 0, destroys = 0, timers = {}, logged = {}, arm = true }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, text, ...)
			scene.logged[#scene.logged + 1] = { level = level, text = string.format(text, ...) }
		end
	end
	scene.renderer = {
		show = function(rows, draw_options)
			scene.draws[#scene.draws + 1] = { rows = rows, options = draw_options }
			if scene.on_show then return scene.on_show(#scene.draws) end
			return true
		end,
		hide = function()
			scene.hides = scene.hides + 1
			if scene.on_hide then return scene.on_hide(scene.hides) end
			return true
		end,
		destroy = function()
			scene.destroys = scene.destroys + 1
			if scene.on_destroy then return scene.on_destroy(scene.destroys) end
			return true
		end,
	}
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, callback)
				if scene.arm == "throw" then error("no timer left") end
				local handle = { armed = scene.arm, delay = delay, callback = callback }
				scene.timers[#scene.timers + 1] = handle
				return handle
			end,
			cancel = function(handle) handle.armed = false; return true end,
		}
		package.loaded[OVERLAY] = nil
		scene.overlay = require(OVERLAY)
		local init = { style = { name = "style" }, renderer = scene.renderer }
		for key, value in pairs(options or {}) do init[key] = value end
		assert(scene.overlay.init(init) == true, "the fixture's overlay starts")
		body(scene.overlay, scene)
	end)
	restore()
	if not ok then error(err, 0) end
end

--- The position of the selected row in the last draw.
--- @param scene table
--- @return integer|nil
local function selected_row(scene)
	for index, row in ipairs(scene.draws[#scene.draws].rows) do
		if row.selected then return index end
	end
	return nil
end





-- ==========================================
-- ==========================================
-- ======= 1/ Showing an offer ==============
-- ==========================================
-- ==========================================

helpers.describe("AI offer: what is shown", function()
	helpers.it("nothing is selected past the first line before any offer", function()
		with_offer(nil, function(overlay)
			helpers.assert_eq(overlay.active_index(), 1)
			helpers.assert_eq(overlay.is_showing(), false)
		end)
	end)

	helpers.it("hands the renderer the style, the anchor and the screen", function()
		local anchor, screen = { x = 3 }, { x = 1, y = 2, w = 30, h = 40 }
		with_offer({ anchor_provider = function() return anchor end, screen_provider = function() return screen end },
			function(overlay, scene)
				helpers.assert_eq(overlay.show(offer("a")), true)
				helpers.assert_eq(scene.draws[1].options, { style = { name = "style" }, anchor = anchor, screen = screen })
			end)
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(scene.draws[1].options,
				{ style = { name = "style" }, screen = { x = 0, y = 0, w = 1920, h = 1080 } },
				"without providers: no anchor, a full HD screen")
		end)
	end)

	helpers.it("starts on the asked line, kept inside the offer", function()
		for _, case in ipairs({ { nil, 1 }, { 2, 2 }, { "2", 2 }, { 0, 1 }, { -4, 1 }, { 3, 3 }, { 4, 3 }, { "last", 1 } }) do
			with_offer(nil, function(overlay, scene)
				helpers.assert_eq(overlay.show(offer("a", "b", "c"), { active_index = case[1] }), true)
				helpers.assert_eq(overlay.active_index(), case[2], "asked " .. tostring(case[1]))
				helpers.assert_eq(selected_row(scene), case[2])
			end)
		end
	end)
end)

helpers.describe("AI offer: what is no offer", function()
	helpers.it("draws a loading placeholder without counting it as an offer", function()
		with_offer({ on_expire = function() end }, function(overlay, scene)
			helpers.assert_eq(overlay.show({}, { loading = true, active_index = 5 }), true)
			helpers.assert_eq(#scene.draws, 1)
			helpers.assert_eq(overlay.active_index(), 1)
			helpers.assert_eq(overlay.is_showing(), false)
		end)
	end)

	helpers.it("takes details that are no table as none", function()
		with_offer(nil, function(overlay)
			helpers.assert_eq(overlay.show(offer("a"), 7), true)
			helpers.assert_eq(overlay.show(offer("a")), true)
		end)
	end)

	helpers.it("refuses candidates that are no table and keeps the offer on screen", function()
		with_offer(nil, function(overlay, scene)
			local first = offer("a")
			overlay.show(first)
			for _, value in ipairs({ "text", 4, true }) do helpers.assert_eq(overlay.show(value), false) end
			helpers.assert_eq(overlay.show(nil), false)
			helpers.assert_eq(overlay.shows(first), true)
			helpers.assert_eq(#scene.draws, 1)
		end)
	end)

	helpers.it("hides the previous offer when the new one has nothing to draw", function()
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.show(offer("")), false)
			helpers.assert_eq(#scene.draws, 1)
			helpers.assert_eq(scene.hides, 1)
			helpers.assert_eq(overlay.is_showing(), false)
			helpers.assert_eq(overlay.destroy(), true, "no draw is left pending")
		end)
	end)

	helpers.it("recognises only the very table it was given", function()
		with_offer(nil, function(overlay)
			local mine = offer("a")
			helpers.assert_eq(overlay.shows(mine), false)
			overlay.show(mine)
			helpers.assert_eq(overlay.shows(mine), true)
			helpers.assert_eq(overlay.shows(offer("a")), false, "an equal offer of another owner")
			overlay.hide()
			helpers.assert_eq(overlay.shows(mine), false)
		end)
	end)
end)

helpers.describe("AI offer: whether it is visible", function()
	helpers.it("is visible only while the renderer says so and an offer is held", function()
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.is_visible(), false, "a renderer that cannot tell")
			local answer = true
			scene.renderer.is_visible = function() return answer end
			helpers.assert_eq(overlay.is_visible(), true)
			answer = false
			helpers.assert_eq(overlay.is_visible(), false)
			answer = "mapped"
			helpers.assert_eq(overlay.is_visible(), false)
			answer = true
			overlay.hide()
			helpers.assert_eq(overlay.is_visible(), false, "the window outlives the offer")
			local during
			scene.on_show = function() during = { overlay.is_visible(), overlay.is_showing() }; return true end
			overlay.show(offer("b"))
			helpers.assert_eq(during, { false, false }, "an unfinished draw is not an offer yet")
			overlay.destroy()
			helpers.assert_eq(overlay.is_visible(), false)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Selection =====================
-- ==========================================
-- ==========================================

helpers.describe("AI offer: the selected line", function()
	helpers.it("selects any line of the offer and nothing else", function()
		for _, case in ipairs({ { 1, true, 1 }, { 3, true, 3 }, { 0, false, 2 }, { 4, false, 2 }, { 1.5, false, 2 },
			{ "1", false, 2 }, { nil, false, 2 } }) do
			with_offer(nil, function(overlay, scene)
				overlay.show(offer("a", "b", "c"), { active_index = 2 })
				helpers.assert_eq(overlay.select(case[1]), case[2], "select " .. tostring(case[1]))
				helpers.assert_eq(overlay.active_index(), case[3])
				helpers.assert_eq(#scene.draws, case[2] and 2 or 1)
				helpers.assert_eq(selected_row(scene), case[3])
			end)
		end
	end)

	helpers.it("moves by the given step, around both ends", function()
		for _, case in ipairs({ { 1, 1, 2 }, { 3, 1, 1 }, { 1, -1, 3 }, { 2, -1, 1 }, { 2, 2, 1 } }) do
			with_offer(nil, function(overlay, scene)
				overlay.show(offer("a", "b", "c"), { active_index = case[1] })
				helpers.assert_eq(overlay.move(case[2]), true)
				helpers.assert_eq(overlay.active_index(), case[3], case[1] .. " moved by " .. case[2])
				helpers.assert_eq(selected_row(scene), case[3])
			end)
		end
	end)

	helpers.it("does not move without a second line or a numeric step", function()
		with_offer(nil, function(overlay, scene)
			helpers.assert_eq(overlay.move(1), false)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.move(1), false)
			helpers.assert_eq(#scene.draws, 1)
			overlay.show(offer("a", "b"))
			helpers.assert_eq(overlay.move("1"), false)
			helpers.assert_eq(overlay.move(nil), false)
			helpers.assert_eq(overlay.move(1), true, "two lines are enough")
			helpers.assert_eq(overlay.active_index(), 2)
		end)
	end)

	helpers.it("a redraw keeps the selection", function()
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a", "b"), { active_index = 2 })
			helpers.assert_eq(overlay.redraw(), true)
			helpers.assert_eq(#scene.draws, 2)
			helpers.assert_eq(selected_row(scene), 2)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Lifetime ======================
-- ==========================================
-- ==========================================

--- Init options whose expiry is counted.
--- @param more table|nil Extra options.
--- @return table options, table expired { count }
local function expiring(more)
	local expired = { count = 0 }
	local options = { on_expire = function() expired.count = expired.count + 1 end }
	for key, value in pairs(more or {}) do options[key] = value end
	return options, expired
end

helpers.describe("AI offer: its lifetime", function()
	helpers.it("arms nothing without an owner to tell or an answer to end", function()
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(#scene.timers, 0, "no owner")
			helpers.assert_eq(scene.logged, {})
		end)
		with_offer(expiring(), function(overlay, scene)
			overlay.show({})
			helpers.assert_eq(#scene.timers, 0, "no candidate")
		end)
	end)

	helpers.it("expires once, and the next answer gets a lifetime of its own", function()
		local options, expired = expiring()
		with_offer(options, function(overlay, scene)
			overlay.show(offer("a"))
			scene.timers[1].callback()
			scene.timers[1].callback()
			helpers.assert_eq(expired.count, 1)
			overlay.show(offer("b"))
			helpers.assert_eq(#scene.timers, 2)
			scene.timers[1].callback()
			helpers.assert_eq(expired.count, 1, "an old lifetime cannot end a newer offer")
			scene.timers[2].callback()
			helpers.assert_eq(expired.count, 2)
			helpers.assert_eq(scene.logged, {})
		end)
	end)

	helpers.it("falls back to the shared lifetime, with a warning, when the user's delay is unreadable", function()
		with_offer(expiring({ lifetime_override = function() error("settings unreadable") end }), function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(scene.timers[1].delay, require("core.ui.ui.tooltip.config").llm_timeout_seconds())
			helpers.assert_eq(#scene.logged, 1)
			helpers.assert_eq(scene.logged[1].level, "warn")
			helpers.assert_contains(scene.logged[1].text, "settings unreadable")
		end)
	end)

	helpers.it("reports a refused delay as an error, then that the offer stays", function()
		with_offer(expiring({ lifetime_override = function() return -1 end }), function(overlay, scene)
			helpers.assert_eq(overlay.show(offer("a")), true)
			helpers.assert_eq(#scene.timers, 0)
			helpers.assert_eq(#scene.logged, 2)
			helpers.assert_eq({ scene.logged[1].level, scene.logged[2].level }, { "error", "warn" })
			helpers.assert_contains(scene.logged[1].text, "-1")
			helpers.assert_true(scene.logged[2].text ~= "", "the warning says something")
		end)
	end)

	helpers.it("a delay of 0 is a choice, not a fault", function()
		with_offer(expiring({ lifetime_override = function() return 0 end }), function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq({ #scene.timers, #scene.logged }, { 0, 0 })
		end)
	end)
end)

helpers.describe("AI offer: a lifetime that cannot be kept", function()
	helpers.it("keeps the offer, warns, and tries again when no timer can be armed", function()
		for _, arm in ipairs({ false, "yes", "throw" }) do
			with_offer(expiring(), function(overlay, scene)
				scene.arm = arm
				helpers.assert_eq(overlay.show(offer("a")), true, tostring(arm))
				helpers.assert_eq(#scene.logged, 1, tostring(arm))
				helpers.assert_eq(scene.logged[1].level, "warn")
				helpers.assert_true(scene.logged[1].text ~= "", "the warning says something")
				local before = #scene.timers
				scene.arm = true
				overlay.show(offer("b"))
				helpers.assert_eq(#scene.timers, before + 1, "a refused lifetime is not an armed one")
			end)
		end
	end)

	helpers.it("survives a scheduler that answers no handle", function()
		with_offer(expiring(), function(overlay, scene)
			package.loaded["core.events.timer_scheduler"].after = function() return nil end
			helpers.assert_eq(overlay.show(offer("a")), true)
			helpers.assert_eq(#scene.logged, 1)
			helpers.assert_eq(overlay.hide(), true)
		end)
	end)

	helpers.it("warns with the cause when the owner fails to dismiss the offer", function()
		with_offer({ on_expire = function() error("engine gone") end }, function(overlay, scene)
			overlay.show(offer("a"))
			scene.timers[1].callback()
			helpers.assert_eq(#scene.logged, 1)
			helpers.assert_eq(scene.logged[1].level, "warn")
			helpers.assert_contains(scene.logged[1].text, "engine gone")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 4/ Hiding and destroying =========
-- ==========================================
-- ==========================================

helpers.describe("AI offer: its end", function()
	helpers.it("hiding forgets the offer, its selection and its lifetime", function()
		with_offer(expiring(), function(overlay, scene)
			overlay.show(offer("a", "b"), { active_index = 2 })
			helpers.assert_eq(overlay.hide(), true)
			helpers.assert_eq({ scene.hides, overlay.active_index(), overlay.is_showing(), scene.timers[1].armed },
				{ 1, 1, false, false })
			helpers.assert_eq(overlay.redraw(), false)
			helpers.assert_eq(#scene.draws, 1)
		end)
	end)

	helpers.it("a window that does not hide keeps its offer and lifetime", function()
		for _, answer in ipairs({ "refuse", "throw" }) do
			with_offer(expiring(), function(overlay, scene)
				overlay.show(offer("a"))
				scene.on_hide = function() if answer == "throw" then error("gtk") end; return "later" end
				helpers.assert_eq(overlay.hide(), false, answer)
				helpers.assert_eq(overlay.is_showing(), true, answer)
				helpers.assert_eq(scene.timers[1].armed, true, answer)
				scene.on_hide = nil
				helpers.assert_eq(overlay.hide(), true, "a later hide still works")
			end)
		end
	end)

	helpers.it("revoking an offer ends it and its lifetime without touching the window", function()
		with_offer(expiring(), function(overlay, scene)
			overlay.show(offer("a", "b"), { active_index = 2 })
			overlay.revoke_presentation()
			helpers.assert_eq({ overlay.is_showing(), overlay.active_index(), scene.timers[1].armed, scene.hides },
				{ false, 1, false, 0 })
		end)
	end)

	helpers.it("answers no call made while its window is being hidden or destroyed", function()
		for _, moment in ipairs({ "hide", "destroy" }) do
			with_offer(nil, function(overlay, scene)
				-- During destroy the offer is already gone; a refused hide keeps it.
				overlay.show(offer("a", "b"))
				local nested
				scene["on_" .. moment] = function()
					nested = nested or { overlay.show(offer("c")), overlay.select(2), overlay.move(1), overlay.redraw(),
						overlay.hide(), overlay.destroy(), overlay.init({ style = {}, renderer = scene.renderer }) }
					return true
				end
				helpers.assert_eq(overlay[moment](), true, moment)
				helpers.assert_eq(nested, { false, false, false, false, false, false, false }, moment)
				helpers.assert_eq({ #scene.draws, scene.hides, overlay.active_index() }, { 1, 1, 1 }, moment)
				scene["on_" .. moment] = nil
				helpers.assert_eq(overlay.init({ style = {}, renderer = scene.renderer }), true, "free again after it")
			end)
		end
	end)
end)

helpers.describe("AI offer: the end of its window", function()
	helpers.it("destroys the window once and draws no more until it is initialised again", function()
		with_offer(nil, function(overlay, scene)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.destroy(), true)
			helpers.assert_eq({ scene.hides, scene.destroys }, { 1, 1 })
			helpers.assert_eq(overlay.destroy(), true)
			helpers.assert_eq({ scene.hides, scene.destroys }, { 1, 1 }, "the window is no longer its own")
			helpers.assert_eq(overlay.show(offer("b")), false)
			helpers.assert_eq(overlay.is_showing(), false)
			helpers.assert_eq(overlay.init({ style = {}, renderer = scene.renderer }), true)
			helpers.assert_eq(overlay.show(offer("b")), true)
		end)
	end)

	helpers.it("a window that does not hide or refuses its destruction stays owned", function()
		for _, case in ipairs({ { "on_hide", 0 }, { "on_destroy", 1 } }) do
			for _, answer in ipairs({ "refuse", "throw" }) do
				with_offer(nil, function(overlay, scene)
					scene[case[1]] = function() if answer == "throw" then error("gtk") end; return nil end
					helpers.assert_eq(overlay.destroy(), false, case[1])
					helpers.assert_eq(scene.destroys, case[2], case[1])
					scene[case[1]] = nil
					helpers.assert_eq(overlay.destroy(), true, case[1])
					helpers.assert_eq(scene.destroys, case[2] + 1, case[1])
				end)
			end
		end
	end)

	helpers.it("ends without a renderer able to hide or destroy", function()
		with_offer({ renderer = { show = function() return true end } }, function(overlay)
			overlay.show(offer("a"))
			helpers.assert_eq(overlay.hide(), true)
			helpers.assert_eq(overlay.is_showing(), false)
			helpers.assert_eq(overlay.destroy(), true)
		end)
	end)
end)
