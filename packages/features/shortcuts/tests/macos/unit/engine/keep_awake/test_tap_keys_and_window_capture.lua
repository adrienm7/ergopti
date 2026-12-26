--- tests/unit/shortcuts/engine/keep_awake/test_tap_keys_and_window_capture.lua

--- ==============================================================================
--- MODULE: Tap Keys And Window Capture Tests (macOS)
--- DESCRIPTION:
--- Which number-row presses the tap-key tap consumes, what it runs and when,
--- which presses it claims for other owners, and the frontmost-window capture it
--- can run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local ASSIGNED = 18

--- Binds the tap keys with one assigned keycode; returns the owner and a record.
local function bind(desk, admission)
	local record = { ran = 0, asked = {} }
	local owner = desk.system.bind_tap_keys(admission, function(keycode, keyboard_type)
		record.asked[#record.asked + 1] = { keycode, keyboard_type }
		if keycode ~= ASSIGNED then return nil end
		return function()
			record.ran = record.ran + 1
			return "ran"
		end
	end)
	return owner, record
end

local function press(desk, fields)
	fields = fields or {}
	if fields.keycode == nil then fields.keycode = ASSIGNED end
	return desk.taps[1].callback(desk:event(fields))
end

helpers.describe("number-row tap keys", function()
	helpers.it("requires the assignment callback", function()
		Desk.with({}, function(desk)
			local ok, err = pcall(desk.system.bind_tap_keys, nil, "not a function")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "bind_tap_keys: decide must be a function")
		end)
	end)

	helpers.it("consumes an assigned plain press and runs its action afterwards", function()
		Desk.with({}, function(desk)
			local _, record = bind(desk)
			helpers.assert_eq(press(desk), true)
			helpers.assert_eq(record.ran, 0, "nothing runs inside the tap")
			helpers.assert_eq(record.asked, { { ASSIGNED, "iso" } })
			helpers.assert_eq(desk.consumer, "shortcuts.tap_keys")
			helpers.assert_eq(desk:run_deferred(), { "ran" })
			helpers.assert_eq(record.ran, 1)
		end)
	end)

	helpers.it("lets every other press through", function()
		for name, fields in pairs({
			unassigned = { keycode = 4 },
			cmd = { flags = { cmd = true } },
			alt = { flags = { alt = true } },
			ctrl = { flags = { ctrl = true } },
			shift = { flags = { shift = true } },
			fn = { flags = { fn = true } },
			bad_flags = { flags = "none" },
			unreadable_flags = { raise_flags = true },
			unreadable_keycode = { raise_keycode = true },
			late = { late = true },
			owned = { metadata = {} },
		}) do
			Desk.with({}, function(desk)
				local _, record = bind(desk)
				helpers.assert_eq(press(desk, fields), false, name)
				desk:run_deferred()
				helpers.assert_eq(record.ran, 0, name)
				if name == "unreadable_keycode" then helpers.assert_eq(record.asked, {}) end
			end)
		end
	end)

	helpers.it("consumes the auto-repeat of an assigned key and runs nothing", function()
		Desk.with({}, function(desk)
			local _, record = bind(desk)
			helpers.assert_eq(press(desk, { properties = { autorepeat = 1 } }), true)
			helpers.assert_eq(#desk.queue, 0)
			helpers.assert_eq(record.ran, 0)
		end)
	end)

	helpers.it("lets the press through when the action cannot be scheduled", function()
		Desk.with({ defer_refused = true }, function(desk)
			bind(desk)
			helpers.assert_eq(press(desk), false)
		end)
	end)
end)

helpers.describe("number-row tap keys, part 2", function()
	helpers.it("runs nothing once its layer withdrew its admission", function()
		Desk.with({}, function(desk)
			local admitted = true
			local _, record = bind(desk, function() return admitted end)
			helpers.assert_eq(press(desk), true)
			admitted = false
			helpers.assert_eq(desk:run_deferred(), { false })
			helpers.assert_eq(record.ran, 0)
			helpers.assert_eq(press(desk), false)
			helpers.assert_eq(#record.asked, 1)
		end)
		for name, guard in pairs({
			text = "yes",
			raising = function() error("guard broke", 0) end,
			ambiguous = function() return 1 end,
			callable = setmetatable({}, { __call = function() return true end }),
		}) do
			Desk.with({}, function(desk)
				local _, record = bind(desk, guard)
				helpers.assert_eq(press(desk), false, name)
				helpers.assert_eq(record.asked, {}, name)
			end)
		end
	end)

	helpers.it("claims exactly the plain presses its assignment runs", function()
		Desk.with({}, function(desk)
			local owner = bind(desk)
			helpers.assert_eq(desk.system.has_tap_key_claim(ASSIGNED, nil, "iso"), true)
			helpers.assert_eq(desk.system.has_tap_key_claim(ASSIGNED, {}, "iso"), true)
			helpers.assert_eq(desk.system.has_tap_key_claim(4, nil, "iso"), false)
			for _, flag in ipairs({ "cmd", "alt", "ctrl", "shift", "fn" }) do
				helpers.assert_eq(desk.system.has_tap_key_claim(ASSIGNED, { [flag] = true }, "iso"), false, flag)
			end
			owner:delete()
			helpers.assert_eq(desk.system.has_tap_key_claim(ASSIGNED, nil, "iso"), false)
		end)
	end)

	helpers.it("cannot tell the claim when the assignment raises", function()
		Desk.with({}, function(desk)
			desk.system.bind_tap_keys(nil, function() error("unreadable assignment", 0) end)
			helpers.assert_nil(desk.system.has_tap_key_claim(ASSIGNED, nil, "iso"))
			helpers.assert_contains(desk:log_text("error"), "projection was refused: unreadable assignment")
		end)
	end)
end)

helpers.describe("frontmost window capture", function()
	helpers.it("saves the frontmost window for the dispatching parent", function()
		for _, case in ipairs({ { expected = "shortcut_bindings" }, { parent = "gestures", expected = "gestures" } }) do
			Desk.with({ window = { id = function() return 42 end } }, function(desk)
				helpers.assert_eq(desk.system.capture_frontmost_window(case.parent), true)
				helpers.assert_eq(desk.shots, { { args = { "-l", "42" }, kind = "screenshot", parent = case.expected } })
				helpers.assert_eq(desk.notices, {})
			end)
		end
	end)

	helpers.it("warns that there is no window to capture", function()
		for name, options in pairs({
			none = {},
			unreadable = { window_raises = true },
			no_id = { window = { id = function() return nil end } },
			bad_id = { window = { id = function() error("gone", 0) end } },
		}) do
			Desk.with(options, function(desk)
				helpers.assert_nil(desk.system.capture_frontmost_window(), name)
				helpers.assert_eq(desk.notices, { { message = "text:shortcuts.no_active_window", kind = "warning" } }, name)
				helpers.assert_eq(desk.shots, {}, name)
			end)
		end
	end)
end)

return true
