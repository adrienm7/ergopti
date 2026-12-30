--- tests/unit/menu/engine/test_magic_frame_snapshot_mut.lua

--- ==============================================================================
--- MODULE: Magic Trigger Frame Snapshot Behaviour
--- DESCRIPTION:
--- Which frames are admitted and which later changes withdraw publication.
--- ==============================================================================

local helpers = require("tests.helpers")
local Frame = require("menu.engine.frames.magic_frame")

local KEY = "hotstrings_magic_trigger_frame"

local function world(key)
	local platforms = { "hs", "linux" }
	local rows = { { id = "a", platforms = platforms }, { id = "b" }, { id = "c" } }
	local root = { [key or KEY] = rows }
	local renderer = { root = root }
	renderer.get_root = function() return renderer.root end
	return renderer, root, rows, platforms
end

helpers.describe("magic frame: admission", function()

	helpers.it("captures the default frame of three rows", function()
		local renderer, root, rows = world()
		local snapshot = Frame.snapshot(renderer)
		helpers.assert_true(snapshot.root == root and snapshot.frame == rows)
		helpers.assert_eq(snapshot.key, KEY)
		helpers.assert_eq(#snapshot.rows, 3)
		helpers.assert_true(snapshot.rows[2].identity == rows[2])
		helpers.assert_eq(snapshot.rows[2].fields, { id = "b" })
		helpers.assert_eq(snapshot.rows[1].fields.platforms.entries, { "hs", "linux" })
		helpers.assert_eq(Frame.current(renderer, snapshot), true)
	end)

	helpers.it("captures a named frame of a given size", function()
		local renderer, root = world("other")
		root.other = { { id = "x" } }
		helpers.assert_eq(#Frame.snapshot(renderer, "other", 1).rows, 1)
		helpers.assert_nil(Frame.snapshot(renderer, "other", 2))
		helpers.assert_nil(Frame.snapshot(renderer, "other"))
		helpers.assert_nil(Frame.snapshot(renderer))
	end)

	helpers.it("refuses a frame that is not a dense plain array of the size", function()
		local function refused(mutate, label)
			local renderer, root, rows = world()
			mutate(renderer, root, rows)
			helpers.assert_nil(Frame.snapshot(renderer), label)
		end
		refused(function(r) r.root = nil end, "no root")
		refused(function(r) r.root = "x" end, "text root")
		refused(function(_, root) root[KEY] = nil end, "no frame")
		refused(function(_, root) root[KEY] = "x" end, "text frame")
		refused(function(_, _, rows) setmetatable(rows, {}) end, "frame metatable")
		refused(function(_, _, rows) rows[4] = { id = "d" } end, "extra row")
		refused(function(_, _, rows) rows[3] = nil end, "short")
		refused(function(_, _, rows) rows.extra = { id = "d" } end, "string key")
		refused(function(_, _, rows) rows[0] = {} end, "zero key")
		refused(function(_, _, rows) rows[1.5] = {} end, "fraction key")
		refused(function(_, _, rows) rows[2] = nil end, "hole")
		-- A hole balanced by a stray key keeps the slot count and the length.
		-- Built in one constructor so the length stays three despite the hole.
		for _, stray in ipairs({ 1.5, 0, 4, -1, "x" }) do
			refused(function(_, root, rows)
				root[KEY] = { rows[1], nil, rows[3], [stray] = { id = "stray" } }
			end, "hole and " .. tostring(stray))
		end
		refused(function(_, _, rows) rows[2] = "b" end, "text row")
		refused(function(_, _, rows) rows[2] = setmetatable({}, {}) end, "row metatable")
		refused(function(_, _, rows) rows[2].fn = function() end end, "function field")
		refused(function(_, _, rows) rows[1].platforms = setmetatable({}, {}) end, "field metatable")
		refused(function(_, _, rows) rows[1].platforms = { {} } end, "nested table")
		refused(function(_, _, rows) rows[1].platforms = { print } end, "nested function")
	end)
end)

helpers.describe("magic frame: currency", function()

	helpers.it("stays current until a captured identity or field moves", function()
		local moves = {
			root = function(r, root) r.root = { [KEY] = root[KEY] } end,
			frame = function(_, root, rows) root[KEY] = { rows[1], rows[2], rows[3] } end,
			frame_meta = function(_, _, rows) setmetatable(rows, {}) end,
			extra = function(_, _, rows) rows[4] = { id = "d" } end,
			shorter = function(_, _, rows) rows[3] = nil end,
			string_key = function(_, _, rows) rows.x = 1 end,
			zero_key = function(_, _, rows) rows[0] = 1 end,
			fraction_key = function(_, _, rows) rows[1.5] = 1 end,
			hole = function(_, _, rows) rows[2] = nil end,
			last_hole = function(_, _, rows) rows[1] = nil end,
			row = function(_, _, rows) rows[2] = { id = "b" } end,
			row_meta = function(_, _, rows) setmetatable(rows[2], {}) end,
			value = function(_, _, rows) rows[2].id = "z" end,
			added = function(_, _, rows) rows[2].more = true end,
			removed = function(_, _, rows) rows[2].id = nil end,
			table_field = function(_, _, rows) rows[1].platforms = { "hs", "linux" } end,
			table_meta = function(_, _, _, platforms) setmetatable(platforms, {}) end,
			entry = function(_, _, _, platforms) platforms[2] = "ahk" end,
			entry_added = function(_, _, _, platforms) platforms[3] = "ahk" end,
			entry_removed = function(_, _, _, platforms) platforms[2] = nil end,
		}
		for name, move in pairs(moves) do
			local renderer, root, rows, platforms = world()
			local snapshot = Frame.snapshot(renderer)
			helpers.assert_eq(Frame.current(renderer, snapshot), true, name)
			move(renderer, root, rows, platforms)
			helpers.assert_eq(Frame.current(renderer, snapshot), false, name)
		end
	end)

	helpers.it("answers false without a snapshot", function()
		local renderer = world()
		helpers.assert_eq(Frame.current(renderer, nil), false)
		helpers.assert_eq(Frame.current(renderer, false), false)
	end)
end)
