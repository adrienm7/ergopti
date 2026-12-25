--- tests/unit/core/network/engine/test_vscode_bridge_caret_position.lua

--- ==============================================================================
--- MODULE: VS Code Bridge Caret Position
--- DESCRIPTION:
--- Pins the pixel position computed from the editor's telemetry and its
--- accessibility frame: which application, frame and caret are accepted, the exact
--- coordinates, the edges of the editor, and the lifetime of the cached frame.
---
--- WHY:
--- The position anchors the prediction tooltip. A bound off by one pixel draws it
--- over the caret or outside the editor, and a frame cached too long follows a
--- window that has moved, without any error.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"core.fs.adapters.json_codec",
	"core.logger.engine.logger",
	"core.network.engine.vscode_bridge",
	"hs.axuielement",
}
local VSCODE = "com.microsoft.VSCode"

-- The first caret of the editor below: line 0, column 0, at the text's left edge
local FRAME = { x = 100, y = 50, w = 800, h = 600 }
local ORIGIN = { x = 162, y = 50, h = 19, type = "vscode_caret" }





-- =================================
-- =================================
-- ======= 1/ Position Rig =========
-- =================================
-- =================================

--- Loads the bridge with a frontmost application, an editor frame and a clock.
--- The accessibility double answers only the two attributes macOS exposes under
--- the names the lookup must use.
--- @param options table|nil `bundle` (false: no application), `frame` (false: no
---   frame), `focused` (false: no focused element), `ax_error`.
--- @return table rig Bridge, mutable world and lookup counter.
local function load_rig(options)
	options = options or {}
	local rig = {
		now = 0,
		lookups = 0,
		frame = options.frame == nil and FRAME or options.frame,
	}
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local request
	local server = { port = 0 }
	function server:setInterface() return self end
	function server:setPort(port) self.port = port; return self end
	function server:setCallback(callback) request = callback; return self end
	function server:start() return self end
	function server:getPort() return self.port end
	function server:stop() self.port = 0; return self end

	rig.bridge = helpers.load_with_stubs("core.network.engine.vscode_bridge", {
		application = {
			frontmostApplication = function()
				if options.bundle == false then return nil end
				return { bundleID = function() return options.bundle or VSCODE end }
			end,
		},
		httpserver = { new = function() return server end },
		timer = { secondsSinceEpoch = function() return rig.now end },
	})
	local focused = {
		attributeValue = function(_, name)
			return name == "AXFrame" and rig.frame or nil
		end,
	}
	package.loaded["hs.axuielement"] = {
		systemWideElement = function()
			rig.lookups = rig.lookups + 1
			if options.ax_error then error(options.ax_error, 0) end
			return {
				attributeValue = function(_, name)
					if name ~= "AXFocusedUIElement" or options.focused == false then return nil end
					return focused
				end,
			}
		end,
	}
	assert(rig.bridge.start_server() == true, "the caret server double must start")
	rig.post = function(body) request("POST", "/caret", {}, body) end
	return rig
end

--- Renders the telemetry of one active caret.
--- @param line number|string Caret line, as JSON.
--- @param first_line number|string First visible line, as JSON.
--- @param character number|string Caret column, as JSON.
--- @return string body Request body.
local function caret(line, first_line, character)
	return string.format('{"active":true,"line":%s,"visibleStartLine":%s,"character":%s}',
		line, first_line, character)
end

--- Declares one case whose modules and globals are restored on every outcome.
--- @param name string Case name.
--- @param body function Case body.
local function case(name, body)
	helpers.it(name, function() helpers.with_stub_scope(OWNED_MODULES, body) end)
end





-- =======================================
-- =======================================
-- ======= 2/ Accepted Situations ========
-- =======================================
-- =======================================

helpers.describe("vscode_bridge accepted situations", function()
	case("only the VS Code bundle counts as VS Code", function()
		for _, front in ipairs({
			{ bundle = VSCODE, expected = true, position = ORIGIN, lookups = 1 },
			{ bundle = "com.microsoft.VSCodeInsiders", expected = false, lookups = 0 },
			{ bundle = false, expected = false, lookups = 0 },
		}) do
			local label = tostring(front.bundle)
			local rig = load_rig({ bundle = front.bundle })
			rig.post(caret(0, 0, 0))
			helpers.assert_eq(rig.bridge.is_vscode(), front.expected, label)
			helpers.assert_eq(rig.bridge.estimate_position(), front.position, label)
			helpers.assert_eq(rig.lookups, front.lookups,
				label .. ": the blocking lookup is only worth its cost inside VS Code")
		end
	end)

	case("incomplete or inactive telemetry gives no position and no lookup", function()
		for _, body in ipairs({
			'{"active":false,"line":0,"visibleStartLine":0,"character":0}',
			'{"line":0,"visibleStartLine":0,"character":0}',
			'{"active":true,"visibleStartLine":0,"character":0}',
			'{"active":true,"line":0,"character":0}',
			'{"active":true,"line":0,"visibleStartLine":0}',
			-- Lua would silently compute with a numeric string
			caret('"3"', 0, 0),
			caret(0, '"0"', 0),
			caret(0, 0, '"3"'),
		}) do
			local rig = load_rig()
			rig.post(body)
			helpers.assert_nil(rig.bridge.estimate_position(), body)
			helpers.assert_eq(rig.lookups, 0, body)
		end
	end)

	case("a caret older than five seconds gives no position", function()
		local rig = load_rig()
		helpers.assert_nil(rig.bridge.estimate_position(), "no telemetry received yet")
		rig.post(caret(0, 0, 0))
		rig.now = 5
		helpers.assert_eq(rig.bridge.estimate_position(), ORIGIN)
		rig.now = 5.25
		helpers.assert_nil(rig.bridge.estimate_position())
	end)

	case("a frame is usable only when complete, wider than 100 and taller than 50", function()
		for _, sample in ipairs({
			{ label = "just wide enough", frame = { x = 100, y = 50, w = 100.5, h = 600 },
				position = ORIGIN },
			{ label = "too narrow", frame = { x = 100, y = 50, w = 100, h = 600 } },
			{ label = "just tall enough", frame = { x = 100, y = 50, w = 800, h = 50.5 }, position = ORIGIN },
			{ label = "too short", frame = { x = 100, y = 50, w = 800, h = 50 } },
			{ label = "no x", frame = { y = 50, w = 800, h = 600 } },
			{ label = "no y", frame = { x = 100, w = 800, h = 600 } },
			{ label = "no width", frame = { x = 100, y = 50, h = 600 } },
			{ label = "no height", frame = { x = 100, y = 50, w = 800 } },
			{ label = "no frame", frame = false },
			{ label = "no focused element", focused = false },
			{ label = "accessibility error", ax_error = "AX refused" },
		}) do
			local rig = load_rig(sample)
			rig.post(caret(0, 0, 0))
			helpers.assert_eq(rig.bridge.estimate_position(), sample.position, sample.label)
			helpers.assert_eq(rig.lookups, 1, sample.label)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Coordinates ==========
-- =================================
-- =================================

helpers.describe("vscode_bridge caret coordinates", function()
	case("the metrics are those of the default VS Code editor", function()
		local bridge = load_rig().bridge
		helpers.assert_eq(bridge.LINE_HEIGHT, 19)
		helpers.assert_eq(bridge.CHAR_WIDTH, 7.65)
		helpers.assert_eq(bridge.GUTTER_WIDTH, 62)
	end)

	case("the position follows the visible line and the column up to each edge", function()
		-- Metrics exact in binary, so each bound is hit exactly
		for _, sample in ipairs({
			{ label = "first caret", line = 0, first = 0, column = 0, x = 160, y = 50 },
			{ label = "scrolled editor", line = 12, first = 10, column = 4, x = 192, y = 90 },
			{ label = "above the view", line = 9, first = 10, column = 0 },
			{ label = "last whole line", line = 29, first = 0, column = 0, x = 160, y = 630 },
			{ label = "line cut by the bottom edge", line = 29.5, first = 0, column = 0 },
			{ label = "below the view", line = 30, first = 0, column = 0 },
			{ label = "last free column", line = 0, first = 0, column = 90, x = 880, y = 50 },
			{ label = "past the right limit", line = 1, first = 0, column = 91, x = 880, y = 70 },
			{ label = "far past the right limit", line = 0, first = 0, column = 500, x = 880, y = 50 },
			{ label = "half a pixel before the right limit", line = 0, first = 0, column = 89.9375, x = 879.5, y = 50 },
			{ label = "one column before the right limit", line = 0, first = 0, column = 89, x = 872, y = 50 },
		}) do
			local rig = load_rig()
			rig.bridge.LINE_HEIGHT = 20
			rig.bridge.CHAR_WIDTH = 8
			rig.bridge.GUTTER_WIDTH = 60
			rig.post(caret(sample.line, sample.first, sample.column))
			local expected = sample.x
				and { x = sample.x, y = sample.y, h = 20, type = "vscode_caret" } or nil
			helpers.assert_eq(rig.bridge.estimate_position(), expected, sample.label)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Frame Lifetime =========
-- ===================================
-- ===================================

helpers.describe("vscode_bridge cached editor frame", function()
	case("a frame serves for less than 200 ms counted from its lookup", function()
		local rig = load_rig()
		rig.post(caret(0, 0, 0))
		-- The clock starts at zero: a first call must look the frame up even when
		-- no time separates it from the initial timestamp
		for _, step in ipairs({
			{ at = 0, frame_x = 100, x = 162, lookups = 1 },
			{ at = 0.1, frame_x = 300, x = 162, lookups = 1 },
			-- Reading the cache at 0.1 must not have extended it
			{ at = 0.199, frame_x = 300, x = 162, lookups = 1 },
			{ at = 0.2, frame_x = 300, x = 362, lookups = 2 },
			{ at = 0.3, frame_x = 500, x = 362, lookups = 2 },
			{ at = 0.4, frame_x = 500, x = 562, lookups = 3 },
		}) do
			rig.now = step.at
			rig.frame = { x = step.frame_x, y = 50, w = 800, h = 600 }
			local label = "at " .. step.at
			helpers.assert_eq(rig.bridge.estimate_position(),
				{ x = step.x, y = 50, h = 19, type = "vscode_caret" }, label)
			helpers.assert_eq(rig.lookups, step.lookups, label)
		end
	end)

	case("a missing frame is remembered, then looked up again", function()
		local rig = load_rig({ frame = false })
		rig.post(caret(0, 0, 0))
		helpers.assert_nil(rig.bridge.estimate_position())
		rig.frame = FRAME
		rig.now = 0.199
		helpers.assert_nil(rig.bridge.estimate_position())
		helpers.assert_eq(rig.lookups, 1)
		rig.now = 0.2
		helpers.assert_eq(rig.bridge.estimate_position(), ORIGIN)
		helpers.assert_eq(rig.lookups, 2)
		rig.frame = false
		rig.now = 0.4
		helpers.assert_nil(rig.bridge.estimate_position(), "a vanished editor must drop the older frame")
		helpers.assert_eq(rig.lookups, 3)
	end)
end)

return true
