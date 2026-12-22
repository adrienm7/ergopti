--- tests/unit/core/ui/tooltip/test_preview_caret_anchor.lua

--- ==============================================================================
--- MODULE: Preview Caret Anchor (Linux)
--- DESCRIPTION:
--- The preview used to have no caret rung at all: it noticed that the AT-SPI
--- bus existed, logged that it could not ask it, and placed the tooltip at the
--- bottom of the window. The resident focus worker now reads the focused
--- field's caret rectangle on each "object:text-caret-moved" event; these cases
--- pin its transport, its binding to the focused field, and the rung that uses
--- it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

-- The modules these cases pin, loaded fresh for each case: another test may
-- leave a double of one in package.loaded, and the watcher must publish into
-- the very modules the preview reads.
local FRESH = { "platform.focus.atspi_focus", "platform.focus.atspi_caret", "platform.focus.atspi_focus_watch",
	"core.ui.ui.tooltip.preview" }
local AtspiFocus, AtspiCaret = nil, nil

--- Runs one case over freshly loaded owners, restoring the previous ones.
--- @param body function
local function fresh(body)
	local saved = {}
	for _, name in ipairs(FRESH) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	AtspiFocus = require("platform.focus.atspi_focus")
	AtspiCaret = require("platform.focus.atspi_caret")
	local ok, err = pcall(body)
	for _, name in ipairs(FRESH) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- A watcher fed through a scripted private transport.
--- @return table state
local function watch_fixture()
	local state = { now = 1000, sequence = 0, request = 0, queue = {}, path = "/field/one" }
	local transport, operation = {}, { started = true }
	function operation:is_running() return true end
	function operation:is_settled() return true end
	function operation:on_settled() end
	function operation:cancel() return true end
	function transport.command() return "luajit", {} end
	function transport.close() return true end
	function transport.cleanup() return true end
	function transport.read()
		if #state.queue > 0 then return table.remove(state.queue, 1) end
		return nil, "again"
	end
	function transport.request(request) state.request = request; return true end
	function state.message(kind, fields)
		state.sequence = state.sequence + 1
		local message = { kind = kind, sequence = state.sequence, request = state.request, at_ms = state.now }
		if kind == "snapshot" then
			message.role, message.active_scope, message.bus, message.path = 61, true, ":1.2", state.path
		end
		for key, value in pairs(fields or {}) do message[key] = value end
		state.queue[#state.queue + 1] = Json.encode(message) .. "\n"
	end
	state.watch = require("platform.focus.atspi_focus_watch").new({ now_ms = function() return state.now end,
		create_transport = function() return transport end,
		start_process = function() return operation end,
		pause = function() state.now = state.now + 1 end,
		restore_accessibility = function() return true end })
	assert(state.watch.start())
	state.message("ready")
	state.message("snapshot")
	assert(state.watch.pump())
	return state
end

helpers.describe("AT-SPI caret feed (caret-tooltip)", function()
	helpers.it("binds the worker's caret rectangle to the focused field", function() fresh(function()
		local state = watch_fixture()
		state.message("caret", { x = 400, y = 300, w = 0, h = 18 })
		helpers.assert_true(state.watch.pump())
		local caret = AtspiCaret.cached(AtspiFocus.cached_snapshot())
		helpers.assert_type(caret, "table", "the caret of the focused field is published")
		helpers.assert_eq(caret.x, 400)
		helpers.assert_eq(caret.h, 18)
		state.path = "/field/two"
		state.message("snapshot")
		state.watch.pump()
		helpers.assert_nil(AtspiCaret.cached(AtspiFocus.cached_snapshot()), "another field's focus drops the previous caret")
		state.watch.stop()
	end) end)

	helpers.it("refuses a malformed caret frame", function() fresh(function()
		local state = watch_fixture()
		state.message("caret", { x = 400, y = 300, w = 0, h = 0 })
		state.watch.pump()
		helpers.assert_nil(AtspiCaret.cached(AtspiFocus.cached_snapshot()), "a zero-height caret is never published")
		state.watch.stop()
	end) end)

	helpers.it("reads the caret from the character after it, else the one before", function() fresh(function()
		local boxes = { after = { x = 0, y = 0, w = 0, h = 0 }, before = { x = 390, y = 302, w = 9, h = 18 } }
		local handles = { focus = {}, backend = { caret_boxes = function() return boxes.after, boxes.before end } }
		local rect = AtspiCaret.native_rect(handles)
		helpers.assert_eq(rect.x, 399, "at the end of the text the previous character's right edge stands in")
		boxes.after = { x = 120, y = 340, w = 8, h = 18 }
		rect = AtspiCaret.native_rect(handles)
		helpers.assert_eq(rect.x, 120, "the next character's left edge is the caret")
		helpers.assert_nil(AtspiCaret.native_rect({ focus = {}, backend = {} }),
			"a backend without caret geometry answers nothing")
	end) end)
end)

helpers.describe("preview caret rung (caret-tooltip)", function()
	--- One resolve_anchor over freshly loaded owners.
	local function anchor_with_fresh(x11, caret)
		local saved_display = package.loaded["core.ui.engine.display_server"]
		local saved_cached = AtspiCaret.cached
		package.loaded["core.ui.engine.display_server"] = { is_x11 = function() return x11 end,
			is_wayland = function() return not x11 end }
		AtspiCaret.cached = function() return caret end
		local ok, result = pcall(function()
			local preview = require("core.ui.ui.tooltip.preview")
			preview.init({ style = { positioning = { window_bottom_inset = 0, max_caret_height = 80 } } })
			return preview.resolve_anchor()
		end)
		AtspiCaret.cached = saved_cached
		package.loaded["core.ui.engine.display_server"] = saved_display
		if not ok then error(result, 0) end
		return result
	end

	--- Runs resolve_anchor over a controlled display server and caret.
	--- @param x11 boolean
	--- @param caret table|nil
	--- @return table|nil anchor
	local function anchor_with(x11, caret)
		local result = nil
		fresh(function() result = anchor_with_fresh(x11, caret) end)
		return result
	end

	helpers.it("places the preview at the caret under X11", function()
		local anchor = anchor_with(true, { x = 400, y = 300, w = 0, h = 18 })
		helpers.assert_eq(anchor and anchor.type, "caret")
		helpers.assert_eq(anchor.x, 400)
		helpers.assert_eq(anchor.h, 18)
	end)

	helpers.it("never uses window-relative extents under Wayland", function()
		local anchor = anchor_with(false, { x = 400, y = 300, w = 0, h = 18 })
		helpers.assert_true(anchor == nil or anchor.type ~= "caret")
	end)

	helpers.it("refuses a rectangle taller than a caret", function()
		local anchor = anchor_with(true, { x = 400, y = 300, w = 0, h = 400 })
		helpers.assert_true(anchor == nil or anchor.type ~= "caret")
	end)
end)

helpers.describe("resident worker caret events (caret-tooltip)", function()
	--- The source of one driver file.
	--- @param relative string
	--- @return string
	local function source(relative)
		local handle = assert(io.open(helpers.driver_root() .. "/" .. relative, "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end

	helpers.it("subscribes to caret moves and reads only the focused field's geometry", function()
		local worker = source("platform/focus/atspi_focus_watch_worker.lua")
		helpers.assert_true(worker:find('"object:text-caret-moved"', 1, true) ~= nil,
			"the worker follows the caret from AT-SPI events, not from a poll")
		helpers.assert_true(worker:find("handles.focus == native.source", 1, true) ~= nil,
			"only the focused field's caret moves are read")
		helpers.assert_true(worker:find('emit("caret", nil, caret)', 1, true) ~= nil)
		local focus = source("platform/focus/atspi_focus.lua")
		local body = focus:match("function backend%.caret_boxes%(node%)(.-)\n\tend\n")
		helpers.assert_type(body, "string", "the caret read exists")
		helpers.assert_true(body:find("atspi_text_get_text", 1, true) == nil,
			"the resident worker reads caret geometry, never text")
	end)
end)
