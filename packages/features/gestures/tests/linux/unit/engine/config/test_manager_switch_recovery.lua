--- tests/unit/gestures/engine/config/test_manager_switch_recovery.lua

--- ==============================================================================
--- MODULE: Gesture Master Switch Recovery
--- DESCRIPTION:
--- A master switch change that the reader, the writer or the file leaves in
--- doubt keeps the gesture configuration owned until one state is known, and
--- then leaves the reader, the file and the other settings agreeing.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local WRITER = "core.text.engine.toml_codec.writer"
local SCOPE = "gestures.engine.scope"
local HOLDS = "gestures.engine.click_hold"

--- A writer over one in-memory document. `publish` is "accept", "refuse" or
--- "lost" (the write raises); `after` is what the file holds afterwards.
local function writer()
	local file = { content = "old", publish = "accept", after = nil, image = "new", writes = 0 }
	return {
		read_classified = function()
			if file.unreadable then error("unreadable") end
			return file.content, "ok"
		end,
		prepare_batch = function()
			return true, nil, file.image, { status = "ok", content = "old" }
		end,
		batch_write = function()
			file.writes = file.writes + 1
			if file.on_write then file.on_write() end
			file.content = file.after or file.content
			if file.publish == "lost" then error("lost acknowledgment") end
			if file.publish == "refuse" then return false, "disk full" end
			file.content = "new"
			return true
		end,
	}, file
end

--- Runs a body over a manager that is on and reading. `file.reader` decides
--- whether the reader starts again.
--- @param options table { persist = boolean }
--- @param body function body(manager, file, logs, toggles)
local function switched_on(options, body)
	local double, file = writer()
	local toggles, scopes = {}, {}
	local holds = {
		toggle = function(button, slot) toggles[#toggles + 1] = button .. ":" .. slot; return true end,
		retire_binding = function() end,
		release = function() return true end,
		release_all = function() return true end,
		capture_retirement = function() return function() end end,
		capture_binding_retirement = function() return function() end end,
		pump = function() end,
		pending = function() return false end,
	}
	local scope = { new = function()
		scopes[#scopes + 1] = true
		return {
			apply = function() return false, "not applied here" end,
			release = function() end,
			revert = function() return true end,
			pending = function() return false end,
			retry_restore = function() return true end,
		}
	end }
	local init = { persist = options.persist, config_path = "/nowhere/config.toml" }
	Fixture.with_manager({ init = init,
		stubs = { [WRITER] = double, [SCOPE] = scope, [HOLDS] = { new = function() return holds end } } },
		function(manager, logs)
			file.reader = true
			manager.start_reading = function()
				if file.reader == "raise" then error("no reader") end
				if not file.reader then return false end
				manager._test_begin_reading({})
				return true
			end
			helpers.assert_eq(manager.enable(), true)
			body(manager, file, logs, toggles)
		end)
end

local function persisted(body)
	switched_on({ persist = true }, body)
end

--- Whether gesture settings are editable again.
local function editable(manager, file)
	file.publish, file.after = "accept", nil
	return manager.set_action("tap_3", "enter")
end

helpers.describe("gestures: a master switch that cannot start or stop", function()
	helpers.it("refuses while a parameter transaction owns the configuration", function()
		persisted(function(manager, file)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(file.writes, 0)
			manager.release_parameter_configuration(owner)
			helpers.assert_eq(editable(manager, file), true, "the refusal left nothing owned")
		end)
	end)

	helpers.it("refuses while the master is on but its reader is gone", function()
		persisted(function(manager, file)
			helpers.assert_eq(manager.stop_reading(), true)
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(file.writes, 0)
		end)
	end)

	for _, persist in ipairs({ true, false }) do
		helpers.it("leaves the switch off and free when the reader refuses, persisting: "
			.. tostring(persist), function()
			switched_on({ persist = persist }, function(manager, file, logs)
				helpers.assert_eq(manager.set_enabled(false), true)
				local writes = file.writes
				file.reader = false
				helpers.assert_eq(manager.set_enabled(true), false)
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(file.writes, writes, "a state that never ran is not saved")
				helpers.assert_true(Fixture.logged(logs, "error", "the previous runtime was restored"))
				helpers.assert_eq(editable(manager, file), true)
			end)
		end)
	end

	for _, failure in ipairs({ false, "raise" }) do
		helpers.it("stays owned while the previous reader cannot come back: " .. tostring(failure), function()
			persisted(function(manager, file, logs, toggles)
				file.publish, file.reader = "refuse", failure
				helpers.assert_eq(manager.set_enabled(false), false)
				helpers.assert_true(Fixture.logged(logs, "error", "runtime rollback remains pending"))
				helpers.assert_eq(editable(manager, file), false)
				helpers.assert_nil(manager.capture_scope_click_retirement())
				helpers.assert_eq(manager.execute_action("left_click_toggle", "tap_2"), false,
					"a gesture takes no hold while its bindings are unsettled")
				helpers.assert_eq(toggles, {})
			end)
		end)
	end

	helpers.it("switches back on without reporting a click cleanup", function()
		persisted(function(manager, _, logs)
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq(Fixture.logged(logs, "error", "click cleanup"), false)
		end)
	end)

	helpers.it("takes no gesture click hold while the switch is being written", function()
		persisted(function(manager, file, _, toggles)
			local answer
			file.on_write = function() answer = manager.execute_action("left_click_toggle", "tap_2") end
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(toggles, {})
		end)
	end)
end)

helpers.describe("gestures: a master switch whose write is in doubt", function()
	helpers.it("restores without judging the file when the writer says it refused", function()
		persisted(function(manager, file, logs)
			file.publish, file.after = "refuse", "another editor"
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_true(Fixture.logged(logs, "error", "the previous runtime was restored"))
			helpers.assert_eq(editable(manager, file), true)
		end)
	end)

	helpers.it("stays pending while the file cannot be read", function()
		persisted(function(manager, file, logs)
			file.publish, file.unreadable = "lost", true
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_true(Fixture.logged(logs, "error", "runtime rollback remains pending"))
			helpers.assert_eq(Fixture.logged(logs, "error", "previous runtime was restored"), false)
			helpers.assert_eq(editable(manager, file), false)
		end)
	end)

	helpers.it("stays pending when there is no candidate image to compare", function()
		persisted(function(manager, file, logs)
			file.publish, file.image = "lost", nil
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_true(Fixture.logged(logs, "error", "runtime rollback remains pending"))
			helpers.assert_eq(editable(manager, file), false)
		end)
	end)

	helpers.it("frees the settings once the file shows the new state", function()
		persisted(function(manager, file)
			file.publish, file.after = "lost", "new"
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(editable(manager, file), true)
		end)
	end)

	helpers.it("only has the runtime left to restore once the old file was seen", function()
		persisted(function(manager, file)
			file.publish, file.reader = "lost", false
			helpers.assert_eq(manager.set_enabled(false), false)
			file.content, file.reader = "new", true
			manager.apply_scope("clear")
			helpers.assert_eq(manager.is_enabled(), true, "the previous switch came back")
			helpers.assert_eq(manager.is_reading(), true)
		end)
	end)
end)

helpers.describe("gestures: the switch left behind in a composed scope", function()
	--- Runs a composed request that is refused before it makes its own owner,
	--- so it retains the settled master switch owner.
	local function composed(body)
		persisted(function(manager)
			helpers.assert_eq(manager.set_enabled(true), true)
			local participant = manager.scope_participant()
			local token = {}
			manager.acquire_parameter_configuration(token)
			local committed
			participant.apply("recommended", function(ok) committed = ok end)
			manager.release_parameter_configuration(token)
			helpers.assert_eq(committed, false)
			body(participant)
		end)
	end

	helpers.it("has nothing to revert", function()
		composed(function(participant)
			local answer
			participant.revert(function(ok, detail) answer = { ok, detail } end)
			helpers.assert_eq(answer, { false, "no committed gesture scope to revert" })
		end)
	end)

	helpers.it("has nothing left to restore", function()
		composed(function(participant)
			local answer
			participant.retry_restore(function(ok) answer = ok end)
			helpers.assert_eq(answer, true)
		end)
	end)
end)
