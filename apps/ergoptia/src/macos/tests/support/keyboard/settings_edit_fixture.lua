--- tests/support/keyboard/settings_edit_fixture.lua

--- ==============================================================================
--- MODULE: Settings Edit Fixture
--- DESCRIPTION:
--- An enabled remap whose settings save, backup files, regeneration and log are
--- recorded, for the tests of the settings the user edits. Every answer of
--- those ports can be chosen call by call: accepted, refused, raised, or
--- followed by a callback that comes back into the remap.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_transaction = require("tests.support.remap_transaction_fixture")

local M = {}

M.KEY, M.OTHER_KEY, M.COMBO = "left_shift", "caps_lock", "left_shift+right_shift"
M.SETTINGS = "/remap/tap_hold.toml"
M.ROWS = "/remap/config.toml"
M.SOURCE = "# the user's own keys\n"

--- The settings a user has before each edit: no field holds a default.
--- @param changes table|nil Fields to replace.
--- @return table settings
function M.user_settings(changes)
	local settings = {
		enabled = true,
		tap_holds_enabled = true,
		key_combinations_enabled = true,
		mod_combos_enabled = true,
		tap_hold_config = {
			[M.KEY] = { tap = "escape", hold = "cmd" },
			[M.OTHER_KEY] = { tap = "none", hold = "ctrl", timeout_ms = 321 },
		},
		mod_combos_config = { [M.COMBO] = { tap = "escape", hold = "cmd", combo = "copy" } },
		tap_hold_timeout_ms = 222,
		lone_modifier_tap_max_ms = 444,
		sticky_timeout_ms = 1111,
		simultaneous_threshold_ms = 77,
		combo_symmetric = true,
	}
	for name, value in pairs(changes or {}) do settings[name] = value end
	return settings
end

--- The shipped recommendation: every field differs from the user's.
--- @return table settings
function M.recommended_settings()
	return {
		tap_holds_enabled = false,
		key_combinations_enabled = false,
		mod_combos_enabled = false,
		tap_hold_config = { [M.KEY] = { tap = "copy", hold = "shift" }, [M.OTHER_KEY] = { tap = "return", hold = "none" } },
		mod_combos_config = { [M.COMBO] = { tap = "paste", hold = "none", combo = "none" } },
		tap_hold_timeout_ms = 200,
		lone_modifier_tap_max_ms = 500,
		sticky_timeout_ms = 2000,
		simultaneous_threshold_ms = 50,
		combo_symmetric = false,
	}
end

--- The neutral settings: nothing is bound.
--- @return table settings
function M.neutral_settings()
	local settings = M.recommended_settings()
	settings.tap_hold_config = { [M.KEY] = { tap = "none", hold = "none" }, [M.OTHER_KEY] = { tap = "none", hold = "none" } }
	settings.mod_combos_config = { [M.COMBO] = { tap = "none", hold = "none", combo = "none" } }
	settings.tap_hold_timeout_ms = 201
	settings.simultaneous_threshold_ms = 51
	return settings
end

--- A deep copy, so a later publication cannot rewrite the evidence.
local function clone(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, item in pairs(value) do copy[key] = clone(item) end
	return copy
end
M.clone = clone

--- The persisted fields of a saved payload, without the live state beside them.
local function persisted(payload)
	local settings = {}
	for name in pairs(M.user_settings()) do settings[name] = clone(payload[name]) end
	return settings
end

--- Records the save port: `desk.save_answers` holds one answer per call, a list
--- of returned values, "raise", or a function giving either.
local function record_saves(desk)
	desk.saves, desk.save_answers = {}, {}
	desk.config.save_user_config = function(settings, path, overwrite, expected, intent)
		desk.saves[#desk.saves + 1] = { settings = persisted(settings), path = path, overwrite = overwrite,
			expected = clone(expected), intent = clone(intent) }
		local answer = table.remove(desk.save_answers, 1)
		if type(answer) == "function" then answer = answer(settings) end
		if answer == "raise" then error("the disk went away") end
		if answer == nil then return true end
		return answer[1], answer[2], answer[3]
	end
end

--- Records the regeneration port: an answer is a function receiving the terminal
--- callback; without one the request is accepted and its terminal kept.
local function record_regenerations(desk)
	desk.terminals, desk.regenerate_answers, desk.regenerations = {}, {}, 0
	desk.real_regenerate = desk.remap.regenerate
	desk.remap.regenerate = function(on_done)
		desk.regenerations = desk.regenerations + 1
		desk.terminals[#desk.terminals + 1] = on_done
		local answer = table.remove(desk.regenerate_answers, 1)
		if answer then return answer(on_done) end
		return true
	end
end

--- Puts the settings files in memory: `desk.reads[path]` replaces what a read
--- answers, `desk.writes[path]` what a write answers.
local function record_files(desk)
	desk.files, desk.reads, desk.writes, desk.read_paths = { [M.SETTINGS] = M.SOURCE }, {}, {}, {}
	local files = require("core.fs.adapters.file_system")
	desk.file_system = files
	files.read_with_status = function(path)
		desk.read_paths[#desk.read_paths + 1] = path
		if desk.reads[path] then return desk.reads[path]() end
		local content = desk.files[path]
		return content, content and "ok" or "absent"
	end
	files.write_if_unchanged = function(path, content, expected)
		if desk.writes[path] then return desk.writes[path](content, expected) end
		local current = desk.files[path]
		if (expected.status == "absent" and current ~= nil)
			or (expected.status == "ok" and current ~= expected.content) then return false, "changed" end
		desk.files[path] = content
		return true
	end
	files.remove_if_unchanged = function(path, expected)
		if desk.files[path] ~= expected.content then return false, "changed" end
		desk.files[path] = nil
		return true
	end
	package.loaded["settings.engine.paths"].get = function(name)
		assert(name == "TapHoldConfigPath", "unexpected path key " .. tostring(name))
		return M.SETTINGS
	end
end

--- Records every rendered log line by level.
local function record_log(desk)
	desk.log = {}
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(_, message, ...)
			desk.log[#desk.log + 1] = { level = level, text = string.format(message, ...) }
		end
	end
	--- Counts the lines of one level naming every given fact.
	function desk.logged(level, ...)
		local count = 0
		for _, line in ipairs(desk.log) do
			local found = line.level == level
			for _, fact in ipairs({ ... }) do found = found and line.text:find(fact, 1, true) ~= nil end
			if found then count = count + 1 end
		end
		return count
	end
end

--- The upvalue a function closes over: a guard that every caller of today
--- already satisfies is still exercised on the function that holds it.
--- @param owner function
--- @param wanted string
--- @return integer index
--- @return any value
function M.upvalue(owner, wanted)
	local index = 1
	while true do
		local name, value = debug.getupvalue(owner, index)
		if name == nil then error("no upvalue " .. wanted) end
		if name == wanted then return index, value end
		index = index + 1
	end
end

--- Wraps a loaded remap with the recorded ports.
--- @param remap table keyboard.engine.
--- @param calls table remap_transaction_fixture observations.
--- @return table desk
function M.desk(remap, calls)
	local desk = { remap = remap, calls = calls, config = package.loaded["keyboard.engine.runtime.config"] }
	desk.config.build_recommended_state = M.recommended_settings
	desk.config.build_default_state = M.neutral_settings
	record_log(desk)
	record_files(desk)
	record_saves(desk)
	record_regenerations(desk)

	--- A public callback and the list of what it received, `n` arguments included.
	function desk.outcomes()
		local received = {}
		return function(...) received[#received + 1] = table.pack(...) end, received
	end
	--- Puts the bridge in a state while a port is being asked, as its own
	--- lifecycle would, and returns what puts it back.
	function desk.force(name, value)
		local owner = (name == "_running" or name == "_shutdown_requested") and remap.is_running
			or remap.has_pending_settings_save
		local index, before = M.upvalue(owner, name)
		debug.setupvalue(owner, index, value)
		return function() debug.setupvalue(owner, index, before) end
	end
	--- Gives the user their settings and forgets how they were written.
	function desk.seed(changes)
		if remap.TAP_HOLD_KEYS and #remap.TAP_HOLD_KEYS == 1 then remap.TAP_HOLD_KEYS[2] = { id = M.OTHER_KEY } end
		desk.regenerate_answers = { function(on_done) on_done(true, "ready"); return true end }
		helpers.assert_true(remap.restore_settings(M.user_settings(changes)), "the user's settings are in force")
		desk.saves, desk.save_answers, desk.log, desk.regenerations = {}, {}, {}, 0
		desk.terminals, desk.regenerate_answers, desk.read_paths = {}, {}, {}
	end
	return desk
end

M.CANDIDATE = "# the edited keys\n"

--- A save answer that did publish its bytes, with the receipt the real Config gives.
--- @param desk table
--- @param saved any First value the save answers.
--- @param cleanup function|nil Native cleanup still owed.
--- @return function answer
function M.published(desk, saved, cleanup)
	return function()
		desk.files[M.SETTINGS] = M.CANDIDATE
		return { saved, nil, { path = M.SETTINGS, source = { status = "ok", content = M.SOURCE },
			candidate = M.CANDIDATE, verify_absence = true, publication_cleanup = cleanup } }
	end
end

--- Runs a body over an enabled remap holding the user's settings.
--- @param body function Receives the desk and the transaction fixture.
--- @param options table|nil remap_transaction_fixture options; `seed = false` keeps its own settings.
function M.with_desk(body, options)
	with_transaction(function(fixture)
		local remap, calls = fixture.load_enabled_remap(options)
		local desk = M.desk(remap, calls)
		if not (options and options.seed == false) then desk.seed() end
		body(desk, fixture)
	end)
end

--- Whether a desk can serve another case: the bridge runs and owes nothing.
--- It then gets its settings, files and lease back.
--- @param desk table
--- @return boolean ready
local function reset(desk)
	if not desk.remap.is_running() or desk.remap.has_pending_settings_save() then return false end
	desk.calls.lease_phase, desk.calls.activation_blocked = "active", false
	desk.calls.set_paused(false)
	desk.files, desk.reads, desk.writes = { [M.SETTINGS] = M.SOURCE }, {}, {}
	desk.seed()
	return true
end

--- Runs a body once per case, on one desk for as long as it is left settled:
--- loading a remap costs more than most cases.
--- @param cases table Name or index -> case.
--- @param body function Receives the desk, the name and the case.
function M.each(cases, body)
	local names, index = {}, 1
	for name in pairs(cases) do names[#names + 1] = name end
	while index <= #names do
		M.with_desk(function(desk)
			repeat
				body(desk, tostring(names[index]), cases[names[index]])
				index = index + 1
			until index > #names or not reset(desk)
		end)
	end
end

--- Asserts one public callback was called once with exactly these values.
--- @param received table List of desk.outcomes().
--- @param expected table Expected arguments.
--- @param message string|nil
function M.assert_outcome(received, expected, message)
	helpers.assert_eq(#received, 1, (message or "the caller") .. ": answered exactly once")
	helpers.assert_eq({ table.unpack(received[1], 1, received[1].n) }, expected, message)
	helpers.assert_eq(received[1].n, #expected, message)
end

return M
