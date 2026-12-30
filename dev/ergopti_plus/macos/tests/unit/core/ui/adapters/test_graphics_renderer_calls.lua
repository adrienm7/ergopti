--- tests/unit/core/ui/adapters/test_graphics_renderer_calls.lua

--- ==============================================================================
--- MODULE: GraphicsRenderer Native Calls
--- DESCRIPTION:
--- Proves the exact hs.canvas calls of the port adapter: the frame and its
--- defaults, the Space behaviour, the window level, click-through, and which
--- handles reach native code at all.
---
--- WHY:
--- The contract vectors assert that no operation raises, which a removed native
--- call satisfies too.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.adapters.graphics_renderer"
local LOGGER = "core.logger.engine.logger"

--- Runs a scenario over a recording hs.canvas.
--- @param native table { new?: function replacing the constructor, raise?: string }
--- @param callback function Receives the adapter, the calls and the errors.
local function with_adapter(native, callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local calls, errors = {}, {}
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, _, detail) errors[#errors + 1] = { tag, detail } end
		package.loaded[LOGGER] = logger
		local canvas = setmetatable({}, { __index = function(_, method)
			return function(_, ...)
				calls[#calls + 1] = { method, ... }
				if native.raise == method then error("native " .. method .. " refused", 0) end
			end
		end })
		_G.hs = { canvas = {
			new = native.new or function(frame)
				calls[#calls + 1] = { "new", frame }
				return canvas
			end,
			windowBehaviors = { canJoinAllSpaces = 11 },
			windowLevels = { normal = 21, overlay = 22 },
		} }
		callback(require(MODULE), calls, errors, canvas)
	end)
end

helpers.describe("GraphicsRenderer: createWindow", function()
	local DEFAULT_FRAME = { x = 0, y = 0, w = 100, h = 100 }

	local cases = {
		{ name = "every option", opts = { x = 1, y = 2, w = 3, h = 4, clickThrough = true, alwaysOnTop = true },
			frame = { x = 1, y = 2, w = 3, h = 4 }, level = 22, through = true },
		{ name = "numbers given as text", opts = { x = "1", y = "2", w = "3", h = "4" },
			frame = { x = 1, y = 2, w = 3, h = 4 }, level = 22, through = true },
		{ name = "no option", opts = nil, frame = DEFAULT_FRAME, level = 22, through = true },
		{ name = "options that are no table", opts = "wide", frame = DEFAULT_FRAME, level = 22, through = true },
		{ name = "unreadable numbers", opts = { x = "a", y = "?", w = "b", h = false }, frame = DEFAULT_FRAME,
			level = 22, through = true },
		{ name = "a window among the others", opts = { alwaysOnTop = false }, frame = DEFAULT_FRAME,
			level = 21, through = true },
		{ name = "a window that takes clicks", opts = { clickThrough = false }, frame = DEFAULT_FRAME,
			level = 22, through = false },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_adapter({}, function(adapter, calls, errors, canvas)
				local handle = adapter.createWindow(case.opts)
				helpers.assert_true(rawequal(handle, canvas), "the native canvas is the handle")
				local expected = { { "new", case.frame }, { "behavior", 11 }, { "level", case.level } }
				if case.through then expected[4] = { "ignoresMouseEvents", true } end
				helpers.assert_eq(calls, expected)
				helpers.assert_eq(errors, {})
			end)
		end)
	end

	helpers.it("answers zero without an error when the native constructor gives nothing", function()
		with_adapter({ new = function() return nil end }, function(adapter, calls, errors)
			helpers.assert_eq(adapter.createWindow({}), 0)
			helpers.assert_eq(calls, {})
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("answers zero and reports a native call that raises", function()
		with_adapter({ raise = "level" }, function(adapter, _, errors)
			helpers.assert_eq(adapter.createWindow({}), 0)
			helpers.assert_eq(errors, { { "core.ui.adapters.graphics_renderer", "native level refused" } })
		end)
	end)
end)

helpers.describe("GraphicsRenderer: operations on a handle", function()
	local OPERATIONS = {
		{ operation = "destroyWindow", method = "delete" },
		{ operation = "show", method = "show" },
		{ operation = "hide", method = "hide" },
	}

	for _, case in ipairs(OPERATIONS) do
		helpers.it(case.operation .. " calls " .. case.method .. " once on a real handle only", function()
			with_adapter({}, function(adapter, calls, _, canvas)
				adapter[case.operation](nil)
				adapter[case.operation](false)
				adapter[case.operation](0)
				helpers.assert_eq(calls, {})
				helpers.assert_eq(select("#", adapter[case.operation](canvas)), 0)
				helpers.assert_eq(calls, { { case.method } })
			end)
		end)

		helpers.it(case.operation .. " keeps a native refusal inside the port", function()
			with_adapter({ raise = case.method }, function(adapter, calls, _, canvas)
				helpers.assert_eq(select("#", adapter[case.operation](canvas)), 0)
				helpers.assert_eq(calls, { { case.method } })
			end)
		end)
	end

	helpers.it("drawBitmap hands the handle to the draw function and reports what it raises", function()
		with_adapter({}, function(adapter, _, errors, canvas)
			local drawn = {}
			local function draw(...) drawn[#drawn + 1] = table.pack(...) end
			for _, handle in ipairs({ false, 0 }) do adapter.drawBitmap(handle, draw) end
			adapter.drawBitmap(nil, draw)
			helpers.assert_eq(#drawn, 0)
			adapter.drawBitmap(canvas, draw)
			helpers.assert_eq(#drawn, 1)
			helpers.assert_eq(drawn[1].n, 1)
			helpers.assert_true(rawequal(drawn[1][1], canvas))
			-- A draw function that is missing or no function paints nothing: no error.
			adapter.drawBitmap(canvas, nil)
			adapter.drawBitmap(canvas, "draw")
			helpers.assert_eq(errors, {})
			adapter.drawBitmap(canvas, function() error("paint refused", 0) end)
			helpers.assert_eq(errors, { { "core.ui.adapters.graphics_renderer", "paint refused" } })
		end)
	end)
end)

return true
