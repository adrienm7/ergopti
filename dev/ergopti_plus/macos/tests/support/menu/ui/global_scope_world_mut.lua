--- tests/support/menu/ui/global_scope_world_mut.lua

--- ==============================================================================
--- MODULE: Global Scope World
--- DESCRIPTION:
--- Loads the global scope over a recording logger, a journaling composition and
--- a chosen manifest, so a test reaches the exact participants it registers and
--- the exact arguments of each port it calls.
---
--- FEATURES & RATIONALE:
--- 1. Raw Log Arguments: a log line keeps its level, tag, format and arguments
---    apart, so a value passed without its conversion is a difference.
--- 2. No Leak: every replaced package.loaded entry is restored by the loader.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MODULE = "menu.ui.transactions.global_scope"
local LOGGER = "core.logger.engine.logger"
local COMPOSITION = "settings.engine.scope.composition"
local MANIFEST = "menu.engine.manifest_reader"
local LEVELS = { "info", "start", "success", "warn", "error" }

--- Marks a nil in a recorded argument list, which a table cannot hold.
M.NIL = "<nil>"

--- Lists arguments, their nil ones included.
--- @param ... any Arguments.
--- @return table list
function M.list(...)
	local listed = {}
	for index = 1, select("#", ...) do
		local value = select(index, ...)
		if value == nil then value = M.NIL end
		listed[index] = value
	end
	return listed
end

--- Records each settlement of one continuation.
--- @return function done Continuation to hand to a participant.
--- @return table settled Its ordered argument lists.
function M.settlements()
	local settled = {}
	return function(...)
		settled[#settled + 1] = M.list(...)
		return "settled"
	end, settled
end

--- Loads a fresh global scope.
--- @param scopes table|nil Scope declarations replacing the shipped manifest's.
--- @return table world module, logs, and the composition of the last owner.
function M.load(scopes)
	local world = { logs = {}, composed = nil, calls = {}, debt = false }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(...) world.logs[#world.logs + 1] = { level, M.list(...) } end
	end
	local composition = {
		new = function(options)
			world.composed = options
			return {
				pending = function()
					world.calls[#world.calls + 1] = "pending"
					return world.debt
				end,
				retry_restore = function(done)
					world.calls[#world.calls + 1] = "retry"
					world.retry = done
					if world.on_retry then world.on_retry(done) end
					return true
				end,
				apply = function(mode, done)
					world.calls[#world.calls + 1] = "apply:" .. mode
					world.finish = done
					return "accepted"
				end,
			}
		end,
	}
	local names = { MODULE, LOGGER, COMPOSITION }
	if scopes then names[#names + 1] = MANIFEST end
	world.module = helpers.with_fresh_modules(names, function()
		package.loaded[LOGGER] = logger
		package.loaded[COMPOSITION] = composition
		if scopes then package.loaded[MANIFEST] = { scopes = function() return scopes end } end
		return require(MODULE)
	end)
	return world
end

--- A remap facade whose terminals the test settles.
--- @return table remap `calls` lists every request with its arguments.
function M.remap()
	local remap = { calls = {}, enabled = true, pending = false, recovered = true, snapshot = { marker = "before" } }
	function remap.get_enabled() return remap.enabled end
	function remap.snapshot_settings() return remap.snapshot end
	function remap.settings_pending() return remap.pending end
	function remap.retry_settings_recovery()
		remap.calls[#remap.calls + 1] = { "recover" }
		return remap.recovered
	end
	function remap.apply_scope(request, on_done)
		remap.calls[#remap.calls + 1] = { "apply", request }
		remap.terminal = on_done
		return true
	end
	function remap.restore_settings(snapshot, on_done, receipt)
		remap.calls[#remap.calls + 1] = { "restore", M.list(snapshot, receipt) }
		remap.terminal = on_done
		return true
	end
	return remap
end

--- A scoped owner that journals its calls and accepts them.
--- @param calls table Shared ordered journal.
--- @param name string Name in the journal.
--- @return table owner
function M.owner(calls, name)
	local function port(label, reply)
		return function(...)
			calls[#calls + 1] = table.concat({ name, label, ... }, ":")
			return reply
		end
	end
	return { apply = port("apply", true), revert = port("revert", true), release = port("release", true),
		retry_restore = port("retry", true), pending = function() return false end }
end

--- Asserts that a call raises exactly one message.
--- @param expected string Complete message without its source position.
--- @param callback function Call expected to raise.
--- @param ... any Its arguments.
function M.assert_raises(expected, callback, ...)
	local ok, message = pcall(callback, ...)
	helpers.assert_eq(ok, false, "expected a refusal: " .. expected)
	helpers.assert_eq((tostring(message):gsub("^[^\n]-%.lua:%d+: ", "")), expected)
end

return M
