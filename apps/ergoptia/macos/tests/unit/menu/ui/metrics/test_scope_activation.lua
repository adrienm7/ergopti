--- tests/unit/menu/ui/metrics/test_scope_activation.lua

local helpers = require("tests.helpers")

local function fixture(synchronous, accepted)
	local saved = package.loaded["core.timing.engine.deferred_work"]
	local callback, starts, running = nil, 0, false
	local deferred_work = { after = function(_, fn, label)
		if label == "menu_state.keystats_start" then
			callback = fn
			if synchronous then fn() end
			return accepted
		end
		return true
	end }
	package.loaded["core.timing.engine.deferred_work"] = deferred_work
	local MenuState = helpers.load_with_stubs("menu.ui.builder.state")
	-- Models the engine's own guard: a start while running is refused, so the
	-- count below is the number of start requests the menu owner made.
	local core = {
		start = function() starts = starts + 1; running = true; return true end,
		stop = function() running = false; return true end,
		is_running = function() return running end,
	}
	local function sync(enabled, state)
		state = state or { keystats_enabled = enabled, hotstrings = {} }
		package.loaded["core.timing.engine.deferred_work"] = deferred_work
		local committed = MenuState.sync_state_to_modules(state, {}, false,
			{ core_mods = { keystats = core }, hotstring_editor = {}, save_prefs = function() return true end })
		package.loaded["core.timing.engine.deferred_work"] = saved
		return committed
	end
	sync(true)
	return MenuState, function() callback() end, function() return starts end, sync, core
end

helpers.describe("Metrics scope deferred activation admission", function()
	helpers.it("keeps activation pending until the actual keystats start returns", function()
		local owner, dispatch, starts = fixture(false, true)
		helpers.assert_eq(owner.metrics_start_pending(), true)
		helpers.assert_eq(starts(), 0)
		helpers.assert_nil(owner.keystats_start_ms(), "(keystats-start-ms) no duration before the start")
		dispatch()
		helpers.assert_eq(owner.metrics_start_pending(), false)
		helpers.assert_eq(starts(), 1)
		local held = owner.keystats_start_ms()
		helpers.assert_true(type(held) == "number" and held >= 0,
			"(keystats-start-ms) the deferred start's hold is kept for the field run")
	end)
	helpers.it("a refused scheduler cannot activate through a captured or synchronous callback", function()
		for _, synchronous in ipairs({ false, true }) do
			local owner, dispatch, starts = fixture(synchronous, false)
			helpers.assert_eq(owner.metrics_start_pending(), false)
			dispatch()
			helpers.assert_eq(starts(), 0)
		end
	end)
	helpers.it("an explicit OFF supersedes the older queued boot start", function()
		local owner, dispatch, starts, sync = fixture(false, true)
		sync(false)
		dispatch()
		helpers.assert_eq(starts(), 0)
		helpers.assert_eq(owner.metrics_start_pending(), false)
	end)
	-- Field log 2026-12-08 (v1.1.2): every preference rollback re-runs the sync
	-- with Metrics ON, which queued a second start of the running engine and
	-- logged « M.start() called while already running ».
	helpers.it("a re-sync with Metrics ON keeps the running engine instead of starting it again", function()
		local owner, dispatch, starts, sync = fixture(false, true)
		dispatch()
		helpers.assert_eq(starts(), 1)
		helpers.assert_eq(sync(true), true, "keeping the running engine is a committed sync")
		helpers.assert_eq(owner.metrics_start_pending(), false, "no second start is queued")
		dispatch()
		helpers.assert_eq(starts(), 1, "the engine starts exactly once per lifecycle")
	end)
	helpers.it("a queued boot start yields to an engine another owner started meanwhile", function()
		local owner, dispatch, starts, _, core = fixture(false, true)
		helpers.assert_eq(core.start(), true)
		dispatch()
		helpers.assert_eq(starts(), 1, "the menu toggle's start is the only one")
		helpers.assert_eq(owner.metrics_start_pending(), false)
	end)
	helpers.it("a queued boot start yields to a Metrics OFF made before it fired", function()
		local owner, dispatch, starts, sync = fixture(false, true)
		local state = { keystats_enabled = true, hotstrings = {} }
		sync(true, state)
		-- The menu toggle publishes OFF without re-running the sync.
		state.keystats_enabled = false
		dispatch()
		helpers.assert_eq(starts(), 0, "Metrics OFF must not be followed by a start")
		helpers.assert_eq(owner.metrics_start_pending(), false, "the scope admission is released")
	end)
end)
