--- tests/support/template_fixture.lua

--- ==============================================================================
--- MODULE: Template Executor Fixture
--- DESCRIPTION:
--- Builds the macOS template executor
--- (hotstrings/engine/template/executor.lua) over the real shared engine and
--- registry, the real providers and the real key and counter modules, with a
--- fake desktop, a fake timer queue, a recording token emitter and an in-memory
--- counters file. The unit suite drives every operation, every provider refusal
--- and the cancellations through it, and the expander tests install it as the
--- driver's executor.
--- ==============================================================================

local M = {}

--- The fixed clock of the corpus: 2026-12-01 09:05:07.
M.NOW = { year = 2026, month = 12, day = 1, hour = 9, min = 5, sec = 7 }
M.TIMESTAMP = 1796115907
M.UUID = "123e4567-e89b-42d3-a456-426614174000"

--- Reads and decodes a JSON file.
--- @param path string
--- @return table
function M.load_json(path)
	local handle = assert(io.open(path, "rb"))
	local decoded = require("core.text.engine.json").decode(handle:read("*a"))
	handle:close()
	return decoded
end

--- A timer queue the test advances by hand.
--- @return table timer { after, cancel, run_all, pending, delays }
function M.fake_timer()
	local queue, now, delays, serial = {}, 0, {}, 0
	local timer = { delays = delays }
	function timer.after(delay, fn)
		serial = serial + 1
		local handle = { id = serial, at = now + delay, fn = fn, delay = delay }
		queue[#queue + 1] = handle
		return handle, true
	end
	function timer.cancel(handle)
		handle.cancelled = true
		return true
	end
	function timer.pending()
		local count = 0
		for _, handle in ipairs(queue) do if not handle.cancelled and not handle.fired then count = count + 1 end end
		return count
	end
	--- Fires every live timer in deadline order; a callback may schedule more.
	--- @param limit integer|nil Stops after that many firings.
	function timer.run_all(limit)
		local fired = 0
		while true do
			local next_handle
			for _, handle in ipairs(queue) do
				if not handle.cancelled and not handle.fired and (not next_handle or handle.at < next_handle.at
					or (handle.at == next_handle.at and handle.id < next_handle.id)) then next_handle = handle end
			end
			if not next_handle or (limit and fired >= limit) then return fired end
			next_handle.fired = true
			now = math.max(now, next_handle.at)
			delays[#delays + 1] = next_handle.delay
			fired = fired + 1
			next_handle.fn()
		end
	end
	return timer
end

--- A logger that records every line, with its level.
--- @return table logger
--- @return table lines { { level, tag, text } }
function M.recording_logger()
	local lines = {}
	local logger = {}
	local base = require("tests.helpers").make_logger_stub()
	for name, value in pairs(base) do logger[name] = value end
	for _, level in ipairs({ "trace", "debug", "info", "warn", "error", "done" }) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = select("#", ...) > 0 and string.format(message, ...) or message }
		end
	end
	return logger, lines
end

--- A desktop that answers like a Mac with an open Chrome window; each field can be replaced.
--- @param overrides table|nil
--- @return table desktop
function M.fake_desktop(overrides)
	local calls = {}
	local desktop = {
		calls = calls,
		frontmost = function(with_title)
			return { name = "Google Chrome", bundle_id = "com.google.Chrome", title = with_title and "Notes - Document" or nil }
		end,
		clipboard_holder = function() return nil end,
		clipboard_text = function() return "  ada LOVELACE " end,
		selection_ax = function() return nil end,
		selection_copy = function(done) done("Selected text") return true end,
		run_osascript = function(_, done) done(true, "https://www.example.com/path", "") return function() end end,
		address_bar = function() return nil end,
		user = function() return "ada" end,
		host = function() return "ada-laptop" end,
		locale = function() return "fr_FR" end,
		lang = function() return "fr" end,
		battery_percent = function() return 87.4 end,
		personal_info = function(field) return field == "first_name" and "Ada" or nil, "not_found" end,
		personal_folder = function() return "/personal" end,
		real_path = function(path) return path end,
		read_file = function() return "file text", "ok" end,
		uuid = function() return M.UUID end,
		language = function() return "fr" end,
		secure_random = function(low) return low end,
		notify = function(text) calls[#calls + 1] = "notify:" .. text return true end,
		beep = function() calls[#calls + 1] = "beep" return true end,
		open_url = function(url) calls[#calls + 1] = "open:" .. url return true end,
		run_workflow = function(id) calls[#calls + 1] = "workflow:" .. id return true end,
	}
	for key, value in pairs(overrides or {}) do desktop[key] = value end
	return desktop
end

--- Builds the executor and everything a test inspects.
--- @param helpers table The test helpers.
--- @param options table|nil { desktop = overrides, secure = boolean, fence = number, counters = { name = n },
---   counter_write = function|nil, emit_fails = boolean }
--- @return table fixture { executor, engine, timer, batches, desktop, lines, notices, files, keys, compile, run }
function M.build(helpers, options)
	options = options or {}
	local logger, lines = M.recording_logger()
	package.loaded["core.logger.engine.logger"] = logger
	for name in pairs(package.loaded) do
		if type(name) == "string" and (name:match("^hotstrings%.engine%.template") or name == "hotstrings.adapters.template_desktop") then
			package.loaded[name] = nil
		end
	end
	local Template = require("hotstrings.engine.template")
	local Executor = require("hotstrings.engine.template.executor")
	local Providers = require("hotstrings.engine.template.providers")
	local Keys = require("hotstrings.engine.template.keys")
	local Counters = require("hotstrings.engine.template.counters")

	local engine = Template.new(M.load_json(helpers.shared("hotstrings/data/template_variables.json")))
	local vocabulary = M.load_json(helpers.shared("shortcuts/data/actions/send_keys.json"))
	local keys = Keys.new(vocabulary)
	local timer = M.fake_timer()
	local desktop = M.fake_desktop(options.desktop)
	local batches = {}
	local files = {}
	if options.counters then
		files["/config/" .. Counters.FILE_NAME] = require("core.text.engine.json").encode(
			{ version = 1, counters = options.counters })
	end
	local codec = require("core.text.engine.json")
	local counters = Counters.new({
		path = function() return "/config/" .. Counters.FILE_NAME end,
		read = function(path)
			if files[path] == nil then return nil, "absent" end
			return files[path], "ok"
		end,
		write = function(path, content)
			if options.counter_write == false then return false end
			files[path] = content
			return true
		end,
		encode = codec.encode,
		decode = codec.decode,
	})
	local emit_calls = 0
	local notices = {}
	local fixture = {
		engine = engine, timer = timer, batches = batches, desktop = desktop, lines = lines, files = files, keys = keys,
		notices = notices,
		counters = counters, Executor = Executor, Providers = Providers,
	}
	fixture.executor = Executor.new({
		engine = engine,
		providers = Providers.new(desktop, engine.limits),
		keys = keys,
		counters = counters,
		timer = timer,
		emit_tokens = function(tokens)
			emit_calls = emit_calls + 1
			if options.emit_fails == emit_calls then error("the key event was refused", 0) end
			batches[#batches + 1] = tokens
			return #tokens, "", "", options.fence or 0
		end,
		caret_steps = require("keyboard.engine.composed_text").count,
		desktop = desktop,
		clock = { now = function() return M.NOW end, time = function() return M.TIMESTAMP end },
		language = desktop.language,
		random = function(low) return low end,
		secure_random = desktop.secure_random,
		secure_field = function() return options.secure end,
		deadline_sec = 1.5,
		translate = function(key) return "[" .. key .. "] %1" end,
		notice = function(text) notices[#notices + 1] = text end,
	})

	--- Compiles an output for macOS.
	function fixture.compile(output)
		local compiled = engine.compile(output, { os = "macos" })
		assert(compiled.ok, "the template does not compile: " .. tostring(compiled.reason))
		return compiled
	end

	--- Resolves, begins and runs a template to its end.
	--- @param output string The template.
	--- @param hooks table|nil { current = fn }.
	--- @return table outcome { result, finished = { completed, reason }|nil, execution }
	function fixture.run(output, hooks)
		local compiled = fixture.compile(output)
		local outcome = {}
		fixture.executor.resolve(compiled, function(result) outcome.result = result end)
		timer.run_all()
		if not outcome.result or not outcome.result.ok then return outcome end
		outcome.execution = fixture.executor.begin(outcome.result, {
			current = (hooks and hooks.current) or function() return true end,
			finished = function(completed, reason) outcome.finished = { completed = completed, reason = reason } end,
		})
		outcome.execution.emit()
		outcome.execution.settled()
		timer.run_all()
		return outcome
	end

	return fixture
end

--- Flattens a batch of tokens into one readable string for assertions.
--- @param tokens table
--- @return string
function M.describe_tokens(tokens)
	local parts = {}
	for _, token in ipairs(tokens) do
		if token.kind == "text" then
			parts[#parts + 1] = (token.paste and "paste:" or "text:") .. token.value
		elseif token.kind == "key" then
			parts[#parts + 1] = "key:" .. token.value
		else
			parts[#parts + 1] = "chord:" .. table.concat(token.modifiers, "+") .. "+" .. token.value
		end
	end
	return table.concat(parts, "|")
end

return M
