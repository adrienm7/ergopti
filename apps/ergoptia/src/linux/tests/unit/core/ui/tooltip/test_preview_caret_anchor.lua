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
	"core.ui.ui.tooltip.placement_frames", "core.ui.ui.tooltip.preview" }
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

	helpers.it("keeps the caret of a field a refresh confirms", function() fresh(function()
		local state = watch_fixture()
		state.message("caret", { x = 400, y = 300, w = 0, h = 18 })
		state.watch.pump()
		helpers.assert_true(state.watch.invalidate())
		helpers.assert_nil(AtspiCaret.cached(AtspiFocus.cached_snapshot()), "no caret is answered while the focus is unknown")
		state.message("snapshot")
		state.watch.pump()
		local caret = AtspiCaret.cached(AtspiFocus.cached_snapshot())
		helpers.assert_eq(caret and caret.x, 400, "the same field has not moved its caret")
		state.watch.stop()
	end) end)

	helpers.it("reports the drained caret moves once, however many arrived", function() fresh(function()
		local state = watch_fixture()
		helpers.assert_eq(state.watch.take_caret_move(), false, "a focus receipt is no caret move")
		state.message("caret", { x = 400, y = 300, w = 0, h = 18 })
		state.message("caret", { x = 408, y = 300, w = 0, h = 18 })
		state.watch.pump()
		helpers.assert_eq(state.watch.take_caret_move(), true)
		helpers.assert_eq(state.watch.take_caret_move(), false, "a burst makes one tooltip move")
		helpers.assert_eq(AtspiCaret.cached(AtspiFocus.cached_snapshot()).x, 408, "at the last place")
		state.message("caret", { x = 416, y = 300, w = 0, h = 18 })
		state.path = "/field/two"
		state.message("snapshot")
		state.watch.pump()
		helpers.assert_eq(state.watch.take_caret_move(), false, "a move of the field that lost the focus is dropped")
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

helpers.describe("visible preview caret follow (caret-tooltip)", function()
	--- Follows the caret over a recording renderer.
	--- @param case table { x11?, visible?, caret?, refuse? }
	--- @return boolean moved, table moves The anchors the renderer received.
	local function follow(case)
		local moves, moved = {}, nil
		local names = { "core.ui.engine.display_server", "core.ui.adapters.graphics_renderer" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		fresh(function()
			package.loaded["core.ui.engine.display_server"] = { is_x11 = function() return case.x11 ~= false end,
				is_wayland = function() return case.x11 == false end }
			package.loaded["core.ui.adapters.graphics_renderer"] = {
				is_visible = function() return case.visible ~= false end,
				move = function(anchor) moves[#moves + 1] = anchor; return case.refuse ~= true end,
			}
			AtspiCaret.cached = function() return case.caret end
			local preview = require("core.ui.ui.tooltip.preview")
			preview.init({ style = { positioning = { window_bottom_inset = 0, max_caret_height = 80 } } })
			moved = preview.follow_caret()
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		return moved, moves
	end
	local CARET = { x = 408, y = 300, w = 0, h = 18 }

	helpers.it("moves the bubble on screen to the caret", function()
		local moved, moves = follow({ caret = CARET })
		helpers.assert_eq(moved, true)
		helpers.assert_eq(moves, { { type = "caret", x = 408, y = 300, h = 18 } })
	end)

	helpers.it("moves nothing hidden, unlocated, implausible or under Wayland", function()
		for name, case in pairs({ hidden = { caret = CARET, visible = false }, unlocated = {},
			tall = { caret = { x = 1, y = 1, w = 0, h = 400 } }, wayland = { caret = CARET, x11 = false } }) do
			local moved, moves = follow(case)
			helpers.assert_eq(moved, false, name)
			helpers.assert_eq(#moves, 0, name)
		end
		helpers.assert_eq((follow({ caret = CARET, refuse = true })), false, "a refused move is not reported as done")
	end)

	helpers.it("is asked by the event loop after its keys, never by a key", function()
		local handle = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local daemon = handle:read("*a")
		handle:close()
		local keys = assert(daemon:find('RuntimeGuard.call("keyboard pump"', 1, true))
		local asked = assert(daemon:find("watch.take_caret_move()", 1, true), "the loop follows the caret")
		helpers.assert_true(keys < asked, "the keys of a tick go first")
		helpers.assert_nil(daemon:find("follow_caret", asked + 200, true), "nothing else follows it")
	end)
end)

--- A scripted LuaJIT FFI over one desktop whose active window holds one
--- focused field, so the real native backend runs without libatspi.
--- @param boxes table Character boxes by offset, { x, y, width, height }.
--- @param caret number The field's caret offset.
--- @return table ffi
--- @return table calls Counts of the native calls the caret read makes.
local function scripted_ffi(boxes, caret)
	local calls = { text = 0, freed = 0, coordinates = {} }
	local field = { states = { [12] = true }, children = {}, role = 61 }
	local window = { states = { [1] = true }, children = { field }, role = 23 }
	local desktop = { states = {}, children = { { states = {}, children = { window }, role = 75 } }, role = 14 }
	local function pass(node) return node end
	local function nothing() return nil end
	local atspi = {
		atspi_is_initialized = function() return 1 end,
		atspi_get_desktop = function() return desktop end,
		atspi_accessible_get_child_count = function(node) return #node.children end,
		atspi_accessible_get_child_at_index = function(node, index) return node.children[index + 1] end,
		atspi_accessible_get_state_set = pass,
		atspi_state_set_contains = function(node, state) return node.states[state] and 1 or 0 end,
		atspi_accessible_get_role = function(node) return node.role end,
		atspi_accessible_get_name = nothing, atspi_accessible_get_attributes = nothing,
		atspi_accessible_clear_cache = nothing,
		atspi_accessible_get_text_iface = pass,
		atspi_text_get_caret_offset = function() return caret end,
		atspi_text_get_character_extents = function(_, offset, coordinates)
			calls.coordinates[#calls.coordinates + 1] = coordinates
			return boxes[offset]
		end,
		atspi_text_get_text = function() calls.text = calls.text + 1; return "secret" end,
	}
	local libraries = {
		["libatspi.so.0"] = atspi,
		["libgobject-2.0.so.0"] = { g_object_ref = pass, g_object_unref = nothing },
		["libglib-2.0.so.0"] = { g_free = function() calls.freed = calls.freed + 1 end, g_error_free = nothing },
	}
	return { cdef = nothing, new = function() return {} end, string = tostring,
		cast = function() return {} end,
		load = function(name) return assert(libraries[name], name) end }, calls
end

helpers.describe("resident worker caret events (caret-tooltip)", function()
	helpers.it("subscribes to caret moves and reads only the focused field's caret", function()
		local subscribed = {}
		for _, event_type in ipairs(require("platform.focus.atspi_focus_watch_worker").EVENT_TYPES) do
			subscribed[event_type] = true
		end
		helpers.assert_true(subscribed["object:text-caret-moved"],
			"the worker follows the caret from AT-SPI events, not from a poll")
		local worker = require("tests.support.platform.focus_watch_worker_fixture").new()
		worker.fields.A.before = { x = 390, y = 302, w = 9, h = 18 }
		worker.fields.B.before = { x = 10, y = 20, w = 9, h = 18 }
		worker.caret_moved("B")
		helpers.assert_nil(worker.idle, "only the focused field's caret moves are read")
		worker.caret_moved("A")
		worker.run_idle()
		helpers.assert_eq(worker.caret_reads, 1)
		helpers.assert_eq(#worker.messages, 1, "one caret move publishes one frame")
		local message = worker.messages[1]
		helpers.assert_eq(message.kind, "caret")
		helpers.assert_eq({ message.x, message.y, message.w, message.h }, { 399, 302, 0, 18 })
	end)

	helpers.it("reads the caret's geometry on the screen, never the field's text", function()
		local saved_ffi, saved_identity = package.loaded["ffi"], package.loaded["platform.focus.atspi_native_identity"]
		local ffi, calls = scripted_ffi({ [4] = { x = 390, y = 302, width = 9, height = 18 },
			[5] = { x = 0, y = 0, width = 0, height = 0 } }, 5)
		package.loaded["ffi"], package.loaded["platform.focus.atspi_native_identity"] = ffi, {}
		local ok, err = pcall(fresh, function()
			local snapshot, conclusive, handles = AtspiFocus._get_native_watch_snapshot()
			helpers.assert_true(conclusive, "the scripted desktop has one focused field")
			helpers.assert_eq(snapshot.role, 61)
			local rect = AtspiCaret.native_rect(handles)
			helpers.assert_type(rect, "table", "the caret read exists")
			helpers.assert_eq({ rect.x, rect.y, rect.w, rect.h }, { 399, 302, 0, 18 })
			helpers.assert_eq(calls.coordinates, { 0, 0 }, "both characters are asked in screen coordinates")
			helpers.assert_eq(calls.freed, 2, "each native box is freed")
			helpers.assert_eq(calls.text, 0, "the resident worker reads caret geometry, never text")
		end)
		package.loaded["ffi"], package.loaded["platform.focus.atspi_native_identity"] = saved_ffi, saved_identity
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("preview placement forks nothing under X11 (preview-no-fork)", function()
	--- Places a preview over a recording shell and a scripted X server answer.
	--- @param x11 table { screen_frame = function, active_frame = function }
	--- @param shell_answer string What every command prints.
	--- @return table result { screen, anchor, commands }
	local function place(x11, shell_answer)
		local names = { "core.ui.engine.display_server", "core.process.adapters.shell_runner", "platform.focus.x11_focus" }
		local saved, commands, result = {}, {}, nil
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local ok, failure = pcall(function()
			local display = helpers.load_module(names[1])
			display._set_for_test(display.X11, "preview placement fixture")
			local shell = helpers.load_module(names[2])
			shell._set_runner(function(command) commands[#commands + 1] = command; return shell_answer end)
			package.loaded[names[1]], package.loaded[names[2]], package.loaded[names[3]] = display, shell, x11
			fresh(function()
				local preview = require("core.ui.ui.tooltip.preview")
				preview.init({ style = { positioning = { window_bottom_inset = 10, max_caret_height = 80 } } })
				result = { screen = preview.screen_frame(), anchor = preview.resolve_anchor(), commands = commands }
			end)
			shell._reset_runner()
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(failure, 0) end
		return result
	end

	helpers.it("(preview-no-fork) reads the screen and the window from the X server without a child process", function()
		helpers.with_available_programs({ xdotool = true }, function()
			local placed = place({
				screen_frame = function() return { x = 0, y = 0, w = 2560, h = 1440 } end,
				active_frame = function() return { x = 100, y = 50, w = 800, h = 600 } end,
			}, "")
			helpers.assert_eq(placed.screen, { x = 0, y = 0, w = 2560, h = 1440 })
			helpers.assert_eq(placed.anchor, { type = "window", x = 500, y = 640, h = 0 })
			helpers.assert_eq(placed.commands, {}, "a draw runs on the loop that reads the keyboard: it starts no process")
		end)
	end)

	helpers.it("(preview-no-fork) starts none either when no window is active", function()
		helpers.with_available_programs({ xdotool = true }, function()
			local placed = place({
				screen_frame = function() return { x = 0, y = 0, w = 2560, h = 1440 } end,
				active_frame = function() return nil end,
			}, "")
			helpers.assert_nil(placed.anchor)
			helpers.assert_eq(placed.commands, {})
		end)
	end)

	helpers.it("(preview-no-fork) asks xdotool only while the server connection is in trouble", function()
		helpers.with_available_programs({ xdotool = true }, function()
			local trouble = function() return nil, "no server" end
			local placed = place({ screen_frame = trouble, active_frame = trouble },
				"1024 768")
			helpers.assert_eq(placed.screen, { x = 0, y = 0, w = 1024, h = 768 })
			helpers.assert_eq(#placed.commands, 2, "one question for the screen, one for the window")
		end)
	end)
end)
