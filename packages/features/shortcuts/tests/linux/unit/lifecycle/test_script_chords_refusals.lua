--- tests/unit/shortcuts/lifecycle/test_script_chords_refusals.lua

--- ==============================================================================
--- MODULE: Script chords when something is refused or revoked (Linux)
--- DESCRIPTION:
--- Outdated or unreadable values are named, a configuration that is owned
--- elsewhere is left alone, a queued chord that lost its admission does not
--- run, and a refused queue gives the key back to the application.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

local KEY_ENTER, KEY_DELETE = 28, 111
local PAUSE_PRESS = { code = KEY_ENTER, mods = { altgr = true }, prior_role = "altgr" }
local DELETE_PRESS = { code = KEY_DELETE, mods = { altgr = true }, prior_role = "altgr" }
local KNOWN = { script_pause_toggle = true, script_reload = true, open_personal_shortcuts = true,
	script_quit = true, screen_capture = true }

--- A fresh module over a config.toml body, restored afterwards.
--- @param source string|nil config.toml content; nil for an absent file.
--- @param body function (Chords, log)
--- @param world table|nil { init = false, defaults = overrides of manifest defaults }.
local function with_chords(source, body, world)
	world = world or {}
	local path = os.tmpname()
	os.remove(path)
	if source then
		local handle = assert(io.open(path, "wb"))
		handle:write(source)
		handle:close()
	end
	local log = { deferred = {}, executed = {}, lines = {}, reports = {}, paused = false, known = {}, queue = true }
	for id in pairs(KNOWN) do log.known[id] = true end
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...)
			log.lines[#log.lines + 1] = level .. ": " .. string.format(message, ...)
			if log.on_line then log.on_line(level) end
		end
	end }))
	replace("settings.engine.paths", { config = function() return path end })
	local Outdated = require("settings.engine.migration.outdated")
	replace("settings.engine.migration.outdated", setmetatable({ report = function(segments, reason)
		log.reports[#log.reports + 1] = table.concat(segments, ".") .. ": " .. reason
	end }, { __index = Outdated }))
	replace("gestures.engine.manager", {
		is_assignable = function(id) return log.known[id] == true end,
		execute_action = function(action) log.executed[#log.executed + 1] = action end,
	})
	if world.defaults then
		local Manifest = require("menu.engine.manifest_reader")
		replace("menu.engine.manifest_reader", setmetatable({ default_for = function(key)
			if world.defaults[key] ~= nil then return world.defaults[key] end
			return Manifest.default_for(key)
		end }, { __index = Manifest }))
	end
	local previous = package.loaded["shortcuts.engine.script_chords"]
	package.loaded["shortcuts.engine.script_chords"] = nil
	local Chords = require("shortcuts.engine.script_chords")
	log.ports = {
		is_paused = function() return log.paused end,
		defer = function(fn) log.deferred[#log.deferred + 1] = fn return log.queue end,
	}
	if world.init ~= false then Chords.init(log.ports) end
	function log.run()
		local queued = log.deferred
		log.deferred = {}
		for _, fn in ipairs(queued) do fn() end
	end
	function log.has(line)
		for _, each in ipairs(log.lines) do if each == line then return true end end
		return false
	end
	log.path = path
	local ok, err = pcall(body, Chords, log)
	package.loaded["shortcuts.engine.script_chords"] = previous
	put_back()
	os.remove(path)
	os.remove(path .. ".tmp")
	helpers.assert_true(ok, tostring(err))
end

local function raised(fn, ...)
	local ok, detail = pcall(fn, ...)
	helpers.assert_eq(ok, false)
	return tostring(detail)
end

helpers.describe("Linux script chords: values it cannot run", function()
	helpers.it("(mutation-chords) names each outdated value by its key", function()
		with_chords('[shortcuts.script_control]\nchords_enabled = "no"\nscript_altgr_enter = "retired"\n', function(Chords, log)
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "script_pause_toggle")
			helpers.assert_eq(Chords.chords_enabled(), true)
			table.sort(log.reports)
			helpers.assert_eq(log.reports, {
				"shortcuts.script_control.chords_enabled: the switch is not a boolean",
				"shortcuts.script_control.script_altgr_enter: action 'retired' no longer exists",
			})
		end)
	end)

	helpers.it("(mutation-chords) a written document may hold no such value", function()
		with_chords(nil, function(Chords, log)
			local detail = raised(Chords.configuration_candidate,
				{ shortcuts = { script_control = { script_altgr_enter = "retired" } } }, true)
			helpers.assert_true(detail:find("invalid script chord value: script_altgr_enter", 1, true) ~= nil, detail)
			log.known.script_quit = nil
			detail = raised(Chords.configuration_candidate, {})
			helpers.assert_true(detail:find("invalid script chord assignment: script_altgr_escape", 1, true) ~= nil, detail)
		end)
	end)

	helpers.it("(mutation-chords) a switch without a boolean default is a defect", function()
		with_chords(nil, function(Chords)
			local detail = raised(Chords.chords_enabled)
			helpers.assert_true(detail:find("the switch must be a boolean", 1, true) ~= nil, detail)
		end, { init = false, defaults = { ["shortcuts.script_control.chords_enabled"] = "yes" } })
	end)

	helpers.it("(mutation-chords) a malformed file is refused as such", function()
		with_chords("[shortcuts\n", function(Chords)
			local detail = raised(Chords.get_action, "script_altgr_enter")
			helpers.assert_true(detail:find("script_chords: malformed configuration: ", 1, true) ~= nil, detail)
		end)
	end)
end)

helpers.describe("Linux script chords: refused changes", function()
	helpers.it("(mutation-chords) an unknown slot or action is refused and said", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.set_action("nowhere", "script_reload"), false)
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "retired"), false)
			helpers.assert_true(log.has(
				"warn: set_action(): refusing unknown action 'retired' for script chord 'script_altgr_enter'."))
		end)
	end)

	helpers.it("(mutation-chords) owned elsewhere, every change answers no without reading", function()
		with_chords("[shortcuts\n", function(Chords, log)
			local owner = {}
			helpers.assert_true(Chords.acquire_configuration(owner))
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
			helpers.assert_eq(Chords.set_chords_enabled(false), false)
			helpers.assert_eq(Chords.init(log.ports), false)
		end)
	end)

	helpers.it("(mutation-chords) a port of the wrong type is refused at boot", function()
		with_chords(nil, function(Chords, log)
			for _, ports in ipairs({ { is_paused = 1, defer = log.ports.defer }, { is_paused = log.ports.is_paused } }) do
				local detail = raised(Chords.init, ports)
				helpers.assert_true(detail:find("needs is_paused and defer", 1, true) ~= nil, detail)
			end
		end)
	end)

	helpers.it("(mutation-chords) the catalogue is read at boot, not at the first chord", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.published_binding_catalogue(), nil)
			Chords.init(log.ports)
			helpers.assert_true(Chords.published_binding_catalogue() ~= nil)
		end, { init = false })
	end)

	helpers.it("(mutation-chords) a state that is not the owner's complete one is not applied", function()
		with_chords(nil, function(Chords)
			local owner = {}
			Chords.acquire_configuration(owner)
			local state = Chords.configuration_snapshot(owner)
			helpers.assert_eq(Chords.apply_configuration({}, state), false)
			helpers.assert_eq(Chords.apply_configuration(owner, "state"), false)
			helpers.assert_eq(Chords.apply_configuration(owner, { assignments = state.assignments }), false)
			helpers.assert_eq(Chords.apply_configuration(owner, state), true)
		end)
	end)
end)

helpers.describe("Linux script chords: pauses and reloads", function()
	helpers.it("(mutation-chords) a state applied while paused keeps the chords of the file until the resume", function()
		with_chords(nil, function(Chords, log)
			log.paused = true
			local owner = {}
			Chords.acquire_configuration(owner)
			local none = { assignments = { script_altgr_enter = "none", script_altgr_backspace = "none",
				script_altgr_delete = "none", script_altgr_escape = "none" }, chords_on = true }
			helpers.assert_eq(Chords.apply_configuration(owner, none), true)
			Chords.release_configuration(owner)
			helpers.assert_eq(Chords.on_key(PAUSE_PRESS), true, "the resume chord of the pause stays")
			log.paused = false
			helpers.assert_eq(Chords.on_key(PAUSE_PRESS), false)
		end)
	end)

	helpers.it("(mutation-chords) each pause keeps its own chords", function()
		with_chords(nil, function(Chords, log)
			log.paused = true
			helpers.assert_true(Chords.set_action("script_altgr_enter", "none"))
			log.paused = false
			helpers.assert_eq(Chords.on_key(PAUSE_PRESS), false)
			log.paused = true
			helpers.assert_eq(Chords.on_key(PAUSE_PRESS), false, "the next pause starts from the current chords")
		end)
	end)

	helpers.it("(mutation-chords) the reset seam reads the file again", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "script_pause_toggle")
			local handle = assert(io.open(log.path, "wb"))
			handle:write('[shortcuts.script_control]\nscript_altgr_enter = "none"\n')
			handle:close()
			Chords._reset()
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "none")
		end)
	end)
end)

helpers.describe("Linux script chords: a queued press", function()
	helpers.it("(mutation-chords) a queue that refuses leaves the key to the application", function()
		with_chords(nil, function(Chords, log)
			log.queue = false
			helpers.assert_eq(Chords.on_key(PAUSE_PRESS), false)
			helpers.assert_true(log.has("error: Script chord 'script_altgr_enter' could not queue "
				.. "'script_pause_toggle' — the key goes to the application."))
		end)
	end)

	helpers.it("(mutation-chords) an admission revoked while it is logged runs nothing", function()
		with_chords('[shortcuts.script_control]\nscript_altgr_delete = "screen_capture"\n', function(Chords, log)
			helpers.assert_true(Chords.on_key(DELETE_PRESS))
			log.on_line = function(level)
				if level == "debug" then
					log.on_line = nil
					Chords.acquire_configuration({})
				end
			end
			log.run()
			helpers.assert_eq(log.executed, {})
		end)
	end)

	helpers.it("(mutation-chords) a change of the chords cancels what was queued", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_true(Chords.on_key(PAUSE_PRESS))
			helpers.assert_true(Chords.set_action("script_altgr_delete", "none"))
			log.run()
			helpers.assert_eq(log.executed, {})
			helpers.assert_true(log.has("info: Script chord 'script_altgr_enter' no longer runs "
				.. "'script_pause_toggle' — nothing done."), "the taken chord says why nothing happened")
		end)
	end)
end)
