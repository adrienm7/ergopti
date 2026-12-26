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
--- 5. An entry with several results in random mode draws one before anything is
---    read, and remembers it once it was typed.
--- 6. A choice (the list at the caret, or the palette on a category) returns at once:
---    the trigger stays on screen and is erased only when the chosen text is typed.
--- 7. Values are never logged: a variable name, a reason or a length only.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")
local Paths = require("core.fs.engine.paths")
local Template = require("hotstrings.engine.template")
local Results = require("hotstrings.engine.template.results")
local Draws = require("hotstrings.engine.template.draws")
local FileHead = require("core.fs.engine.file_head")
local TemplateEntry = require("hotstrings.engine.template.entry")
local Providers = require("hotstrings.engine.template.providers")
local Counters = require("hotstrings.engine.template.counters")
local Executor = require("hotstrings.engine.template.executor")
local OsRandom = require("core.crypto.engine.os_random")
local SystemCommands = require("core.process.engine.system_commands")

local M = {}

local LOG = "hotstrings.engine.template.runner"

-- Bumped by each expansion and by `cancel_all`: a pending continuation of an
-- older template compares it with the one it started under.
local _generation = 0
local _pending_timers = {}

--- A version 4 UUID in its canonical text form.
--- @return string
local function uuid_v4()
	local bytes = { assert(OsRandom.bytes(16), "no random source"):byte(1, 16) }
	bytes[7] = bytes[7] % 16 + 0x40
	bytes[9] = bytes[9] % 64 + 0x80
	return (string.format(string.rep("%02x", 16), unpack(bytes)):gsub("^(........)(....)(....)(....)(.+)$",
		"%1-%2-%3-%4-%5"))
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

--- The values, the clock and the generators a template is rendered with.
--- @param run table The fired expansion (see `M.fire`).
--- @param requirements table From the engine: what the template, or its preview, reads.
--- @return table env
local function env_of(run, requirements)
	local deps = run.deps
	local counters_path = run.counters_path
	local clock = deps.clock or { time = os.time, date = os.date }
	local values = (deps.providers or Providers).fetch(requirements, {
		limits = run.engine.limits,
		deadline_ms = deps.deadline_ms or Timings.ms("hotstrings", "template_prefetch_deadline_ms"),
		now_ms = deps.now_ms or function() return require("core.logger.engine.monotonic").now_ms() end,
		deps = deps.provider_sources,
	})
	local moment = clock.date("*t", clock.time())
	return {
		os = "linux",
		now = { year = moment.year, month = moment.month, day = moment.day, hour = moment.hour,
			min = moment.min, sec = moment.sec },
		timestamp = clock.time(),
		lang = (deps.language or require("core.i18n.engine.locale").current_locale)(),
		provider = Template.values_provider(values),
		uuid = deps.uuid or uuid_v4,
		random = run.random,
		secure_random = deps.secure_random or OsRandom.integer,
		counter = function(name) return Counters.next_value(counters_path, name) end,
	}
end

--- Erases the trigger and runs a rendered operation list.
--- @param run table The fired expansion.
--- @param rendered table { ops, commits }.
--- @param mark_typed function Called once the text landed.
--- @return table outcome As `M.fire`.
local function type_out(run, rendered, mark_typed)
	-- One expansion at a time: an older template still waiting is abandoned.
	M.cancel_all()
	local generation = _generation
	Logger.trace(LOG, "Running a template of %d operation(s)…", #rendered.ops)
	local outcome = Executor.run(rendered.ops, {
		backspace_count = run.result.backspace_count,
		terminator = run.result.replay_terminator,
		publication = run.destination,
		sink = run.deps.sink or default_sink(),
		cancelled = function() return generation ~= _generation end,
		on_finished = function(ok, reason)
			if not ok then
				Logger.error(LOG, "The template stopped before its end (%s); no counter was committed.", tostring(reason))
				return
			end
			Counters.commit(run.counters_path, rendered.commits)
			Logger.done(LOG, "Running a template of %d operation(s) done.", #rendered.ops)
		end,
	})
	if not outcome.ok then return { ok = false, error = outcome.error } end
	mark_typed()
	return { ok = true }
end

--- Renders one template and types it.
local function expand(run, compiled, mark_typed)
	local rendered = run.engine.render(compiled, env_of(run, run.engine.requirements(compiled)))
	if not rendered.ok then return refuse(rendered.reason, rendered.name, run.notify) end
	return type_out(run, rendered, mark_typed)
end

--- Nothing to remember: the user picked the text.
local function picked() end

--- Waits for the user's choice in a window: the trigger stays as typed until then.
--- @param run table The fired expansion.
--- @param open function (chosen) -> boolean Opens the window; `chosen(outcome)` hears
---   how the late output went.
--- @return table outcome
local function wait_for(run, open)
	local opened = open(function(outcome)
		if outcome.ok and run.deps.landed then run.deps.landed() end
	end)
	-- The window manager has already said why a window could not open.
	if not opened then Logger.warn(LOG, "A template hotstring was not expanded: its list could not open.") end
	return { ok = false, refused = true, reason = opened and "pending" or "cancelled" }
end

--- Shows the results of an entry in a list at the caret and types the one chosen.
local function choose(run, compiled)
	local lines = Draws.lines(run.engine, compiled, function(result)
		return env_of(run, run.engine.preview_requirements(result))
	end)
	return wait_for(run, function(settled)
		return run.deps.palette().choose({
			lines = lines, place = run.deps.place,
			chosen = function(index) settled(expand(run, compiled.results[index], picked)) end,
		})
	end)
end

--- Types a hotstring of a category: one drawn, or the one picked in the palette.
local function draw(run, compiled)
	local palette = run.deps.palette()
	local entries, records = palette.catalogue()
	local rows = Draws.matching(entries, records, compiled.draw.category)
	if #rows == 0 then return refuse(Draws.EMPTY, compiled.draw.category, run.notify) end
	local vocabulary = (run.deps.vocabulary or require("shortcuts.engine.manager").send_vocabulary)()
	if compiled.draw.from == "random" then
		local row, typed = Draws.take(compiled, rows, run.random)
		return type_out(run, Draws.rendered(records[row.id], vocabulary), typed)
	end
	return wait_for(run, function(settled)
		return palette.open({
			catalogue = { entries = rows, records = records },
			chosen = function(record) settled(type_out(run, Draws.rendered(record, vocabulary), picked)) end,
		})
	end)
end

--- Runs a fired template hotstring.
--- @param result table The matcher's result (template, backspace_count, replay_terminator).
--- @param destination table|nil The admitted destination of the expansion (nil: a secure
---   or unknown field).
--- @param deps table|nil { palette = function () -> the window of the choices
---   (hotstrings/ui/hotstring_palette.lua), place = where the list opens, landed = function called when a text chosen
---   later was typed } and the test seams { engine, sink, providers, now_ms, clock,
---   counters_path, random, secure_random, uuid, language, notify, deadline_ms, vocabulary }.
--- @return table outcome { ok = true } when the first output segment landed,
---   { ok = false, refused = true, reason, name } when nothing was typed (`pending`: the
---   user is choosing), { ok = false, error } when the output failed.
function M.fire(result, destination, deps)
	deps = deps or {}
	assert(type(result) == "table" and result.template, "fire needs a template result")
	local notify = deps.notify
	if notify == nil then
		notify = function(text) require("platform.system.notifier").send(text, { level = "warning" }) end
	end
	if destination == nil then return refuse(Template.PROVIDER_REFUSALS.secure_field, nil, notify) end

	local run = {
		result = result, destination = destination, deps = deps, notify = notify,
		engine = deps.engine or TemplateEntry.shared_engine(Paths.shared, FileHead.read),
		random = deps.random or OsRandom.integer,
		counters_path = deps.counters_path or require("settings.engine.paths").config(Counters.FILE_NAME),
	}
	local compiled = result.template
	if compiled.pick == Results.CHOOSE then return choose(run, compiled) end
	if compiled.draw then return draw(run, compiled) end
	return expand(run, Results.take(compiled, run.random))
end

return M
