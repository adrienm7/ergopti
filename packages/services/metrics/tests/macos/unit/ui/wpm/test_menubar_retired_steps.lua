--- tests/unit/metrics/ui/wpm/test_menubar_retired_steps.lua

--- ==============================================================================
--- MODULE: Menu Bar Readout Retired At Each Step
--- DESCRIPTION:
--- A dependency may stop or restart the readout from inside a refresh, a start
--- or a stop. Whatever the step, the retired call asks and draws nothing more,
--- and never forgets the item or the timer of the call that replaced it.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menubar = require("tests.support.metrics.wpm_menubar_fixture")

--- Runs the real readout and records each step of a refresh. A hook named after
--- a step runs once, at that step.
local function with_steps(body)
	with_menubar(function(menubar, state)
		local world = { steps = {}, hooks = {}, wpm = 10, source = "llm", texts = {} }
		local function step(name)
			world.steps[#world.steps + 1] = name
			local hook = world.hooks[name]
			world.hooks[name] = nil
			if hook then hook() end
		end
		local shared, scheduler = package.loaded["metrics.ui.wpm.shared"], package.loaded["core.events.timer_scheduler"]
		local canon, cancel = shared.canon(), scheduler.cancel
		package.loaded["metrics.engine"].get_live_stats = function() step("stats"); return { wpm = world.wpm } end
		shared.get_active_source = function() step("source"); return world.wpm > 0 and world.source or "none" end
		shared.canon = function() step("canon"); return canon end
		shared.get_source_color = function() step("color"); return { hex = "#000000" } end
		package.loaded["core.ui.ui.tooltip"].is_visible = function() step("tooltip"); return false end
		hs.styledtext.new = function(text) step("styled"); return text end
		scheduler.cancel = function(timer) step("cancel"); return cancel(timer) end
		state.on_new = function()
			local item = state.items[#state.items]
			local delete = item.delete
			item.delete = function(self) step("delete"); return delete(self) end
			item.setTitle = function() step("title") end
			step("new")
		end
		state.on_log = function(_, message)
			world.texts[#world.texts + 1] = message
			step(message)
		end
		world.live = function()
			local count = 0
			for _, item in ipairs(state.items) do if not item.deleted then count = count + 1 end end
			return count
		end
		world.tick = function() state.timers[#state.timers].run() end
		body(menubar, state, world)
	end)
end

-- Reading the canon is not here: the item it leads to is created, then released.
local REFRESH = { "stats", "source", "tooltip", "new", "Menubar item created.", "color", "styled", "title" }

helpers.describe("menu bar readout retired during a refresh", function()
	helpers.it("asks and draws nothing after the step that stopped it", function()
		for index = 1, #REFRESH - 1 do
			local name = REFRESH[index]
			with_steps(function(menubar, _, world)
				local stopped
				world.hooks[name] = function()
					world.steps = {}
					stopped = menubar.stop()
					world.steps = {}
				end
				helpers.assert_eq(menubar.start(), false, name)
				helpers.assert_eq(stopped, true, name)
				local asked = {}
				for _, step in ipairs(world.steps) do asked[step] = true end
				for later = index + 1, #REFRESH do helpers.assert_nil(asked[REFRESH[later]], name .. " then " .. REFRESH[later]) end
				helpers.assert_eq(world.live(), 0, name)
				helpers.assert_eq(world.texts[#world.texts], "Retired WPM menubar startup discarded.", name)
				for _, text in ipairs(world.texts) do
					helpers.assert_nil(text:find("failed", 1, true), name .. ": " .. text)
				end
			end)
		end
	end)

	helpers.it("keeps the item a restart created while the idle one was deleted", function()
		with_steps(function(menubar, _, world)
			menubar.start()
			world.wpm = 0
			world.hooks.delete = function()
				menubar.stop()
				world.wpm = 10
				world.restarted = menubar.start()
			end
			world.tick()
			helpers.assert_eq({ world.restarted, world.live() }, { true, 1 })
			for _, text in ipairs(world.texts) do helpers.assert_true(text ~= "Menubar item hidden (idle).") end
			world.tick()
			helpers.assert_eq(world.live(), 1, "the readout still knows its item")
		end)
	end)

	helpers.it("draws nowhere when a nested refresh replaced or hid its item", function()
		with_steps(function(menubar, _, world)
			world.hooks.new = function() world.tick() end
			menubar.start()
			helpers.assert_eq(world.live(), 0, "two refreshes at once end the start")
			helpers.assert_eq(menubar.is_running(), false)
			for _, name in ipairs({ "color", "styled" }) do
				world.hooks[name] = function()
					world.wpm = 0
					world.tick()
					world.wpm, world.steps = 10, {}
				end
				helpers.assert_eq(menubar.start(), false, name)
				helpers.assert_eq({ world.live(), world.steps[1] }, { 0, "cancel" }, name .. ": only the stop follows")
			end
		end)
	end)
end)

helpers.describe("menu bar readout restarted during a stop", function()
	helpers.it("keeps the timer a restart armed while the old one was canceled", function()
		with_steps(function(menubar, state, world)
			menubar.start()
			world.hooks.cancel = function() world.restarted = menubar.start() end
			helpers.assert_eq(menubar.stop(), false)
			helpers.assert_eq({ world.restarted, menubar.is_running(), #state.timers }, { true, true, 2 })
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_nil(state.timers[2].timer, "the second timer was still owned")
		end)
	end)

	helpers.it("keeps the item a restart created while the old one was deleted", function()
		with_steps(function(menubar, _, world)
			menubar.start()
			world.hooks.delete = function()
				world.wpm = 0
				menubar.start()
				menubar.stop()
				world.wpm = 10
				menubar.start()
				world.texts = {}
			end
			helpers.assert_eq(menubar.stop(), false)
			helpers.assert_eq(world.texts, {}, "the retired stop says nothing")
			helpers.assert_eq(world.live(), 1)
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(world.live(), 0)
		end)
	end)

	helpers.it("answers false when another call follows it from the log", function()
		for _, text in ipairs({ "Stopping WPM menubar widget…", "WPM menubar widget stopped." }) do
			with_steps(function(menubar, _, world)
				menubar.start()
				world.hooks[text] = function() menubar.start(); menubar.stop(); world.texts = {} end
				helpers.assert_eq(menubar.stop(), false, text)
				helpers.assert_eq(world.texts, {}, text)
			end)
		end
	end)

	helpers.it("leaves the timer of a start made from the log of another", function()
		with_steps(function(menubar, state, world)
			world.hooks["Starting WPM menubar widget…"] = function() world.nested = menubar.start() end
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_eq({ world.nested, #state.timers, state.timers[1].timer ~= nil }, { true, 1, true })
		end)
	end)

	helpers.it("answers false to a call made while a retired item is released", function()
		with_steps(function(menubar, state, world)
			world.hooks.new = function() menubar.stop(); state.delete_failure = true end
			menubar.start()
			helpers.assert_eq(menubar.stop(), false, "the retired item is still held")
			helpers.assert_eq(menubar.start(), false)
			state.delete_failure = false
			world.hooks.delete = function() world.nested = { menubar.stop(), menubar.start() } end
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(world.nested, { false, false })
			helpers.assert_eq({ world.live(), menubar.start() }, { 0, true })
		end)
	end)
end)
