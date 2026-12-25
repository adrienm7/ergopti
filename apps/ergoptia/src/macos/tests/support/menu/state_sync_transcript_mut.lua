--- tests/support/menu/state_sync_transcript_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync Transcript
--- DESCRIPTION:
--- Runs the menu state synchronisation over owners that write every call into
--- one transcript, with its arguments, and answer as the test says.
--- ==============================================================================

local Recorder = require("tests.support.menu.builder_recorder_mut")

local M = {}

local MODULE = "menu.ui.builder.state"

--- Writes a value on one line, table fields in key order.
--- @param value any
--- @return string text
local function show(value)
	if type(value) == "function" then return "<function>" end
	if type(value) ~= "table" then return tostring(value) end
	local parts = {}
	for key, child in pairs(value) do parts[#parts + 1] = tostring(key) .. "=" .. show(child) end
	table.sort(parts)
	return "{" .. table.concat(parts, " ") .. "}"
end

--- The doubles of every module the synchroniser reads.
--- @param f table The fixture.
--- @param recorder table
--- @return table doubles Module name -> double.
local function owner_doubles(f, recorder)
	return {
	["core.logger.engine.logger"] = recorder.logger,
	["core.fs.adapters.storage"] = { set = f.method("Storage.set") },
	["core.timing.engine.deferred_work"] = { after = function(delay, callback, label)
		recorder.note("after " .. tostring(delay) .. " " .. tostring(label))
		f.deferred = callback
		if f.fires_at_once then callback() end
		return f.schedule_answer
	end },
	["menu.ui.keyboard.keymap_lifecycle"] = { ensure_started = function(ctx, reason)
		recorder.note("ensure_started " .. reason)
		f.start_ctx = ctx
		-- The real owner clears the switch on a refusal and sets it on a start.
		ctx.state.keymap = f.answers.ensure_started ~= false
		return ctx.state.keymap
	end },
	["settings.engine.value_check"] = {
		KEY = { HOTSTRINGS_EXPANSION_DELAY = "hotstrings.expansion_delay" },
		declaration = function(key) return "declared " .. key end,
		check_value = function(entry, value)
			recorder.note("check " .. show(entry) .. " " .. show(value))
			return f.checked or { ok = true, value = value }
		end,
	},
	["settings.engine.migration.outdated"] = { report = f.method("outdated.report") },
	["hotstrings.engine.catalogue.config"] = { resolve = function(category, section)
		recorder.note("resolve " .. show(category) .. " " .. show(section))
		return f.resolved and f.resolved[category]
	end },
	["hotstrings.engine.dynamic.typography.typography_settings"] = { of_state = function(state)
		return state == f.state and "typography" or "another state"
	end },
	["ai.ui.menu.backend_labels"] = { brand = function(backend) return "Brand " .. backend end },
	["ai.engine.context_limit"] = { valid = function(value) return value ~= 7 end },
	-- The vault rules the cipher: any call of the synchroniser shows in the transcript.
	["metrics.engine.privacy.text_cipher"] = { set_enabled = f.method("cipher.set_enabled") },
	}
end

--- Runs a body over a fresh synchroniser.
--- @param body function Receives the fixture.
function M.with_state(body)
	local recorder = Recorder.new("menu_state")
	local f = { take = recorder.take, note = recorder.note, answers = {}, clock = 0, schedule_answer = true,
		state = { hotstrings = {}, delays = {} }, saved = {}, deps = { hotstring_editor = {}, core_mods = {} } }

	--- One owner method: notes its call, then answers true, the value `answers`
	--- holds under its name, or raises an answer { raises = message }.
	function f.method(name)
		return function(...)
			local parts = { name }
			for index = 1, select("#", ...) do parts[#parts + 1] = show((select(index, ...))) end
			recorder.note(table.concat(parts, " "))
			local answer = f.answers[name]
			if answer == nil then return true end
			if type(answer) == "table" and answer.raises then error(answer.raises, 0) end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end
	--- An owner with these methods.
	function f.owner(prefix, names, fields)
		local owner = fields or {}
		for _, name in ipairs(names) do owner[name] = f.method(prefix .. "." .. name) end
		return owner
	end
	--- Synchronises and answers what it returned.
	function f.sync()
		return f.module.sync_state_to_modules(f.state, f.saved, false, f.deps)
	end
	--- The transcript without the calls every keymap receives.
	function f.lines()
		local kept = {}
		for _, line in ipairs(recorder.take()) do
			if line ~= "keymap.set_llm_model nil" and not line:find("Hotstring group sync: 0 enable / 0 disable", 1, true) then
				kept[#kept + 1] = line
			end
		end
		return kept
	end

	Recorder.with_hs({ timer = { secondsSinceEpoch = function()
		f.clock = f.clock + 0.25
		return f.clock
	end } }, function()
		Recorder.with_modules({ MODULE }, owner_doubles(f, recorder), function()
			f.module = require(MODULE)
			body(f)
		end)
	end)
end

return M
