--- tests/unit/platform/input/keyboard_hook/dispatch/test_position_lost.lua

--- ==============================================================================
--- MODULE: A Position Request The Capture Outlived
--- DESCRIPTION:
--- A page that asked for the next key is told nothing once the capture that
--- accepted it was restarted, its keyboard reopened or one of the ports it was
--- checked with replaced; it is then not even asked whether it is still there.
--- A cancelled request keeps nothing of its page.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local A = 30

local function yes() return true end

helpers.describe("position observation: after the capture changed", function()
	helpers.it("neither asks nor tells the page", function()
		local changes = {
			["restarted"] = function(s) s.hook.stop(); s.hook.start(s.start) end,
			["a replaced port"] = function(s) s.hook.cancel_position = yes end,
			["a keyboard with another name"] = function(s)
				s.on.finder.physical_sources = function(base, paths)
					local rows = base(paths)
					for _, row in ipairs(rows) do row.name = "renamed keyboard" end
					return rows
				end
				s.hook.physical_source_receipt()
			end,
			["a replaced finder"] = function() package.loaded["hotstrings.engine.device_finder"] = {} end,
			["a lost finder"] = function() package.loaded["hotstrings.engine.device_finder"] = nil end,
		}
		for name, change in pairs(changes) do
			Dispatch.session(nil, function(s)
				local asked, told = 0, 0
				assert(s.hook.capture_position(function() asked = asked + 1; return true end, function() told = told + 1; return true end))
				local before = asked
				change(s)
				s.type({ A, 1 })
				assert_eq({ asked - before, told, s.wire[#s.wire] }, { 0, 0, "30:1" }, name)
			end)
		end
	end)
end)

helpers.describe("position observation: without its genuine helpers", function()
	helpers.it("is not available, and says so without failing", function()
		for name, finder in pairs({ missing = false, foreign = "not a module" }) do
			Dispatch.session(nil, function(s)
				package.loaded["hotstrings.engine.device_finder"] = finder or nil
				assert_eq({ s.hook.position_capture_available(), s.hook.capture_position(yes, yes) == nil }, { false, true }, name)
			end)
		end
	end)

	helpers.it("is not available with a layout source from another file", function()
		Dispatch.session({ layout_source = function() return 1, nil, yes end }, function(s)
			assert_eq({ s.hook.position_capture_available(), s.hook.capture_position(yes, yes) == nil }, { false, true })
		end)
	end)
end)

helpers.describe("position observation: a cancelled request", function()
	helpers.it("keeps nothing of its page, even while its token is kept", function()
		Dispatch.session(nil, function(s)
			local pages = setmetatable({}, { __mode = "v" })
			local function ask()
				local page = { open = true }
				pages[1] = page
				return s.hook.capture_position(function() return page.open end, yes)
			end
			local token = assert(ask())
			assert_eq(s.hook.cancel_position(token), true)
			if type(jit) == "table" then jit.flush() end
			collectgarbage(); collectgarbage()
			assert_eq(pages[1], nil)
			assert_eq(s.hook.cancel_position(token), true, "the token is still known")
		end)
	end)

	helpers.it("keeps nothing of its page either once it was answered", function()
		Dispatch.session(nil, function(s)
			local pages = setmetatable({}, { __mode = "v" })
			local function ask()
				local page = { open = true }
				pages[1] = page
				return s.hook.capture_position(function() return page.open end, yes)
			end
			local token = assert(ask())
			s.type({ A, 1 })
			if type(jit) == "table" then jit.flush() end
			collectgarbage(); collectgarbage()
			assert_eq({ pages[1] == nil, s.hook.cancel_position(token) }, { true, true })
		end)
	end)
end)

helpers.describe("position observation: a helper replaced by the last check of the layout", function()
	helpers.it("tells the page nothing", function()
		Dispatch.session(nil, function(s)
			local checks, told = 0, 0
			s.source_generation = function() return 1, nil, function()
				checks = checks + 1
				if checks == 2 then package.loaded["hotstrings.engine.device_finder"] = {} end
				return true
			end end
			assert(s.hook.capture_position(yes, function() told = told + 1; return true end))
			s.type({ A, 1 })
			assert_eq({ checks, told, s.wire }, { 2, 0, { "30:1" } })
		end)
	end)
end)

helpers.describe("position observation: a press that ends while its page is asked", function()
	helpers.it("tells the page nothing", function()
		Dispatch.session(nil, function(s)
			local pressed, asked, told = false, 0, 0
			assert(s.hook.capture_position(function()
				if pressed then asked = asked + 1 end
				-- The last question before the page would be told.
				if asked == 2 then s.on.reader.event_current = function() return false end end
				return true
			end, function() told = told + 1; return true end))
			pressed = true
			s.type({ A, 1 })
			assert_eq({ asked, told, s.wire }, { 2, 0, { "30:1" } })
		end)
	end)
end)
