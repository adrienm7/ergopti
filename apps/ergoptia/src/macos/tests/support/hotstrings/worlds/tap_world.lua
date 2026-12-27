--- tests/support/hotstrings/worlds/tap_world.lua

--- ==============================================================================
--- MODULE: Keymap Tap World (macOS tests)
--- DESCRIPTION:
--- The real keymap graph of tests.support.keymap_world, with what a test of the
--- key-down tap itself needs: the buffer as an interceptor receives it, raw
--- events handed to the tap with their two return values, and the log lines.
--- ==============================================================================

local KeymapWorld = require("tests.support.keymap_world")

local M = {}

local NO_FLAGS = { cmd = false, ctrl = false, alt = false, shift = false }

--- Records every line the engine logs, by level.
local function record_log(lines)
	local Logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "debug", "info", "warn", "warning", "error" }) do
		if type(Logger[level]) == "function" then
			Logger[level] = function(_, message, ...)
				local ok, text = pcall(string.format, message, ...)
				lines[#lines + 1] = level .. ": " .. (ok and text or message)
			end
		end
	end
end

--- Adds what reads the engine's calls, log lines and typed text.
--- @param w table The keymap world.
local function add_observers(w)
	--- Records every call of one function of a loaded module, which still runs.
	function w.spy(name, field)
		local module, calls = w.module(name), {}
		local real = module[field]
		module[field] = function(...)
			calls[#calls + 1] = { ... }
			return real(...)
		end
		return calls
	end

	--- Forgets the lines logged so far.
	function w.forget_logs()
		for index = #w.logs, 1, -1 do w.logs[index] = nil end
	end

	--- Whether any log line holds the text.
	function w.logged(text)
		for _, line in ipairs(w.logs) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end

	--- The text of the hotstrings the engine typed.
	function w.typed()
		local out = {}
		for _, entry in ipairs(w.effects.emitted) do out[#out + 1] = entry.text end
		return table.concat(out, "|")
	end
end

--- Adds what hands events to the tap and starts the engine.
--- @param w table The keymap world.
local function add_drivers(w)
	--- Hands one physical key-down to the tap, without running queued work.
	--- @return boolean|nil consumed
	--- @return table|nil events What the tap returns to Quartz with its answer.
	function w.send(spec) return w.tap.fn(w.event(spec or {})) end

	--- Answers the next provenance reads with what `answer` returns, or reads
	--- them for real again when it is nil.
	local real_classify = w.module("diagnostics.adapters.event_provenance").classify_with_fence
	function w.classify(answer)
		w.module("diagnostics.adapters.event_provenance").classify_with_fence = answer or real_classify
	end

	--- Starts the engine over a one-shot Shift double.
	--- @return table shift The double; replace its functions to make one fail.
	function w.start()
		local shift = {}
		for _, name in ipairs({ "claim_repeat", "key_down", "key_up", "forget_passed_key",
			"finish", "reset", "arm" }) do
			shift[name] = function() return false end
		end
		package.loaded["keyboard.adapters.one_shot_shift"] = { new = function() return shift end }
		assert(w.keymap.start() == true, "the engine must start over the stub")
		return shift
	end

	--- Declares a hotstring as a category file would.
	function w.add(trigger, replacement, options)
		w.keymap.add(trigger, replacement, options)
		w.keymap.sort_mappings()
	end
end

--- Builds the keymap over the stub.
--- @param opts table|nil tests.support.keymap_world options.
--- @return table world The keymap world, with hs, tap, logs and the helpers below.
---   Each call loads a fresh graph, so a replaced function lasts one case.
function M.new(opts)
	local w = KeymapWorld.new(opts)
	w.hs = _G.hs
	w.tap = KeymapWorld.keydown_tap(w.hs)
	w.logs = {}
	record_log(w.logs)
	local seen
	w.keymap.register_interceptor(function(_, buffer) seen = buffer end)

	--- The module of the loaded graph.
	function w.module(name) return assert(package.loaded[name], name .. " is not loaded") end

	--- The typed text the engine holds, as the next key would find it.
	function w.buffer()
		w.press("")
		return seen
	end

	--- A physical key-down event.
	--- @param spec table { chars, keycode, flags, properties, stamp }
	function w.event(spec)
		local event = KeymapWorld.key_event(spec.chars or "a", spec.keycode, spec.flags or NO_FLAGS)
		if spec.properties then
			event.getProperty = function(_, property) return spec.properties[property] or 0 end
		end
		if spec.stamp then event.timestamp = function() return spec.stamp end end
		return event
	end

	add_observers(w)
	add_drivers(w)
	return w
end

return M
