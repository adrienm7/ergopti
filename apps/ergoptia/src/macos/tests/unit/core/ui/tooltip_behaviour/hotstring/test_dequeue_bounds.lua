--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_dequeue_bounds.lua

--- ==============================================================================
--- MODULE: Tooltip Dequeue Bounds
--- DESCRIPTION:
--- Tables of rows on both sides of every bound of the dequeue rules: a duration
--- of zero, the shared floor, an expiry equal to now, the smallest timer delay,
--- the safety lifetime, and the field names a caller may rename.
---
--- WHY:
--- The shared contract vectors pin typical stacks; an off-by-one at a deadline
--- shows only on the deadline itself, where a row would flash or never leave.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dequeue = require("core.ui.ui.tooltip.dequeue")

local TIMING = { timeout_decrement_sec = 0.25, timeout_floor_sec = 0.5 }
local RENAMED = { duration_field = "life", expire_field = "dies" }

--- TIMING plus other options.
local function timed(extra)
	local opts = {}
	for key, value in pairs(TIMING) do opts[key] = value end
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end

--- The rows' names, in order.
local function names(rows)
	local list = {}
	for index, row in ipairs(rows) do list[index] = row.name end
	return list
end

helpers.describe("tooltip dequeue bounds: effective duration", function()
	helpers.it("shortens a duration down to the floor and never below", function()
		for _, case in ipairs({
			{ 3, 2.75 }, { 1, 0.75 }, { 0.75, 0.5 }, { 0.7, 0.5 }, { 0.001, 0.5 },
			{ 0, 0 }, { -1, 0 }, { "3", 0 },
		}) do
			helpers.assert_eq(Dequeue.effective_duration_sec(case[1], TIMING), case[2])
		end
		helpers.assert_eq(Dequeue.effective_duration_sec(nil, TIMING), 0)
	end)

	helpers.it("raises at the caller's line when a timing value is missing or no number", function()
		local expected = "dequeue: opts.timeout_decrement_sec and opts.timeout_floor_sec are required"
			.. " (tooltip/constants.toml [timing])"
		for _, opts in ipairs({
			false, "text", {}, { timeout_decrement_sec = 0.25 }, { timeout_floor_sec = 0.5 },
			{ timeout_decrement_sec = "0.25", timeout_floor_sec = 0.5 },
			{ timeout_decrement_sec = 0.25, timeout_floor_sec = "0.5" },
		}) do
			for _, call in ipairs({
				function() local value = Dequeue.effective_duration_sec(3, opts); return value end,
				function() local rows = Dequeue.stamp_expiry_times({}, 0, opts); return rows end,
			}) do
				local ok, err = pcall(call)
				helpers.assert_eq(ok, false)
				local file, message = tostring(err):match("^(.-):%d+: (.*)$")
				helpers.assert_eq(message, expected)
				helpers.assert_eq(file:match("[^/\\]+$"), "test_dequeue_bounds.lua")
			end
		end
	end)
end)

helpers.describe("tooltip dequeue bounds: which path a stack takes", function()
	local cases = {
		{ name = "no row", rows = {}, answer = { false, false, false }, path = false },
		{ name = "no duration", rows = { {}, { duration = 0 }, { duration = -2 }, { duration = "3" } },
			answer = { false, false, false }, path = false },
		{ name = "one duration", rows = { { duration = 0.5 } }, answer = { false, true, false }, path = false },
		{ name = "one shared duration", rows = { { duration = 2 }, { duration = 2 } },
			answer = { false, true, false }, path = false },
		{ name = "a timed row beside a row with none", rows = { { duration = 0 }, { duration = 2 } },
			answer = { false, true, false }, path = false },
		{ name = "two durations", rows = { { duration = 2 }, { duration = 3 } },
			answer = { false, true, true }, path = true },
		{ name = "the last duration differs", rows = { { duration = 2 }, { duration = 2 }, { duration = 1 } },
			answer = { false, true, true }, path = true },
		{ name = "a stamp on the last row", rows = { { duration = 2 }, { duration = 3, expire_at = 9 } },
			answer = { true, false, false }, path = true },
		{ name = "a zero stamp is no stamp", rows = { { duration = 2, expire_at = 0 } },
			answer = { false, true, false }, path = false },
		{ name = "renamed fields", rows = { { life = 2, duration = 9 }, { life = 3, expire_at = 5 } },
			opts = RENAMED, answer = { false, true, true }, path = true },
		{ name = "a renamed stamp", rows = { { dies = 4 } }, opts = RENAMED, answer = { true, false, false }, path = true },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			helpers.assert_eq(table.pack(Dequeue.analyze_durations(case.rows, case.opts)),
				table.pack(table.unpack(case.answer, 1, 3)))
			helpers.assert_eq(Dequeue.should_use_dequeue_path(case.rows, case.opts), case.path)
		end)
	end
end)

helpers.describe("tooltip dequeue bounds: expiry stamps", function()
	local cases = {
		{ name = "no row", rows = {}, stamps = {} },
		{ name = "each timed row gets its deadline and the earliest is answered",
			rows = { { duration = 4 }, { duration = 1 }, { duration = 2 } }, stamps = { 103.75, 100.75, 101.75 }, next = 100.75 },
		{ name = "a row with no delay never leaves without a safety lifetime",
			rows = { { duration = 0 }, { duration = 2 } }, stamps = { false, 101.75 }, next = 101.75 },
		{ name = "a row with no delay leaves after the safety lifetime",
			rows = { { duration = 0 }, { duration = 9 } }, opts = { safety_timeout_sec = 6 },
			stamps = { 106, 108.75 }, next = 106 },
		{ name = "a safety lifetime of zero, below zero or no number is none",
			rows = { {} }, each = { { safety_timeout_sec = 0 }, { safety_timeout_sec = -1 }, { safety_timeout_sec = "6" } },
			stamps = { false } },
		{ name = "a safety lifetime below a second counts", rows = { {} }, opts = { safety_timeout_sec = 0.5 },
			stamps = { 100.5 }, next = 100.5 },
		{ name = "a rebuild keeps its stamps and stamps only the new rows",
			rows = { { duration = 3, expire_at = 100.1 }, { duration = 3 }, { duration = 3, expire_at = 0 } },
			stamps = { 100.1, 102.75, 102.75 }, next = 100.1 },
		{ name = "renamed fields", rows = { { life = 3, duration = 9 }, { life = 1, dies = 100.2 } }, opts = RENAMED,
			field = "dies", stamps = { 102.75, 100.2 }, next = 100.2 },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			for _, opts in ipairs(case.each or { case.opts or {} }) do
				local stamped, next_expire = Dequeue.stamp_expiry_times(case.rows, 100, timed(opts))
				helpers.assert_eq(#stamped, #case.stamps)
				for index, expected in ipairs(case.stamps) do
					helpers.assert_eq(stamped[index][case.field or "expire_at"], expected or nil)
				end
				helpers.assert_eq(next_expire, case.next)
			end
		end)
	end

	helpers.it("copies every field and leaves the caller's rows as they were", function()
		local tint = { red = 1 }
		local row = { name = "a", tint = tint, duration = 2 }
		local stamped = Dequeue.stamp_expiry_times({ row }, 100, TIMING)
		helpers.assert_eq(stamped, { { name = "a", tint = tint, duration = 2, expire_at = 101.75 } })
		helpers.assert_true(rawequal(stamped[1].tint, tint))
		helpers.assert_eq(row, { name = "a", tint = tint, duration = 2 })
	end)
end)

helpers.describe("tooltip dequeue bounds: pruning and the next deadline", function()
	local ROWS = {
		{ name = "past", expire_at = 9 }, { name = "now", expire_at = 10 }, { name = "soon", expire_at = 10.01 },
		{ name = "never" }, { name = "zero", expire_at = 0 }, { name = "refused", expire_at = false },
		{ name = "later", expire_at = 12 },
	}

	helpers.it("drops a row at its deadline, not before, and keeps the endless ones", function()
		local remaining = Dequeue.prune_expired(ROWS, 10)
		helpers.assert_eq(names(remaining), { "soon", "never", "zero", "refused", "later" })
		helpers.assert_true(rawequal(remaining[1], ROWS[3]), "a surviving row keeps its identity")
		helpers.assert_eq(names(Dequeue.prune_expired(ROWS, 8.99)),
			{ "past", "now", "soon", "never", "zero", "refused", "later" })
		helpers.assert_eq(names(Dequeue.prune_expired(ROWS, 100, RENAMED)),
			{ "past", "now", "soon", "never", "zero", "refused", "later" })
		helpers.assert_eq(names(Dequeue.prune_expired({ { name = "a", dies = 5 }, { name = "b", dies = 200 } }, 100, RENAMED)),
			{ "b" })
	end)

	helpers.it("waits for the earliest deadline still ahead, at least the smallest timer", function()
		for _, case in ipairs({
			{ rows = {}, delay = 0 },
			{ rows = { {}, { expire_at = 0 }, { expire_at = false } }, delay = 0 },
			{ rows = { { expire_at = 10 }, { expire_at = 9 } }, delay = 0 },
			{ rows = { { expire_at = 14 }, { expire_at = 12 }, { expire_at = 13 }, { expire_at = 9 } }, delay = 2 },
			{ rows = { { expire_at = 10.03125 } }, delay = 0.05 },
			{ rows = { { expire_at = 10.0625 } }, delay = 0.0625 },
			{ rows = { { dies = 11, expire_at = 10.5 } }, opts = RENAMED, delay = 1 },
		}) do
			helpers.assert_eq(Dequeue.next_expiry_delay_sec(case.rows, 10, case.opts), case.delay)
		end
	end)
end)

return true
