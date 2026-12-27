--- tests/unit/metrics/engine/physical/test_baseline_named_refusals.lua

--- ==============================================================================
--- MODULE: Physical Baseline Named Refusals
--- DESCRIPTION:
--- Each malformed page, row or observation is refused for its own reason, handed
--- on without a second source position, and the values just inside a limit are taken.
--- ==============================================================================

local helpers = require("tests.helpers")
local Baseline = require("metrics.engine.capture.physical_baseline")

local KEYBOARD, CONSUMER = 0x07, 0x0C
local BOUNDARY = "200"
local ROWS_MAX = 64 * 1025

local function envelope(kind)
	return { version = 1, kind = kind, coverage = "complete", incarnation = "i", lease = "1" }
end

--- A row with some fields replaced.
local function changed(row, changes)
	for name, value in pairs(changes or {}) do row[name] = value end
	return row
end

local function device(elements, changes)
	return changed({ kind = "device", device = "1", keyboard = true, keyboard_type = "ansi", elements = elements }, changes)
end

local function key(changes)
	return changed({ kind = "key", device = "1", page = KEYBOARD, usage = 44, cookie = 1, timestamp = "100",
		down = false }, changes)
end

--- A page holding every row of a baseline, unless changed.
local function page(rows, changes)
	return changed(changed(envelope("baseline"), { boundary = BOUNDARY, rows = rows, offset = 0, next = #rows,
		total = #rows, complete = true }), changes)
end

local function opened(total) return Baseline.new({ version = Baseline.VERSION, boundary = BOUNDARY, rows = total }) end

local function admitted(rows)
	local owner = opened(#rows)
	owner.accept(page(rows))
	owner.accept(envelope("baseline_ready"))
	return owner
end

local function observation(changes)
	return changed({ device = "1", page = KEYBOARD, usage = 44, cookie = 1, has_page = true, has_usage = true,
		has_cookie = true, value = "1", timestamp = "300" }, changes)
end

--- Asserts the whole reason of a refusal, after at most the one position it was raised at.
local function refuses(reason, callback, ...)
	local ok, failure = pcall(callback, ...)
	helpers.assert_eq({ ok, (tostring(failure):gsub("^%S+%.lua:%d+: ", "", 1)) }, { false, reason })
end

helpers.describe("physical baseline page refusals", function()
	helpers.it("names what a page or its end gets wrong", function()
		local rows = { device(1), key() }
		for _, case in ipairs({
			{ "Physical baseline cursor changed", { offset = 1 } },
			{ "Invalid physical integer", { total = ROWS_MAX + 1 } },
			{ "Invalid physical integer", { next = 0 } },
			{ "Invalid physical baseline page size", { next = 1 } },
			{ "Invalid physical baseline page completion", { complete = false } },
		}) do refuses(case[1], opened(2).accept, page(rows, case[2])) end
		refuses("Premature physical baseline completion", opened(2).accept, envelope("baseline_ready"))
		refuses("Unexpected physical field", opened(2).accept, changed(envelope("baseline_ready"), { note = 1 }))
		refuses("Unexpected physical field", Baseline.new,
			{ version = Baseline.VERSION, boundary = BOUNDARY, rows = 1, note = 1 })
		refuses("Physical baseline is already complete", admitted(rows).accept, page(rows))
	end)

	helpers.it("refuses an end while the last device lacks a key", function()
		local owner = opened(1)
		owner.accept(page({ device(1) }))
		refuses("Incomplete physical baseline device", owner.accept, envelope("baseline_ready"))
	end)

	helpers.it("takes the largest total and refuses a page of sixty-five rows", function()
		helpers.assert_eq(opened(ROWS_MAX).accept(page({ device(0, { keyboard = false, keyboard_type = "none" }) },
			{ total = ROWS_MAX, complete = false })), "1")
		local rows = { device(64) }
		for cookie = 1, 64 do rows[#rows + 1] = key({ cookie = cookie }) end
		refuses("Invalid physical integer", opened(65).accept, page(rows))
	end)

	helpers.it("refuses a sixty-fifth device", function()
		local rows = {}
		for id = 1, 64 do rows[id] = device(0, { device = tostring(id), keyboard = false, keyboard_type = "none" }) end
		local owner = opened(65)
		owner.accept(page(rows, { total = 65, complete = false }))
		refuses("Invalid physical baseline device marker", owner.accept,
			page({ device(0, { device = "65", keyboard = false, keyboard_type = "none" }) },
				{ offset = 64, next = 65, total = 65 }))
	end)
end)

helpers.describe("physical baseline row refusals", function()
	helpers.it("names what a row gets wrong", function()
		for _, case in ipairs({
			{ "Invalid physical decimal identifier", device(1, { device = "0" }), key() },
			{ "Unexpected physical field", device(1, { note = 1 }), key() },
			{ "Invalid physical baseline device marker", device(1, { keyboard = 1 }), key() },
			{ "Invalid physical baseline keyboard type", device(1, { keyboard_type = "none" }), key() },
			{ "Unexpected physical field", device(1), key({ note = 1 }) },
			{ "Physical key has no baseline device", key(), key() },
			{ "Physical key has no baseline device", device(1), key({ device = "2" }) },
			{ "Invalid physical integer", device(1), key({ page = 65536 }) },
			{ "Physical baseline element is not on a key page", device(1), key({ page = 1 }) },
			{ "Invalid physical integer", device(1), key({ page = CONSUMER, usage = 65536 }) },
			{ "Invalid physical integer", device(1), key({ cookie = 4294967296 }) },
			{ "Physical baseline observation exceeds opening", device(1), key({ timestamp = "201" }) },
			{ "Duplicate or excessive physical baseline key", device(1), key(), key({ cookie = 2 }) },
		}) do
			local rows = { table.unpack(case, 2) }
			refuses(case[1], opened(#rows).accept, page(rows))
		end
		local _, failure = pcall(opened(2).accept, page({ device(1), key({ kind = "lamp" }) }))
		helpers.assert_contains(failure, "Unknown physical baseline row")
	end)
end)

helpers.describe("physical baseline observation refusals", function()
	helpers.it("names what an observation gets wrong", function()
		for _, case in ipairs({
			{ "Physical event has no baseline device", { device = "2" } },
			{ "Physical key usage is missing", { has_usage = false } },
			{ "Physical element cookie is missing", { has_cookie = false } },
			{ "Invalid physical integer", { usage = 256 } },
			{ "Invalid physical integer", { cookie = 4294967296 } },
			{ "Physical element identity changed", { usage = 45 } },
			{ "Unqualified physical key value", { value = "2" } },
			{ "Physical observation contradicts baseline", { timestamp = "100" } },
			{ "Physical transition is ambiguous at opening", { timestamp = BOUNDARY } },
		}) do
			refuses(case[1], admitted({ device(1), key() }).transition, observation(case[2]))
		end
		local owner = admitted({ device(1), key() })
		owner.transition(observation())
		refuses("Physical element chronology changed", owner.transition, observation({ timestamp = "299" }))
	end)

	helpers.it("answers nothing about state before it is complete, or about an unknown device", function()
		refuses("Physical baseline is not ready", opened(1).transition, observation())
		refuses("Physical baseline is not ready", opened(1).held_keys)
		refuses("Physical event has no baseline device", admitted({ device(1), key() }).keyboard_type, "2")
	end)

	helpers.it("refuses a held keyboard error and takes its release", function()
		local rows = { device(1), key({ usage = 3 }) }
		refuses("Active physical keyboard error", admitted(rows).transition, observation({ usage = 3 }))
		local owner = admitted(rows)
		helpers.assert_nil(owner.transition(observation({ usage = 3, value = "0" })))
		helpers.assert_eq(owner.ready(), true)
	end)

	helpers.it("takes the first usage and the first cookie of a consumer page", function()
		local owner = admitted({ device(1), key({ page = CONSUMER, usage = 1, cookie = 0 }) })
		helpers.assert_eq(owner.transition(observation({ page = CONSUMER, usage = 1, cookie = 0 })), "press")
	end)

	helpers.it("lets no observation older than the baseline change what is held", function()
		local owner = admitted({ device(1), key() })
		helpers.assert_nil(owner.transition(observation({ timestamp = "0" })))
		helpers.assert_eq(owner.held_keys(), {})
		helpers.assert_eq(owner.transition(observation()), "press")
	end)
end)
