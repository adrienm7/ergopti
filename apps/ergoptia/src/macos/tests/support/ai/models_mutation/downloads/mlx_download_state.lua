--- tests/support/ai/models_mutation/downloads/mlx_download_state.lua

--- ==============================================================================
--- MODULE: MLX Download Journal
--- DESCRIPTION:
--- The ordered journal of the MLX download world: events with their fault hooks,
--- the comparison of a journal, and the timers and tasks the fakes handed out.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Renders one call argument for the journal.
--- @param value any
--- @return string text
local function render(value)
	if type(value) == "table" then
		local keys, parts = {}, {}
		for key in pairs(value) do keys[#keys + 1] = tostring(key) end
		table.sort(keys)
		for _, key in ipairs(keys) do
			local item = value[key]
			if item == nil then item = value[tonumber(key)] end
			parts[#parts + 1] = key .. "=" .. render(item)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	if type(value) == "function" then return "function" end
	return tostring(value)
end

--- Renders an argument list, trailing nils included.
--- @param ... any
--- @return string text
local function render_all(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = render((select(index, ...))) end
	return table.concat(parts, " | ")
end

M.render = render
M.render_all = render_all

--- Flattens an expected journal whose items may be named runs of events.
--- @param items table
--- @param flat table Receives the events.
--- @return table flat
local function flatten(items, flat)
	for _, item in ipairs(items) do
		if type(item) == "table" then flatten(item, flat) else flat[#flat + 1] = item end
	end
	return flat
end

--- Sorts each run of canceled timers: they leave an unordered table together.
--- @param journal table
--- @return table journal
local function sort_cancelled_timers(journal)
	local start = 1
	while start <= #journal do
		local stop = start
		while journal[stop] and journal[stop]:find("^timer cancel ") do stop = stop + 1 end
		if stop > start then
			local group = table.move(journal, start, stop - 1, 1, {})
			table.sort(group)
			table.move(group, 1, #group, start, journal)
		end
		start = stop + 1
	end
	return journal
end

--- Attaches the events and their hooks.
--- @param world table
local function attach_events(world)
	--- Journals one event, then lets the hook of that event answer for it.
	--- @param text string Event text, also the hook key.
	--- @param ... any Results when no hook answers.
	--- @return any ... Results of the event.
	function world.event(text, ...)
		world.journal[#world.journal + 1] = text
		return world.answer(text, ...)
	end

	--- Runs the hook of one event without journaling it.
	--- @param text string Hook key.
	--- @param ... any Results when no hook answers.
	--- @return any ... Results of the event.
	function world.answer(text, ...)
		local hook = world.on[text]
		if hook == nil then return ... end
		if hook == "raise" then error("injected refusal at " .. text, 0) end
		if hook == "false" then return false end
		if hook == "nil" then return nil end
		local results = table.pack(hook(...))
		if results.n == 0 then return ... end
		return table.unpack(results, 1, results.n)
	end

	--- Registers a hook that serves only its first event.
	--- @param text string Hook key.
	--- @param hook function|string
	function world.once(text, hook)
		world.on[text] = function(...)
			world.on[text] = nil
			if type(hook) == "string" then
				if hook == "raise" then error("injected refusal at " .. text, 0) end
				if hook == "false" then return false end
				return nil
			end
			return hook(...)
		end
	end
end

--- Attaches the comparison of the journal.
--- @param world table
local function attach_journal(world)
	--- Returns the journal since the last call, and starts a new one.
	--- @return table journal
	function world.take()
		local journal = world.journal
		world.journal = {}
		return sort_cancelled_timers(journal)
	end

	--- Compares the journal since the last comparison, then starts a new one.
	--- @param expected table Expected events, in order; a nested list is one named run.
	--- @param message string|nil Behavior the events prove.
	function world.expect(expected, message)
		helpers.assert_eq(table.concat(world.take(), "\n"), table.concat(flatten(expected, {}), "\n"), message)
	end
end

--- Attaches the scheduler's side of the timers.
--- @param world table
local function attach_timers(world)
	--- Fires the live timer of one delay, as the scheduler does at its due time.
	--- @param delay number Delay in seconds.
	--- @return any result Result of the owned callback.
	function world.fire(delay)
		for _, handle in ipairs(world.timers) do
			if handle.timer ~= nil and handle.delay == delay and handle.fired ~= true then
				handle.fired = true
				if world.answer("stop " .. delay, true) == true then handle.timer = nil end
				return handle.callback()
			end
		end
		error("no live timer of " .. tostring(delay) .. " s", 2)
	end

	--- Settles a fired timer whose native stop was refused.
	--- @param delay number Delay in seconds.
	function world.settle(delay)
		for _, handle in ipairs(world.timers) do
			if handle.timer ~= nil and handle.delay == delay then
				handle.timer = nil
				local observers = handle.observers
				handle.observers = {}
				for _, observer in ipairs(observers) do observer() end
				return
			end
		end
		error("no unsettled timer of " .. tostring(delay) .. " s", 2)
	end

	--- Lists the delays of the timers still armed.
	--- @return string delays
	function world.armed()
		local delays = {}
		for _, handle in ipairs(world.timers) do
			if handle.timer ~= nil and handle.fired ~= true then delays[#delays + 1] = tostring(handle.delay) end
		end
		table.sort(delays)
		return table.concat(delays, " ")
	end
end

--- Attaches the lookup of tasks and of the shared task slots.
--- @param world table
local function attach_tasks(world)
	--- Returns the latest task of one kind.
	--- @param kind string launcher or tail.
	--- @return table task
	function world.task(kind)
		for index = #world.tasks, 1, -1 do
			if world.tasks[index].kind == kind then return world.tasks[index] end
		end
		error("no task of kind " .. kind, 2)
	end

	--- Names what holds the two shared task slots.
	--- @return string slots
	function world.slots()
		local function owner_of(value)
			if value == nil then return "free" end
			return type(value) == "table" and (value.kind or "owner") or tostring(value)
		end
		return "download=" .. owner_of(world.deps.active_tasks.download)
			.. " tail=" .. owner_of(world.deps.active_tasks.download_tail)
	end
end

--- Builds one journaled world, before any port or global uses it.
--- @param plan table Test plan.
--- @return table world
function M.new(plan)
	local world = {
		journal = {}, labels = {}, files = {}, on = {}, timers = {}, tasks = {},
		now = 1000, session = 0, window_active = false, current = true,
		commands = {}, plan = plan,
	}
	attach_events(world)
	attach_journal(world)
	attach_timers(world)
	attach_tasks(world)
	return world
end

return M
