--- tests/unit/platform/input/keyboard_hook/dispatch/test_after_a_replay.lua

--- ==============================================================================
--- MODULE: What A Replayed List Of Events Leaves
--- DESCRIPTION:
--- A replay opens a keyboard of its own and closes it. Afterwards no keyboard is
--- known, no pinned one is looked for, no queue is lost, and the keyboard of the
--- replay is named for nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, CTRL = 30, 29
local PRESS = { type = Dispatch.EV_KEY, code = A, value = 1, at_ms = 10 }
local DROPPED = { type = Dispatch.EV_SYN, code = 3, value = 0, at_ms = 20 }

local function yes() return true end

helpers.describe("keyboard hook: after a replay", function()
	helpers.it("knows no keyboard", function()
		Dispatch.session({ idle = true }, function(s)
			local before = s.hook.physical_source_receipt().generation
			s.hook._test_drive({ PRESS }, { onEmitRaw = yes }, true)
			assert_eq(s.hook.physical_source_receipt().generation, before, "the same set of none")
		end)
	end)

	helpers.it("types the home row key that waited, though events were lost", function()
		Dispatch.session({ idle = true }, function(s)
			local written = {}
			s.hook.set_home_row(Dispatch.HOME_ROW)
			s.hook._test_drive({ PRESS, DROPPED }, { onEmitRaw = function(code, value) written[#written + 1] = code .. ":" .. value; return true end }, true)
			assert_eq(written, {})
			s.hook.set_home_row(nil)
			assert_eq(written, { "30:1" })
		end)
	end)

	helpers.it("names its keyboard for nothing", function()
		local sources = {}
		local engine = Engines.new({ release_all = function() return { { code = CTRL, value = 0, holder = "late" } } end }, { has_combinations = false })
		Dispatch.session({ idle = true, engine = engine }, function(s)
			s.hook._test_drive({ PRESS }, { onEmitRaw = yes, onPhysical = function(_, _, _, _, source) sources[#sources + 1] = source end }, true)
			sources = {}
			s.hook.release_remapped()
			for _, source in ipairs(sources) do assert_eq(source:find("/dev/input", 1, true), nil, source) end
			assert_eq(#sources > 0, true)
		end)
	end)

	helpers.it("looks for no keyboard that an ended capture was pinned to", function()
		for _, ending in ipairs({ "stop", "emergency_stop" }) do
			Dispatch.session({ idle = true }, function(s)
				s.start.device, s.start.pinned = Dispatch.KEYBOARD, true
				s.hook.start(s.start)
				s.hook[ending]("ended")
				local searches = 0
				s.on.finder.find_devices = function(find) searches = searches + 1; return find() end
				s.hook._test_drive({ PRESS }, { onEmitRaw = yes, onPhysical = function()
					for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
				end }, true)
				assert_eq(searches, 1, ending .. ": every keyboard is looked for")
			end)
		end
	end)
end)
