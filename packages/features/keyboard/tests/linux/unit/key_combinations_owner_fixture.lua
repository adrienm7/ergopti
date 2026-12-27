--- tests/unit/keyboard/key_combinations_owner_fixture.lua

--- ==============================================================================
--- MODULE: Fixture of the Ordered-Pair Settings Owner (Linux)
--- DESCRIPTION:
--- Loads a private copy of the pair settings owner over a controlled
--- config.toml, and lets a test act during any file, route or pause question
--- the owner asks, since each of those callbacks may change the configuration.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.OWNER = "shortcuts.engine.key_combinations"
M.MANAGER = "tap_hold.engine.manager"
M.PATH = "/controlled/config.toml"
M.PAIR = "caps_lock_then_tab"
M.REVERSE = "tab_then_caps_lock"
M.BINDING = "combination__" .. M.PAIR

-- One tap, one hold and one chord on the same pair.
M.TEXT = table.concat({
	"[shortcuts.key_combination_taps]",
	'caps_lock_then_tab = "copy"',
	"[shortcuts.key_combination_holds]",
	'caps_lock_then_tab = "shift"',
	"[mod_combos.config.caps_lock_then_tab]",
	'combo = "paste"',
	"",
}, "\n")

-- The numeric entry and the truthy answer are there to be refused: an action
-- is a name, and only an exact true admits it.
local ASSIGNABLE = { copy = true, paste = true, run_program = true, open_url = true, one_shot_shift = true, [5] = true, vague = 1 }

--- The catalogue of three keys, in the order the pairs are listed.
--- @return table keys
function M.keys()
	local keys = {}
	for _, id in ipairs({ "caps_lock", "tab", "space" }) do keys[#keys + 1] = { id = id, key = id } end
	return keys
end

--- The ports of one owner; each question is counted and announced to state.on.
--- @param state table Controlled configuration.
--- @param overrides table|nil Options replaced for one case.
--- @return table options
local function owner_options(state, overrides)
	local function ask(port)
		state.calls[port] = state.calls[port] + 1
		if state.on then state.on(port, state.calls[port]) end
	end
	local options = {
		keys = M.keys(),
		hold_picker = { modifiers = { "ctrl", "shift" }, layers = { "nav" } },
		files = { read_with_status = function(path)
			ask("read")
			state.read_path = path
			return state.bytes, state.status
		end },
		route = function() ask("route"); return state.route end,
		is_paused = function() ask("pause"); return state.paused end,
		changed = function() return state.changed() end,
		actions = { is_assignable = function(action) return ASSIGNABLE[action] or false end },
	}
	for name, value in pairs(overrides or {}) do options[name] = value end
	return options
end

--- Runs a body with a private copy of the owner module, then restores every module.
--- @param options table|nil { text, status, undeclared, features, keys, prepare } of the case.
--- @param body function Receives the controlled state.
function M.with(options, body)
	options = options or {}
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	local Logger = require("core.logger.engine.shim")
	local warn, err = Logger.warn, Logger.error
	local state = { bytes = options.text or M.TEXT, status = options.status or "ok", route = M.PATH, paused = false,
		calls = { read = 0, route = 0, pause = 0 }, warnings = {}, errors = {}, changed = function() return true end }
	local ok, reason = xpcall(function()
		if options.undeclared then require("tests.support.core.key_combination_declaration_fixture").install_unavailable() end
		if options.features then package.loaded["menu.engine.manifest_reader"] = options.features end
		if options.prepare then options.prepare(state) end
		Logger.warn = function(scope, message, ...) state.warnings[#state.warnings + 1] = scope .. ": " .. string.format(message, ...) end
		Logger.error = function(scope, message, ...) state.errors[#state.errors + 1] = scope .. ": " .. string.format(message, ...) end
		package.loaded[M.OWNER] = nil
		state.module = require(M.OWNER)
		state.new = function(overrides) return state.module.new(owner_options(state, overrides)) end
		state.options = function(overrides) return owner_options(state, overrides) end
		if options.build ~= false then state.owner = state.new(options.overrides) end
		body(state)
	end, debug.traceback)
	Logger.warn, Logger.error = warn, err
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not ok then error(reason, 0) end
end

--- Runs a body with an owner over the production ports and a manager that
--- answers from the manager's own source file.
--- @param body function Receives the state; state.answer is the manager's.
--- @param case table|nil { path, text, overrides } of an unauthentic setup.
function M.with_issued(body, case)
	case = case or {}
	M.with({ build = false, text = case.text, prepare = function(state)
		local ports = state
		package.loaded["settings.engine.paths"] = { config = function() return ports.route end }
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function()
			ports.calls.read = ports.calls.read + 1
			if ports.on then ports.on("read", ports.calls.read) end
			return ports.bytes, ports.status
		end }
	end }, function(state)
		local path = case.path or package.searchpath(M.MANAGER, package.path)
		-- Compiled under the manager's file name: the owner trusts that source only.
		local observe = assert(loadstring("local state = ... return function(...) return state.observe(...) end", "@" .. path))(state)
		function state.observe(owner, configured)
			state.asked = { owner, configured }
			return state.answer
		end
		state.answer, state.manager = true, { managed_pair_options_current = observe }
		if case.manager ~= nil then state.manager = case.manager end
		package.loaded[M.MANAGER] = state.manager
		local options = state.options()
		options.files, options.route = nil, nil
		for name, value in pairs(case.overrides or {}) do options[name] = value end
		state.owner = state.module.new(options)
		state.issued = state.owner.engine_options({ tab = 300 })
		function state.current() return state.module.buffered_settings_current(state.issued) end
		body(state)
	end)
end

--- Runs an act during the nth question of one port, and nothing afterwards.
--- @param state table Controlled state.
--- @param port string "read", "route" or "pause".
--- @param nth integer Which question.
--- @param act function What happens during it.
function M.during(state, port, nth, act)
	state.calls = { read = 0, route = 0, pause = 0 }
	state.on = function(asked, count)
		if asked == port and count == nth then
			state.on = nil
			act()
		end
	end
end

--- How many questions of each port one call asks.
--- @param state table Controlled state.
--- @param call function The call to watch.
--- @return table counts
function M.questions(state, call)
	state.calls, state.on = { read = 0, route = 0, pause = 0 }, nil
	call()
	local counts = state.calls
	state.calls = { read = 0, route = 0, pause = 0 }
	return counts
end

--- Asserts that a call answers no before it opens the configuration file.
--- @param state table Controlled state.
--- @param call function The refused call.
--- @param label string Case name.
function M.assert_unread(state, call, label)
	local answer
	local counts = M.questions(state, function() answer = call() end)
	helpers.assert_true(answer == nil or answer == false, label .. ": refused")
	helpers.assert_eq(counts.read, 0, label .. ": the file is not even read")
end

--- Asserts that a call raises, and that its reason names the refusal.
--- @param call function The refused call.
--- @param text string Words of the reason.
--- @param label string|nil Case name.
function M.assert_raises(call, text, label)
	local ok, reason = pcall(call)
	helpers.assert_eq(ok, false, (label or text) .. ": must be refused")
	helpers.assert_true(tostring(reason):find(text, 1, true) ~= nil, (label or text) .. ": " .. tostring(reason))
end

--- Whether one collected log line holds every given part.
--- @param lines table Collected lines.
--- @param ... string Parts.
--- @return boolean
function M.said(lines, ...)
	for _, line in ipairs(lines) do
		local all = true
		for _, part in ipairs({ ... }) do all = all and line:find(part, 1, true) ~= nil end
		if all then return true end
	end
	return false
end

return M
