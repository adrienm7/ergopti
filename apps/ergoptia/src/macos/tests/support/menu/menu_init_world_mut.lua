--- tests/support/menu/menu_init_world_mut.lua

--- ==============================================================================
--- MODULE: Recorded World for the Menu Controller (mutation campaign)
--- DESCRIPTION:
--- Runs the real menu/ui/init.lua over recording doubles of every module it
--- wires. Each double has the real module's names and arity, writes its call
--- with its exact arguments in one journal, and answers what the case scripts.
---
--- FEATURES & RATIONALE:
--- 1. One journal. The controller only wires owners together, so what it does is
---    which port it calls, with what, and in which order.
--- 2. Pure owners stay real (feature notices, refresh scope, session demotions,
---    quit admission, logo choice): a double would answer for their rules.
--- 3. Every package.loaded and package.preload entry and the hs global are put
---    back when the case ends, whatever its outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.menu.menu_init_doubles_mut")
local Native = require("tests.support.menu.menu_init_native_mut")

local M = {}

M.image = Native.image

-- Pure modules run for real, reloaded so they write to the case's logger.
local REAL = {
	"menu.engine.feature_notice",
	"menu.ui.transactions.refresh_scope",
	"menu.ui.transactions.session_demotions",
	"core.lifecycle.engine.shutdown.quit_admission",
	"menu.ui.menubar_logo",
	"settings.ui.save_notice",
	"menu.ui.init",
}





-- ==========================
-- ==========================
-- ======= 1/ Journal =======
-- ==========================
-- ==========================

--- Creates the empty world of one case.
--- @return table world { calls, on, logs, port, find, last, count, clear, has_log }
local function new_world()
	local w = { calls = {}, on = {}, logs = {} }

	--- Creates one recording port.
	--- @param name string Journal name.
	--- @param default any Default answer, or the function that computes it.
	--- @return function port
	function w.port(name, default)
		return function(...)
			w.calls[#w.calls + 1] = { name = name, n = select("#", ...), ... }
			local answer = w.on[name]
			if answer == nil then answer = default end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end

	--- Lists the recorded calls of one port, in order.
	function w.find(name)
		local found = {}
		for _, call in ipairs(w.calls) do
			if call.name == name then found[#found + 1] = call end
		end
		return found
	end

	--- Returns how many times one port was called.
	function w.count(name) return #w.find(name) end

	--- Returns the last call of one port; raises when it was never called.
	function w.last(name)
		local found = w.find(name)
		if #found == 0 then error("port never called: " .. name, 2) end
		return found[#found]
	end

	--- Lists the names of the recorded calls among those asked for, in order.
	function w.order(...)
		local wanted, names = {}, {}
		for _, name in ipairs({ ... }) do wanted[name] = true end
		for _, call in ipairs(w.calls) do
			if wanted[call.name] then names[#names + 1] = call.name end
		end
		return names
	end

	--- Forgets the journal and the log lines, never the scripted answers.
	function w.clear()
		w.calls, w.logs = {}, {}
	end

	--- Returns the log lines of one level written by the menu controller.
	function w.lines(level)
		local prefix, lines = level .. " menu: ", {}
		for _, line in ipairs(w.logs) do
			if line:sub(1, #prefix) == prefix then lines[#lines + 1] = line:sub(#prefix + 1) end
		end
		return lines
	end

	--- Returns whether one exact line was logged at one level.
	function w.logged(level, text)
		for _, line in ipairs(w.lines(level)) do
			if line == text then return true end
		end
		return false
	end

	return w
end





-- ===========================
-- ===========================
-- ======= 2/ Controls =======
-- ===========================
-- ===========================

--- Adds the boot controls of a world.
--- @param w table World.
local function add_boot(w)
	--- Publishes the doubles and loads the real controller.
	function w.load()
		for name, module in pairs(w.mods) do package.loaded[name] = module end
		local Logo = require("menu.ui.menubar_logo")
		Logo.file_exists = function(path) return w.logo_files[path] ~= false end
		Logo.load_image = w.port("load_image", function() return w.logo, nil end)
		w.menu = require("menu.ui.init")
		return w.menu
	end

	--- Boots the controller with the case's arguments.
	function w.start()
		if not w.menu then w.load() end
		local a = w.args
		local results = table.pack(w.menu.start(a.base_dir, a.hotfiles, w.gestures, w.keymap, w.dynamic, a.sections,
			w.karabiner, a.hotfile_paths, a.packs, a.personal_files, a.personal_root))
		-- The first publication is the dynamic provider AppKit asks on each open.
		local published = w.find("Tray.setMenu")[1]
		w.provider = published and published[1]
		return table.unpack(results, 1, results.n)
	end
end

--- Adds the readers of what the booted controller handed over.
--- @param w table World.
local function add_readers(w)
	--- Returns the options table one factory received.
	function w.options(name) return w.last(name)[1] end

	--- Returns the callback scheduled by TimerScheduler.after with one delay.
	function w.timer(delay)
		for _, call in ipairs(w.find("after")) do
			if call[1] == delay then return call[2] end
		end
		error("no timer of " .. tostring(delay) .. " s", 2)
	end

	--- Returns the actions table the menu rows run.
	function w.actions()
		for _, call in ipairs(w.find("set_extras")) do
			if call[1].factory_reset then return call[1] end
		end
		error("the actions were never handed over", 2)
	end

	--- Builds the tree through the dynamic provider and returns the rows' context.
	function w.context()
		w.provider()
		return w.last("Builder.generate")[1]
	end

	--- Builds the tree and returns the actions its rows received.
	function w.built_actions()
		w.context()
		return w.last("Builder.generate")[3]
	end

	--- Boots and runs the cache prime, after which the menu is static.
	function w.prime()
		local menu = w.start()
		w.timer(2)()
		return menu
	end

	--- Runs the pending coalesced refresh, as Hammerspoon's run loop does.
	function w.refresh() return w.last("hs.timer.doAfter")[2]() end

	--- Returns the engines table the controller shares with its owners.
	function w.engines() return w.last("Preferences.build_initial_state")[3] end

	--- Returns the first five arguments of the last call of one port.
	function w.arguments(name)
		local call = w.last(name)
		return { call[1], call[2], call[3], call[4], call[5] }
	end
end





-- ==============================
-- ==============================
-- ======= 3/ Case Runner =======
-- ==============================
-- ==============================

--- Runs one case in its own world.
--- @param body function Receives the world: `mods` holds the module doubles and
---   may be edited before `load()`; `load()` requires the controller; `start()`
---   boots it and returns the menubar and the watcher.
function M.run(body)
	local w = new_world()
	-- The shared level table must be read before the doubles take the names.
	w.mods = Doubles.modules(w)
	local names = {}
	for name in pairs(w.mods) do names[name] = true end
	for _, name in ipairs(REAL) do names[name] = true end
	local saved = { hs = _G.hs, loaded = {}, preload = {} }
	for name in pairs(names) do
		saved.loaded[name] = package.loaded[name]
		saved.preload[name] = package.preload[name]
		package.loaded[name] = nil
	end
	_G.hs = Native.hs(w)
	w.hs = _G.hs

	Doubles.arguments(w)
	add_boot(w)
	add_readers(w)

	--- Makes one module fail to load with an exact error value.
	function w.break_module(name, message)
		w.mods[name] = nil
		package.loaded[name] = nil
		if not names[name] then
			names[name] = true
			saved.preload[name] = package.preload[name]
		end
		package.preload[name] = function() error(message or "broken", 0) end
	end

	local ok, reason = xpcall(body, debug.traceback, w)

	for name in pairs(names) do
		package.loaded[name] = saved.loaded[name]
		package.preload[name] = saved.preload[name]
	end
	_G.hs = saved.hs
	if not ok then error(reason, 0) end
end





-- ===================================
-- ===================================
-- ======= 4/ Shared Scenarios =======
-- ===================================
-- ===================================

--- One feature its runtime refused, as the synchronisation reports it.
M.DEMOTION = { feature = "Gestures", key = "gestures", persisted = true, demoted = false }

--- Builds one synchronisation report.
--- @param fields table|nil Lists that are not empty.
--- @return table report
function M.report(fields)
	local result = { unsettled = {}, demotions = {}, failures = {}, repairs = {} }
	for key, value in pairs(fields or {}) do result[key] = value end
	return result
end

--- Boots a primed menu and hands its actions over with an empty journal.
--- @param body function Receives (world, actions).
function M.with_actions(body)
	M.run(function(w)
		w.prime()
		local actions = w.actions()
		w.clear()
		body(w, actions)
	end)
end

--- Boots a primed menu and hands its row context over with an empty journal.
--- @param body function Receives (world, context, engines, actions).
--- @param arrange function|nil Edits the world before the boot.
function M.with_context(body, arrange)
	M.run(function(w)
		if arrange then arrange(w) end
		w.start()
		local ctx, core = w.context(), w.engines()
		local actions = w.last("Builder.generate")[3]
		w.timer(2)()
		w.clear()
		body(w, ctx, core, actions)
	end)
end

--- Makes the session read-only, as a corrupt settings file does.
function M.read_only(w) w.saved, w.load_status = {}, "corrupt" end

--- Asserts how many redraws followed a scope, each over a new row cache.
function M.assert_redraws(w, count)
	helpers.assert_eq(w.count("Builder.invalidate_cache"), count)
	helpers.assert_eq(w.count("set_extras"), count)
end

--- Asserts the ports every scoped owner shares.
function M.assert_common(w, deps, core)
	helpers.assert_eq(deps.path, "/cfg/ConfigTomlPath")
	helpers.assert_true(deps.files == w.mods["core.fs.adapters.file_system"], "the file system")
	helpers.assert_true(deps.state == w.state, "the live state")
	helpers.assert_true(deps.preferences == w.mods["settings.engine.preferences.preferences"], "the preferences")
	helpers.assert_true(deps.checkpoint == w.checkpoint, "the checkpoint")
	helpers.assert_type(deps.capture_preferences().snapshot, "number")
	local call = w.last("Preferences.snapshot")
	helpers.assert_true(call[1] == w.state and call[2] == w.args.hotfiles and call[3] == core, "the snapshot")
	helpers.assert_eq(deps.admission("Label", function() return "ran" end), "ran")
	helpers.assert_eq(w.last("exclusive")[1], "Label")
end

return M
