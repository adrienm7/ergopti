--- tests/support/core/ui/tooltip_renderer_world.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Recording World
--- DESCRIPTION:
--- Loads core.ui.ui.tooltip.renderer over a configuration whose every value
--- differs, canvases that keep what was written to them, and recording ports, so
--- a test reads the exact geometry, styles and calls of one render.
---
--- FEATURES & RATIONALE:
--- 1. hs.styledtext objects are userdata, and the renderer branches on that.
---    Light userdata carry the double: each is a distinct identity, and their
---    shared metatable is installed for one scenario and then restored.
--- 2. A text is ten points wide per byte and as tall as its largest font, unless
---    the scenario declares its size, so every expected frame is hand arithmetic.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MODULE = "core.ui.ui.tooltip.renderer"
local OWNERS = {
	M.MODULE, "core.logger.engine.logger", "core.ui.ui.tooltip.config", "core.ui.ui.tooltip.caret_follow",
	"onboarding.adapters.accessibility_permission", "core.ui.adapters.system_accessibility",
	"core.ui.adapters.ax_caret", "core.i18n.engine.i18n",
}
local POINTS_PER_BYTE = 10
local DEFAULT_TEXT_HEIGHT = 12

--- A configuration with no two equal lengths, so a swapped one shows.
local function config()
	return {
		fonts = { main = "Main", bold = "Bold" },
		sizes = { main = 14, hint = 11, info = 9, gap = 4 },
		layout = {
			pad_x = 100, pad_y = 10, line_spacing = 3, hint_spacing = 2, screen_margin = 5, corner_radius = 6,
			label_gap = 16, glyph_badge_pad_x = 4, glyph_badge_pad_y = 3, glyph_badge_gap = 8, glyph_outline = 0.6,
			caret_offset_x = 15, caret_offset_y = 18, window_offset_y = 9, window_bottom_inset = 40,
			max_caret_height = 77,
		},
		colors = {
			bg = { white = 0.25, alpha = 0.9 }, bg_alpha = 0.97, sep = { white = 1, alpha = 0.09 },
			border = { white = 1, alpha = 0.13 }, glyph_badge = { white = 0.82, alpha = 1 },
		},
		tint_config = { lightness = 0.13, saturation = 0.85 },
		settings = { colorization_enabled = true, announcements_enabled = true },
		llm_ui = { footer_space_divider = " ", footer_combined_sep = "|" },
	}
end

--- Installs the styled-text userdata double.
--- @return function make Builds one from its pieces.
--- @return table pieces_of The pieces each one holds.
--- @return function restore Puts the light userdata metatable back.
local function styled_texts()
	local pieces_of, anchors = {}, {}
	local make
	local methods = {}
	function methods:getString()
		local parts = {}
		for index, piece in ipairs(pieces_of[self]) do parts[index] = piece.text end
		return table.concat(parts)
	end
	function methods:isIdentical(other) return helpers.deep_equal(pieces_of[self], pieces_of[other]) end
	function methods:setStyle(style, first, last)
		local copy = make(pieces_of[self])
		pieces_of[copy].style = { style, first, last }
		return copy
	end
	function make(pieces)
		local cell = {}
		local anchor = function() return cell end
		local id = debug.upvalueid(anchor, 1)
		anchors[id] = anchor
		pieces_of[id] = table.move(pieces, 1, #pieces, 1, {})
		return id
	end
	local probe = make({})
	local previous = debug.getmetatable(probe)
	debug.setmetatable(probe, {
		__index = methods,
		__len = function(self) return #methods.getString(self) end,
		__concat = function(left, right)
			local pieces = table.move(pieces_of[left], 1, #pieces_of[left], 1, {})
			return make(table.move(pieces_of[right], 1, #pieces_of[right], #pieces + 1, pieces))
		end,
	})
	return make, pieces_of, function() debug.setmetatable(probe, previous) end
end

--- Builds a canvas double that keeps its elements and native state.
local function canvas_double(world, name, initial)
	local canvas = { name = name, frames = { initial }, showing = false, replaced = 0, measured = {} }
	function canvas:level(value) self.level_value = value; return self end
	function canvas:behavior(value) self.behavior_value = value; return self end
	function canvas:appendElements(...)
		for _, element in ipairs({ ... }) do self[#self + 1] = element end
		return self
	end
	function canvas:replaceElements(elements)
		self.replaced = self.replaced + 1
		for index = #self, 1, -1 do self[index] = nil end
		for index, element in ipairs(elements) do self[index] = element end
		return self
	end
	function canvas:minimumTextSize(index, text)
		assert(type(index) == "number" and self[index] ~= nil, "minimumTextSize needs one of the canvas's elements")
		local plain = type(text) == "string" and text or text:getString()
		self.measured[#self.measured + 1] = { index, plain }
		if world.sizes[plain] then return world.sizes[plain] end
		local height = 0
		for _, piece in ipairs(world.pieces_of[text] or {}) do
			height = math.max(height, piece.attributes and piece.attributes.font and piece.attributes.font.size or 0)
		end
		return { w = #plain * POINTS_PER_BYTE, h = height > 0 and height or DEFAULT_TEXT_HEIGHT }
	end
	function canvas:frame(value)
		if value == nil then return self.frames[#self.frames] end
		self.frames[#self.frames + 1] = value
		world.note(name .. " frame")
		return self
	end
	function canvas:show() self.showing = true; world.note(name .. " show"); return self end
	function canvas:hide() self.showing = false; world.note(name .. " hide"); return self end
	function canvas:isShowing() return self.showing end
	return canvas
end

--- Runs a scenario on a freshly loaded renderer.
--- @param options table|nil { no_canvas?: boolean } No native canvas at load.
--- @param callback function Receives the renderer and the world.
function M.run(options, callback)
	options = options or {}
	helpers.with_stub_scope(OWNERS, function()
		local world = { events = {}, errors = {}, debugs = {}, sizes = {}, canvases = {}, opaque = false,
			pid = 7, askable = true, config = config() }
		function world.note(...) world.events[#world.events + 1] = select("#", ...) > 1 and { ... } or ... end
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message, ...)
			world.errors[#world.errors + 1] = { tag, message, n = 2 + select("#", ...), ... }
		end
		logger.debug = function(tag, _, ...) world.debugs[#world.debugs + 1] = { tag, ... } end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.ui.tooltip.config"] = world.config
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		package.loaded["core.ui.ui.tooltip.caret_follow"] = {
			attach = function(renderer) world.attached = renderer end,
			follow = function() end,
			set_field = function(pid, element) world.field = { pid, element } end,
			note_placed = function(...) world.note("placed", ...) end,
			note_removed = function(name) world.note("removed", name) end,
		}
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			frontmost_pid = function() return world.pid end,
			is_askable = function(pid) return pid == world.pid and world.askable end,
			mark_unanswered = function(pid) world.unanswered_pid = pid end,
			unanswered_cooldown_sec = function() return 30 end,
		}
		package.loaded["core.ui.adapters.system_accessibility"] = {
			wants_opaque = function() return world.opaque end,
			announce = function(text) world.note("announce", text or "nothing"); return world.announced end,
			forget_announcement = function() world.note("forget") end,
		}
		package.loaded["core.ui.adapters.ax_caret"] = { resolve = function(pid, height)
			world.asked = { pid, height }
			return world.anchor, world.unanswered == true, world.caret_element
		end }
		local make, pieces_of, restore = styled_texts()
		world.pieces_of = pieces_of
		function world.styled(text, attributes) return make({ { text = text, attributes = attributes } }) end
		_G.hs = {
			canvas = {
				new = function(initial)
					if options.no_canvas or world.refuse_canvas then return nil end
					local name = #world.canvases == 0 and "standard" or "stacked"
					local canvas = canvas_double(world, name, initial)
					world.canvases[#world.canvases + 1] = canvas
					return canvas
				end,
				windowLevels = { cursor = 71 }, windowBehaviors = { canJoinAllSpaces = 72 },
			},
			styledtext = { new = world.styled },
			window = { focusedWindow = function() world.window_reads = (world.window_reads or 0) + 1; return world.window end },
			screen = { mainScreen = function() return { frame = function() return world.main_screen end } end },
		}
		world.main_screen = { x = 0, y = 0, w = 4000, h = 3000 }
		local outcome = table.pack(xpcall(function()
			world.renderer = require(M.MODULE)
			callback(world.renderer, world)
		end, debug.traceback))
		restore()
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

--- Reads a styled text back as its pieces, or any other value as it is.
function M.plain(world, value)
	return type(value) == "userdata" and world.pieces_of[value] or value
end

return M
