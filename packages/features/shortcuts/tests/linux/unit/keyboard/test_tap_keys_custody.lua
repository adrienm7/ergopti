--- tests/unit/shortcuts/keyboard/test_tap_keys_custody.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Keys, Refusals And Custody (Linux)
--- DESCRIPTION:
--- What a press answers when it cannot be decided or queued, what an edit
--- refuses and says, what a configuration applies, and that a reset or an
--- exclusive owner retires what was queued.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")

local TAG = "shortcuts.engine.tap_keys"
local ACTIONS = { screen_capture = true, send_text = true }
local LEFT = { code = 41, mods = {} }

--- Runs a body over a fresh module, a throwaway config.toml and queued work.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param body function Receives (TapKeys, seen).
local function with_keys(content, body)
	local path = os.tmpname()
	if content then Sandbox.write_bytes(path, content) else os.remove(path) end
	local restore = helpers.keep_loaded({ "shortcuts.engine.tap_keys", "settings.engine.paths",
		"gestures.engine.manager" })
	local seen = { path = path, queue = {}, fired = {}, accept = true, active = true }
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	seen.catalogue = {
		is_assignable = function(id) return ACTIONS[id] == true end,
		execute_action = function(action, binding) seen.fired[#seen.fired + 1] = action .. "@" .. binding end,
	}
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.tap_keys"] = nil
	local ok, err = pcall(function()
		local TapKeys = require("shortcuts.engine.tap_keys")
		seen.ports = {
			is_active = function() return seen.active end,
			defer = function(fn) seen.queue[#seen.queue + 1] = fn return seen.accept end,
		}
		body(TapKeys, seen)
	end)
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

local CAPTURE_LEFT = '[shortcuts.tap_keys]\nnumber_row_left = "screen_capture"\n'

--- The lines of one level.
local function of_level(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line end
	end
	return out
end

--- Answers every read of `path` with a failure while the body runs.
local function unreadable(path, body)
	local real = Writer.read_classified
	Writer.read_classified = function(asked, ...)
		if asked == path then return nil, "error", "EACCES" end
		return real(asked, ...)
	end
	local ok, err = pcall(body)
	Writer.read_classified = real
	if not ok then error(err, 0) end
end

--- Every key mapped to "none", with the given overrides.
local function full_state(TapKeys, overrides)
	local assignments = {}
	for _, key in ipairs(TapKeys.keys()) do assignments[key.id] = "none" end
	for id, action in pairs(overrides or {}) do assignments[id] = action end
	return { assignments = assignments }
end

helpers.describe("tap keys: loading", function()
	helpers.it("tap-custody: an unreadable file raises with its cause", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			unreadable(seen.path, function()
				local lines = logged(function()
					local ok, err = pcall(TapKeys.get_action, "number_row_left")
					helpers.assert_eq(ok, false)
					helpers.assert_true(tostring(err):find("cannot read configuration: EACCES", 1, true) ~= nil,
						tostring(err))
				end)
				helpers.assert_eq(#of_level(lines, "error"), 1)
				helpers.assert_true(of_level(lines, "error")[1]:find(TAG .. " Tap keys not loaded", 1, true) ~= nil)
			end)
		end)
	end)

	helpers.it("tap-custody: a section of another shape is reported and read as unset", function()
		for _, content in ipairs({ "shortcuts = 3\n", "[shortcuts]\ntap_keys = 3\n" }) do
			with_keys(content, function(TapKeys)
				helpers.assert_eq(TapKeys.get_action("number_row_left"), "none", content)
				local marked = {}
				TapKeys.mark_config_reads(require("core.text.engine.toml_codec").decode(content),
					function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
				helpers.assert_eq(marked, {}, content)
			end)
		end
	end)

	helpers.it("tap-custody: without a catalogue the stored ids are kept for cleanup and left unrun", function()
		with_keys('[shortcuts.tap_keys]\nnumber_row_left = "retired_action"\n', function(TapKeys, seen)
			package.loaded["gestures.engine.manager"] = nil
			local preload = package.preload["gestures.engine.manager"]
			package.preload["gestures.engine.manager"] = function() error("not built yet") end
			local ok, err = pcall(function()
				local marked = {}
				TapKeys.mark_config_reads({ shortcuts = { tap_keys = { number_row_left = "retired_action" } } },
					function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
				helpers.assert_eq(marked, { "shortcuts.tap_keys.number_row_left" },
					"nothing can be proved outdated, so the cleanup keeps it")
				helpers.assert_eq(TapKeys.get_action("number_row_left"), "none", "an unproved id never runs")
				helpers.assert_eq(TapKeys.set_action("number_row_left", "screen_capture"), false,
					"no action can be admitted without the catalogue")
				helpers.assert_eq(Sandbox.read_bytes(seen.path),
					'[shortcuts.tap_keys]\nnumber_row_left = "retired_action"\n')
			end)
			package.preload["gestures.engine.manager"] = preload
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("tap keys: editing", function()
	helpers.it("tap-custody: a stored edit answers true and says what it bound", function()
		with_keys(nil, function(TapKeys, seen)
			local answered
			local lines = logged(function() answered = TapKeys.set_action("number_row_left", "send_text") end)
			helpers.assert_eq(answered, true)
			helpers.assert_true(Sandbox.read_bytes(seen.path):find("send_text", 1, true) ~= nil)
			local info = of_level(lines, "info")
			helpers.assert_true(info[#info]:find("number_row_left", 1, true) ~= nil, tostring(info[#info]))
		end)
	end)

	helpers.it("tap-custody: an unknown key or action is refused, named and not written", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			local first, second
			local lines = logged(function()
				first = TapKeys.set_action("number_row_top", "send_text")
				second = TapKeys.set_action("number_row_left", "no_such_action")
			end)
			helpers.assert_eq({ first, second }, { false, false })
			helpers.assert_eq(#of_level(lines, "error"), 1, "the unknown key")
			helpers.assert_true(of_level(lines, "error")[1]:find("number_row_top", 1, true) ~= nil)
			helpers.assert_eq(#of_level(lines, "warn"), 1, "the unknown action")
			helpers.assert_eq(Sandbox.read_bytes(seen.path), CAPTURE_LEFT)
		end)
	end)

	helpers.it("tap-custody: an unreadable or refused file keeps the live assignment", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "screen_capture")
			unreadable(seen.path, function()
				helpers.assert_eq(TapKeys.set_action("number_row_left", "send_text"), false)
			end)
			Writer.refuse_writes(seen.path, "injected")
			local answered
			local lines = logged(function() answered = TapKeys.set_action("number_row_left", "send_text") end)
			helpers.assert_eq(answered, false)
			local errors = of_level(lines, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("could not persist tap key 'number_row_left'", 1, true) ~= nil, errors[1])
			helpers.assert_true(errors[1]:find("remain refused", 1, true) ~= nil, errors[1])
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "screen_capture")
			helpers.assert_eq(Sandbox.read_bytes(seen.path), CAPTURE_LEFT)
		end)
	end)
end)

helpers.describe("tap keys: configuration owner", function()
	helpers.it("tap-custody: an owner locks edits, presses and wiring, and only it releases", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			local owner = {}
			helpers.assert_eq(TapKeys.acquire_configuration("owner"), false, "a token is a table")
			helpers.assert_eq(TapKeys.acquire_configuration(owner), true)
			helpers.assert_eq(TapKeys.acquire_configuration({}), false)
			helpers.assert_eq(TapKeys.on_key(LEFT), false, "a held configuration keeps no key")
			helpers.assert_eq(TapKeys.set_action("number_row_left", "send_text"), false)
			helpers.assert_eq(TapKeys.init(seen.ports), false)
			helpers.assert_eq(TapKeys.capture_collision_inventory(), nil)
			helpers.assert_eq(TapKeys.configuration_snapshot({}), nil)
			helpers.assert_eq(TapKeys.apply_configuration({}, full_state(TapKeys)), false)
			helpers.assert_eq(TapKeys.release_configuration({}), false)
			helpers.assert_eq(TapKeys.configuration_snapshot(owner).assignments.number_row_left, "screen_capture")
			helpers.assert_eq(TapKeys.release_configuration(owner), true)
			helpers.assert_eq(TapKeys.release_configuration(owner), false)
			helpers.assert_eq(TapKeys.on_key(LEFT), true)
		end)
	end)

	helpers.it("tap-custody: only a complete, known map is applied", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			local owner = {}
			helpers.assert_true(TapKeys.acquire_configuration(owner))
			local partial = full_state(TapKeys)
			partial.assignments.number_row_left = nil
			local extra = full_state(TapKeys)
			extra.assignments.number_row_top = "none"
			local unknown = full_state(TapKeys, { number_row_left = "no_such_action" })
			local typed = full_state(TapKeys, { number_row_left = 3 })
			for name, state in pairs({ partial = partial, extra = extra, unknown = unknown, typed = typed,
				empty = {} }) do
				helpers.assert_eq(TapKeys.apply_configuration(owner, state), false, name)
			end
			helpers.assert_eq(TapKeys.apply_configuration(owner, nil), false)
			helpers.assert_eq(TapKeys.configuration_snapshot(owner).assignments.number_row_left, "screen_capture")
			helpers.assert_eq(TapKeys.apply_configuration(owner, full_state(TapKeys, { number_row_left = "send_text" })), true)
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "send_text")
			helpers.assert_eq(Sandbox.read_bytes(seen.path), CAPTURE_LEFT, "applying writes nothing")
		end)
	end)
end)

helpers.describe("tap keys: a press", function()
	helpers.it("tap-custody: events without a code or modifiers", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			helpers.assert_eq(TapKeys.on_key(nil), false)
			helpers.assert_eq(TapKeys.on_key("41"), false)
			helpers.assert_eq(TapKeys.on_key({ mods = {} }), false)
			helpers.assert_eq(TapKeys.on_key({ code = 41 }), true, "a press with no modifier table is plain")
		end)
	end)

	helpers.it("tap-custody: a press before wiring types the key", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			helpers.assert_eq(TapKeys.on_key(LEFT), false)
			TapKeys.init(seen.ports)
			helpers.assert_eq(TapKeys.on_key(LEFT), true)
			TapKeys._reset()
			helpers.assert_eq(TapKeys.on_key(LEFT), false, "a reset forgets the wiring")
		end)
	end)

	helpers.it("tap-custody: a press that cannot be queued is typed and reported", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			seen.accept = false
			local answered
			local lines = logged(function() answered = TapKeys.on_key(LEFT) end)
			helpers.assert_eq(answered, false)
			helpers.assert_eq(#of_level(lines, "error"), 1)
		end)
	end)

	helpers.it("tap-custody: a reset or an owner retires the queued action", function()
		for _, retire in ipairs({ "reset", "owner" }) do
			with_keys(CAPTURE_LEFT, function(TapKeys, seen)
				TapKeys.init(seen.ports)
				helpers.assert_eq(TapKeys.on_key(LEFT), true)
				if retire == "reset" then
					TapKeys._reset()
					TapKeys.init(seen.ports)
				else
					local owner = {}
					helpers.assert_true(TapKeys.acquire_configuration(owner))
					helpers.assert_true(TapKeys.release_configuration(owner))
				end
				seen.queue[1]()
				helpers.assert_eq(seen.fired, {}, retire)
			end)
		end
	end)

	helpers.it("tap-custody: a pause lifetime that ends before delivery retires the action", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			local epoch = 1
			seen.ports.pause_epoch = function() return epoch end
			TapKeys.init(seen.ports)
			helpers.assert_eq(TapKeys.on_key(LEFT), true)
			seen.queue[1]()
			helpers.assert_eq(seen.fired, { "screen_capture@tap_key__number_row_left" })
			helpers.assert_eq(TapKeys.on_key(LEFT), true)
			epoch = 2
			seen.queue[2]()
			helpers.assert_eq(#seen.fired, 1)
			for _, broken in ipairs({ function() error("gone") end, function() return "two" end }) do
				seen.ports.pause_epoch = broken
				TapKeys.init(seen.ports)
				helpers.assert_eq(TapKeys.on_key(LEFT), false, "an unreadable pause keeps the key native")
			end
			helpers.assert_eq(pcall(TapKeys.init, { is_active = seen.ports.is_active, defer = seen.ports.defer,
				pause_epoch = 3 }), false)
		end)
	end)

	helpers.it("tap-custody: wiring needs both ports", function()
		with_keys(nil, function(TapKeys, seen)
			for _, broken in ipairs({ 3, { defer = seen.ports.defer }, { is_active = seen.ports.is_active } }) do
				local ok, err = pcall(TapKeys.init, broken)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("is_active and defer", 1, true) ~= nil, tostring(err))
			end
		end)
	end)
end)
