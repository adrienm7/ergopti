--- hotstrings/engine/template/runner.lua

--- ==============================================================================
--- MODULE: Hotstring Template Runner (Linux)
--- DESCRIPTION:
--- Runs a fired template hotstring: the secure-field gate, the prefetch of the
--- providers the template needs under one deadline, the shared render, and then
--- the operation executor. It is the join between the matcher's result
--- (`result.template`, the compiled template of the entry) and the owners that
--- do the work (hotstrings/engine/template/providers.lua, template/executor.lua,
--- template/counters.lua).
---
--- FEATURES & RATIONALE:
--- 1. Order of events (packages/features/hotstrings/docs/hotstring-templates.md): no destination
---    (a secure or password field, or an unknown one) refuses before any
---    provider is called; a refusal of the prefetch or of the render leaves the
---    trigger as typed, logs ONE warning with the reason and the variable name
---    and shows the translated notice; only then is the trigger erased and the
---    operations performed.
--- 2. The prefetch is synchronous under the registry's deadline
---    (`[hotstrings] template_prefetch_deadline_ms`): the daemon waits at most
---    that long, and the one source that can hang (the AT-SPI reader) runs in a
---    child that is killed at the deadline.
--- 3. Counters are committed after the last operation, never before.
--- 4. A newer expansion, or the daemon stopping, cancels the pending rest of an
---    older template (a `wait` in progress).
--- 5. Values are never logged: a variable name, a reason or a length only.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")
local Paths = require("core.fs.engine.paths")
local Template = require("hotstrings.engine.template")
local TemplateEntry = require("hotstrings.engine.template.entry")
local Providers = require("hotstrings.engine.template.providers")
local Counters = require("hotstrings.engine.template.counters")
local Executor = require("hotstrings.engine.template.executor")
local SystemCommands = require("core.process.engine.system_commands")

local M = {}

local LOG = "hotstrings.engine.template.runner"

-- Bumped by each expansion and by `cancel_all`: a pending continuation of an
-- older template compares it with the one it started under.
local _generation = 0
local _pending_timers = {}

--- Fills 16 random bytes from the kernel.
--- @return string bytes
local function random_bytes(count)
	local handle = assert(io.open("/dev/urandom", "rb"), "no random source")
	local bytes = handle:read(count)
	handle:close()
	assert(bytes and #bytes == count, "the random source returned too little")
	return bytes
end

--- A version 4 UUID in its canonical text form.
--- @return string
local function uuid_v4()
	local bytes = { random_bytes(16):byte(1, 16) }
	bytes[7] = bytes[7] % 16 + 0x40
	bytes[9] = bytes[9] % 64 + 0x80
	return (string.format(string.rep("%02x", 16), unpack(bytes)):gsub("^(........)(....)(....)(....)(.+)$",
		"%1-%2-%3-%4-%5"))
end

--- A random integer in [min, max], inclusive.
--- @param min integer
--- @param max integer
--- @return integer
local function random_integer(min, max)
	local value = 0
	for _, byte in ipairs({ random_bytes(6):byte(1, 6) }) do value = value * 256 + byte end
	return min + value % (max - min + 1)
end

--- The translated notice of a refusal.
--- @param reason string Refusal of the registry's vocabulary.
--- @param name string|nil The variable it concerns.
--- @return string text
local function refusal_text(reason, name)
	local I18n = require("core.i18n.engine.i18n")
	local text = I18n.get("hotstring_template.refusal." .. reason)
	return (text:gsub("%%1", function() return name or "" end))
end

--- The real sinks of the executor.
--- @return table sink
local function default_sink()
	local Injector = require("hotstrings.engine.injector")
	return {
		inject = Injector.inject_template,
		caret_steps = Injector.caret_steps,
		chord = require("hotstrings.engine.template.chord").resolve,
		notify = function(text) require("platform.system.notifier").send(text, { level = "info" }) end,
		beep = function()
			-- The terminal bell through the controlling terminal-less daemon is
			-- nothing; the desktop's own sound is the portable beep.
			local Shell = require("core.process.adapters.shell_runner")
			-- Optional tool: minimal images lack it, and a missing sound player must not
			-- break the rest of the template.
			if not Shell.has_command("canberra-gtk-play") then
				Logger.warn(LOG, "canberra-gtk-play is unavailable — a template beep is skipped.")
				return false
			end
			return Shell.run(SystemCommands.path("canberra-gtk-play") .. " -i bell >/dev/null 2>&1 &") == true
		end,
		open = function(url)
			local Shell = require("core.process.adapters.shell_runner")
			if not Shell.has_command("xdg-open") then
				Logger.error(LOG, "xdg-open is unavailable — a template address cannot be opened.")
				return false
			end
			return Shell.run(SystemCommands.path("xdg-open") .. " " .. Shell.quote(url) .. " >/dev/null 2>&1 &") == true
		end,
		workflow = function(id)
			local ok, reason = require("shortcuts.engine.workflows").run({ id = id })
			if not ok then Logger.warn(LOG, "The workflow of a template did not run: %s.", tostring(reason)) end
			return ok == true
		end,
		after = function(ms, fn)
			local Scheduler = require("core.events.timer_scheduler")
			local handle
			handle = Scheduler.after(ms / 1000, function()
				_pending_timers[handle] = nil
				fn()
			end)
			_pending_timers[handle] = true
			return handle
		end,
	}
end

--- Cancels every pending continuation (a wait in progress). Called when a newer
--- expansion starts and when the daemon stops.
function M.cancel_all()
	_generation = _generation + 1
	local Scheduler = require("core.events.timer_scheduler")
	for handle in pairs(_pending_timers) do Scheduler.cancel(handle) end
	_pending_timers = {}
end

--- Refuses an expansion: nothing typed, the trigger stays, one warning, one notice.
--- @param reason string
--- @param name string|nil
--- @param notify function|nil
--- @return table result
local function refuse(reason, name, notify)
	Logger.warn(LOG, "A template hotstring was not expanded: %s (variable %s).", reason, tostring(name or "-"))
	if notify then notify(refusal_text(reason, name)) end
	return { ok = false, refused = true, reason = reason, name = name }
end

--- Runs a fired template hotstring.
--- @param result table The matcher's result (template, backspace_count, replay_terminator).
--- @param destination table|nil The admitted destination of the expansion (nil: a secure
---   or unknown field).
--- @param deps table|nil Test seams { engine, sink, providers, now_ms, clock, counters_path,
---   random, uuid, notify, deadline_ms }.
--- @return table outcome { ok = true } when the first output segment landed,
---   { ok = false, refused = true, reason, name } when nothing was typed,
---   { ok = false, error } when the output failed.
function M.fire(result, destination, deps)
	deps = deps or {}
	assert(type(result) == "table" and result.template, "fire needs a template result")
	local notify = deps.notify
	if notify == nil then
		notify = function(text) require("platform.system.notifier").send(text, { level = "warning" }) end
	end
	if destination == nil then return refuse(Template.PROVIDER_REFUSALS.secure_field, nil, notify) end

	local engine = deps.engine or TemplateEntry.shared_engine(Paths.shared)
	local requirements = engine.requirements(result.template)
	local counters_path = deps.counters_path or require("settings.engine.paths").config(Counters.FILE_NAME)
	local clock = deps.clock or { time = os.time, date = os.date }
	local now_ms = deps.now_ms or function() return require("core.logger.engine.monotonic").now_ms() end

	local values = (deps.providers or Providers).fetch(requirements, {
		limits = engine.limits,
		deadline_ms = deps.deadline_ms or Timings.ms("hotstrings", "template_prefetch_deadline_ms"),
		now_ms = now_ms,
		deps = deps.provider_sources,
	})
	local moment = clock.date("*t", clock.time())
	local env = {
		os = "linux",
		now = { year = moment.year, month = moment.month, day = moment.day, hour = moment.hour,
			min = moment.min, sec = moment.sec },
		timestamp = clock.time(),
		provider = Template.values_provider(values),
		uuid = deps.uuid or uuid_v4,
		random = deps.random or random_integer,
		counter = function(name) return Counters.next_value(counters_path, name) end,
	}
	local rendered = engine.render(result.template, env)
	if not rendered.ok then return refuse(rendered.reason, rendered.name, notify) end

	-- One expansion at a time: an older template still waiting is abandoned.
	M.cancel_all()
	local generation = _generation
	Logger.trace(LOG, "Running a template of %d operation(s)…", #rendered.ops)
	local sink = deps.sink or default_sink()
	local outcome = Executor.run(rendered.ops, {
		backspace_count = result.backspace_count,
		terminator = result.replay_terminator,
		publication = destination,
		sink = sink,
		cancelled = function() return generation ~= _generation end,
		on_finished = function(ok, reason)
			if not ok then
				Logger.error(LOG, "The template stopped before its end (%s); no counter was committed.", tostring(reason))
				return
			end
			Counters.commit(counters_path, rendered.commits)
			Logger.done(LOG, "Running a template of %d operation(s) done.", #rendered.ops)
		end,
	})
	if not outcome.ok then return { ok = false, error = outcome.error } end
	return { ok = true }
end

return M
