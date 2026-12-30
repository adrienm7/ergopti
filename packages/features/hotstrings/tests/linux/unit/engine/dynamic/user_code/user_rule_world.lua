--- tests/unit/hotstrings/engine/dynamic/user_code/user_rule_world.lua

--- ==============================================================================
--- MODULE: Scripted Native World For Programmable Rules
--- DESCRIPTION:
--- A programmable-rule owner over native ports whose every answer a case sets.
--- ==============================================================================

local Core = require("hotstrings.engine.dynamic.user_code_core")

local M = {}

local function answer(mode, message)
	if mode == "error" then error(message) end
	if mode == "false" then return false end
	if mode == "yes" then return "yes" end
	return true
end

local function invoke(w)
	return function(_, context, done)
		if w.invoke == "error" then error("invoke") end
		if w.invoke == "text" then return "x" end
		w.context, w.done = context, done
		local operation = {
			start = function()
				w.started = w.started + 1
				return answer(w.start, "start")
			end,
			cancel = function()
				w.cancels = w.cancels + 1
				return w.cancel_answer
			end,
		}
		if w.invoke == "no_start" then operation.start, w.done = nil, nil end
		if w.invoke == "no_cancel" then operation.cancel, w.done = nil, nil end
		if w.invoke == "invalidate" then w.owner.invalidate("t") end
		return operation
	end
end

--- @param extra table|nil Extra ports: publication_current, publication_cached, retire.
--- @return table world
function M.new(extra)
	local w = { current = true, started = 0, cancels = 0, cancel_answer = true, reports = {}, retired = {},
		committed = {} }
	local ports = {
		capture = function()
			if w.capture == "error" then error("capture") end
			if w.capture == "nil" then return nil end
			if w.capture == "false" then return false end
			if w.capture == "invalidate" then w.owner.invalidate("t") end
			return "native capture"
		end,
		current = function(capture, source)
			w.asked = { capture, source }
			if w.current == "error" then error("current") end
			return w.current
		end,
		invoke = invoke(w),
		commit = function(result, capture, rule, publication)
			w.committed[#w.committed + 1] = { result = result, capture = capture, rule = rule,
				publication = publication }
			if w.on_commit then w.on_commit() end
			return answer(w.commit, "commit"), w.receipt
		end,
		report = function(kind, id)
			w.reports[#w.reports + 1] = kind .. " " .. tostring(id)
			if w.on_report then w.on_report() end
			return true
		end,
		retire = function(_, _, reason)
			w.retired[#w.retired + 1] = reason
			return w.retire_answer == nil or w.retire_answer
		end,
	}
	for key, value in pairs(extra or {}) do ports[key] = value end
	w.owner = Core.new(ports)
	function w.reload()
		return w.owner.reload({ { id = "a", suffix = "@c", preview = "A", callback = print } },
			{ path = "/p", present = true, content = "c" })
	end
	return w
end

--- A world whose source is published and enabled.
function M.ready(extra)
	local w = M.new(extra)
	assert(w.reload() and w.owner.set_enabled(true))
	return w
end

return M
