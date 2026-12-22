--- hotstrings/engine/template/executor.lua

--- ==============================================================================
--- MODULE: Template Operation Executor (Linux)
--- DESCRIPTION:
--- Executes the ordered operation list the shared renderer returns for a
--- hotstring output template (packages/features/hotstrings/docs/hotstring-templates.md, "The
--- operation executor contract"): erases the trigger, then performs `text`,
--- `key`, `paste`, `cursor`, `notify`, `beep`, `open`, `workflow` and `wait` in
--- order.
---
--- FEATURES & RATIONALE:
--- 1. Every operation that reaches the application (text, chords, pastes, the
---    cursor steps, the replayed terminator) runs inside the injector's output
---    transaction. A side operation (notice, beep, browser, workflow) or a wait
---    ends the transaction before it, so the order is exactly the template's.
--- 2. A `wait` never blocks the input loop: the rest of the template resumes on
---    a timer. Keys typed meanwhile follow the daemon's normal path, and the
---    resumed segment is held to the destination the expansion started in, so a
---    focus change cancels it instead of typing into another window.
--- 3. A failure stops the sequence, logs the failing operation index and
---    persists nothing; what was typed stays typed. Counters are committed only
---    after the last operation succeeded.
--- 4. The sink (the injector, the notifier, the timer, the workflow runner) is
---    injected: the suite drives every operation against a recording fake.
--- 5. Nothing here logs a value: kinds, indexes and counts only.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "hotstrings.engine.template.executor"

--- The operation kinds the renderer produces, which the executor must know.
local KINDS = { "text", "key", "wait", "paste", "notify", "beep", "open", "workflow", "cursor" }

--- The key an operation is, or nil for a malformed one.
--- @param op table
--- @return string|nil kind
local function kind_of(op)
	for _, kind in ipairs(KINDS) do
		if op[kind] ~= nil then return kind end
	end
	return nil
end

--- Whether a result of the injector is a success.
--- @param result any
--- @return boolean
local function succeeded(result)
	return type(result) == "table" and result.ok == true
end

--- Runs the operations of one rendered template.
--- @param ops table The renderer's operation list.
--- @param options table {
---   backspace_count = integer, terminator = string|nil, publication = table|nil,
---   commits = table, sink = { inject, notify, beep, open, workflow, after, chord, caret_steps },
---   cancelled = function|nil, on_finished = function(ok, reason) } (see the suite for the sink contract)
--- @return table result { ok = true, pending = boolean } when the first segment ran,
---   or { ok = false, error = string, index = integer }.
function M.run(ops, options)
	local sink = options.sink
	local state = { erased = false, index = 0 }

	--- Ends the run: reports once, whatever the path.
	local function finish(ok, reason)
		if options.on_finished then options.on_finished(ok, reason, state.index) end
	end

	--- Runs the pending atoms of the current segment as one transaction.
	local function flush(atoms)
		if #atoms == 0 and state.erased then return true end
		local erase = state.erased and 0 or options.backspace_count
		local result = sink.inject(erase, atoms, options.publication)
		state.erased = true
		if not succeeded(result) then
			return false, type(result) == "table" and result.error or "output refused"
		end
		return true
	end

	--- Performs ops from `first` on; returns when done, failed, or waiting.
	local step
	step = function(first, atoms)
		local index = first
		while index <= #ops do
			local op = ops[index]
			state.index = index
			local kind = kind_of(op)
			if kind == "text" then
				atoms[#atoms + 1] = { text = op.text }
			elseif kind == "paste" then
				atoms[#atoms + 1] = { paste = op.paste }
			elseif op.line_break then
				atoms[#atoms + 1] = { line_break = true }
			elseif kind == "key" then
				local resolved_ok, chord = pcall(sink.chord, op.key)
				if not resolved_ok then return false, "key " .. tostring(op.key) .. " cannot be pressed" end
				atoms[#atoms + 1] = { chord = chord }
			elseif kind == "cursor" then
				local tail = (op.after or "") .. (options.terminator or "")
				if options.terminator then atoms[#atoms + 1] = { terminator = options.terminator } end
				options.terminator = nil
				local steps = sink.caret_steps(tail)
				if steps > 0 then atoms[#atoms + 1] = { left = steps } end
			else
				-- A side operation or a wait: the text before it lands first.
				local flushed, reason = flush(atoms)
				if not flushed then return false, reason end
				atoms = {}
				if kind == "notify" then
					sink.notify(op.notify)
				elseif kind == "beep" then
					sink.beep()
				elseif kind == "open" then
					if sink.open(op.open) ~= true then return false, "the address could not be opened" end
				elseif kind == "workflow" then
					if sink.workflow(op.workflow) ~= true then return false, "the workflow did not run" end
				elseif kind == "wait" then
					local rest = index + 1
					sink.after(op.wait, function()
						if options.cancelled and options.cancelled() then
							Logger.warn(LOG, "A template was cancelled while waiting (operation %d).", rest - 1)
							finish(false, "cancelled")
							return
						end
						local ok, reason_or_pending = step(rest, {})
						if ok == false then
							Logger.error(LOG, "Template operation %d failed: %s.", state.index, tostring(reason_or_pending))
							finish(false, reason_or_pending)
						elseif ok == true then
							finish(true)
						end
					end)
					return nil
				else
					return false, "unknown operation"
				end
			end
			index = index + 1
		end
		if options.terminator then
			atoms[#atoms + 1] = { terminator = options.terminator }
			options.terminator = nil
		end
		local flushed, reason = flush(atoms)
		if not flushed then return false, reason end
		return true
	end

	local ok, reason = step(1, {})
	if ok == false then
		Logger.error(LOG, "Template operation %d failed: %s.", state.index, tostring(reason))
		finish(false, reason)
		return { ok = false, error = reason, index = state.index }
	elseif ok == true then
		finish(true)
		return { ok = true, pending = false }
	end
	return { ok = true, pending = true }
end

return M
