--- tests/support/platform/input/keyboard_hook/keyboard_hook_dispatch_engine.lua

--- ==============================================================================
--- MODULE: Scripted Tap-Hold Engine For The Hook's Dispatch Tests
--- DESCRIPTION:
--- An engine with the ports the hook calls, whose answers the test chooses. Its
--- journal helpers build the ordered steps a key combination hands to the hook,
--- each on the genuine buffered press the hook issued, and record in `calls`
--- every acknowledgement the hook gave.
--- ==============================================================================

local M = {}

--- Builds an engine. `answers` holds optional functions per port, each called
--- with the engine and the port's own arguments.
--- @param answers table { process?, tick?, release_all?, end_delivery?, ... }
--- @param fields table|nil Extra fields (has_combinations = false for a plain engine).
--- @return table engine `engine.calls` lists the hook's calls in order.
function M.new(answers, fields)
	local engine = { has_combinations = true, calls = {}, answers = answers or {} }
	local defaults = {
		process = function() return nil end,
		tick = function() return {} end,
		release_all = function() return {} end,
		ack_retirement = function() return true end,
		activate = function() return true end,
		activity = function() end,
		handles = function() return false end,
		begin_delivery = function() return {} end,
		end_delivery = function() return true end,
		output_holder = function(_, row) return row.holder end,
	}
	for name, default in pairs(defaults) do
		engine[name] = function(self, ...)
			self.calls[#self.calls + 1] = name
			return (self.answers[name] or default)(self, ...)
		end
	end
	for name, value in pairs(fields or {}) do
		if value == false and name ~= "has_combinations" then value = nil end
		engine[name] = value
	end
	return engine
end

--- Answers of an engine that still holds `rows` until their release is
--- acknowledged.
--- @param rows table The key-ups it owes.
--- @param acknowledged table Receives each acknowledgement.
--- @return table answers
function M.holding(rows, acknowledged)
	local settled = false
	return {
		release_all = function() return settled and {} or rows end,
		ack_retirement = function(_, accepted, released)
			if #released > 0 then acknowledged[#acknowledged + 1] = accepted end
			settled = settled or accepted
			return accepted
		end,
	}
end

--- Whether the hook called one port, and how often.
--- @param engine table
--- @param name string
--- @return integer
function M.count(engine, name)
	local count = 0
	for _, call in ipairs(engine.calls) do if call == name then count = count + 1 end end
	return count
end

--- One journal step that every hook acknowledgement satisfies. `log` receives
--- the hook's calls; `fields` replaces any of the step's own.
--- @param token table The hook's buffered press.
--- @param log table
--- @param fields table|nil
--- @return table step
function M.step(token, log, fields)
	local step = { buffered = token, rows = {} }
	local function note(text) log[#log + 1] = text end
	step.ack = function(accepted) note("ack " .. tostring(accepted)); return true end
	step.admit = function(source) note("admit " .. source.source); return true end
	step.fresh = function() note("fresh"); return true end
	step.delivery_current = function() return true end
	step.run = function(callback, source)
		note("run " .. source.source)
		callback(step.tap, step.binding)
		return true
	end
	step.restore = function(source) note("restore " .. source.source); return {} end
	step.finish = function(source) note("finish " .. source.source); return true end
	for name, value in pairs(fields or {}) do step[name] = value end
	return step
end

--- The `process` answer of an engine whose press of `code` runs `action` as a
--- combination's.
--- @param code integer
--- @param action string
--- @return function process
function M.asking(code, action)
	return function(_, pressed, value)
		if pressed ~= code or value ~= 1 then return {} end
		local frame = M.step(nil, {}, { fresh = false, run = function(callback) return callback(action, "pair") end })
		frame.owned = true
		return {}, action, "pair", frame
	end
end

--- Restoration rows as an engine returns them, with their own acknowledgement.
--- @param rows table
--- @param log table
--- @param fields table|nil Replaces the frame's fields.
--- @return function restore
function M.restoring(rows, log, fields)
	return function()
		local frame = { delivery_current = function() return true end,
			ack = function(accepted) log[#log + 1] = "restored " .. tostring(accepted); return true end }
		for name, value in pairs(fields or {}) do frame[name] = value end
		return rows, frame
	end
end

--- A frame that hands `steps` over one at a time, then says it is done.
--- @param steps table
--- @param fields table|nil { abort?, replay?, last? } `last` replaces "done".
--- @return table frame
function M.journal(steps, fields)
	local frame = { owned = true, handed = 0 }
	frame.next = function()
		frame.handed = frame.handed + 1
		local step = steps[frame.handed]
		if step == nil then return nil, frame.last or "done" end
		return step
	end
	for name, value in pairs(fields or {}) do frame[name] = value end
	return frame
end

--- An engine whose first press of `code` is buffered, then answered by `build`.
--- @param code integer
--- @param build function (token, engine) -> rows, tap, binding, frame
--- @param answers table|nil Other ports' answers.
--- @return table engine
function M.buffering(code, build, answers)
	answers = answers or {}
	local token
	answers.process = function(engine, pressed, value, at_ms)
		if pressed ~= code or value ~= 1 or token then return nil end
		token = assert(package.loaded["platform.input.keyboard_hook"].capture_buffered_input(engine, pressed, at_ms),
			"the hook issued no buffered press")
		return build(token, engine)
	end
	return M.new(answers)
end

return M
