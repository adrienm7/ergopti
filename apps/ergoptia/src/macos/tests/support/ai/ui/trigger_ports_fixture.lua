--- tests/support/ai/ui/trigger_ports_fixture.lua

--- ==============================================================================
--- MODULE: Trigger Ports Fixture
--- DESCRIPTION:
--- Runs the real trigger orchestrator, chord formatter and shortcut normalizer
--- over scripted registrar, preference, menu, profile and prediction ports.
---
--- FEATURES & RATIONALE:
--- 1. One ordered journal records every port call, so a test can state the whole
---    transaction rather than a call count.
--- 2. The recording logger keeps level, component and text: a diagnostic is the
---    only trace a refused shortcut leaves, so tests assert it exactly.
--- 3. A handle keeps its callback after it is disabled or released, which lets a
---    test deliver the late press macOS can still send.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"core.logger.engine.logger",
	"ai.engine",
	"platform.input.hotkey_registrar",
	"shortcuts.ui.menu.utils",
	"ai.ui.menu.trigger_orchestrator",
}





-- ===================================
-- ===================================
-- ======= 1/ Recording Logger =======
-- ===================================
-- ===================================

--- Builds a logger that records "level: text" lines for one component.
--- A line from any other component carries its name, so it never matches.
--- @param component string Component expected on every line.
--- @return table logger
--- @return table lines Recorded lines, in order.
--- @return table labels Labels handed to Logger.callback, in order.
function M.recording_logger(component)
	local logger, lines, labels = helpers.make_logger_stub(), {}, {}
	for _, level in ipairs({"debug", "info", "warn", "error"}) do
		logger[level] = function(name, message, ...)
			local text = string.format(message, ...):gsub("\nstack traceback:.*", " <traceback>")
			local origin = name == component and "" or "@" .. tostring(name)
			lines[#lines + 1] = level .. origin .. ": " .. text
		end
	end
	logger.callback = function(name, label, callback, ...)
		labels[#labels + 1] = (name == component and "" or tostring(name) .. " ") .. label
		return xpcall(callback, debug.traceback, ...)
	end
	return logger, lines, labels
end

--- Empties a recorded list and returns what it held.
--- @param list table Recorded list.
--- @return table taken
local function drain(list)
	local taken = {}
	for index = 1, #list do taken[index], list[index] = list[index], nil end
	return taken
end





-- =================================
-- =================================
-- ======= 2/ Scripted Ports =======
-- =================================
-- =================================

--- Builds the scripted profile engine, with the malformed entries it must skip.
--- @param terminal function Journals a port call and answers from its script.
--- @return table engine
local function engine_ports(terminal)
	return {
		BUILTIN_PROFILES = {
			true,
			{},
			{id = 7},
			{id = "basic", label = "Basic"},
			{id = "advanced", label = "Advanced"},
			{id = "unlabelled"},
			{id = "shared", label = "Built-in shared"},
			{id = "shared", label = "Second built-in shared"},
		},
		set_active_profile = function(id) return terminal("profile", "profile " .. tostring(id)) end,
	}
end

--- Builds the scripted native hotkey registrar.
--- @param terminal function Journals a port call and answers from its script.
--- @param handles table Receives every handle bound.
--- @return table registrar
local function registrar_ports(terminal, handles)
	return {
		bind = function(chord, callback)
			local result = terminal("bind", "bind " .. chord)
			if result ~= true then return result end
			local handle = {id = "h" .. (#handles + 1), chord = chord, callback = callback, enabled = true}
			handles[#handles + 1] = handle
			return handle
		end,
		setEnabled = function(handle, enabled)
			local port = enabled and "enable" or "disable"
			local result = terminal(port, port .. " " .. handle.id)
			if result == true then handle.enabled = enabled end
			return result
		end,
		unbind = function(handle)
			local result = terminal("unbind", "unbind " .. handle.id)
			if result == "pending" then
				handle.enabled, handle.deleting = false, true
				return false
			end
			if result == true then handle.enabled, handle.deleting, handle.released = false, false, true end
			return result
		end,
		release_pending = function(handle) return handle.deleting == true end,
	}
end

--- Runs one scenario against a fresh orchestrator.
--- @param options table|nil `state`, `omit` (context fields to drop) and `keymap`.
--- @param body function Receives the fixture.
function M.with_orchestrator(options, body)
	options = options or {}
	helpers.with_fresh_modules(OWNED_MODULES, function()
		local logger, lines = M.recording_logger("menu_llm.trigger_orchestrator")
		local journal, plans, handles, profile_hks = {}, {}, {}, {}
		local fixture = {hks = profile_hks, handles = handles}

		--- Records one port call and returns its next scripted result.
		--- @param port string Port name.
		--- @param entry string Journal line.
		--- @return any result Literal true unless scripted.
		local function terminal(port, entry)
			journal[#journal + 1] = entry
			local step = table.remove(plans[port] or {}, 1)
			if step == nil then return true end
			if type(step) == "function" then return step() end
			if step == "nil" then return nil end
			if step == "throw" then error(port .. " exploded", 0) end
			return step
		end

		local state = options.state or {}
		if state.llm_enabled == nil then state.llm_enabled = true end
		fixture.state = state

		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["ai.engine"] = engine_ports(terminal)
		package.loaded["platform.input.hotkey_registrar"] = registrar_ports(terminal, handles)

		local keymap = options.keymap or {
			reset_predictions = function() return terminal("reset", "reset") end,
			trigger_prediction = function(forced, label)
				return terminal("predict", "predict " .. tostring(forced) .. " " .. tostring(label))
			end,
		}
		local context = {
			state = state,
			keymap = keymap,
			save_prefs = function() return terminal("save", "save") end,
			update_menu = function() return terminal("menu", "menu") end,
			get_profile_hks = function() return profile_hks end,
			set_profile_hk = function(id, handle)
				journal[#journal + 1] = "publish " .. id .. " " .. (handle and handle.id or "none")
				profile_hks[id] = handle
			end,
		}
		for _, name in ipairs(options.omit or {}) do context[name] = nil end

		fixture.module = require("ai.ui.menu.trigger_orchestrator")
		fixture.owner = fixture.module.new(context)

		--- Scripts the next results of one port.
		function fixture.plan(port, ...) plans[port] = {...} end
		--- Returns the port calls since the last read.
		function fixture.calls() return drain(journal) end
		--- Returns the log lines since the last read.
		function fixture.logs() return drain(lines) end
		--- Forgets the calls and log lines of the arrangement.
		function fixture.forget() drain(journal); drain(lines) end
		--- Delivers a press through the retained callback, whatever the native state.
		function fixture.press(handle, ...) return handle.callback(...) end
		--- Applies a shortcut and returns the handle published for its profile.
		function fixture.seed(id, mods, key, opts)
			opts = opts or {persist = false}
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut(id, mods, key, opts), true)
			fixture.forget()
			return profile_hks[id]
		end

		body(fixture)
	end)
end

--- Keeps only the lines of the given levels.
--- @param lines table Recorded log lines.
--- @param ... string Levels to keep.
--- @return table kept
function M.only(lines, ...)
	local wanted, kept = {}, {}
	for _, level in ipairs({...}) do wanted[level] = true end
	for _, line in ipairs(lines) do
		if wanted[line:match("^%a+")] then kept[#kept + 1] = line end
	end
	return kept
end

return M
