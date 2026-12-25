--- tests/unit/layouts/ui/test_keyboard_layout_switching.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu — Automatic Switching
--- DESCRIPTION:
--- The switch by stored layout name, the pause and resume dispatch with its
--- pending state, and the policy a scope restore captures, applies and puts back.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = {
	"layouts.ui.menu.keyboard_layout",
	"layouts.engine.input_sources",
	"core.timing.engine.deferred_work",
	"core.logger.engine.logger",
}

local ON = { layout_pause_switch_enabled = true, layout_on_pause = "French", layout_on_resume = "Sample_v2" }

--- Runs `run` over recorded input-source and deferral owners.
--- @param run function run(layout, world)
local function with_layout(run)
	helpers.with_stub_scope(NAMES, function()
		local world = { switches = {}, deferred = {}, refreshed = 0, accepted = true, records = {
			{ id = "Sample_v2", name = "Sample layout" }, { id = "Bare", name = "" }, { id = "French", name = "Français" },
		} }
		local sources = require("layouts.engine.input_sources")
		sources.list_active_keyboard_layouts = function() return world.records end
		sources.set_input_source_async = function(localised, kl_name, on_done)
			world.switches[#world.switches + 1] = { localised = localised, kl_name = kl_name, done = on_done }
			if world.accepted == "raise" then error("switch failed") end
			return world.accepted
		end
		sources.refresh_active_layouts_async = function(on_done)
			world.refreshed, world.refresh_callback = world.refreshed + 1, on_done
		end
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, run_later, name)
			world.deferred[#world.deferred + 1] = { delay = delay, run = run_later, name = name }
			return true
		end }
		world.errors, world.infos = 0, 0
		local logger = helpers.make_logger_stub()
		logger.error = function() world.errors = world.errors + 1 end
		logger.info = function() world.infos = world.infos + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		run(require("layouts.ui.menu.keyboard_layout"), world)
	end)
end

--- A scheduler that keeps the dispatch for the suite to run.
local function held()
	local queue = {}
	return function(fn) queue[#queue + 1] = fn; return true end, queue
end

helpers.describe("keyboard layout: switching by stored name", function()
	helpers.it("hands over the localised name macOS lists for it", function()
		with_layout(function(layout, world)
			local done = function() end
			local cases = { { "Sample_v2", "Sample layout" }, { "French", "Français" }, { "Bare", "Bare" },
				{ "Unlisted", "Unlisted" } }
			for index, case in ipairs(cases) do
				helpers.assert_eq(layout.set_layout_by_kl_name_async(case[1], done), true)
				local switch = world.switches[index]
				helpers.assert_eq({ switch.localised, switch.kl_name }, { case[2], case[1] })
				helpers.assert_true(rawequal(switch.done, done))
			end
			world.records = { { id = "X" } }
			world.accepted = false
			helpers.assert_eq(layout.set_layout_by_kl_name_async("X"), false, "a refusal is answered")
			helpers.assert_eq(world.switches[#world.switches].localised, "X")
		end)
	end)

	helpers.it("refuses a missing name with its reason and starts nothing", function()
		with_layout(function(layout, world)
			for _, name in ipairs({ "", 3, false }) do
				local answers = {}
				helpers.assert_eq(layout.set_layout_by_kl_name_async(name, function(...) answers[#answers + 1] = { ... } end),
					false)
				helpers.assert_eq(answers, { { false, nil, "invalid_name" } })
			end
			helpers.assert_eq(layout.set_layout_by_kl_name_async(nil), false)
			helpers.assert_eq(#world.switches, 0)
		end)
	end)

	helpers.it("tells that quitting applies the pause layout, only then", function()
		with_layout(function(layout, world)
			helpers.assert_eq({ layout.apply_quit_layout({}), world.infos }, { "none", 0 })
			helpers.assert_eq({ layout.apply_quit_layout(ON), world.infos }, { "pending", 1 })
			helpers.assert_eq(world.switches[1].kl_name, "French")
		end)
	end)

	helpers.it("lists the input sources again when primed", function()
		with_layout(function(layout, world)
			layout.prime()
			helpers.assert_eq(world.refreshed, 1)
			helpers.assert_nil(world.refresh_callback)
		end)
	end)
end)

helpers.describe("keyboard layout: the pause and resume switch", function()
	helpers.it("defers the switch of the event and stays pending until its boolean answer", function()
		with_layout(function(layout, world)
			helpers.assert_eq(layout.schedule_pause_layout_switch(true, ON), "French")
			helpers.assert_eq(layout.scope_pending(), true)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].name, "menu_keyboard_layout.pause_switch")
			helpers.assert_eq(#world.switches, 0)
			world.deferred[1].run()
			world.deferred[1].run()
			helpers.assert_eq({ #world.switches, world.errors }, { 1, 0 }, "one dispatch per schedule")
			world.switches[1].done("later")
			helpers.assert_eq(layout.scope_pending(), true)
			world.switches[1].done(false)
			helpers.assert_eq(layout.scope_pending(), false)
			world.deferred[1].run()
			helpers.assert_eq(#world.switches, 1)
			helpers.assert_eq(layout.schedule_pause_layout_switch(false, ON), "Sample_v2")
		end)
	end)

	helpers.it("dispatches once after scheduling when the scheduler fires at once", function()
		with_layout(function(layout, world)
			local during
			local target = layout.schedule_pause_layout_switch(true, ON, function(fn)
				fn()
				during = #world.switches
				return true
			end)
			helpers.assert_eq(target, "French")
			helpers.assert_eq(during, 0)
			helpers.assert_eq(#world.switches, 1)
		end)
	end)

	helpers.it("answers nil and forgets a switch that was not scheduled", function()
		with_layout(function(layout, world)
			local held_dispatch
			for _, schedule in ipairs({ function(fn) held_dispatch = fn; return false end,
				function(fn) fn(); return nil end, function() error("no timer") end }) do
				helpers.assert_nil(layout.schedule_pause_layout_switch(true, ON, schedule))
				helpers.assert_eq(layout.scope_pending(), false)
			end
			helpers.assert_eq(world.errors, 3, "each is told")
			held_dispatch()
			helpers.assert_eq(#world.switches, 0)
			helpers.assert_nil(layout.schedule_pause_layout_switch(true, nil, held()))
		end)
	end)

	helpers.it("stays pending when the dispatch is refused or raises", function()
		for _, accepted in ipairs({ false, "raise" }) do
			with_layout(function(layout, world)
				world.accepted = accepted
				local schedule, queue = held()
				layout.schedule_pause_layout_switch(true, ON, schedule)
				queue[1]()
				helpers.assert_eq(world.errors, 1)
				helpers.assert_eq(layout.scope_pending(), true)
				helpers.assert_eq(layout.apply_scope({}, {}), false)
				helpers.assert_eq(layout.restore_scope({}, {}), false)
				helpers.assert_nil(layout.capture_scope({}))
			end)
		end
	end)
end)

helpers.describe("keyboard layout: the scope policy", function()
	helpers.it("captures every row the clear of the scope writes", function()
		with_layout(function(layout)
			local state = { layout_on_pause = "French", layout_pause_switch_enabled = true, unrelated = 1 }
			local snapshot = layout.capture_scope(state)
			local Manifest = require("menu.engine.manifest_reader")
			helpers.assert_eq(#snapshot, #Manifest.scope_operations("keyboard_layout", "clear"))
			local values = {}
			for _, item in ipairs(snapshot) do values[item.key] = item.value end
			helpers.assert_eq(values.layout_on_pause, "French")
			helpers.assert_eq(values.layout_pause_switch_enabled, true)
			helpers.assert_nil(values.unrelated)
		end)
	end)

	helpers.it("captures over a readable or absent source, and refuses any other", function()
		with_layout(function(layout)
			local function captured(source) return layout.capture_scope({}, source) ~= nil end
			local function content(text) return { status = "ok", content = text } end
			local accepted = { { status = "absent" }, content(""), content("[layout]\non_pause = \"x\"\n"),
				content("[other]\nx = 1\n"), content("[layout]\ndirect_access_digits = \"digits\"\n") }
			for index, source in ipairs(accepted) do helpers.assert_eq(captured(source), true, "accepted " .. index) end
			local refused = { "text", { status = "error" }, {}, content(nil), content("[layout\n"),
				content("layout = 3\n"), content("[layout]\ndirect_access_digits = \"sideways\"\n") }
			for index, source in ipairs(refused) do helpers.assert_eq(captured(source), false, "refused " .. index) end
		end)
	end)

	helpers.it("applies planned values, defaulting a deleted one, and puts a snapshot back", function()
		with_layout(function(layout)
			local state = { layout_on_pause = "French", layout_on_resume = "Sample_v2" }
			local snapshot = layout.capture_scope(state)
			local rows = { { section = "layout", key = "on_pause", value = "Bepo" },
				{ section = "layout", key = "on_resume", delete = true, value = "ignored" } }
			helpers.assert_eq(layout.apply_scope(state, rows), true)
			helpers.assert_eq(state.layout_on_pause, "Bepo")
			helpers.assert_eq(state.layout_on_resume, layout.DEFAULT_STATE.layout_on_resume)
			helpers.assert_eq(layout.restore_scope(state, snapshot), true)
			helpers.assert_eq({ state.layout_on_pause, state.layout_on_resume }, { "French", "Sample_v2" })
		end)
	end)

	helpers.it("refuses a field outside the layout scope before writing anything", function()
		with_layout(function(layout)
			local state = { layout_on_pause = "French" }
			local ok, detail = pcall(layout.apply_scope, state,
				{ { section = "layout", key = "on_pause", value = "Bepo" }, { section = "llm", key = "enabled", value = true } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "unexpected layout scope field: llm.enabled")
			helpers.assert_eq(state.layout_on_pause, "French")
		end)
	end)
end)
