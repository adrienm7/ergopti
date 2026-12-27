--- tests/unit/keyboard/test_pair_editor_sessions.lua

--- ==============================================================================
--- MODULE: Pair Editor Sessions Of The Menu
--- DESCRIPTION:
--- The menu calls the pair editor through its module functions. One session is
--- kept from one menu to the next, so a rollback the keyboard still owes is
--- settled before anything else is written, and Quit can see it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("settings.engine.scope.registry")
local World = require("tests.unit.keyboard.pair_scope_world")

local MODULE = "keyboard.engine.keys.combinations_scope"
local REPLACED = { MODULE, "settings.engine.paths", "core.fs.adapters.file_system", "shortcuts.engine.key_combinations",
	"gestures.engine.manager", "menu.engine.manifest_reader" }

--- Runs a case with the menu's own module over a small keyboard, then puts the
--- driver's modules and the real pending probe back.
local function with_session(settings, body)
	local restore = helpers.keep_loaded(REPLACED)
	local world = World.new(settings)
	local ok, failure = pcall(function()
		package.loaded["settings.engine.paths"] = { config = function(name) return "/controlled/" .. name end }
		package.loaded["core.fs.adapters.file_system"] = world.files
		package.loaded["shortcuts.engine.key_combinations"] = world.combinations
		package.loaded["gestures.engine.manager"] = world.gestures
		package.loaded["menu.engine.manifest_reader"] = world.manifest
		body(helpers.load_module(MODULE), world)
	end)
	restore()
	helpers.fresh_module(MODULE)
	if not ok then error(failure, 0) end
end

local function pending() return table.concat(Registry.pending_names(), ",") end

local function settings(delay, symmetric) return { simultaneous_threshold_ms = delay, combo_symmetric = symmetric } end

local ROWS = { World.row("tap", "copy") }

--- Each menu command, given the source the menu read, and what it leaves in force.
local COMMANDS = {
	edit = { function(scope, source) return scope.edit(ROWS, source) end,
		function(world) return world.pairs.taps[World.PAIR] end, "copy" },
	set_enabled = { function(scope, source) return scope.set_enabled(false, source) end,
		function(world) return world.pairs.enabled end, false },
	set_chord_settings = { function(scope, source) return scope.set_chord_settings(settings(75, true), source) end,
		function(world) return world.pairs.delay end, 75 },
	copy_taps_to_chords = { function(scope, source) return scope.copy_taps_to_chords(source) end,
		function(world) return world.pairs.chords[World.PAIR] end, "open_url" },
	apply = { function(scope, source) return scope.apply("recommended", source) end,
		function(world) return world.pairs.holds[World.PAIR] end, "alt" },
}

--- The backups written beside the configuration, by session number.
local function backups(world)
	local found = {}
	for path in pairs(world.bytes) do
		local number = path:match("^/controlled/config%.toml%.combinations%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-(%d+)%.bak$")
		if path ~= World.PATH then found[#found + 1] = number or ("unexpected " .. path) end
	end
	table.sort(found)
	return found
end

helpers.describe("pair editor sessions", function()
	helpers.it("runs each menu command on the configuration in force", function()
		for name, command in pairs(COMMANDS) do
			with_session(nil, function(scope, world)
				helpers.assert_eq(pending(), "", name .. ": nothing is owed at first")
				helpers.assert_eq(command[1](scope), true, name)
				helpers.assert_eq(command[2](world), command[3], name)
				helpers.assert_eq(world.publications, 1, name)
				helpers.assert_eq(backups(world), { "1" }, name .. ": the previous file is kept beside it, dated")
				helpers.assert_eq(pending(), "", name)
			end)
		end
	end)
	helpers.it("runs each menu command only on the source the menu read", function()
		for name, command in pairs(COMMANDS) do
			with_session(nil, function(scope, world)
				local stale = { path = World.PATH, status = "ok", content = World.SOURCE, guard = function() return false end }
				helpers.assert_eq(command[1](scope, stale), false, name .. " on a stale menu")
				World.assert_untouched(world, name)
				helpers.assert_eq(command[1](scope, world.combinations.capture_edit_source()), true, name .. " on a fresh menu")
			end)
		end
	end)
	helpers.it("keeps one backup for each write of a menu session", function()
		with_session(nil, function(scope, world)
			helpers.assert_eq(scope.edit(ROWS), true)
			helpers.assert_eq(scope.set_enabled(false), true)
			helpers.assert_eq(scope.apply("clear"), true)
			helpers.assert_eq(backups(world), { "1", "2", "3" })
		end)
	end)
	helpers.it("refuses malformed values before opening a session", function()
		for label, run in pairs({
			["no rows"] = function(scope) return scope.edit({}) end,
			["no settings"] = function(scope) return scope.set_chord_settings("75") end,
			["settings with a metatable"] = function(scope) return scope.set_chord_settings(setmetatable(settings(75, true), {})) end,
			["an unknown setting"] = function(scope)
				return scope.set_chord_settings({ simultaneous_threshold_ms = 75, combo_symmetric = true, enabled = false })
			end,
			["a delay of zero"] = function(scope) return scope.set_chord_settings(settings(0, true)) end,
		}) do
			with_session(nil, function(scope, world)
				local _, opened = World.break_answer(package.loaded["settings.engine.paths"], "config", { raises = true })
				helpers.assert_eq(run(scope), false, label)
				helpers.assert_eq(opened(), 0, label .. ": no session opens")
				World.assert_untouched(world, label)
			end)
		end
	end)
	helpers.it("writes the values as they were when the menu asked", function()
		with_session(nil, function(scope, world)
			local values, row = settings(75, true), World.row("tap", "copy")
			local paths = package.loaded["settings.engine.paths"]
			local config = paths.config
			paths.config = function(name)
				values.simultaneous_threshold_ms, row.value = 9, "one_shot_shift"
				return config(name)
			end
			helpers.assert_eq(scope.set_chord_settings(values), true)
			helpers.assert_eq(world.pairs.delay, 75)
			row.value = "copy"
			helpers.assert_eq(scope.edit({ row }), true)
			helpers.assert_eq(world.pairs.taps[World.PAIR], "copy")
		end)
	end)
end)




--- Leaves the first edit of a session in debt: the programs would not stop.
local function in_debt(scope, world)
	local repair = World.break_answer(world.gestures, "stop_programs", { answer = false })
	helpers.assert_eq(scope.edit(ROWS), false)
	helpers.assert_eq(pending(), "key_combinations_scope", "Quit sees the debt")
	return repair
end

helpers.describe("pair editor debt between two menus", function()
	helpers.it("settles the debt on request, and only then lets Quit go", function()
		with_session(nil, function(scope, world)
			helpers.assert_eq(scope.retry_restore(), true, "no session, no debt")
			local repair = in_debt(scope, world)
			helpers.assert_eq(scope.retry_restore(), false)
			helpers.assert_eq(pending(), "key_combinations_scope")
			repair()
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(pending(), "")
			World.assert_untouched(world, "a settled debt")
			World.assert_free(world, "a settled debt")
			helpers.assert_eq(scope.retry_restore(), true, "a session without debt has nothing to settle")
		end)
	end)
	helpers.it("settles the debt before the next command writes, or refuses it", function()
		for name, command in pairs(COMMANDS) do
			with_session(nil, function(scope, world)
				local repair = in_debt(scope, world)
				helpers.assert_eq(command[1](scope), false, name .. " waits for the debt")
				World.assert_untouched(world, name)
				helpers.assert_eq(pending(), "key_combinations_scope", name)
				repair()
				helpers.assert_eq(command[1](scope), true, name .. " settles it first")
				helpers.assert_eq(command[2](world), command[3], name)
				helpers.assert_eq(backups(world), { "2" }, name .. ": the failed session wrote no backup")
				helpers.assert_eq(pending(), "", name)
			end)
		end
	end)
end)




helpers.describe("pair editor sessions that meet", function()
	helpers.it("runs one session at a time, visible to Quit while it runs", function()
		with_session(nil, function(scope, world)
			local nested
			local acquire = world.combinations.acquire_configuration
			world.combinations.acquire_configuration = function(token)
				nested = { scope.edit(ROWS), scope.retry_restore(), pending() }
				return acquire(token)
			end
			helpers.assert_eq(scope.set_enabled(false), true)
			helpers.assert_eq(nested, { false, false, "key_combinations_scope" })
			helpers.assert_eq(world.pairs.taps[World.PAIR], "open_url", "the nested edit wrote nothing")
			helpers.assert_eq(scope.edit(ROWS), true, "the next command runs")
		end)
	end)
	helpers.it("opens one session at a time", function()
		with_session(nil, function(scope, world)
			local paths = package.loaded["settings.engine.paths"]
			local config, nested = paths.config, nil
			paths.config = function(name)
				paths.config = config
				nested = { scope.edit(ROWS), scope.retry_restore(), pending() }
				return config(name)
			end
			helpers.assert_eq(scope.set_enabled(false), true)
			helpers.assert_eq(nested, { false, false, "key_combinations_scope" })
			helpers.assert_eq(world.pairs.taps[World.PAIR], "open_url", "the nested edit wrote nothing")
		end)
	end)
	helpers.it("settles one debt at a time", function()
		with_session(nil, function(scope, world)
			local repair = in_debt(scope, world)
			repair()
			local nested
			local stop = world.gestures.stop_programs
			world.gestures.stop_programs = function()
				nested = { scope.retry_restore(), scope.edit(ROWS), pending() }
				return stop()
			end
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(nested, { false, false, "key_combinations_scope" })
			world.gestures.stop_programs = stop
			helpers.assert_eq(scope.edit(ROWS), true, "the next command runs")
		end)
	end)
	helpers.it("answers no when a session cannot open, and opens the next one", function()
		with_session(nil, function(scope, world)
			local paths = package.loaded["settings.engine.paths"]
			local config = paths.config
			paths.config = function() error("PRIVATE PATH FAILURE") end
			helpers.assert_eq(scope.edit(ROWS), false)
			World.assert_untouched(world, "no session")
			paths.config = config
			helpers.assert_eq(scope.edit(ROWS), true)
		end)
	end)
end)
