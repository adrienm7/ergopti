--- tests/support/diagnostics/field_run_world.lua

--- ==============================================================================
--- MODULE: Field Run World (Linux diagnostics)
--- DESCRIPTION:
--- The shipped declaration and an in-memory world of files, timers and check
--- doubles for one field run session.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Reader = require("core.fs.engine.regular_file_reader")
local FieldRun = require("diagnostics.engine.field_run.field_run")
local helpers = require("tests.helpers")

local M = {}

M.FOLDER = "/run/fr"

local function read_json(path)
	return Json.decode(assert(Reader.read_source(path), path))
end

function M.shared_root() return helpers.driver_root() .. "/../_shared" end
function M.protocol() return read_json(M.shared_root() .. "/" .. FieldRun.PROTOCOL_PATH) end
function M.linux_steps() return read_json(helpers.driver_root() .. "/diagnostics/data/field_run_steps.json") end
function M.shipped() return FieldRun.load(M.shared_root(), helpers.driver_root()) end

function M.world(options)
	options = options or {}
	local w = { files = options.files or {}, dirs = {}, timers = {}, now = 0, config = "a", cancelled = {}, removed = {},
		lines = {} }
	local next_id = 0
	w.ports = {
		read = function(path) return w.files[path] end,
		write = function(path, text)
			if w.refuse_write and path:find(w.refuse_write, 1, true) then return false end
			w.files[path] = text
			return true
		end,
		remove = function(path) w.removed[#w.removed + 1] = path; w.files[path] = nil; return true end,
		exists = function(path) return w.files[path] ~= nil or w.dirs[path] == true end,
		make_dir = function(path) w.dirs[path] = true; return true end,
		watch = function(_, on_change)
			w.on_change = on_change
			return { close = function()
				if w.close_raises then error("close raised", 0) end
				return not w.close_refused
			end }
		end,
		after = function(ms, fn)
			next_id = next_id + 1
			local handle = { id = next_id, at = w.now + ms, ms = ms, fn = fn }
			w.timers[handle] = true
			return handle
		end,
		cancel = function(handle) w.cancelled[#w.cancelled + 1] = handle; w.timers[handle] = nil end,
		now_ms = function() return w.now end,
		iso_now = function() return "T" end,
		config_bytes = function() return w.config end,
		reload = function() return true end,
		run_check = options.run_check or function(check, on_result)
			on_result({ check = check, passed = true, steps = {} })
			return true
		end,
	}
	function w.flush(advance)
		w.now = w.now + (advance or 0)
		while true do
			local due
			for handle in pairs(w.timers) do
				if handle.at <= w.now and (due == nil or handle.id < due.id) then due = handle end
			end
			if not due then return end
			w.timers[due] = nil
			due.fn()
		end
	end
	function w.pending()
		local count = 0
		for _ in pairs(w.timers) do count = count + 1 end
		return count
	end
	function w.request(steps, deadline, id)
		w.files[M.FOLDER .. "/request.json"] = Json.encode({ schema = 1, request_id = id or "r", steps = steps,
			deadline_seconds = deadline })
		w.on_change("request.json")
		w.flush()
	end
	function w.json(name) return w.files[M.FOLDER .. "/" .. name] and Json.decode(w.files[M.FOLDER .. "/" .. name]) end
	return w
end

function M.started(options)
	local w = M.world(options)
	local session = FieldRun.new({ spec = M.shipped(), folder = M.FOLDER, pid = 1, ports = w.ports })
	session:start()
	return session, w
end

--- A resume file of the timed reload, with `change` applied over its fields.
--- @param change table
--- @return string
function M.resume_file(change)
	local resume = { schema = 1, request_id = "r", index = 1, step = "driver_reload", steps = { "driver_reload" },
		deadline_seconds = 100, started_at = "s", elapsed_ms = 0, verdicts = {}, order = Json.array({}),
		codes = Json.array({}) }
	for key, value in pairs(change) do resume[key] = value end
	return Json.encode(resume)
end

return M
