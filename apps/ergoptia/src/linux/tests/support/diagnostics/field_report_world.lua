--- tests/support/diagnostics/field_report_world.lua

--- ==============================================================================
--- MODULE: In-App Field Report World (Linux)
--- DESCRIPTION:
--- A one-step field session with recording native services, and the real report
--- window loaded over a recording logger.
--- ==============================================================================

local Doubles = require("tests.support.diagnostics.module_doubles")

local M = {}

local MODULE = "diagnostics.ui.field_check.field_report"

local function with_report(extra, body)
	local logger, lines = Doubles.logger()
	local doubles = { ["core.logger.engine.shim"] = logger }
	for name, value in pairs(extra or {}) do doubles[name] = value end
	Doubles.with(doubles, { MODULE }, function()
		local Ui = require(MODULE)
		body(Ui, lines)
	end)
end

--- A session with one step; `world.observer` receives the run's events.
local function make_world(change)
	local world = { notes = {}, dialogs = {}, deferred = {}, js = {}, hidden = 0, shown = 0, copies = {}, opened = {} }
	local session = { cancelled = 0, spec = { files = { accepted = "accepted.json", done = "done.json" } },
		ports = { read = function() return nil end, write = function() return true end } }
	function session:submit_in_app(observer)
		world.observer = observer
		return { request_id = "app-1", dir = "/fr", steps = { { id = "field_network" } }, not_run = {} }
	end
	function session:cancel_in_app()
		self.cancelled = self.cancelled + 1
		return true
	end
	world.session = session
	world.services = {
		translate = function(key) return "[" .. key .. "]" end,
		notify = function(message) world.notes[#world.notes + 1] = message end,
		dialog = function(...)
			world.dialogs[#world.dialogs + 1] = { ... }
			return world.answer
		end,
		copy = function(text) world.copies[#world.copies + 1] = text; return world.copy_answer end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		session = function() return session end,
		coverage = function() return { points = {} } end,
		locale = function() return "fr" end,
		window = {
			show = function(app, locale) world.shown = world.shown + 1; world.show_args = { app, locale }; return world.windowed ~= false end,
			hide = function(app) world.hidden = world.hidden + 1; world.hid = app; return true end,
			bring_to_front = function() return world.front ~= false end,
			eval_js = function(_, js) world.js[#world.js + 1] = js; return true end,
		},
		open_folder = function(dir, done)
			world.opened[#world.opened + 1] = dir
			world.open_done = done
			if world.open_refused then return nil end
			return {}
		end,
		issue = function(line, text, done) world.issued = { line, text }; world.issue_done = done end,
	}
	for key, value in pairs(change or {}) do world[key] = value end
	return world
end

local function finish(world, interrupted)
	world.observer.finished({ request_id = "app-1", interrupted = interrupted == true }, "/fr")
end

local function last_message(world)
	local Json = require("core.text.engine.json")
	return Json.decode(world.js[#world.js]:match("receiveFieldReport%((.*)%)$"))
end

--- A world whose last run was interrupted, over a translator that marks each key.
local function interrupted(run, known)
	local world = make_world({ answer = false })
	world.services.translate = function(key)
		if key == "field_report.interrupted.body" then return "{1}/{2} {3} | {4} | {5}" end
		if key == known then return "KNOWN" end
		if key == "field_report.interrupted.cause.unknown" then return "UNKNOWN" end
		if key == "field_report.interrupted.no_step" then return "NOSTEP" end
		if key:find("^field_report%.interrupted%.cause%.") then return key end
		return "[" .. key .. "]"
	end
	world.services.interrupted_run = function() return run end
	return world
end

M.with_report = with_report
M.make_world = make_world
M.finish = finish
M.last_message = last_message
M.interrupted = interrupted

return M
