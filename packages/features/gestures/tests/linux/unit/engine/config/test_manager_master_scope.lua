--- tests/unit/gestures/engine/config/test_manager_master_scope.lua

--- ==============================================================================
--- MODULE: Gesture Master And Scope Transactions
--- DESCRIPTION:
--- The master switch and the restore or clear of the gesture scope commit as a
--- whole, or restore the previous state and keep it owned until they do.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local WRITER = "core.text.engine.toml_codec.writer"
local SCOPE = "gestures.engine.scope"

--- A writer over one in-memory document. `publish` decides what a write does.
local function writer()
	local file = { content = "old", publish = "accept", prepared = true }
	local double = {
		read_classified = function()
			if file.unreadable then error("unreadable") end
			return file.content, "ok"
		end,
		prepare_batch = function()
			if not file.prepared then return false end
			return true, nil, "new", { status = "ok", content = "old" }
		end,
		batch_write = function()
			if file.publish == "accept" then file.content = "new"; return true end
			if file.publish == "refuse" then return false, "disk full" end
			file.content = file.publish
			error("lost acknowledgment")
		end,
	}
	return double, file
end

--- Runs a body over a persisted manager that believes it is reading.
local function transaction(body)
	local double, file = writer()
	Fixture.with_manager({ stubs = { [WRITER] = double },
		init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager, logs)
		file.content = "old"
		manager.start_reading = function()
			manager._test_begin_reading({})
			return true
		end
		manager.enable()
		body(manager, file, logs)
	end)
end

helpers.describe("gestures: the master switch beside a composed scope", function()
	helpers.it("answers a composed scope whose request is refused after a switch", function()
		transaction(function(manager)
			helpers.assert_eq(manager.set_enabled(false), true)
			local participant, answer = manager.scope_participant(), nil
			participant.apply("no such mode", function(committed, detail) answer = { committed, detail } end)
			helpers.assert_eq(answer, { false, "invalid gesture scope mode" })
			participant.revert(function(reverted) answer = reverted end)
			helpers.assert_eq(answer, false, "the switch is no scope to undo")
			helpers.assert_nil(participant.release())
			helpers.assert_eq(participant.pending(), false)
			helpers.assert_eq(manager.is_enabled(), false, "the switch stays as the user left it")
		end)
	end)
end)

helpers.describe("gestures: the master switch commits as a whole", function()
	helpers.it("commits a disable and frees the configuration", function()
		transaction(function(manager, file, logs)
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(file.content, "new")
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
			helpers.assert_eq(Fixture.logged(logs, "error", "Could not advance"), false)
		end)
	end)

	helpers.it("refuses a non-boolean state", function()
		transaction(function(manager, _, logs)
			helpers.assert_eq(manager.set_enabled("off"), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_true(Fixture.logged(logs, "error", "Gesture state must be a boolean"))
		end)
	end)

	helpers.it("changes nothing when the write cannot be prepared", function()
		transaction(function(manager, file)
			file.prepared = false
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(file.content, "old")
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true, "nothing stays owned")
		end)
	end)

	helpers.it("restores the runtime when the write is refused", function()
		transaction(function(manager, file, logs)
			file.publish = "refuse"
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_true(Fixture.logged(logs, "error", "the previous runtime was restored"))
			file.publish = "accept"
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)

	for _, case in ipairs({
		{ name = "the file holds the new state", bytes = "new", committed = true, enabled = false,
			level = "warn", text = "publication was confirmed" },
		{ name = "the file still holds the old one", bytes = "old", committed = false, enabled = true,
			level = "error", text = "the previous runtime was restored" },
		{ name = "the file holds something else", bytes = "other", committed = false, enabled = false,
			level = "error", text = "runtime rollback remains pending" },
	}) do
		helpers.it("after a lost acknowledgment, reads that " .. case.name, function()
			transaction(function(manager, file, logs)
				file.publish = case.bytes
				helpers.assert_eq(manager.set_enabled(false), case.committed)
				helpers.assert_eq(manager.is_enabled(), case.enabled)
				helpers.assert_true(Fixture.logged(logs, case.level, case.text))
			end)
		end)
	end

	helpers.it("keeps the configuration owned while the rollback is unsettled", function()
		transaction(function(manager, file)
			file.publish = "other"
			manager.set_enabled(false)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
			helpers.assert_eq(manager.set_enabled(false), false)
		end)
	end)

	helpers.it("toggles from the state it holds and answers the new one", function()
		transaction(function(manager)
			helpers.assert_eq(manager.toggle(), false)
		end)
	end)
end)

helpers.describe("gestures: what a captured scope state may apply", function()
	helpers.it("captures nothing while the master is on without its reader", function()
		Fixture.with_manager({}, function(manager)
			local state = manager.capture_scope_state()
			helpers.assert_eq({ state.enabled, state.reading }, { false, false })
			manager._test_begin_reading({})
			manager.enable()
			local live = manager.capture_scope_state()
			helpers.assert_eq({ live.enabled, live.reading }, { true, true })
		end)
	end)

	helpers.it("refuses every incomplete or foreign snapshot", function()
		Fixture.with_manager({}, function(manager)
			local breaks = {
				function(s) s.enabled = "no" end,
				function(s) s.reading = nil end,
				function(s) s.enabled, s.reading = true, false end,
				function(s) s.actions = "x" end,
				function(s) s.parameters = nil end,
				function(s) s.actions.tap_3 = nil end,
				function(s) s.actions.tap_3 = "unknown" end,
				function(s) s.actions.tap_9 = "enter" end,
				function(s) s.parameters.nonsense = "x" end,
				function(s) s.parameters.tap_3__open_url = "bad" end,
			}
			for index, damage in ipairs(breaks) do
				local state = manager.capture_scope_state()
				state.actions.tap_2 = "enter"
				damage(state)
				helpers.assert_eq(manager.apply_scope_state(state), false, "damage " .. index)
				helpers.assert_eq(manager.get_action("tap_2"), "none", "damage " .. index)
			end
			helpers.assert_eq(manager.apply_scope_state("state"), false)
			local owner = {}
			local state = manager.capture_scope_state()
			manager.acquire_parameter_configuration(owner)
			helpers.assert_eq(manager.apply_scope_state(state), false)
		end)
	end)
end)

--- A scope owner double recording its calls.
local function scope(outcome)
	local record = { releases = 0, retries = 0, pending = false, options = {} }
	local double = { new = function(options)
		record.options[#record.options + 1] = options
		return {
			apply = function(mode) record.mode = mode; return outcome[1], outcome[2] end,
			release = function() record.releases = record.releases + 1 end,
			pending = function() return record.pending end,
			retry_restore = function()
				record.retries = record.retries + 1
				return record.retry
			end,
			revert = function() return true end,
		}
	end }
	return double, record
end

local function with_scope(outcome, body, init)
	local double, record = scope(outcome)
	Fixture.with_manager({ stubs = { [SCOPE] = double },
		init = init or { persist = true, config_path = "/nowhere/config.toml" } },
		function(manager, logs) body(manager, record, logs) end)
end

helpers.describe("gestures: restoring or clearing the gesture scope", function()
	helpers.it("commits through one owner with a backup of its own, then releases it", function()
		with_scope({ true }, function(manager, record)
			local committed, detail, backup = manager.apply_scope("recommended")
			helpers.assert_eq(committed, true)
			helpers.assert_nil(detail)
			helpers.assert_eq(record.mode, "recommended")
			helpers.assert_eq(record.releases, 1)
			helpers.assert_eq(record.options[1].path, "/nowhere/config.toml")
			helpers.assert_eq(record.options[1].backup_path, backup)
			helpers.assert_true(backup:match("^/nowhere/config%.toml%.gestures%-%d+%-%d+%-1%.bak$") ~= nil, backup)
			local _, _, second = manager.apply_scope("clear")
			helpers.assert_true(second:match("%-2%.bak$") ~= nil, second)
		end)
	end)

	helpers.it("keeps a deferred or refused owner, and logs a refusal", function()
		with_scope({ true }, function(manager, record)
			manager.apply_scope("clear", true)
			helpers.assert_eq(record.releases, 0)
		end)
		with_scope({ false, "busy" }, function(manager, record, logs)
			local committed, detail = manager.apply_scope("clear")
			helpers.assert_eq({ committed, detail }, { false, "busy" })
			helpers.assert_eq(record.releases, 0)
			helpers.assert_true(Fixture.logged(logs, "error", "Gesture scope 'clear' was refused: busy"))
		end)
	end)

	helpers.it("refuses an unknown mode, no persistence, an owned state and unsettled rollback", function()
		with_scope({ true }, function(manager, record)
			helpers.assert_eq({ manager.apply_scope("all") }, { false, "invalid gesture scope mode" })
			local finish = manager.capture_scope_click_retirement()
			helpers.assert_eq({ manager.apply_scope("clear") }, { false, "gesture scope remains owned" })
			finish(false)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			helpers.assert_eq(manager.apply_scope("clear"), false)
			manager.release_parameter_configuration(owner)
			helpers.assert_eq(record.options, {})
		end)
		with_scope({ true }, function(manager)
			helpers.assert_eq({ manager.apply_scope("clear") }, { false, "gesture persistence is not initialized" })
		end, { persist = false })
		with_scope({ false, "no" }, function(manager, record, logs)
			manager.apply_scope("clear")
			record.pending, record.retry = true, false
			helpers.assert_eq({ manager.apply_scope("clear") }, { false, "gesture runtime rollback remains pending" })
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
			helpers.assert_true(Fixture.logged(logs, "error", "owned by a pending scope transaction"))
			helpers.assert_eq(#record.options, 1)
			record.retry = true
			helpers.assert_eq(manager.apply_scope("clear"), false)
			helpers.assert_eq(#record.options, 2, "a settled rollback lets a new scope run")
		end)
	end)

	helpers.it("answers the composed scope with its retained owner, without releasing it", function()
		with_scope({ true }, function(manager, record)
			local participant = manager.scope_participant()
			helpers.assert_eq(participant.pending(), false)
			local committed
			participant.apply("recommended", function(ok) committed = ok end)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(record.releases, 0, "the composition releases it")
			participant.release()
			helpers.assert_eq(record.releases, 1)
		end)
	end)
end)
