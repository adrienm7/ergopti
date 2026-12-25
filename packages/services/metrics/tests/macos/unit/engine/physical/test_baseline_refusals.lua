--- tests/unit/metrics/engine/physical/test_baseline_refusals.lua

--- ==============================================================================
--- MODULE: Physical Baseline Refusals
--- DESCRIPTION:
--- A malformed initial-state page, value or observation never yields a ready
--- baseline or a press, and the exact limits of the format are accepted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Baseline = require("metrics.engine.capture.physical_baseline")

local function marker()
	return { version = 1, kind = "baseline_ready", coverage = "fixture_only", incarnation = "i", lease = "1" }
end

local function device(id, elements, keyboard)
	if keyboard == false then
		return { kind = "device", device = id, keyboard = false, keyboard_type = "none", elements = elements }
	end
	return { kind = "device", device = id, keyboard = true, keyboard_type = "ansi", elements = elements }
end

local function key(cookie, usage, page, down)
	return { kind = "key", device = "1", page = page or 7, usage = usage or 44, cookie = cookie,
		timestamp = "100", down = down == true }
end

local function page(rows, offset, total)
	local frame = marker()
	frame.kind, frame.boundary, frame.rows = "baseline", "200", rows
	frame.offset, frame.total = offset or 0, total or #rows
	frame.next = frame.offset + #rows
	frame.complete = frame.next == frame.total
	return frame
end

local function baseline(total)
	return Baseline.new({ version = Baseline.VERSION, boundary = "200", rows = total })
end

local function admitted(rows)
	local owner = baseline(#rows)
	owner.accept(page(rows))
	owner.accept(marker())
	return owner
end

local function refuses(rows, label, edit)
	local owner = baseline(#rows)
	local frame = page(rows)
	if edit then edit(frame) end
	helpers.assert_eq(pcall(owner.accept, frame), false, label)
	helpers.assert_eq(owner.ready(), false, label)
end

local function observation(value, timestamp, usage, cookie)
	return { device = "1", page = 7, usage = usage or 44, cookie = cookie or 1, has_page = true,
		has_usage = true, has_cookie = true, value = value, timestamp = tostring(timestamp or 300) }
end

helpers.describe("physical baseline pages", function()
	helpers.it("accepts a baseline split over several pages", function()
		local owner = baseline(3)
		helpers.assert_eq(owner.accept(page({ device("1", 2), key(1) }, 0, 3)), "2")
		helpers.assert_eq(owner.accept(page({ key(2) }, 2, 3)), "3")
		owner.accept(marker())
		helpers.assert_eq(owner.ready(), true)
	end)

	helpers.it("refuses a page that moves the cursor, boundary or size", function()
		local rows = { device("1", 1), key(1) }
		for label, edit in pairs({
			offset = function(f) f.offset = 1 end, total = function(f) f.total = 3 end,
			short = function(f) f.next = 1 end, boundary = function(f) f.boundary = "201" end,
			complete = function(f) f.complete = false end, flag = function(f) f.complete = 1 end,
			kind = function(f) f.kind = "batch" end, extra = function(f) f.note = true end,
		}) do refuses(rows, label, edit) end
	end)

	helpers.it("refuses malformed device and key rows", function()
		refuses({ device("1", 1), device("1", 1) }, "device without its keys")
		refuses({ device("1", 1), key(1), device("1", 1), key(2) }, "repeated device")
		refuses({ device("1", 1), key(1), key(2) }, "more keys than declared")
		refuses({ device("1", 1025), key(1) }, "too many elements")
		refuses({ device("1", 0) }, "keyboard without elements")
		refuses({ key(1) }, "key before its device")
		refuses({ device("1", 1), key(1, 0) }, "usage zero")
		refuses({ device("1", 1), key(1, 256) }, "keyboard usage too large")
		refuses({ device("1", 1), key(-1) }, "negative cookie")
		refuses({ device("1", 1), key(1, 3, 7, true) }, "held keyboard error")
		refuses({ { kind = "lamp", device = "1" } }, "unknown row kind")
		local bad = key(1)
		bad.down = 0
		refuses({ device("1", 1), bad }, "non-boolean value")
	end)

	helpers.it("accepts the exact limits of the format", function()
		helpers.assert_eq(admitted({ device("1", 0, false) }).ready(), true)
		helpers.assert_eq(admitted({ device("1", 1), key(4294967295, 255) }).ready(), true)
		helpers.assert_eq(admitted({ device("1", 1), key(0, 4) }).ready(), true)
		helpers.assert_eq(admitted({ device("1", 1), key(1, 3) }).ready(), true,
			"a released error usage is a valid inventory entry")
		helpers.assert_eq(admitted({ device("1", 1, false), key(1, 0xFFFF, 0x0C) }).ready(), true)
		local at_boundary = key(1)
		at_boundary.timestamp = "200"
		helpers.assert_eq(admitted({ device("1", 1), at_boundary }).ready(), true)
		local rows = {}
		for index = 1, 64 do rows[index] = device(tostring(index), 0, false) end
		helpers.assert_eq(admitted(rows).ready(), true, "sixty-four devices fit one page")
	end)

	helpers.it("bounds the declared row count", function()
		for _, total in ipairs({ 0, 64 * 1025 + 1, 1.5 }) do
			helpers.assert_eq(pcall(baseline, total), false, tostring(total))
		end
		helpers.assert_eq(baseline(1).ready(), false)
		helpers.assert_eq(baseline(64 * 1025).ready(), false)
	end)
end)

helpers.describe("physical baseline observations", function()
	helpers.it("lists exactly the keys held at this instant", function()
		local owner = admitted({ device("1", 2), key(1, 44, 7, true), key(2, 41) })
		helpers.assert_eq(owner.held_keys(), {
			{ device = "1", cookie = 1, page = 7, usage = 44, keyboard_type = "ansi" } })
		owner.transition(observation("0"))
		helpers.assert_eq(owner.held_keys(), {})
		helpers.assert_eq(pcall(baseline(1).held_keys), false)
	end)

	helpers.it("reports a release of an inherited key and a matched press and release", function()
		local owner = admitted({ device("1", 1), key(1, 44, 7, true) })
		helpers.assert_eq(owner.transition(observation("0", 300)), "release")
		helpers.assert_eq(owner.transition(observation("1", 400)), "press")
		helpers.assert_nil(owner.transition(observation("1", 400)))
		helpers.assert_eq(owner.transition(observation("0", 500)), "release")
	end)

	helpers.it("ignores usage zero and overflow markers without retiring", function()
		local owner = admitted({ device("1", 1), key(1) })
		for _, usage in ipairs({ 0, -1 }) do
			helpers.assert_nil(owner.transition(observation("1", 300, usage)))
		end
		local unpaged = observation("1", 300)
		unpaged.has_page = false
		helpers.assert_nil(owner.transition(unpaged))
		helpers.assert_eq(owner.transition(observation("1", 300)), "press")
	end)

	helpers.it("refuses a contradictory or unqualified observation", function()
		for _, case in ipairs({
			{ observation("2") }, { observation(1) },
			{ observation("1"), observation("0") },
			{ observation("1", 400), observation("1", 300) },
		}) do
			local owner = admitted({ device("1", 1), key(1) })
			if #case == 2 then owner.transition(case[1]) end
			helpers.assert_eq(pcall(owner.transition, case[#case]), false)
			helpers.assert_eq(owner.ready(), false)
		end
		for _, field in ipairs({ "has_usage", "has_cookie" }) do
			local owner = admitted({ device("1", 1), key(1) })
			local row = observation("1")
			row[field] = false
			helpers.assert_eq(pcall(owner.transition, row), false, field)
		end
		local owner = admitted({ device("1", 1), key(1) })
		helpers.assert_eq(pcall(owner.keyboard_type, "2"), false)
	end)
end)
