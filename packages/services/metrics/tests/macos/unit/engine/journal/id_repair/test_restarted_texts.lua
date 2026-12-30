--- tests/unit/metrics/engine/journal/id_repair/test_restarted_texts.lua

--- ==============================================================================
--- MODULE: Repeated Rows Whose Text Is Sealed
--- DESCRIPTION:
--- A sealed text never has the same bytes twice, so two copies of a row only show
--- once open. Taken for different they are counted twice; taken for equal without
--- being opened, a row the person typed is lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, batch = Memory.typed, Memory.batch

--- A typed row whose two texts are sealed under a key.
local function sealed(id, second, key, text, more)
	more = more or {}
	more.text, more.events = "'sealed:" .. key .. ":" .. text .. "'", "'sealed:" .. key .. ":" .. (more.typed or "[]") .. "'"
	return typed(id, second, nil, more)
end

--- @return table outcome { status, reason } or { status, rows left, rows dropped }
local function outcome(first, second, vault)
	local world = Memory.run(Memory.ledger(batch(first), batch(second)), { cipher = vault or Memory.vault() })
	if world.status ~= "done" then return { world.status, world.reason } end
	return { "done", select(2, world.published:gsub("INSERT ", "")), select(2, world.repair.counts()) }
end

local CASES = {
	{ "the same text sealed twice", sealed(1, 1, "k1", "a"), sealed(1, 1, "k22", "a"), { "done", 1, 1 } },
	{ "a text in clear, then sealed", typed(1, 1, "a"), sealed(1, 1, "k1", "a"), { "done", 1, 1 } },
	{ "two texts of the same instant", sealed(1, 1, "k1", "a"), sealed(1, 1, "k1", "ab"), { "done", 2, 0 } },
	{ "the same text with other keys pressed", sealed(1, 1, "k1", "a"), sealed(1, 1, "k1", "a", { typed = "[1]" }), { "done", 2, 0 } },
	{ "a text no key opens beside one that opens", sealed(1, 1, "gone", "a"), sealed(1, 1, "k22", "a"), { "done", 2, 0 } },
	{ "two texts no key opens", sealed(1, 1, "gone", "a"), sealed(1, 1, "gone", "ab"), { "done", 2, 0 } },
	{ "a text no key opens, copied as it is", sealed(1, 1, "gone", "a"),
		sealed(1, 1, "gone", "a") .. "\n" .. typed(2, 2, "b"), { "done", 2, 1 } },
	{ "an empty text beside one that is not", typed(1, 1, ""), sealed(1, 1, "k1", "a"), { "done", 2, 0 } },
	{ "an empty text beside a sealed one no key opens", typed(1, 1, ""), sealed(1, 1, "gone", "a"), { "done", 2, 0 } },
	{ "a formatted copy the vault removed since", typed(1, 1, "a", { rich = "'<b>a</b>'" }), typed(1, 1, "a"), { "done", 1, 1 } },
	{ "a text with a quote and a line break", typed(1, 1, "it's\r\n;"), typed(1, 1, "it's\r\n;") .. "\n" .. typed(2, 2, "b"),
		{ "done", 2, 1 } },
}

helpers.describe("the copies of a row whose text is sealed", function()
	for _, case in ipairs(CASES) do
		helpers.it("compares " .. case[1], function() helpers.assert_eq(outcome(case[2], case[3]), case[4]) end)
	end

	helpers.it("waits for the vault instead of guessing while it is locked", function()
		local locked = Memory.vault(true)
		helpers.assert_eq(outcome(sealed(1, 1, "k1", "a"), sealed(1, 1, "k22", "a"), locked), { "failed", "the vault is locked" })
	end)

	helpers.it("needs no vault to tell an empty text from one in clear", function()
		helpers.assert_eq(outcome(typed(1, 1, ""), typed(1, 1, "a"), Memory.vault(true)), { "done", 2, 0 })
	end)

	helpers.it("writes no log line for each text that cannot be opened", function()
		local vault = Memory.vault()
		outcome(sealed(1, 1, "gone", "a"), sealed(1, 1, "k22", "a"), vault)
		helpers.assert_eq({ vault.opened > 0, vault.loud }, { true, 0 })
	end)

	helpers.it("takes a missing text for an empty one", function()
		local without = typed(1, 1, "a"):gsub(" events_json,", ""):gsub(" '%[%]',", "")
		helpers.assert_eq(outcome(without, typed(1, 1, "a", { events = "''" }) .. "\n" .. typed(2, 2, "b")), { "done", 2, 1 })
	end)

	helpers.it("asks a locked vault nothing when no two rows can be the same", function()
		local locked = Memory.vault(true)
		helpers.assert_eq(outcome(sealed(1, 1, "k1", "a"), sealed(1, 2, "k1", "b"), locked), { "done", 2, 0 })
		helpers.assert_eq(locked.opened, 0)
	end)

	helpers.it("drops no row whose text it cannot decode", function()
		helpers.assert_eq(outcome(typed(1, 1, nil, { text = "X'61'" }), typed(1, 1, nil, { text = "X'6263'" })), { "done", 2, 0 })
	end)
end)

helpers.describe("the details of a system row", function()
	local function wake(id, details)
		return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, action, metadata_json) "
			.. "VALUES ('mac-a', %d, '%s', 'wake', '%s');", id, Memory.at(1), details)
	end

	helpers.it("are the same whatever the order of their names", function()
		local one, other = {}, {}
		for index = 1, 60 do
			one[index] = string.format('"name%d":%d', index, index)
			other[61 - index] = one[index]
		end
		local function object(parts) return "{" .. table.concat(parts, ",") .. "}" end
		helpers.assert_eq(outcome(wake(1, object(one)), wake(1, object(other)) .. "\n" .. typed(2, 2, "x")), { "done", 2, 1 })
		helpers.assert_eq(outcome(wake(1, '{"a":1,"b":{"c":2,"d":3}}'), wake(1, '{"b":{"d":3,"c":2},"a":1}') .. "\n" .. typed(2, 2, "x")),
			{ "done", 2, 1 })
	end)

	for name, pair in pairs({
		["one value differs"] = { '{"a":1,"b":2}', '{"b":2,"a":10}' },
		["a value moved to another name"] = { '{"a":1,"b":22}', '{"a":22,"b":1} ' },
		["a word is a number"] = { '{"a":"11"}', '{"a":11}' },
		["one value holds what looks like the next name"] = { '{"a":"1,b:string2"}', '{"a":"1","b":"2"}' },
		["a name holds what looks like a whole value"] = { '{"11":"xxxxxxxxxxxxstring1z"}', '{"1string20xxxxxxxxxxxx":"z"}' },
		["they are no JSON"] = { "{a", "{ab" },
	}) do
		helpers.it("tell two rows apart when " .. name, function()
			helpers.assert_eq(outcome(wake(1, pair[1]), wake(1, pair[2]) .. "\n" .. typed(2, 2, "x")), { "done", 3, 0 })
		end)
	end

	helpers.it("tell two rows apart when their values are in other columns", function()
		local one = typed(1, 1, "a", { app = "'_categoryx'" })
		local other = typed(1, 1, "a", { app = "'x'" }):gsub(" app,", " app_category,")
		helpers.assert_eq(outcome(one, other .. "\n" .. typed(2, 2, "x")), { "done", 3, 0 })
	end)

	helpers.it("tell two rows apart when a word moved from one column to the next", function()
		local function window(former, next_title)
			return string.format("INSERT OR IGNORE INTO events_window_switch (device_id, id, ts, prev_title, next_title) "
				.. "VALUES ('mac-a', 1, '%s', '%s', '%s');", Memory.at(1), former, next_title)
		end
		helpers.assert_eq(outcome(window("a", "bnext_title=cc"), window("anext_title=b", "cc") .. "\n" .. typed(2, 2, "x")),
			{ "done", 3, 0 })
	end)
end)
