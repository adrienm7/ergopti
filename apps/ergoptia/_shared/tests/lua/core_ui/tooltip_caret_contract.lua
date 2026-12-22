--- _shared/tests/lua/core_ui/tooltip_caret_contract.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Geometry Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/tooltip/caret_vectors.json against
--- core.ui.engine.tooltip.caret, the module macOS and Linux share; Windows
--- replays the same vectors against core/ui/engine/caret_geometry.ahk. Both Lua
--- drivers register it with their own paths.
--- ==============================================================================

local M = {}

--- Reads a whole file.
--- @param path string
--- @return string
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A decoded JSON value with the decoder's null sentinel turned into nil.
--- @param value any
--- @param is_null function
--- @return any
local function strip_null(value, is_null)
	if is_null(value) then return nil end
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, item in pairs(value) do copy[key] = strip_null(item, is_null) end
	return copy
end

--- Converts a corpus box ({ x, y, w, h } in JS spelling) to the Lua field names.
--- @param entry table|nil
--- @return table|nil
local function memory_entry(entry)
	if type(entry) ~= "table" then return nil end
	return { layer = entry.layer, at_ms = entry.atMs }
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under _shared.
function M.register(helpers, shared)
	local Json = require("core.text.engine.json")
	local Caret = require("core.ui.engine.tooltip.caret")
	local corpus = Json.decode(read_all(shared("tests/corpus/tooltip/caret_vectors.json")))
	local is_null = Json.is_null or function() return false end
	local vectors = strip_null(corpus.vectors, is_null)

	helpers.describe("tooltip caret geometry — shared corpus", function()
		helpers.it("the corpus carries every operation", function()
			local ops = {}
			for _, vector in ipairs(vectors) do ops[vector.op] = true end
			for _, op in ipairs({ "range", "plausible", "order", "memory" }) do
				helpers.assert_true(ops[op] == true, "corpus has no '" .. op .. "' vector")
			end
		end)
		for _, vector in ipairs(vectors) do
			helpers.it(vector.id, function()
				local input = vector.input
				if vector.op == "range" then
					local got = Caret.rect_from_boxes(input.caret, input.previous, input.next)
					if vector.expected == nil then
						helpers.assert_true(got == nil, vector.id .. ": no rectangle expected")
					else
						helpers.assert_true(got ~= nil, vector.id .. ": a rectangle expected")
						for _, key in ipairs({ "x", "y", "w", "h", "from" }) do
							helpers.assert_eq(got[key], vector.expected[key], vector.id .. " " .. key)
						end
					end
				elseif vector.op == "plausible" then
					helpers.assert_eq(Caret.is_plausible(input.rect, input.frame, input.maxHeight),
						vector.expected, vector.id)
				elseif vector.op == "order" then
					local got = Caret.order_layers(input.layers, input.learned)
					helpers.assert_eq(table.concat(got, ","), table.concat(vector.expected, ","), vector.id)
				elseif vector.op == "memory" then
					helpers.assert_eq(Caret.learned_layer(memory_entry(input.entry), input.nowMs, input.ttlMs),
						vector.expected, vector.id)
				else
					error("unknown caret vector op " .. tostring(vector.op))
				end
			end)
		end

		helpers.it("the per-process memory asks the remembered source first, then forgets it", function()
			local now = 0
			local memory = Caret.new_memory(1000, function() return now end)
			local layers = { "selected_range", "line", "frame" }
			helpers.assert_eq(table.concat(memory.order(42, layers), ","), "selected_range,line,frame")
			memory.remember(42, "line")
			helpers.assert_eq(table.concat(memory.order(42, layers), ","), "line,selected_range,frame")
			now = 1000
			helpers.assert_eq(table.concat(memory.order(42, layers), ","), "selected_range,line,frame",
				"an entry as old as the TTL is forgotten")
		end)

		helpers.it("expired entries are swept on each write", function()
			local now = 0
			local memory = Caret.new_memory(10, function() return now end)
			memory.remember(1, "line")
			now = 50
			memory.remember(2, "frame")
			now = 51
			helpers.assert_eq(table.concat(memory.order(1, { "frame", "line" }), ","), "frame,line")
		end)
	end)
end

return M
