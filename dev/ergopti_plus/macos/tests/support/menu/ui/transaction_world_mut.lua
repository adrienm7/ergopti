--- tests/support/menu/ui/transaction_world_mut.lua

--- ==============================================================================
--- MODULE: Menu Transaction Test World
--- DESCRIPTION:
--- Loads one menu transaction owner over a recording logger and supplies the
--- journaling ports its behavioural tests share. Every package.loaded entry it
--- replaces is restored before the load returns, so nothing leaks between files.
---
--- FEATURES & RATIONALE:
--- 1. Whole Log Lines: a line is recorded as « level|tag|formatted text », so a
---    wrong level, tag, argument order or wording is an observable difference.
--- 2. Stable Tracebacks: the traceback an xpcall appends is folded to one marker,
---    which still proves the owner captured it.
--- 3. One Journal: ports append to the same ordered list, so a test compares the
---    exact sequence of calls and their arguments by hand-written values.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Creates a recording logger with the real (tag, format, ...) signature.
--- @return table logger Every level of the real logger.
--- @return table lines Ordered recorded lines.
function M.recording_logger()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, text, ...)
			local message = select("#", ...) > 0 and string.format(text, ...) or text
			lines[#lines + 1] = level .. "|" .. tag .. "|"
				.. (message:gsub("\nstack traceback:.*", " <traceback>"))
		end
	end
	return logger, lines
end

--- Loads a fresh module over the recording logger and optional stubs.
--- @param module_name string Dotted module under test.
--- @param stubs table|nil Module name -> replacement seen while it loads.
--- @return table module Fresh module instance.
--- @return table lines Its ordered log lines.
function M.load(module_name, stubs)
	local names, logger, lines = { module_name, LOGGER }, M.recording_logger()
	for name in pairs(stubs or {}) do names[#names + 1] = name end
	return helpers.with_fresh_modules(names, function()
		package.loaded[LOGGER] = logger
		for name, stub in pairs(stubs or {}) do package.loaded[name] = stub end
		return require(module_name), lines
	end)
end

--- Returns the recorded entries and empties the list.
--- @param list table Ordered log or call journal.
--- @return table taken Former entries.
function M.take(list)
	local taken = {}
	for index = 1, #list do taken[index], list[index] = list[index], nil end
	return taken
end

--- Creates a writer admission port running its body like run_exclusive.
--- @param journal table Shared ordered journal.
--- @return function admission Port recording the label it was given.
--- @return table claims Retained-owner claims received, in order.
function M.admission(journal)
	local claims = {}
	return function(label, callback, claim)
		journal[#journal + 1] = "admit:" .. label
		claims[#claims + 1] = claim
		return callback()
	end, claims
end

--- Binds the state, admission, pause and save ports every setter owner takes.
--- `world.pauses` lists the pause replies, `world.save` replaces the save's
--- receipt ("raise", "raise true" or { value }) and `world.on_save` runs in it.
--- @param world table World under construction; its `state` must be set.
--- @param logs table Log lines of the module under test.
--- @param saved function state -> the value the save journals.
--- @return table world The same world, with journal, claims and options.
function M.bind(world, logs, saved)
	M.take(logs)
	world.logs, world.journal = logs, {}
	local function log(entry) world.journal[#world.journal + 1] = entry end
	local admission, claims = M.admission(world.journal)
	world.claims = claims
	world.options = {
		state = world.state,
		admission = admission,
		paused = function()
			log("paused")
			local reply = table.remove(world.pauses or {}, 1)
			if reply == "raise" then error(true) end
			if reply == nil then return false end
			return reply
		end,
		save_prefs = function()
			log("save:" .. tostring(saved(world.state)))
			if world.on_save then world.on_save() end
			if world.save == "raise" then error("disk raised", 0) end
			if world.save == "raise true" then error(true) end
			if world.save == nil then return true end
			return world.save.value
		end,
	}
	return world
end

--- Journals one runtime reading; `world.get` replaces its reply.
--- @param world table Bound world whose `runtime` is the live value.
--- @return any value
function M.read(world)
	world.journal[#world.journal + 1] = "get"
	if world.get then return world.get() end
	return world.runtime
end

--- Journals one runtime mutation and answers by the next of `world.replies`:
--- "raise", "raise true" (after acting), "ignored" (true without acting) or
--- { value }. Without a reply it acts, runs `world.on_set` and accepts.
--- @param world table Bound world.
--- @param entry string Journal entry.
--- @param act function Mutation.
--- @return any receipt
function M.write(world, entry, act)
	world.journal[#world.journal + 1] = entry
	local reply = table.remove(world.replies or {}, 1)
	if reply == "raise" then error("setter raised", 0) end
	if reply == "raise true" then act(); error(true) end
	if reply == "ignored" then return true end
	if type(reply) == "table" then return reply.value end
	act()
	if world.on_set then world.on_set() end
	return true
end

-- Every native reply that is no acknowledgement, and every such save receipt.
M.REFUSED_WRITES = { { value = false }, { value = 1 }, "raise", "raise true", "ignored" }
M.REFUSED_SAVES = { { value = false }, { value = 1 }, "raise", "raise true" }

--- Leaves a world's owner in debt: its save and then its inverse are refused.
--- @param world table Bound world with an owner.
--- @param mutate function Runs the owner's mutation and returns its result.
--- @return table world The same world, with empty journals.
function M.retain(world, mutate)
	world.save = { value = false }
	world.on_save = function() world.replies = { { value = false } } end
	helpers.assert_eq(mutate(), false)
	helpers.assert_eq(world.owner.pending(), true)
	world.on_save, world.save = nil, nil
	M.take(world.journal)
	M.take(world.logs)
	return world
end

--- Asserts that a constructor names its missing state and each missing port.
--- @param create function Constructor taking one options table.
--- @param label string Prefix of its messages.
function M.assert_ports_required(create, label)
	M.assert_raises(label .. " state required", create, nil)
	M.assert_raises(label .. " state required", create, { state = 1 })
	local ports = { state = {}, admission = print, paused = print, save_prefs = print }
	for _, name in ipairs({ "admission", "paused", "save_prefs" }) do
		local kept = ports[name]
		ports[name] = nil
		M.assert_raises(label .. " port missing: " .. name, create, ports)
		ports[name] = kept
	end
end

--- Asserts the life of one retained inverse: restore_runtime keeps the debt,
--- retry_restore retires it, and a settled owner touches nothing.
--- @param world table World returned by retain().
--- @param recover string Journal entry of the recovery admission.
--- @param inverse table Journal of one inverse.
function M.assert_debt_retires(world, recover, inverse)
	helpers.assert_eq(world.owner.restore_runtime(), true)
	helpers.assert_eq(M.take(world.journal), inverse)
	helpers.assert_eq(world.claims[1].pending(), true, "the ordinary rollback has not returned yet")
	helpers.assert_eq(world.owner.retry_restore(), true)
	helpers.assert_eq(M.take(world.journal), M.sequence(recover, inverse))
	helpers.assert_eq({ world.claims[1].pending(), world.owner.pending() }, { false, false })
	helpers.assert_true(rawequal(world.claims[1], world.claims[2]), "both entries present the same claim")
	helpers.assert_eq(world.owner.retry_restore(), true, "nothing left to restore is a settled state")
	helpers.assert_eq(world.owner.restore_runtime(), true)
	helpers.assert_eq(world.journal, { recover })
end

--- Projects the ordinary rollback's modules through an owner in debt: a bag that
--- is no table or holds another facade is refused, every other module and field
--- passes through, and the caller's own bag keeps its facade.
--- @param owner table Owner in debt.
--- @param facade table Captured shortcuts facade, marked "native".
--- @return table projected Facade the rollback would call.
function M.project_rollback(owner, facade)
	local modules = { shortcuts_mod = facade, gestures = { id = "gestures" } }
	helpers.assert_eq(owner.rollback_modules(12), nil)
	helpers.assert_eq(owner.rollback_modules({ shortcuts_mod = {} }), nil, "a foreign facade is refused")
	local projected = owner.rollback_modules(modules)
	helpers.assert_true(rawequal(projected.gestures, modules.gestures), "other modules pass through")
	helpers.assert_eq(projected.shortcuts_mod.marker, "native")
	helpers.assert_true(rawequal(modules.shortcuts_mod, facade), "the caller's bag is untouched")
	return projected.shortcuts_mod
end

--- Flattens journal entries and lists of entries into one expected journal.
--- @param ... string|table Entries and ordered lists.
--- @return table joined
function M.sequence(...)
	local joined = {}
	for _, part in ipairs({ ... }) do
		for _, entry in ipairs(type(part) == "table" and part or { part }) do joined[#joined + 1] = entry end
	end
	return joined
end

--- Asserts that a call raises exactly the given message.
--- @param expected string Complete message without its source position.
--- @param callback function Call expected to raise.
--- @param ... any Arguments.
function M.assert_raises(expected, callback, ...)
	local ok, message = pcall(callback, ...)
	helpers.assert_eq(ok, false, "expected a refusal: " .. expected)
	helpers.assert_eq((tostring(message):gsub("^[^\n]-%.lua:%d+: ", "")), expected)
end

return M
