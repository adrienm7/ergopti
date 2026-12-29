--- tests/unit/gestures/engine/config/test_manager_ownership.lua

--- ==============================================================================
--- MODULE: Gesture Configuration Ownership
--- DESCRIPTION:
--- A parameter transaction changes gesture values and assignments only under
--- its own token, and a binding that stops naming a click toggle releases the
--- click it held, once the change is final.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local URL = "https://example.org"

--- A click-hold owner that records what the manager retires.
local function clicks()
	local record = { retired = {}, fail = false }
	local holds = {
		retire_binding = function(button, slot) record.retired[#record.retired + 1] = button .. ":" .. slot end,
		capture_binding_retirement = function(button, slot)
			return function()
				if record.fail then error("release refused") end
				record.retired[#record.retired + 1] = button .. ":" .. slot
			end
		end,
		capture_retirement = function() return function() end end,
		toggle = function() return true end,
	}
	record.stubs = { ["gestures.engine.click_hold"] = { new = function() return holds end } }
	return record
end

local function with_clicks(body)
	local record = clicks()
	Fixture.with_manager({ stubs = record.stubs }, function(manager, logs) body(manager, record, logs) end)
end

--- Binds the two click toggles and one plain action.
local function bind(manager)
	manager.set_action("tap_2", "left_click_toggle")
	manager.set_action("tap_3", "right_click_toggle")
	manager.set_action("tap_4", "enter")
end

helpers.describe("gestures: a changed binding releases the click it held", function()
	helpers.it("releases only the click of the slot that stops naming its toggle", function()
		with_clicks(function(manager, record)
			bind(manager)
			manager.set_action("tap_4", "vol_up")
			manager.set_action("tap_2", "left_click_toggle")
			helpers.assert_eq(record.retired, {})
			manager.set_action("tap_2", "enter")
			helpers.assert_eq(record.retired, { "1:tap_2" })
			manager.set_action("tap_3", "none")
			helpers.assert_eq(record.retired, { "1:tap_2", "3:tap_3" })
		end)
	end)

	for _, method in ipairs({ "reset_defaults", "disable_all_actions" }) do
		helpers.it("releases both toggles on " .. method, function()
			with_clicks(function(manager, record)
				bind(manager)
				helpers.assert_eq(manager[method](), true)
				table.sort(record.retired)
				helpers.assert_eq(record.retired, { "1:tap_2", "3:tap_3" })
				for slot in pairs(manager.DEFAULT_GESTURES) do
					local expected = method == "reset_defaults" and manager.RECOMMENDED_GESTURES[slot] or "none"
					helpers.assert_eq(manager.get_action(slot), expected, slot)
				end
			end)
		end)
	end

	helpers.it("writes every slot in one batch on reset and clear", function()
		Fixture.with_config(nil, function(path, read)
			Fixture.with_manager({ init = { persist = true, config_path = path } }, function(manager)
				helpers.assert_eq(manager.reset_defaults(), true)
				local Codec = require("core.text.engine.toml_codec")
				helpers.assert_eq(Codec.decode(read()).gestures, manager.RECOMMENDED_GESTURES)
				helpers.assert_eq(manager.disable_all_actions(), true)
				for slot, action in pairs(Codec.decode(read()).gestures) do helpers.assert_eq(action, "none", slot) end
			end)
		end)
	end)

	helpers.it("a scope releases captured clicks only on commit, and only the changed ones", function()
		with_clicks(function(manager, record)
			bind(manager)
			manager._test_begin_reading({})
			manager.enable()
			local finish = manager.capture_scope_click_retirement()
			finish(false)
			helpers.assert_eq(record.retired, {})
			finish(true)
			helpers.assert_eq(record.retired, {}, "a finished capture does nothing more")
			finish = manager.capture_scope_click_retirement()
			local state = manager.capture_scope_state()
			state.actions.tap_2 = "enter"
			helpers.assert_eq(manager.apply_scope_state_provisional(state), true)
			finish(true)
			helpers.assert_eq(record.retired, { "1:tap_2" })
		end)
	end)

	helpers.it("a committed disable releases every captured click", function()
		with_clicks(function(manager, record)
			bind(manager)
			manager.capture_scope_click_retirement()(true)
			table.sort(record.retired)
			helpers.assert_eq(record.retired, { "1:tap_2", "3:tap_3" })
		end)
	end)

	helpers.it("frees the fence and logs when a release fails", function()
		with_clicks(function(manager, record, logs)
			bind(manager)
			record.fail = true
			manager.capture_scope_click_retirement()(true)
			helpers.assert_true(Fixture.logged(logs, "error", "Could not advance captured gesture click cleanup"))
			helpers.assert_eq(manager.set_action("tap_4", "vol_up"), true)
		end)
	end)
end)

helpers.describe("gestures: a parameter transaction works only under its own token", function()
	helpers.it("admits one table owner and releases only for it", function()
		Fixture.with_manager({}, function(manager)
			local owner = {}
			helpers.assert_eq(manager.acquire_parameter_configuration("token"), false)
			helpers.assert_eq(manager.acquire_parameter_configuration(owner), true)
			helpers.assert_eq(manager.acquire_parameter_configuration({}), false)
			helpers.assert_eq(manager.release_parameter_configuration({}), false)
			helpers.assert_eq(manager.release_parameter_configuration("token"), false)
			helpers.assert_eq(manager.release_parameter_configuration(owner), true)
			helpers.assert_eq(manager.release_parameter_configuration(owner), false)
		end)
	end)

	helpers.it("shows values and assignments to the owner alone, as copies", function()
		Fixture.with_manager({}, function(manager)
			local owner = {}
			manager.set_action("tap_3", "enter")
			manager.set_action_parameter("tap_3", "open_url", URL)
			manager.acquire_parameter_configuration(owner)
			helpers.assert_nil(manager.parameter_configuration_snapshot({}))
			helpers.assert_nil(manager.parameter_configuration_actions_snapshot({}))
			helpers.assert_nil(manager.parameter_configuration_actions_snapshot("token"))
			local values = manager.parameter_configuration_snapshot(owner)
			local actions = manager.parameter_configuration_actions_snapshot(owner)
			helpers.assert_eq(values, { tap_3__open_url = URL })
			helpers.assert_eq(actions.tap_3, "enter")
			values.tap_3__open_url, actions.tap_3 = "changed", "changed"
			helpers.assert_eq(manager.get_action("tap_3"), "enter")
			helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), URL)
		end)
	end)

	helpers.it("applies only a complete, valid map from the owner", function()
		Fixture.with_manager({}, function(manager)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			local actions = manager.parameter_configuration_actions_snapshot(owner)
			local function copy(change)
				local out = {}
				for key, value in pairs(actions) do out[key] = value end
				change(out)
				return out
			end
			local apply = manager.apply_parameter_configuration_actions
			local good = copy(function(map) map.tap_3 = "enter" end)
			helpers.assert_eq(apply({}, good), false)
			helpers.assert_eq(apply(owner, "map"), false)
			helpers.assert_eq(apply(owner, copy(function(map) map.tap_3 = nil end)), false)
			helpers.assert_eq(apply(owner, copy(function(map) map.tap_3 = "unknown" end)), false)
			helpers.assert_eq(apply(owner, copy(function(map) map.tap_9 = "enter" end)), false)
			helpers.assert_eq(manager.get_action("tap_3"), "none")
			helpers.assert_eq(apply(owner, good), true)
			helpers.assert_eq(manager.get_action("tap_3"), "enter")

			local values = manager.apply_parameter_configuration
			helpers.assert_eq(values({}, { tap_3__open_url = URL }), false)
			helpers.assert_eq(values(owner, "map"), false)
			helpers.assert_eq(values(owner, { unknown = URL }), false)
			helpers.assert_eq(values(owner, { tap_3__open_url = "bad" }), false)
			helpers.assert_eq(manager.get_all_action_parameters(), {})
			local sent = { tap_3__open_url = URL }
			helpers.assert_eq(values(owner, sent), true)
			sent.tap_3__open_url = "changed"
			helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), URL)
		end)
	end)
end)

helpers.describe("gestures: a transaction releases clicks only at commit", function()
	helpers.it("releases a click only after seal and commit, for the slot that changed", function()
		with_clicks(function(manager, record, logs)
			bind(manager)
			local owner = {}
			helpers.assert_nil(manager.capture_click_configuration(owner, "tap_2"))
			manager.acquire_parameter_configuration(owner)
			helpers.assert_nil(manager.capture_click_configuration("token", "tap_2"))
			helpers.assert_nil(manager.capture_click_configuration(owner, 4))
			local changed = manager.capture_click_configuration(owner, "tap_2")
			local kept = manager.capture_click_configuration(owner, "tap_3")
			local plain = manager.capture_click_configuration(owner, "tap_4")
			local actions = manager.parameter_configuration_actions_snapshot(owner)
			actions.tap_2, actions.tap_4 = "enter", "vol_up"
			manager.apply_parameter_configuration_actions(owner, actions)
			manager.commit_click_configuration(owner, changed)
			helpers.assert_eq(record.retired, {}, "not sealed yet")
			helpers.assert_eq(manager.seal_click_configuration({}, changed), false)
			helpers.assert_eq(manager.seal_click_configuration(owner, {}), false)
			for _, receipt in ipairs({ changed, kept, plain }) do
				helpers.assert_eq(manager.seal_click_configuration(owner, receipt), true)
				helpers.assert_eq(manager.seal_click_configuration(owner, receipt), false, "sealed once")
			end
			manager.commit_click_configuration({}, changed)
			helpers.assert_eq(record.retired, {})
			manager.commit_click_configuration(owner, kept)
			manager.commit_click_configuration(owner, plain)
			manager.commit_click_configuration(owner, changed)
			manager.commit_click_configuration(owner, changed)
			helpers.assert_eq(record.retired, { "1:tap_2" })
			helpers.assert_eq(Fixture.logged(logs, "error", "click cleanup"), false)
		end)
	end)

	helpers.it("logs a release that fails at commit", function()
		with_clicks(function(manager, record, logs)
			bind(manager)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			local receipt = manager.capture_click_configuration(owner, "tap_2")
			local actions = manager.parameter_configuration_actions_snapshot(owner)
			actions.tap_2 = "enter"
			manager.apply_parameter_configuration_actions(owner, actions)
			manager.seal_click_configuration(owner, receipt)
			record.fail = true
			manager.commit_click_configuration(owner, receipt)
			helpers.assert_true(Fixture.logged(logs, "error", "Could not advance captured gesture click cleanup"))
		end)
	end)
end)

helpers.describe("gestures: a guard notices a newer revision or another owner", function()
	--- Each way the configuration can move on under a captured guard.
	local CHANGES = {
		action = function(manager) manager.set_action("tap_3", "enter") end,
		parameter = function(manager) manager.set_action_parameter("tap_3", "open_url", URL) end,
		reset = function(manager) manager.reset_defaults() end,
		clear = function(manager) manager.disable_all_actions() end,
		scope = function(manager) manager.apply_scope_state(manager.capture_scope_state()) end,
		init = function(manager) manager.init({ enabled = false }) end,
		transaction = function(manager)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			manager.release_parameter_configuration(owner)
		end,
		owned = function(manager) manager.acquire_parameter_configuration({}) end,
		applied_actions = function(manager)
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			manager.apply_parameter_configuration_actions(owner, manager.get_all_actions())
		end,
	}
	for name, change in pairs(CHANGES) do
		helpers.it("withdraws delivery after: " .. name, function()
			Fixture.with_manager({}, function(manager)
				local guard = manager.capture_parameter_delivery_guard()
				helpers.assert_eq(guard(), true)
				change(manager)
				helpers.assert_eq(guard(), false)
			end)
		end)
	end

	helpers.it("matches a document only when recognized values agree, under the named owner", function()
		Fixture.with_manager({}, function(manager)
			manager.set_action_parameter("tap_3", "open_url", URL)
			local function any() return true end
			local same = { gesture_parameters = { tap_3__open_url = URL } }
			local matches = manager.parameter_configuration_matches
			helpers.assert_eq(matches(nil, same, any), true)
			helpers.assert_eq(matches({}, same, any), false)
			helpers.assert_eq(matches(nil, "document", any), false)
			helpers.assert_eq(matches(nil, same, "any"), false)
			helpers.assert_eq(matches(nil, {}, any), false, "a runtime value the file lacks")
			helpers.assert_eq(matches(nil, {}, function() return false end), true, "not ours to judge")
			local extra = { gesture_parameters = { tap_3__open_url = URL, tap_4__open_url = URL } }
			helpers.assert_eq(matches(nil, extra, any), false, "a stored value the runtime lacks")
			helpers.assert_eq(matches(nil, { gesture_parameters = { tap_3__open_url = URL .. "/2" } }, any), false)
			helpers.assert_eq(matches(nil, same, function()
				manager.set_action("tap_2", "enter")
				return true
			end), false, "changed during the comparison")

			local current = manager.capture_parameter_source_guard(same, any)
			helpers.assert_eq(current(), true)
			manager.set_action("tap_2", "none")
			helpers.assert_eq(current(), false)
			helpers.assert_nil(manager.capture_parameter_source_guard({}, any))
			local owner = {}
			manager.acquire_parameter_configuration(owner)
			helpers.assert_eq(matches(owner, same, any), true)
			helpers.assert_nil(manager.capture_parameter_source_guard(same, any))
		end)
	end)
end)
