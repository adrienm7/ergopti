--- tests/unit/core/ui/tooltip/test_caret_geometry.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Geometry Boundaries (Linux)
--- DESCRIPTION:
--- Which boxes locate a caret, the plausibility window around the focused
--- window at its exact edges, and the per-process source memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local Caret = require("core.ui.engine.tooltip.caret")

local function box(x, y, w, h) return { x = x, y = y, w = w, h = h } end

helpers.describe("caret rectangle from boxes", function()
	helpers.it("takes the caret, else the previous right edge, else the next left edge", function()
		helpers.assert_eq(Caret.rect_from_boxes(box(5, 6, 2, 10), box(1, 1, 1, 1), box(2, 2, 2, 2)),
			{ x = 5, y = 6, w = 0, h = 10, from = "caret" })
		helpers.assert_eq(Caret.rect_from_boxes(nil, box(10, 20, 4, 8), box(30, 40, 5, 9)),
			{ x = 14, y = 20, w = 0, h = 8, from = "previous" })
		helpers.assert_eq(Caret.rect_from_boxes("x", nil, box(30, 40, 5, 9)),
			{ x = 30, y = 40, w = 0, h = 9, from = "next" })
		helpers.assert_nil(Caret.rect_from_boxes(nil, nil, nil))
	end)

	helpers.it("accepts a zero width and a single zero coordinate", function()
		for _, good in ipairs({ box(0, 7, 0, 1), box(7, 0, 0, 1), box(-3, -4, 0, 0.5) }) do
			helpers.assert_eq(Caret.rect_from_boxes(good).from, "caret")
		end
	end)

	helpers.it("refuses a box that cannot locate a caret", function()
		local bad = { box(0, 0, 5, 5), box(1, 1, 1, 0), box(1, 1, 1, -1), box(1, 1, -1, 1), "box", 3 }
		for _, field in ipairs({ "x", "y", "w", "h" }) do
			for _, value in ipairs({ 0 / 0, math.huge, -math.huge, "1", false }) do
				local candidate = box(1, 2, 3, 4)
				candidate[field] = value
				bad[#bad + 1] = candidate
			end
			local missing = box(1, 2, 3, 4)
			missing[field] = nil
			bad[#bad + 1] = missing
		end
		for index, candidate in ipairs(bad) do
			helpers.assert_nil(Caret.rect_from_boxes(candidate), "box " .. index)
		end
	end)
end)

helpers.describe("caret plausibility", function()
	local frame = { x = 100, y = 200, w = 300, h = 400 }
	-- max height 20: slack 20, so x is admitted from 80 to 420 and the middle of
	-- the caret from 180 to 620.
	local function ok(x, y, h) return Caret.is_plausible(box(x, y, 0, h or 10), frame, 20) end

	helpers.it("admits the exact slack edges and refuses one unit past them", function()
		helpers.assert_eq(ok(80, 300), true)
		helpers.assert_eq(ok(79, 300), false)
		helpers.assert_eq(ok(420, 300), true)
		helpers.assert_eq(ok(421, 300), false)
		helpers.assert_eq(ok(200, 175), true)
		helpers.assert_eq(ok(200, 174), false)
		helpers.assert_eq(ok(200, 615), true)
		helpers.assert_eq(ok(200, 616), false)
	end)

	helpers.it("uses the middle of the caret, not its top", function()
		helpers.assert_eq(ok(200, 170, 20), true)
		helpers.assert_eq(ok(200, 169, 20), false)
		helpers.assert_eq(ok(200, 610, 20), true)
		helpers.assert_eq(ok(200, 611, 20), false)
	end)

	helpers.it("limits the height and needs a usable box", function()
		helpers.assert_eq(ok(200, 300, 20), true)
		helpers.assert_eq(ok(200, 300, 21), false)
		helpers.assert_eq(Caret.is_plausible(nil, frame, 20), false)
		helpers.assert_eq(Caret.is_plausible(box(0, 0, 0, 5), nil, 20), false)
	end)

	helpers.it("accepts any usable caret when the window is unknown", function()
		helpers.assert_eq(Caret.is_plausible(box(9000, 9000, 0, 5), nil, 20), true)
		helpers.assert_eq(Caret.is_plausible(box(9000, 9000, 0, 5), "frame", 20), true)
		helpers.assert_eq(Caret.is_plausible(box(9000, 9000, 0, 5), {}, 20), true)
		helpers.assert_eq(Caret.is_plausible(box(9000, 9000, 0, 5), { x = "1" }, 20), true)
	end)
end)

helpers.describe("caret source order and memory", function()
	local layers = { "a", "b", "c" }

	helpers.it("asks a known remembered source first and ignores an unknown one", function()
		helpers.assert_eq(Caret.order_layers(layers, "b"), { "b", "a", "c" })
		helpers.assert_eq(Caret.order_layers(layers, "z"), { "a", "b", "c" })
		helpers.assert_eq(Caret.order_layers(layers, nil), { "a", "b", "c" })
	end)

	helpers.it("keeps an entry from its own instant until the TTL", function()
		local entry = { layer = "b", at_ms = 1000 }
		helpers.assert_eq(Caret.learned_layer(entry, 1000, 50), "b")
		helpers.assert_eq(Caret.learned_layer(entry, 1049, 50), "b")
		helpers.assert_nil(Caret.learned_layer(entry, 1050, 50))
		helpers.assert_nil(Caret.learned_layer(entry, 999, 50))
		helpers.assert_nil(Caret.learned_layer(nil, 1000, 50))
		helpers.assert_nil(Caret.learned_layer("b", 1000, 50))
		helpers.assert_nil(Caret.learned_layer({ layer = 3, at_ms = 1000 }, 1000, 50))
		helpers.assert_nil(Caret.learned_layer({ layer = "b" }, 1000, 50))
		helpers.assert_nil(Caret.learned_layer({ layer = "b", at_ms = "1" }, 1000, 50))
		helpers.assert_nil(Caret.learned_layer({ layer = "b", at_ms = math.huge }, 1000, 50))
	end)

	helpers.it("needs a positive TTL and a clock", function()
		local function message(fn)
			local ok, err = pcall(fn)
			helpers.assert_eq(ok, false)
			-- Without the position assert() may prefix.
			return (tostring(err):gsub("^.-:%d+: ", ""))
		end
		for _, ttl in ipairs({ 0, -1, "5" }) do
			helpers.assert_eq(message(function() Caret.new_memory(ttl, os.time) end), "caret memory needs a positive TTL")
		end
		helpers.assert_true(message(function() Caret.new_memory(nil, os.time) end):find("positive TTL", 1, true) ~= nil)
		helpers.assert_eq(message(function() Caret.new_memory(1, nil) end), "caret memory needs a clock")
		helpers.assert_eq(type(Caret.new_memory(1, os.time)), "table")
	end)

	helpers.it("remembers per key, forgets on request and ignores a nil key", function()
		local now = 0
		local memory = Caret.new_memory(100, function() return now end)
		memory.remember("p", "c")
		memory.remember("q", "b")
		helpers.assert_eq(memory.order("p", layers), { "c", "a", "b" })
		helpers.assert_eq(memory.order("p", layers), { "c", "a", "b" }, "reading does not forget")
		helpers.assert_eq(memory.order("q", layers), { "b", "a", "c" })
		helpers.assert_eq(memory.order(nil, layers), { "a", "b", "c" })
		helpers.assert_eq(memory.order("unknown", layers), { "a", "b", "c" })
		memory.remember(nil, "c")
		memory.forget(nil)
		memory.forget("p")
		helpers.assert_eq(memory.order("p", layers), { "a", "b", "c" })
		helpers.assert_eq(memory.order("q", layers), { "b", "a", "c" })
	end)

	helpers.it("drops an expired entry on the read or the next write that meets it", function()
		local now = 0
		local memory = Caret.new_memory(100, function() return now end)
		memory.remember("p", "c")
		now = 100
		helpers.assert_eq(memory.order("p", layers), { "a", "b", "c" })
		-- A clock stepped back must not revive an entry already dropped.
		now = 1
		helpers.assert_eq(memory.order("p", layers), { "a", "b", "c" })
		memory.remember("p", "c")
		now = 101
		memory.remember("q", "b")
		now = 2
		helpers.assert_eq(memory.order("p", layers), { "a", "b", "c" })
	end)
end)
