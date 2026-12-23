--- hotstrings/engine/template/executor.lua

--- ==============================================================================
--- MODULE: Template Executor (macOS)
--- DESCRIPTION:
--- Runs a `template = true` hotstring entry: refuses it in a secure field,
--- fetches the values it needs under one deadline, renders it with the shared
--- engine and executes the operation list (`text`, `key`, `wait`, `paste`,
--- `notify`, `beep`, `open`, `workflow`, `cursor`) through the driver's own
--- output path. The expander (hotstrings/engine/expander/expander.lua) calls
--- `resolve` before it touches the screen and `begin` once the render succeeded;
--- packages/features/hotstrings/docs/hotstring-templates.md, "The operation executor contract", is the
--- specification.
---
--- FEATURES & RATIONALE:
--- 1. Order of events: secure-field gate, prefetch, render, and only then the
---    trigger is erased and the operations run, so a refusal leaves the trigger
---    exactly as typed.
--- 2. One transaction for the head: the leading text, key and paste operations
---    are tokens of one `emit_tokens` call, inside the replacement transaction
---    that erased the trigger, so they carry the driver's synthetic-input
---    provenance and its clipboard restore rules. What follows a `wait`, or an
---    effect (`notify`, `beep`, `open`, `workflow`), runs on timers that never
---    block the input loop.
--- 3. Cancellation: a physical key, a pause, a reload or a focus change stops
---    the remaining operations (`hooks.current`), logs one WARNING and persists
---    no counter.
--- 4. Privacy: only variable names and lengths reach the log, never a value.
--- 5. A refusal is visible: one WARNING and the translated
---    `hotstring_template.refusal.*` notice naming the variable, as on Windows
---    and Linux, so an empty clipboard never looks like a dead hotstring.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local Draws = require("hotstrings.engine.template.draws")
local Template = require("hotstrings.engine.template")

local M = {}

local LOG = "hotstrings.template.executor"

--- The operation kinds, in the order their field is looked up.
local KINDS = { "text", "key", "paste", "cursor", "wait", "notify", "beep", "open", "workflow" }

--- The operation kinds that type or press: they form one emission batch.
local TYPED = { text = true, key = true, paste = true, cursor = true }

--- The kind of one rendered operation.
--- @param op table
--- @return string kind
local function kind_of(op)
	for _, kind in ipairs(KINDS) do
		if op[kind] ~= nil then return kind end
	end
	error("a rendered template operation has no known kind", 0)
end




-- =============================================
-- =============================================
-- ======= 1/ Load-time admission ==============
-- =============================================
-- =============================================

--- Finds a key the macOS driver cannot press in a compiled template.
--- @param nodes table The `nodes` of a compiled template.
--- @param keys table The key resolver (hotstrings/engine/template/keys.lua).
--- @return string|nil name The first unsupported key id.
local function unsupported_key(nodes, keys)
	for _, node in ipairs(nodes) do
		if node.t == "var" and node.name == "key" and not keys.supported(node.chord.key) then
			return node.chord.key
		elseif node.t == "repeat" then
			local found = unsupported_key(node.body, keys)
			if found then return found end
		elseif node.t == "if" then
			local found = unsupported_key(node.yes, keys) or unsupported_key(node.no, keys)
			if found then return found end
		end
	end
	return nil
end

--- Checks a compiled template against what macOS can press, when the entry loads.
--- @param compiled table A successful `engine.compile` result.
--- @param keys table The key resolver.
--- @return boolean admitted
--- @return table|nil refusal { reason = "unsupported_key", name }
function M.admit(compiled, keys)
	local name = unsupported_key(compiled.nodes, keys)
	if name then return false, { reason = "unsupported_key", name = name } end
	return true
end





-- =============================================
-- =============================================
-- ======= 2/ Executor =========================
-- =============================================
-- =============================================

--- Builds an executor over its collaborators.
--- @param deps table {
---   engine = a template engine (hotstrings.engine.template.new),
---   providers = hotstrings/engine/template/providers instance,
---   keys = hotstrings/engine/template/keys instance,
---   counters = hotstrings/engine/template/counters store,
---   timer = { after = fn(seconds, fn) -> handle, committed; cancel = fn(handle) },
---   emit_tokens = fn(tokens) -> count, echo, logical, order_delay (the keymap emitter),
---   caret_steps = fn(text) -> integer (user-perceived characters),
---   desktop = { notify, beep, open_url, run_workflow, uuid },
---   clock = { now = fn() -> { year, month, day, hour, min, sec }, time = fn() -> integer },
---   language = fn() -> string (the driver language code, whose dates and numbers are typed),
---   random = fn(min, max) -> integer,
---   secure_random = fn(min, max) -> integer|nil (the system's cryptographic generator),
---   secure_field = fn() -> boolean|nil (true: a password field has the focus),
---   deadline_sec = number (the one prefetch deadline),
---   translate = fn(key) -> string (the driver's i18n lookup),
---   notice = fn(text) (the warning notification a refusal shows) }
--- @return table executor
function M.new(deps)
	assert(type(deps.translate) == "function", "the template executor needs a translate function")
	assert(type(deps.notice) == "function", "the template executor needs a notice function")
	local executor = {}
	local active = {}

	--- Classifies a requirement list.
	--- @param compiled table
	--- @return table requirements
	--- @return boolean deferred True when a provider needs a timer turn.
	local function classify(compiled)
		local requirements = deps.engine.requirements(compiled)
		for _, requirement in ipairs(requirements) do
			if deps.providers.is_deferred(requirement.name) then return requirements, true end
		end
		return requirements, false
	end

	--- Whether resolving needs a timer turn (the trigger is typed back first).
	--- @param compiled table
	--- @return boolean
	function executor.is_deferred(compiled)
		local _, deferred = classify(compiled)
		return deferred
	end

	--- Whether the rendered output may carry text read from the desktop or a drawn
	--- password: such an expansion is private for the logs, the statistics and the
	--- AI context.
	--- @param compiled table
	--- @return boolean
	function executor.is_private(compiled)
		return deps.engine.is_secret(compiled) or #deps.engine.requirements(compiled) > 0
	end

	--- Logs one refusal (reason and variable name only), shows its translated
	--- notice and answers it.
	local function refuse(on_done, reason, name)
		Logger.warn(LOG, "A template hotstring was refused: %s%s.", reason, name and (" (" .. name .. ")") or "")
		local text = deps.translate("hotstring_template.refusal." .. reason)
		deps.notice((text:gsub("%%1", function() return name or "" end)))
		on_done({ ok = false, reason = reason, name = name })
	end

	--- Refuses an entry that cannot be typed, as a refused value does.
	--- @param reason string
	--- @param name string|nil
	--- @return boolean false
	function executor.refuse(reason, name)
		refuse(function() end, reason, name)
		return false
	end

	--- What a template is rendered with, over the fetched values.
	local function env_of(values)
		return {
			os = "macos",
			now = deps.clock.now(),
			timestamp = deps.clock.time(),
			lang = deps.language(),
			provider = Template.values_provider(values),
			uuid = deps.desktop.uuid,
			random = deps.random,
			secure_random = deps.secure_random,
			counter = deps.counters.next_value,
		}
	end

	--- The lines that show the results of an entry before one is chosen. A preview reads
	--- only values already in memory, which answer at once.
	--- @param compiled table A compiled entry with several results.
	--- @return table lines
	function executor.lines(compiled)
		return Draws.lines(deps.engine, compiled, function(result)
			local values = {}
			for _, requirement in ipairs(deps.engine.preview_requirements(result)) do
				local key = Template.provider_key(requirement.name, requirement.argument)
				values[key] = { reason = "unavailable" }
				deps.providers.fetch(requirement.name, requirement.argument, function(value, reason)
					values[key] = { value = value, reason = reason }
				end)
			end
			return env_of(values)
		end)
	end

	--- Renders with the fetched values.
	local function render(compiled, values, on_done)
		local result = deps.engine.render(compiled, env_of(values))
		if not result.ok then return refuse(on_done, result.reason, result.name) end
		on_done(result)
	end

	--- Resolves a compiled template to its operation list. `on_done(result)` is called exactly once:
	--- inside this call when no provider is deferred, otherwise from a timer turn.
	--- @param compiled table
	--- @param on_done function fn({ ok = true, ops, commits } | { ok = false, reason, name })
	--- @return function cancel Stops the prefetch; `on_done` is then never called.
	function executor.resolve(compiled, on_done)
		if deps.secure_field() == true then
			refuse(on_done, Template.PROVIDER_REFUSALS.secure_field)
			return function() end
		end
		local requirements, deferred = classify(compiled)
		local values = {}
		local finished, cancelled = false, false
		local pending_cancel, deadline_handle = nil, nil

		local function finish()
			if finished then return end
			finished = true
			if deadline_handle then pcall(deps.timer.cancel, deadline_handle) end
			if not cancelled then render(compiled, values, on_done) end
		end

		local function cancel()
			cancelled = true
			if pending_cancel then pcall(pending_cancel) end
			if deadline_handle then pcall(deps.timer.cancel, deadline_handle) end
			finished = true
		end

		local function fetch_from(index)
			if finished then return end
			if index > #requirements then return finish() end
			local requirement = requirements[index]
			local key = Template.provider_key(requirement.name, requirement.argument)
			local settled = false
			local function done(value, reason)
				if settled or finished then return end
				settled = true
				pending_cancel = nil
				if value == nil then
					values[key] = { reason = reason or "unavailable" }
					Logger.debug(LOG, "Template value %s: refused (%s).", requirement.name, tostring(reason))
				else
					values[key] = { value = value }
					Logger.debug(LOG, "Template value %s: %d character(s).", requirement.name, utf8.len(value) or #value)
				end
				fetch_from(index + 1)
			end
			local stop = deps.providers.fetch(requirement.name, requirement.argument, done)
			if not settled then pending_cancel = stop end
		end

		if not deferred then
			fetch_from(1)
			assert(finished, "an immediate template provider did not answer at once")
			return cancel
		end

		local armed, committed = deps.timer.after(deps.deadline_sec, function()
			if finished then return end
			for _, requirement in ipairs(requirements) do
				local key = Template.provider_key(requirement.name, requirement.argument)
				if values[key] == nil then
					values[key] = { reason = "unavailable" }
					Logger.warn(LOG, "A template value did not arrive before the deadline: %s.", requirement.name)
				end
			end
			if pending_cancel then pcall(pending_cancel) end
			finish()
		end)
		if type(armed) ~= "table" or committed ~= true then
			finished = true
			refuse(on_done, Template.PROVIDER_REFUSALS.cancelled)
			return function() end
		end
		deadline_handle = armed
		local first = deps.timer.after(0, function() fetch_from(1) end)
		if type(first) ~= "table" then
			cancel()
			refuse(on_done, Template.PROVIDER_REFUSALS.cancelled)
		end
		return cancel
	end

	--- Builds the emission tokens of one batch of typed operations.
	local function batch_tokens(ops, first, last)
		local tokens = {}
		for index = first, last do
			local op = ops[index]
			if op.text then
				tokens[#tokens + 1] = { kind = "text", value = op.text }
			elseif op.paste then
				tokens[#tokens + 1] = { kind = "text", value = op.paste, paste = true }
			elseif op.key then
				local resolved = assert(deps.keys.resolve(op.key))
				if op.line_break then
					tokens[#tokens + 1] = { kind = "key", value = resolved.key }
				elseif #resolved.modifiers == 0 then
					-- `{key:enter}` presses the key even where a line break would not.
					tokens[#tokens + 1] = { kind = "key", value = resolved.key, pressed = true }
				else
					tokens[#tokens + 1] = { kind = "chord", modifiers = resolved.modifiers, value = resolved.key }
				end
			else
				for _ = 1, deps.caret_steps(op.after) do tokens[#tokens + 1] = { kind = "key", value = "left" } end
			end
		end
		return tokens
	end

	--- Runs one effect operation.
	--- @return boolean ok
	local function run_effect(op)
		if op.notify then return deps.desktop.notify(op.notify) == true end
		if op.beep then return deps.desktop.beep() == true end
		if op.open then return deps.desktop.open_url(op.open) == true end
		return deps.desktop.run_workflow(op.workflow) == true
	end

	--- Prepares the execution of a rendered operation list.
	--- @param result table A successful `resolve` result.
	--- @param hooks table { current = fn() -> boolean, reason }: whether the expansion is still wanted;
	---   `finished = fn(completed, reason)` called once when the sequence ends.
	--- @return table execution { emit, settled, abandon }
	function executor.begin(result, hooks)
		local ops = result.ops
		local head_end = 0
		while head_end < #ops and TYPED[kind_of(ops[head_end + 1])] do head_end = head_end + 1 end
		local state = { index = head_end + 1, fence = 0, timer = nil, ended = false }
		local execution = {}

		local function conclude(completed, reason, detail)
			if state.ended then return end
			state.ended = true
			active[state] = nil
			if completed then
				deps.counters.commit(result.commits)
				Logger.done(LOG, "A template hotstring ran %d operation(s).", #ops)
			elseif reason == "failed" then
				Logger.error(LOG, "A template hotstring stopped at operation %d of %d: %s.", state.index, #ops, detail)
			else
				Logger.warn(LOG, "A template hotstring was cancelled after %d of %d operation(s): %s.",
					math.max(state.index - 1, 0), #ops, reason)
			end
			hooks.finished(completed, reason)
		end

		local function fail(detail) conclude(false, "failed", tostring(detail)) end

		local step
		local function schedule(delay)
			local handle, committed = deps.timer.after(delay, function()
				state.timer = nil
				step()
			end)
			if type(handle) ~= "table" or committed ~= true then return fail("the timer was refused") end
			state.timer = handle
		end

		step = function()
			if state.ended then return end
			local still, why = hooks.current()
			if not still then return conclude(false, why or "cancelled") end
			while state.index <= #ops do
				if state.fence > 0 then
					local delay = state.fence
					state.fence = 0
					return schedule(delay)
				end
				local op = ops[state.index]
				local kind = kind_of(op)
				if kind == "wait" then
					state.fence = op.wait / 1000
					state.index = state.index + 1
				elseif TYPED[kind] then
					local last = state.index
					while last < #ops and TYPED[kind_of(ops[last + 1])] do last = last + 1 end
					local emitted = table.pack(pcall(deps.emit_tokens, batch_tokens(ops, state.index, last)))
					if not emitted[1] then return fail(emitted[2]) end
					state.fence = type(emitted[5]) == "number" and emitted[5] or 0
					state.index = last + 1
				else
					if not run_effect(op) then return fail("the " .. kind .. " operation was refused") end
					state.index = state.index + 1
				end
			end
			conclude(true)
		end

		--- Emits the head inside the replacement transaction that erased the trigger.
		--- @return number count
		--- @return string echo
		--- @return string logical
		--- @return number order_delay
		function execution.emit()
			if head_end == 0 then return 0, "", "", 0 end
			local count, echo, logical, order_delay = deps.emit_tokens(batch_tokens(ops, 1, head_end))
			state.fence = type(order_delay) == "number" and order_delay or 0
			return count, echo, logical, order_delay
		end

		--- Starts the rest of the sequence once the replacement transaction committed. The first
		--- step always runs on a timer turn, after the ordering fence of the head, so the counters
		--- file is never written inside the key callback.
		function execution.settled()
			active[state] = execution
			local delay = state.index <= #ops and state.fence or 0
			state.fence = 0
			schedule(delay)
		end

		--- Drops the execution when the replacement transaction failed.
		function execution.abandon()
			state.ended = true
			hooks.finished(false, "replacement_failed")
		end

		function execution.cancel(reason)
			if state.timer then pcall(deps.timer.cancel, state.timer) end
			state.timer = nil
			conclude(false, reason or "cancelled")
		end

		return execution
	end

	--- Cancels every running sequence (the driver stops or pauses).
	--- @param reason string
	function executor.stop(reason)
		for _, execution in pairs(active) do execution.cancel(reason) end
	end

	return executor
end

return M
