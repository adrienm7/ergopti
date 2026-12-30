--- _shared/shortcuts/engine/sequences/engine.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Engine
--- DESCRIPTION:
--- Decides the double-tap and chord-sequence shortcuts (ADR 013) for a timed
--- stream of the steps a driver hooks: which key presses are let through,
--- swallowed, replayed or fire an action, when a sequence waits for its next
--- step, and what it can still become (the which-key hints).
---
--- FEATURES & RATIONALE:
--- 1. Pure and tick-driven, like the tap-hold engine: times come in, nothing
---    is read from a clock or the OS, so the shared corpus
---    (_shared/tests/corpus/shortcuts/sequence_vectors.json) decides the same on
---    every driver; the AutoHotkey port and the page script replay it too.
--- 2. No cost for ordinary keys: a driver hooks only the steps first_steps()
---    names (an OS hotkey on Windows and macOS); a driver that sees every key
---    asks is_hooked() first, one table lookup, and calls nothing else.
--- 3. Conflicts are found when the bindings are loaded (check.lua).
--- 4. The double tap is counted by the shared multi-tap counter
---    (keyboard/engine/multi_tap.lua), the one the tap dance uses too.
--- ==============================================================================

local Check = require("shortcuts.engine.sequences.check")
local Grammar = require("shortcuts.engine.sequences.grammar")
local MultiTap = require("keyboard.engine.multi_tap")

local M = {}
M.__index = M

local Data = Grammar.data

--- The problems check() reports and the check itself, the engine's own.
M.REFUSALS, M.WARNINGS, M.check = Check.REFUSALS, Check.WARNINGS, Check.check

local UNKNOWN = {}
for _, value in ipairs(Data.unknown_continuation) do UNKNOWN[value] = true end

--- Raises unless the value is a positive whole number of milliseconds.
local function require_ms(name, value)
	if type(value) ~= "number" or value < 1 or value ~= math.floor(value) then
		error("sequences: " .. name .. " must be a positive whole number of milliseconds, got " .. tostring(value), 3)
	end
end

--- Whether a binding applies in an application.
--- @param scope table A normalized scope.
--- @param app string|nil The lowercased application id, nil when unknown.
local function in_scope(scope, app)
	if scope.mode == "all" then return true end
	local listed = app ~= nil and scope.apps[app] == true
	if scope.mode == "only" then return listed end
	return not listed
end

--- Joins steps into a key for comparisons.
local function joined(steps, last)
	return table.concat(steps, Data.separator, 1, last or #steps)
end

--- Creates an engine.
--- @param opts table { bindings, leader?, slots?, driver?, double_window_ms, step_wait_ms, unknown = "pass"|"report" }.
--- @return table engine
function M.new(opts)
	assert(type(opts) == "table", "sequences: options table required")
	require_ms("double_window_ms", opts.double_window_ms)
	require_ms("step_wait_ms", opts.step_wait_ms)
	if not UNKNOWN[opts.unknown] then error("sequences: unknown continuation must be pass or report, got " .. tostring(opts.unknown), 2) end
	local accepted, problems = M.check(opts.bindings or {}, opts)
	local self = setmetatable({
		step_wait_ms = opts.step_wait_ms,
		unknown = opts.unknown,
		problems_list = problems,
		taps = {},
		root = { children = {}, display = {} },
		first = {},
		released = {},
		counter = MultiTap.new({ window_ms = opts.double_window_ms, max_count = Data.max_taps }),
		deferred = nil,
		due = nil,
		node = nil,
		path = nil,
		deadline = nil,
	}, M)
	for _, binding in ipairs(accepted) do
		local first = binding.steps[1]
		if binding.kind == Grammar.TAPS then
			local list = self.taps[first] or {}
			list[#list + 1] = binding
			self.taps[first] = list
			self.first[first] = self.first[first] or { step = first, taps = true, sequence = false, swallow = false }
			self.first[first].swallow = self.first[first].swallow or binding.swallow
		elseif binding.kind == Grammar.RELEASE then
			-- Read by the session (release_chord.lua): no key of it is hooked.
			local keys = joined(binding.steps)
			self.released[keys] = self.released[keys] or {}
			table.insert(self.released[keys], binding)
		else
			local node = self.root
			for index, step in ipairs(binding.steps) do
				local child = node.children[step]
				if child == nil then
					local display = {}
					for i = 1, index do display[i] = binding.display[i] end
					child = { children = {}, display = display, leaves = {} }
					node.children[step] = child
				end
				child.leaves[#child.leaves + 1] = binding
				node = child
			end
			node.bindings = node.bindings or {}
			node.bindings[#node.bindings + 1] = binding
			self.first[first] = self.first[first] or { step = first, taps = false, sequence = true, swallow = true }
		end
	end
	return self
end

--- The problems found when the bindings were loaded.
function M:problems() return self.problems_list end

--- The pairs of modifier keys bound to their release.
--- @return table pairs Array of { first key, second key }, sorted.
function M:release_pairs()
	local list = {}
	for _, bindings in pairs(self.released) do list[#list + 1] = { bindings[1].steps[1], bindings[1].steps[2] } end
	table.sort(list, function(a, b) return joined(a) < joined(b) end)
	return list
end

--- The steps the driver must hook, sorted by step.
--- @return table Array of { step, taps, sequence, swallow }.
function M:first_steps()
	local list = {}
	for _, entry in pairs(self.first) do list[#list + 1] = { step = entry.step, taps = entry.taps, sequence = entry.sequence, swallow = entry.swallow } end
	table.sort(list, function(a, b) return a.step < b.step end)
	return list
end

--- Whether a step needs the engine at all: false is the ordinary-key fast path.
--- @param step string
function M:is_hooked(step)
	return self.node ~= nil or self.deferred ~= nil or self.due ~= nil or self.first[step] ~= nil
end

--- Whether a sequence waits for its next step.
function M:waiting() return self.node ~= nil end

--- The earliest moment tick() has something to do, nil when idle.
function M:next_deadline()
	local earliest = self.deadline
	for _, waiting in ipairs({ self.deferred or false, self.due or false }) do
		if waiting and (earliest == nil or waiting.deadline < earliest) then earliest = waiting.deadline end
	end
	return earliest
end

--- Resolves the application of a context once.
local function app_of(ctx)
	if ctx == nil then return nil end
	if ctx.resolved_app == nil then
		local app = ctx.app
		if type(app) == "function" then app = app() end
		ctx.resolved_app = type(app) == "string" and app:lower() or false
	end
	return ctx.resolved_app or nil
end

--- The first binding of a list that applies in the context.
local function pick(list, ctx)
	if list == nil then return nil end
	for _, binding in ipairs(list) do
		if in_scope(binding.scope, app_of(ctx)) then return binding end
	end
	return nil
end

--- Whether a trie node leads to a binding that applies in the context.
local function live(node, ctx)
	return node ~= nil and pick(node.leaves, ctx) ~= nil
end

--- Whether a longer sequence than this node's applies in the context. A longer
--- one of another application must not keep a sequence waiting here.
local function continues(node, ctx)
	for _, child in pairs(node.children) do
		if live(child, ctx) then return true end
	end
	return false
end

--- The binding of a pair released together, nil when none applies there.
--- @param keys table { first key, second key }, in the shared order.
--- @param ctx table|nil { app }.
--- @return table|nil binding
function M:release_binding(keys, ctx) return pick(self.released[joined(keys)], ctx) end

--- What a waiting sequence can become in the context, sorted by step.
--- @param ctx table|nil { app }.
--- @return table Array of { step, action?, prefix? } (prefix: the trigger id of a group).
function M:hints(ctx)
	local list = {}
	if self.node == nil then return list end
	for step, child in pairs(self.node.children) do
		if live(child, ctx) then
			local done = pick(child.bindings, ctx)
			if done ~= nil and not continues(child, ctx) then
				list[#list + 1] = { step = step, action = done.action, trigger = done.trigger }
			else
				list[#list + 1] = { step = step, prefix = Data.sequence_kind .. Data.separator .. joined(child.display) }
			end
		end
	end
	table.sort(list, function(a, b) return a.step < b.step end)
	return list
end

--- The steps typed so far in a waiting sequence, as displayed (leader kept).
function M:path_display()
	return self.node and self.node.display or {}
end

--- Ends a waiting sequence.
local function end_sequence(self)
	self.node, self.deadline = nil, nil
end

--- Ends a run of taps with what it reached: the swallowed presses to replay, or
--- the binding of the count reached, held back while a longer run was possible.
--- @param decision table Receives replay, replay_times (past one) and fire.
--- @return table decision
local function end_run(self, decision)
	local deferred, due = self.deferred, self.due
	self.deferred, self.due = nil, nil
	if deferred ~= nil then
		decision.replay = deferred.step
		if deferred.times > 1 then decision.replay_times = deferred.times end
	end
	if due ~= nil then
		self.counter:reset()
		decision.fire = due.binding
	end
	return decision
end

--- Another key, which the engine does not hook, went down.
--- @return table decision { replay?, replay_times?, fire? }: what to run before that key.
function M:interrupt()
	self.counter:interrupt()
	return end_run(self, {})
end

--- Cancels everything (Escape, the feature switched off, a reload).
--- @return table decision { cancelled = "escape", consume = true }.
function M:cancel()
	self.counter:reset()
	self.deferred, self.due = nil, nil
	local was_waiting = self.node ~= nil
	end_sequence(self)
	return { cancelled = "escape", consume = was_waiting }
end

--- Advances time: a sequence past its step timeout ends, and a run of taps past
--- the window ends with what it reached.
--- @param now_ms number
--- @return table|nil decision { cancelled = "timeout" }, { replay = step } and/or { fire = binding }, nil when nothing expired.
function M:tick(now_ms)
	local decision
	if self.deadline ~= nil and now_ms > self.deadline then
		end_sequence(self)
		decision = { cancelled = "timeout" }
	end
	local run = self.deferred or self.due
	if run ~= nil and now_ms > run.deadline then decision = end_run(self, decision or {}) end
	return decision
end

--- The bindings of a step's repeated taps that apply in the context.
--- @return table|nil run { by_count, last, swallow }, nil when none does.
local function live_taps(self, step, ctx)
	local list = self.taps[step]
	if list == nil then return nil end
	local run = { by_count = {}, last = 0, swallow = false }
	for _, binding in ipairs(list) do
		if run.by_count[binding.count] == nil and in_scope(binding.scope, app_of(ctx)) then
			run.by_count[binding.count] = binding
			run.last = math.max(run.last, binding.count)
			run.swallow = run.swallow or binding.swallow
		end
	end
	return run.last > 0 and run or nil
end

--- One tap of a step bound to repeated taps. The longest count bound fires at its
--- press; a shorter one waits for the window, or for another key, since the run
--- may still grow. A count nothing is bound to does nothing by itself.
local function tap(self, run, step, now_ms, decision)
	local held = self.deferred or self.due
	if held ~= nil and held.step ~= step then
		end_run(self, decision)
		self.counter:interrupt()
	end
	local count = self.counter:tap(step, now_ms)
	local binding, deadline = run.by_count[count], now_ms + self.counter.window_ms
	self.due = nil
	if binding ~= nil then
		self.deferred = nil
		decision.consume = true
		if count < run.last then
			self.due = { step = step, binding = binding, deadline = deadline }
		else
			self.counter:reset()
			decision.fire = binding
		end
	elseif run.swallow then
		self.deferred = { step = step, deadline = deadline, times = count }
		decision.consume = true
	end
	return decision
end

--- One press while a sequence waits: the next step, its end, or a cancellation.
local function continue_sequence(self, step, now_ms, ctx, decision)
	if ctx ~= nil and ctx.is_repeat == true then
		decision.consume = true
		return decision
	end
	if step == Data.cancel_key then
		end_sequence(self)
		decision.consume, decision.cancelled = true, "escape"
		return decision
	end
	local child = self.node.children[step]
	if live(child, ctx) then
		local done = pick(child.bindings, ctx)
		decision.consume = true
		if done ~= nil and not continues(child, ctx) then
			end_sequence(self)
			decision.fire = done
		else
			self.node, self.deadline = child, now_ms + self.step_wait_ms
			decision.waiting = true
		end
		return decision
	end
	local path = {}
	for index, shown in ipairs(self.node.display) do path[index] = shown end
	path[#path + 1] = step
	end_sequence(self)
	decision.cancelled, decision.unknown = "unknown", path
	decision.consume = self.unknown == "report"
	return decision
end

--- The autorepeat of a hooked step with no sequence waiting. A held key is no
--- further tap: its run ends with what it reached.
local function held_down(self, step, decision)
	self.counter:repeat_seen(step)
	local held = self.deferred or self.due
	if held ~= nil and held.step == step then end_run(self, decision) end
	decision.consume = self.first[step] ~= nil and self.first[step].sequence == true
	return decision
end

--- Decides one press of a hooked step (or of any key while a sequence waits).
--- @param step string The step pressed (a slot, a lone modifier tap, a key, or the cancel key).
--- @param now_ms number The press's time.
--- @param ctx table|nil { app = string|function, is_repeat = boolean }.
--- @return table decision { consume?, fire?, replay?, replay_times?, waiting?, cancelled?, unknown? }.
function M:press(step, now_ms, ctx)
	local expired = self:tick(now_ms)
	local decision = {}
	if expired ~= nil then
		decision.replay, decision.replay_times, decision.fire = expired.replay, expired.replay_times, expired.fire
	end
	if self.node ~= nil then return continue_sequence(self, step, now_ms, ctx, decision) end
	if ctx ~= nil and ctx.is_repeat == true then return held_down(self, step, decision) end

	local run = live_taps(self, step, ctx)
	if run ~= nil then return tap(self, run, step, now_ms, decision) end

	end_run(self, decision)
	self.counter:interrupt()
	local child = self.root.children[step]
	if live(child, ctx) then
		self.node, self.deadline = child, now_ms + self.step_wait_ms
		decision.consume, decision.waiting = true, true
	end
	return decision
end

return M
