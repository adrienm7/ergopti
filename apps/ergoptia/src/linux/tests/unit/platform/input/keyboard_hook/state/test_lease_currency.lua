--- tests/unit/platform/input/keyboard_hook/state/test_lease_currency.lua

--- ==============================================================================
--- MODULE: What Keeps A One-Shot Lease Current
--- DESCRIPTION:
--- The lease a key combination gets inside its action names one engine, one
--- output channel and one set of keyboards. Whatever replaces one of them, even
--- with a function answering the same, must withdraw it at once; putting the
--- original back proves that the replacement alone was the reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_lease")

local ISSUER, READER = "keyboard.engine.keys.combination_engine", "platform.input.evdev_reader"
local WRITER, BROKER = "platform.input.uinput_writer", "platform.input.modifier_broker"
local HOOK, FINDER = "platform.input.keyboard_hook", "hotstrings.engine.device_finder"

-- The functions each module lends to a lease.
local LENT = {
	[ISSUER] = { "capture_input_owner", "input_owner_current", "capture_input_guard", "arm_one_shot", "arm_sticky",
		"input_owner_state", "clear_input_arm", "buffered_request_current" },
	[READER] = { "capture_event", "event_view", "event_current", "source_current", "reconcile_sources",
		"capture_source_owner", "source_owner_current", "retire_source", "open", "close", "grab", "ungrab",
		"event_capabilities", "use_ffi_backend", "_set_backend", "_reset_backend" },
	[HOOK] = { "capture_input_owner", "input_owner_current", "arm_one_shot", "set_remapper", "stop", "emergency_stop",
		"key_text", "capture_buffered_input", "buffered_input_current", "buffered_input_view", "retire_buffered_input",
		"refresh_capture" },
	[WRITER] = { "capture_output", "capture_output_observer", "output_view", "acquire_transaction", "transaction_view",
		"transaction_current", "transaction_emit", "dispatch_transaction", "commit_transaction", "retire_transaction",
		"close_owned" },
	[BROKER] = { "for_channel" },
	[FINDER] = { "physical_sources" },
}

--- Checks that the lease is refused during a replacement and current around it.
local function refused_while(current, owner, name, value, message)
	helpers.assert_true(current(), message .. ": current before the replacement")
	Lease.with_field(owner, name, value, function()
		helpers.assert_eq(current(), false, message .. " must withdraw the lease")
	end)
	helpers.assert_true(current(), message .. ": current again with the original back")
end

--- Replaces every lent function, then every module that lends them.
local function check_replacements(s, lease)
	local ask = s.hook.input_owner_current
	local function current() return ask(lease) end
	for module_name, names in pairs(LENT) do
		local module = assert(package.loaded[module_name], module_name)
		for _, name in ipairs(names) do
			local original = assert(rawget(module, name), module_name .. "." .. name)
			refused_while(current, module, name, Lease.lookalike(original), "a stand-in for " .. module_name .. "." .. name)
			refused_while(current, module, name, false, "a missing " .. module_name .. "." .. name)
		end
		local copy = {}
		for name, value in pairs(module) do copy[name] = value end
		refused_while(current, package.loaded, module_name, copy, "another copy of " .. module_name)
	end
	for _, name in ipairs({ "view", "has_debt", "output_current", "output_retired", "retire" }) do
		refused_while(current, s.broker, name, Lease.lookalike(s.broker[name]), "a stand-in for the output broker's " .. name)
	end
end

--- Marks the lease itself: only the untouched token the hook issued counts.
local function check_token(s, lease)
	local ask = s.hook.input_owner_current
	helpers.assert_true(ask(lease))
	helpers.assert_eq(ask({}), false, "an empty table is not a lease")
	helpers.assert_eq(ask(nil), false, "no lease is current")
	lease.mark = true
	helpers.assert_eq(ask(lease), false, "a lease someone wrote into is refused")
	lease.mark = nil
	helpers.assert_true(ask(lease))
	setmetatable(lease, {})
	helpers.assert_eq(ask(lease), false, "a lease someone gave a metatable is refused")
	setmetatable(lease, nil)
	helpers.assert_true(ask(lease))
end

helpers.describe("keyboard hook: a one-shot lease follows its owners", function()

	helpers.it("is withdrawn by any replaced function or module inside its action", function()
		Lease.in_action(nil, check_replacements)
	end)

	helpers.it("is withdrawn by any replaced function or module once it armed", function()
		Lease.after_arm(nil, check_replacements)
	end)

	helpers.it("is the untouched token the hook issued, before and after the arm", function()
		Lease.in_action(nil, check_token)
		Lease.after_arm(nil, check_token)
	end)

	helpers.it("is one token however often the action asks for it", function()
		Lease.in_action(nil, function(s, lease)
			helpers.assert_true(rawequal(s.hook.capture_input_owner(), lease), "one action holds one lease")
		end)
	end)

	helpers.it("exists only inside the action of a pair that arms the one-shot Shift", function()
		Lease.after_arm(nil, function(s)
			helpers.assert_eq(s.hook.capture_input_owner(), nil, "the action is over")
		end)
	end)

end)

helpers.describe("keyboard hook: a one-shot lease arms once", function()

	helpers.it("arms the Shift for the next key, then refuses a second arm", function()
		Lease.in_action(nil, function(s, lease)
			helpers.assert_eq(s.hook.arm_one_shot(lease), true)
			helpers.assert_eq(s.base:input_arm_state(), "armed", "the engine holds the arm")
			helpers.assert_eq(s.hook.arm_one_shot(lease), false, "a lease arms once")
			helpers.assert_true(s.hook.input_owner_current(lease), "the refused second arm leaves the first one in place")
		end)
	end)

	helpers.it("refuses to arm a forged, marked or withdrawn lease", function()
		Lease.in_action(nil, function(s, lease)
			local arm = s.hook.arm_one_shot
			helpers.assert_eq(arm({}), false, "not a lease")
			lease.mark = true
			helpers.assert_eq(arm(lease), false, "a marked lease")
			lease.mark = nil
			setmetatable(lease, {})
			helpers.assert_eq(arm(lease), false, "a lease with a metatable")
			setmetatable(lease, nil)
			Lease.with_field(s.writer, "output_view", Lease.lookalike(s.writer.output_view), function()
				helpers.assert_eq(arm(lease), false, "the output channel changed")
			end)
			helpers.assert_eq(s.base:input_arm_state(), nil, "no refusal left an arm behind")
			helpers.assert_eq(arm(lease), true, "the lease was still good for one arm")
		end)
	end)

	helpers.it("refuses a lease its action kept for later", function()
		local kept
		require("tests.support.core.input_owner_fixture").with_session({
			on_action = function(s) kept = s.hook.capture_input_owner(); s.hook.capture_input_owner = nil end,
		}, function(s)
			local capture = s.hook.capture_input_owner
			s.pair()
			s.hook.capture_input_owner = capture
			helpers.assert_true(kept ~= nil, "the action captured its lease")
			helpers.assert_eq(s.hook.input_owner_current(kept), false, "the action is over and nothing was armed")
			helpers.assert_eq(s.hook.arm_one_shot(kept), false, "a late arm is refused")
			helpers.assert_eq(s.base:input_arm_state(), nil)
		end)
	end)

end)
