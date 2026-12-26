--- tests/support/metrics/icon_world.lua

--- ==============================================================================
--- MODULE: Panel Icon Painting World
--- DESCRIPTION:
--- An image and text library that keeps what the panel icon is made of: the
--- filled shapes, the glyphs' placed ink and the file written.
--- ==============================================================================

local M = {}

M.SCALE = 1024

--- Ink boxes of the fake font, in pixels; `false` draws nothing.
local INK = { ["1"] = { 2, 5, 9, 23 }, I = { 3, 5, 6, 24 }, other = { 1, 4, 20, 25 } }
M.INK = INK

--- A library for one painting; `log` receives the fills, glyphs and files.
--- @param spec table { ink, write }
--- @return table lgi, table log
function M.library(spec)
	local log = { fills = {}, glyphs = {}, created = {}, written = {} }
	local state = { sx = 1, sy = 1, x = 0, y = 0 }
	local stack, path = {}, {}
	local function at(x, y) return { x, y } end
	local cr = {}
	function cr:new_sub_path() path = {} end
	function cr:arc(x, y, radius, from, to)
		path[#path + 1] = at(x + radius * math.cos(from), y + radius * math.sin(from))
		path[#path + 1] = at(x + radius * math.cos(to), y + radius * math.sin(to))
	end
	function cr:close_path() path[#path + 1] = "closed" end
	function cr:rectangle(x, y, w, h) path = { at(x, y), at(x + w, y + h) } end
	function cr:set_source_rgba(r, g, b, a) state.colour = { r, g, b, a } end
	function cr:fill()
		log.fills[#log.fills + 1] = { colour = state.colour, path = path }
		path = {}
	end
	function cr:save()
		local copy = {}
		for key, value in pairs(state) do copy[key] = value end
		stack[#stack + 1] = copy
	end
	function cr:restore() state = table.remove(stack) end
	function cr:translate(x, y) state.x, state.y = state.x + x * state.sx, state.y + y * state.sy end
	function cr:scale(x, y) state.sx, state.sy = state.sx * x, state.sy * y end
	function cr:move_to(x, y) state.pen = { x, y } end
	local function box_of(char)
		if spec.ink and spec.ink[char] ~= nil then return spec.ink[char] end
		return INK[char] or INK.other
	end
	local layout = {}
	function layout:get_context() return self end
	function layout:context_changed() self.changed = true end
	function layout:set_font_description(description) log.font = description end
	function layout:set_text(text) self.text = text end
	function layout:get_extents()
		local box = box_of(self.text)
		return { x = box[1] * M.SCALE, y = box[2] * M.SCALE, width = box[3] * M.SCALE, height = box[4] * M.SCALE }
	end
	local lgi = {
		cairo = {
			ImageSurface = { create = function(format, w, h)
				log.created[#log.created + 1] = { format, w, h }
				return { write_to_png = function(_, file)
					log.written[#log.written + 1] = file
					return spec.write or "SUCCESS"
				end }
			end },
			Context = { create = function() return cr end },
			FontOptions = { create = function()
				local options = {}
				function options:set_antialias(mode) options.mode = mode end
				return options
			end },
		},
		require = function(name)
			if name == "Pango" then
				return { SCALE = M.SCALE, FontDescription = { from_string = function(family)
					return { family = family, set_absolute_size = function(self, size) self.size = size end }
				end } }
			end
			return {
				create_layout = function() return layout end,
				context_set_font_options = function(_, options) log.antialias = options.mode end,
				show_layout = function(_, shown)
					assert(shown.changed, "the font options reach the layout")
					local box = box_of(shown.text)
					local left = state.x + (state.pen[1] + box[1]) * state.sx
					local top = state.y + (state.pen[2] + box[2]) * state.sy
					log.glyphs[#log.glyphs + 1] = { text = shown.text, colour = state.colour, left = left,
						width = box[3] * state.sx, baseline_top = state.y + (state.pen[2] + INK["1"][2]) * state.sy,
						top = top, height = box[4] * state.sy }
				end,
			}
		end,
	}
	return lgi, log
end

return M
