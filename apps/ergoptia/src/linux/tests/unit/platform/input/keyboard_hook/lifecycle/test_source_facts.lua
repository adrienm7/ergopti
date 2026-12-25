--- tests/unit/platform/input/keyboard_hook/lifecycle/test_source_facts.lua

--- ==============================================================================
--- MODULE: What The Hook Knows About Its Sources
--- DESCRIPTION:
--- Which keyboard a key came from, whether every source is a real keyboard, the
--- mode the hook runs in, the window it last saw and the layout family it
--- reports to the metrics.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"





-- ====================================
-- ====================================
-- ======= 1/ Admission receipt =======
-- ====================================
-- ====================================

helpers.describe("keyboard hook: the receipt of its physical sources", function()

	helpers.it("is ready only when every captured source is a real keyboard", function()
		for _, case in ipairs({
			{ {}, function() end, true, "two real keyboards under the grab" },
			{ {}, function(w) w.virtual[RIGHT] = true end, false, "one synthetic keyboard" },
			{ { observe = true }, function() end, false, "an observed keyboard still types on its own" },
			{ {}, function(w) w.hook.stop() end, false, "a stopped hook has no source" },
			{ {}, function(w) w.finder.physical_sources = nil end, false, "a finder that cannot tell" },
			{ {}, function(w)
				local all = w.finder.physical_sources
				w.finder.physical_sources = function() return all({ LEFT }) end
			end, false, "a source the kernel no longer lists" },
		}) do
			case[1].keyboards = { LEFT, RIGHT }
			Session.run(case[1], function(w)
				case[2](w)
				helpers.assert_eq(w.hook.physical_source_receipt().ready, case[3], case[4])
			end)
		end
	end)

	helpers.it("changes generation exactly when a source changes", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			local generation = w.hook.physical_source_receipt().generation
			helpers.assert_eq(w.hook.physical_source_receipt().generation, generation, "the same sources keep it")
			local all, changed = w.finder.physical_sources, nil
			w.finder.physical_sources = function(paths)
				local rows = all(paths)
				for name, value in pairs(changed) do rows[2][name] = value end
				return rows
			end
			for _, change in ipairs({ { path = "/dev/input/event9" }, { sysfs = "/devices/other" },
				{ name = "another keyboard" }, { physical = false } }) do
				changed = change
				local after = w.hook.physical_source_receipt().generation
				helpers.assert_eq(after, generation + 1, "a new " .. next(change) .. " is another source")
				generation = after
			end
		end)
	end)

	helpers.it("does not confuse two sources whose fields only meet end to end", function()
		Session.run({}, function(w)
			local sysfs, name = "1", "abcdefgh;1z"
			w.finder.physical_sources = function(paths)
				return { { path = paths[1], sysfs = sysfs, name = name, physical = true } }
			end
			local generation = w.hook.physical_source_receipt().generation
			sysfs, name = ";11abcdefgh", "z"
			helpers.assert_eq(w.hook.physical_source_receipt().generation, generation + 1)
		end)
	end)

end)





-- =======================================
-- =======================================
-- ======= 2/ Identity of a source =======
-- =======================================
-- =======================================

helpers.describe("keyboard hook: which keyboard a source is", function()

	helpers.it("answers the device number of an open source and refuses no source", function()
		Session.run({}, function(w)
			helpers.assert_eq(w.hook.source_device_identity(LEFT), "13:" .. LEFT)
			for _, path in ipairs({ "", 12, false }) do
				local device, reason = w.hook.source_device_identity(path)
				helpers.assert_eq({ device, reason }, { nil, "no source" }, "not a source: " .. tostring(path))
			end
			local device, reason = w.hook.source_device_identity(RIGHT)
			helpers.assert_eq({ device, reason }, { nil, "device is not open" })
		end)
	end)

	helpers.it("names the keyboard of a source, nil for one it does not know", function()
		Session.run({ keyboards = { LEFT, RIGHT }, idle = true }, function(w)
			helpers.assert_eq(w.hook.keyboard_of(LEFT), nil, "nothing was checked before the start")
			w.names[LEFT] = "usb-1234"
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(w.hook.keyboard_of(LEFT), "usb-1234")
			helpers.assert_eq(w.hook.keyboard_of(RIGHT), nil)
		end)
	end)

end)





-- =======================================
-- =======================================
-- ======= 3/ Mode, window, layout =======
-- =======================================
-- =======================================

helpers.describe("keyboard hook: the mode it runs in", function()

	helpers.it("says intercept under the grab and observe without it", function()
		for observe, mode in pairs({ [false] = "intercept", [true] = "observe" }) do
			Session.run({ observe = observe }, function(w)
				helpers.assert_eq(w.hook.get_mode(), mode)
				helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. LEFT), not observe, "the mode is the device's state")
			end)
		end
	end)

	helpers.it("captures under the grab only with a channel to put events back", function()
		Session.run({ idle = true }, function(w)
			local emit = function() return true end
			for _, case in ipairs({
				{ true, emit, true }, { false, emit, true }, { false, nil, true }, { true, nil, false }, { true, "emit", false },
			}) do
				local allowed, refusal = w.hook.can_capture(case[1], case[2])
				helpers.assert_eq(allowed, case[3])
				helpers.assert_eq(refusal, not case[3] and "intercept mode requires an onEmitRaw pass-through channel" or nil)
			end
		end)
	end)

end)

helpers.describe("keyboard hook: the window it last saw", function()

	helpers.it("keeps the last identity and answers a copy", function()
		Session.run({ idle = true }, function(w)
			helpers.assert_eq(w.hook.getContext(), { appId = "", windowTitle = "" }, "unknown before a refresh")
			w.focused = { appId = "editor", windowTitle = "notes" }
			w.hook.refreshContext()
			w.hook.getContext().appId = "changed by a caller"
			helpers.assert_eq(w.hook.getContext(), { appId = "editor", windowTitle = "notes" })
			w.focused = nil
			w.hook.refreshContext()
			helpers.assert_eq(w.hook.getContext(), { appId = "editor", windowTitle = "notes" }, "no answer keeps the last one")
		end)
	end)

	helpers.it("reads the window when the capture starts", function()
		Session.run({ idle = true }, function(w)
			w.focused = { appId = "terminal", windowTitle = "shell" }
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(w.hook.getContext(), { appId = "terminal", windowTitle = "shell" })
		end)
	end)

end)

helpers.describe("keyboard hook: the layout family it reports", function()

	helpers.it("takes a known family and logs it, refuses any other name and keeps the last", function()
		Session.run({ idle = true }, function(w)
			helpers.assert_eq(w.hook.get_layout(), "qwerty", "the family before any choice")
			helpers.assert_eq(w.hook.set_layout("azerty"), true)
			helpers.assert_eq({ w.hook.get_layout(), w.lines("info"), w.lines("error") }, { "azerty", 1, 0 })
			for index, name in ipairs({ "", 3, "dvorak" }) do
				helpers.assert_eq(w.hook.set_layout(name), false, "not a family: " .. tostring(name))
				helpers.assert_eq({ w.hook.get_layout(), w.lines("error") }, { "azerty", index }, "each refusal is logged")
			end
		end)
	end)

	helpers.it("takes any name when nothing lists the families", function()
		Session.run({ idle = true }, function(w)
			package.loaded["hotstrings.engine.input_reader"] = {}
			helpers.assert_eq(w.hook.valid_layout("dvorak"), true)
			helpers.assert_eq(w.hook.valid_layout(""), false)
		end)
	end)

	helpers.it("accepts a function or nil as the number-row gate and nothing else", function()
		Session.run({ idle = true }, function(w)
			helpers.assert_eq(w.hook.number_row_mode(), "native")
			w.hook.set_number_row_native_gate(function() return true end)
			w.hook.set_number_row_native_gate(nil)
			local failure = tostring(helpers.assert_throws(function() w.hook.set_number_row_native_gate(true) end))
			helpers.assert_contains(failure, "test_source_facts.lua", "the fault is the caller's")
			helpers.assert_contains(failure, "the number-row gate must be a function")
		end)
	end)

end)
