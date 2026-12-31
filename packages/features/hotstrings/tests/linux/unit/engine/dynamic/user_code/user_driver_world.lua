--- tests/unit/hotstrings/engine/dynamic/user_code/user_driver_world.lua

--- ==============================================================================
--- MODULE: Scripted Driver Ports For Programmable Rules
--- DESCRIPTION:
--- The shared driver lifecycle over an in-memory source and a native owner
--- whose answers a case sets.
--- ==============================================================================

local Driver = require("hotstrings.engine.dynamic.user_code_driver")

local M = {}

M.SOURCE = 'return function() return { { id = "a", suffix = "@c", preview = "A", '
	.. 'callback = function() return "t" end } } end'

local function binding(w)
	return function()
		return {
			capture = function(_, seconds) w.captured_seconds = seconds; return { id = 1 } end,
			current = function() return w.native_current end,
			publication_current = function() return w.publication_current end,
			publication_cached = function()
				return w.publication_cached
			end,
			invoke = function(rule, context, done)
				return {
					start = function()
						if w.hold then
							w.done = done
						else
							local ok, result = pcall(rule.callback, context)
							if ok then done(result) else done(nil, "callback-error") end
						end
						return true
					end,
					cancel = function() return w.cancel_answer end,
				}
			end,
			retire = function(_, _, reason) w.retired = reason; return true end,
			commit = function(_, _, _, publication)
				w.publication = publication
				return w.commit_answer, w.receipt
			end,
		}
	end
end

--- @param extra table|nil Extra or replaced ports.
--- @return table world
function M.new(extra)
	local w = { warns = {}, errors = {}, notified = {}, native = {}, dir = "/owned",
		native_current = true, publication_current = true, publication_cached = true, commit_answer = true,
		cancel_answer = true }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "done", "trace" }) do logger[level] = function() end end
	logger.warn = function(_, fmt, ...) w.warns[#w.warns + 1] = string.format(fmt, ...) end
	logger.error = function(_, fmt, ...) w.errors[#w.errors + 1] = string.format(fmt, ...) end
	w.ports = {
		logger = logger, log = "TEST", platform = "testos",
		read = function()
			if w.on_read then w.on_read() end
			if w.status then return w.source, w.status end
			if w.source == nil then return nil, "absent" end
			return w.source, "ok"
		end,
		write = function(_, text) w.source = text; return true end,
		config_dir = function() return w.dir end,
		translate = function(key) return "T:" .. key end,
		notify = function(text, severity)
			w.notified[#w.notified + 1] = { text = text, severity = severity }
			return true
		end,
		default_time_seconds = function() return 0.5 end,
		native_binding = binding(w),
	}
	for key, value in pairs(extra or {}) do w.ports[key] = value end
	w.module = Driver.new(w.ports)
	return w
end

--- A started world with the source published and enabled.
--- @param extra table|nil Extra or replaced ports.
--- @param source string|nil The personal source, one rule typing `t` after `@c` by default.
--- @return table world
function M.ready(extra, source)
	local w = M.new(extra)
	w.source = source or M.SOURCE
	w.module.start(w.native)
	assert(w.module.set_enabled(true))
	return w
end

return M
