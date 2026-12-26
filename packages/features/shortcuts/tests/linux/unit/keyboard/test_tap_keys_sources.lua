--- tests/unit/shortcuts/keyboard/test_tap_keys_sources.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Keys, Sources And Claims (Linux)
--- DESCRIPTION:
--- What the tap keys read and report (key list, stored actions, outdated
--- entries), what another owner is told about them (publication, parameter
--- domain, collision claims), how a change retires a queued press, and the
--- label of a key.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local Paths = require("core.fs.engine.paths")
local Outdated = require("settings.engine.migration.outdated")
local Manifest = require("menu.engine.manifest_reader")

local CAPTURE_LEFT = '[shortcuts.tap_keys]\nnumber_row_left = "screen_capture"\n'
local LEFT = { code = 41, mods = {} }

--- Runs a body over a fresh module, a throwaway config.toml and queued work.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param body function Receives (TapKeys, seen).
local function with_keys(content, body)
	local path = os.tmpname()
	if content then Sandbox.write_bytes(path, content) else os.remove(path) end
	local restore = helpers.keep_loaded({ "shortcuts.engine.tap_keys", "settings.engine.paths",
		"gestures.engine.manager" })
	local seen = { path = path, queue = {}, fired = {}, active = true, asked = 0, reads = 0 }
	local routes = { config = function() return path end }
	package.loaded["settings.engine.paths"] = routes
	seen.routes = routes
	seen.catalogue = {
		is_assignable = function(id) return id == "screen_capture" or id == "send_text" end,
		execute_action = function(action) seen.fired[#seen.fired + 1] = action end,
	}
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.tap_keys"] = nil
	local read, shared = Writer.read_classified, Paths.shared
	Writer.read_classified = function(asked, ...)
		if asked == path then seen.reads = seen.reads + 1 end
		return read(asked, ...)
	end
	seen.counting_read = Writer.read_classified
	Outdated.reset_for_tests()
	local ok, err = pcall(function()
		local TapKeys = require("shortcuts.engine.tap_keys")
		seen.ports = {
			is_active = function() seen.asked = seen.asked + 1 return seen.active end,
			defer = function(fn) seen.queue[#seen.queue + 1] = fn return true end,
		}
		body(TapKeys, seen)
	end)
	Writer.read_classified, Paths.shared = read, shared
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- Whether one line of a level holds a text.
local function has(lines, level, text)
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(text, 1, true) then return true end
	end
	return false
end

--- Points the shared key list at a throwaway file.
local function redirect_list(content, body)
	local list = os.tmpname()
	if content then Sandbox.write_bytes(list, content) else os.remove(list) end
	local real = Paths.shared
	Paths.shared = function(rel)
		if rel == "shortcuts/data/actions/tap_keys.json" then return list end
		return real(rel)
	end
	local ok, err = pcall(body, list)
	Paths.shared = real
	os.remove(list)
	if not ok then error(err, 0) end
end

local function full_state(TapKeys, left)
	local assignments = {}
	for _, key in ipairs(TapKeys.keys()) do assignments[key.id] = "none" end
	assignments.number_row_left = left or "none"
	return { assignments = assignments }
end

helpers.describe("tap keys: the shared key list", function()
	helpers.it("tap-sources: a missing list raises with its path", function()
		with_keys(nil, function(TapKeys)
			redirect_list(nil, function(list)
				local ok, err = pcall(TapKeys.keys)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("tap_keys: cannot read " .. list, 1, true) ~= nil, tostring(err))
			end)
		end)
	end)

	helpers.it("tap-sources: an entry without its id or evdev code is refused", function()
		for _, content in ipairs({ '{"keys":[{"linux":41}]}', '{"keys":[{"id":"number_row_left"}]}' }) do
			with_keys(nil, function(TapKeys)
				redirect_list(content, function()
					local ok, err = pcall(TapKeys.keys)
					helpers.assert_eq(ok, false, content)
					helpers.assert_true(tostring(err):find("lacks its id or evdev code", 1, true) ~= nil, tostring(err))
				end)
			end)
		end
	end)

	helpers.it("tap-sources: a reset reads the list again", function()
		with_keys(nil, function(TapKeys)
			helpers.assert_eq(#TapKeys.keys(), 3)
			redirect_list('{"keys":[{"id":"number_row_left","linux":41}]}', function()
				helpers.assert_eq(#TapKeys.keys(), 3, "read once")
				TapKeys._reset()
				helpers.assert_eq(#TapKeys.keys(), 1)
			end)
		end)
	end)

	helpers.it("tap-sources: the read list is published, with each key's binding domain", function()
		with_keys(nil, function(TapKeys)
			TapKeys.keys()
			local published = TapKeys.published_binding_catalogue()
			helpers.assert_not_nil(published)
			helpers.assert_eq(published.slots, { number_row_left = true, number_row_right_1 = true,
				number_row_right_2 = true })
			for _, key in ipairs(TapKeys.keys()) do
				helpers.assert_eq(TapKeys.configuration_domain(TapKeys.binding_id(key.id)), "tap_key", key.id)
			end
			helpers.assert_eq(TapKeys.configuration_domain("tap_key__number_row_top"), nil)
			helpers.assert_eq(TapKeys.configuration_domain("keyboard__primary_a"), nil)
		end)
	end)
end)

helpers.describe("tap keys: presses and paths", function()
	helpers.it("tap-sources: a modifier keeps an assigned key's own character", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			for _, name in ipairs({ "ctrl", "shift", "alt", "altgr", "meta" }) do
				helpers.assert_eq(TapKeys.on_key({ code = 41, mods = { [name] = true } }), false, name)
			end
			helpers.assert_eq(#seen.queue, 0)
			helpers.assert_eq(TapKeys.on_key({ code = 41, mods = { fn = true } }), true)
		end)
	end)

	helpers.it("tap-sources: a list with no path is named as unreadable", function()
		with_keys(nil, function(TapKeys)
			local real = Paths.shared
			Paths.shared = function() return nil end
			local ok, err = pcall(TapKeys.keys)
			Paths.shared = real
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("tap_keys: cannot read nil", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("tap keys: stored actions", function()
	helpers.it("tap-sources: a retired action is reported once, unmarked and run as none", function()
		local content = '[shortcuts.tap_keys]\nnumber_row_left = "retired"\nnumber_row_right_1 = "none"\n'
		with_keys(content, function(TapKeys)
			local action, marked = nil, {}
			local lines = logged(function()
				action = TapKeys.get_action("number_row_left")
				TapKeys.mark_config_reads(Codec.decode(content),
					function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			end)
			helpers.assert_eq(action, "none")
			helpers.assert_eq(marked, { "shortcuts.tap_keys.number_row_right_1" })
			helpers.assert_true(has(lines, "warn",
				"'shortcuts.tap_keys.number_row_left' ignored (action 'retired' no longer exists)"),
				table.concat(lines, "\n"))
			helpers.assert_eq(has(lines, "warn", "holds unknown action"), false, "one report, not two")
			helpers.assert_eq(has(lines, "warn", "number_row_right_1"), false, "none is a stored choice")
			helpers.assert_true(has(lines, "info", "Tap keys loaded"))
			helpers.assert_eq(TapKeys.get_action("number_row_top"), "none")
		end)
	end)

	helpers.it("tap-sources: a section of another shape names its own path", function()
		for content, path in pairs({ ["shortcuts = 3\n"] = "'shortcuts'",
			["[shortcuts]\ntap_keys = 3\n"] = "'shortcuts.tap_keys'" }) do
			with_keys(content, function(TapKeys)
				local lines = logged(function() TapKeys.get_action("number_row_left") end)
				helpers.assert_true(has(lines, "warn", path .. " ignored"), table.concat(lines, "\n"))
			end)
		end
	end)

	helpers.it("tap-sources: without a catalogue the unrun id is named", function()
		with_keys(CAPTURE_LEFT, function(TapKeys)
			package.loaded["gestures.engine.manager"] = nil
			local preload = package.preload["gestures.engine.manager"]
			package.preload["gestures.engine.manager"] = function() error("not built yet") end
			local ran, lines = pcall(logged, function() TapKeys.get_action("number_row_left") end)
			package.preload["gestures.engine.manager"] = preload
			helpers.assert_true(ran, tostring(lines))
			helpers.assert_true(has(lines, "warn", "'number_row_left' holds unknown action 'screen_capture'"),
				table.concat(lines, "\n"))
		end)
	end)

	helpers.it("tap-sources: a candidate checks what a scope wrote and the shipped defaults", function()
		with_keys(nil, function(TapKeys, seen)
			local stored = { shortcuts = { tap_keys = { number_row_left = "retired" } } }
			helpers.assert_eq(TapKeys.configuration_candidate(stored).assignments.number_row_left, "none")
			for _, value in ipairs({ "retired", 3 }) do
				local ok, err = pcall(TapKeys.configuration_candidate,
					{ shortcuts = { tap_keys = { number_row_left = value } } }, true)
				helpers.assert_eq(ok, false, "a written value must be assignable")
				helpers.assert_true(tostring(err):find("invalid tap-key assignment: number_row_left", 1, true) ~= nil,
					tostring(err))
			end
			for _, value in ipairs({ "none", "send_text" }) do
				helpers.assert_eq(TapKeys.configuration_candidate(
					{ shortcuts = { tap_keys = { number_row_left = value } } }, true).assignments.number_row_left, value)
			end
			local real = Manifest.default_for
			for _, default in ipairs({ "not_an_action", 3 }) do
				Manifest.default_for = function() return default end
				local ran, err = pcall(TapKeys.configuration_candidate, {})
				Manifest.default_for = real
				helpers.assert_eq(ran, false)
				helpers.assert_true(tostring(err):find("invalid tap-key assignment: ", 1, true) ~= nil, tostring(err))
			end
			package.loaded["gestures.engine.manager"] = nil
			local preload = package.preload["gestures.engine.manager"]
			package.preload["gestures.engine.manager"] = function() error("not built yet") end
			local ran, err = pcall(TapKeys.configuration_candidate, {})
			local applied_owner = {}
			TapKeys.acquire_configuration(applied_owner)
			local applied = TapKeys.apply_configuration(applied_owner, full_state(TapKeys))
			package.preload["gestures.engine.manager"] = preload
			package.loaded["gestures.engine.manager"] = seen.catalogue
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(err):find("tap-key action catalogue is unavailable", 1, true) ~= nil,
				tostring(err))
			helpers.assert_eq(applied, false)
		end)
	end)

	helpers.it("tap-sources: an external change is named, an unreadable file is not one", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.get_action("number_row_left")
			local read = Writer.read_classified
			Writer.read_classified = function() return nil, "error", "EACCES" end
			local lines = logged(function()
				helpers.assert_eq(TapKeys.set_action("number_row_left", "send_text"), false)
			end)
			Writer.read_classified = read
			helpers.assert_eq(has(lines, "warn", "changed externally"), false)
			Sandbox.write_bytes(seen.path, '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n')
			lines = logged(function()
				helpers.assert_eq(TapKeys.set_action("number_row_right_1", "send_text"), false)
			end)
			helpers.assert_true(has(lines, "warn", "changed externally"), table.concat(lines, "\n"))
		end)
	end)

	helpers.it("tap-sources: an owner taken while the file is read cancels the edit", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.get_action("number_row_left")
			local read = Writer.read_classified
			Writer.read_classified = function(...)
				local owner = {}
				TapKeys.acquire_configuration(owner)
				TapKeys.release_configuration(owner)
				return read(...)
			end
			local ran, answered = pcall(TapKeys.set_action, "number_row_left", "send_text")
			Writer.read_classified = read
			helpers.assert_true(ran, tostring(answered))
			helpers.assert_eq(answered, false)
			helpers.assert_eq(Sandbox.read_bytes(seen.path), CAPTURE_LEFT)
		end)
	end)
end)

helpers.describe("tap keys: what never reads the file or asks", function()
	helpers.it("tap-sources: another key, or an edit while owned, reads nothing", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			helpers.assert_eq(TapKeys.on_key({ code = 30, mods = {} }), false)
			local owner = {}
			TapKeys.acquire_configuration(owner)
			local lines = logged(function()
				helpers.assert_eq(TapKeys.set_action("number_row_top", "send_text"), false)
				helpers.assert_eq(TapKeys.on_key(LEFT), false)
			end)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(seen.reads, 0)
			TapKeys._reset()
			helpers.assert_eq(TapKeys.set_action("number_row_left", "send_text"), true, "a reset drops the owner")
		end)
	end)

	helpers.it("tap-sources: a press before wiring or after a reset asks and logs nothing", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.get_action("number_row_left")
			local lines = logged(function() helpers.assert_eq(TapKeys.on_key(LEFT), false) end)
			helpers.assert_eq(lines, {})
			local epochs = 0
			seen.ports.pause_epoch = function() epochs = epochs + 1 return 1 end
			TapKeys.init(seen.ports)
			TapKeys._reset()
			TapKeys.get_action("number_row_left")
			lines = logged(function() helpers.assert_eq(TapKeys.on_key(LEFT), false) end)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(seen.asked, 0)
			helpers.assert_eq(epochs, 0, "the old pause reader is forgotten")
		end)
	end)

	helpers.it("tap-sources: an inactive driver queues nothing", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			seen.active = false
			helpers.assert_eq(TapKeys.on_key(LEFT), false)
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

	helpers.it("tap-sources: a retired press asks the driver nothing more", function()
		local retirements = {
			owner = function(TapKeys)
				local owner = {}
				TapKeys.acquire_configuration(owner)
				TapKeys.release_configuration(owner)
			end,
			applied = function(TapKeys)
				local owner = {}
				TapKeys.acquire_configuration(owner)
				TapKeys.release_configuration(owner)
				TapKeys.acquire_configuration(owner)
				TapKeys.apply_configuration(owner, full_state(TapKeys, "screen_capture"))
				TapKeys.release_configuration(owner)
			end,
			rewired = function(TapKeys, seen)
				TapKeys.init({ is_active = function() return true end, defer = seen.ports.defer })
			end,
			["new pause reader"] = function(TapKeys, seen)
				TapKeys.init({ is_active = seen.ports.is_active, defer = seen.ports.defer,
					pause_epoch = function() return 1 end })
			end,
		}
		for name, retire in pairs(retirements) do
			with_keys(CAPTURE_LEFT, function(TapKeys, seen)
				TapKeys.init(seen.ports)
				helpers.assert_eq(TapKeys.on_key(LEFT), true, name)
				retire(TapKeys, seen)
				local asked = seen.asked
				local lines = logged(seen.queue[1])
				helpers.assert_eq(has(lines, "debug", "fired"), false, name .. ": a retired press is not logged as run")
				helpers.assert_eq(seen.fired, {}, name)
				helpers.assert_eq(seen.asked, asked, name)
			end)
		end
	end)

	helpers.it("tap-sources: a catalogue gone before delivery runs nothing", function()
		with_keys(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.init(seen.ports)
			helpers.assert_eq(TapKeys.on_key(LEFT), true)
			package.loaded["gestures.engine.manager"] = nil
			local preload = package.preload["gestures.engine.manager"]
			package.preload["gestures.engine.manager"] = function() error("gone") end
			local ran, err = pcall(seen.queue[1])
			package.preload["gestures.engine.manager"] = preload
			helpers.assert_true(ran, tostring(err))
			helpers.assert_eq(seen.fired, {})
		end)
	end)

	helpers.it("tap-sources: an applied map replaces a held read failure for good", function()
		with_keys("[shortcuts.tap_keys\n", function(TapKeys, seen)
			local Monotonic = require("core.logger.engine.monotonic")
			local Activity = require("core.events.input_activity")
			local now = Monotonic.now_ms()
			helpers.assert_eq(pcall(TapKeys.get_action, "number_row_left"), false)
			local owner = {}
			TapKeys.acquire_configuration(owner)
			helpers.assert_eq(TapKeys.apply_configuration(owner, full_state(TapKeys, "send_text")), true)
			TapKeys.release_configuration(owner)
			Sandbox.write_bytes(seen.path, CAPTURE_LEFT)
			Activity._reset()
			helpers.assert_eq(TapKeys.retry_failed_load(now + 3600000), false)
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "send_text")
		end)
	end)

	helpers.it("tap-sources: a reset forgets a held read failure", function()
		with_keys("[shortcuts.tap_keys\n", function(TapKeys, seen)
			helpers.assert_eq(pcall(TapKeys.get_action, "number_row_left"), false)
			Sandbox.write_bytes(seen.path, CAPTURE_LEFT)
			TapKeys._reset()
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "screen_capture")
		end)
	end)

	helpers.it("tap-sources: a wrong pause reader is named", function()
		with_keys(nil, function(TapKeys, seen)
			local ok, err = pcall(TapKeys.init, { is_active = seen.ports.is_active, defer = seen.ports.defer,
				pause_epoch = 3 })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("pause_epoch must be a function", 1, true) ~= nil, tostring(err))
		end)
	end)
end)
