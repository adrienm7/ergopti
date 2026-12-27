--- tests/unit/diagnostics/bench/test_trigger_recognition_bench.lua

--- ==============================================================================
--- MODULE: Trigger Recognition Bench Unit Tests
--- DESCRIPTION:
--- Runs the bench tool linux-trigger-recognition.lua in a child interpreter over a
--- test-owned matcher and clock: what it types, the catalogue it builds, the
--- percentiles it prints and its budget verdict.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.diagnostics.spawned_script")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local SCRIPT = Spawned.tool(checkout, "bench/linux-trigger-recognition.lua")

local SENTENCE = "the quick brown fox jumps over the lazy dog because people think about "
	.. "government before the morning comes and nothing else really matters here "
local TEXT = SENTENCE:rep(8)
local SIZES = { 1000, 5000, 20000 }
-- One key of each sentence completes a trigger in the double: its single "z".
local MATCHES = 8
-- The first seeded triggers, with their word and auto expansion flags.
local FIRST_MAPPINGS = {
	"zer true false", "nopuzus false true", "mides true true",
	"xuci false false", "fugyta true true", "xeqe false true",
}
local TIMED_PASSES = 20
local TIMED_KEYS = TIMED_PASSES * (#TEXT - MATCHES)

-- The double matcher costs each timed key that completes nothing its own number
-- of microseconds, the dearest first, and a full second on every other key.
local SETUP = [[
local clock, facts = 0, {}
local function fact(...) facts[#facts + 1] = table.concat({ ... }, " ") end
package.preload["core.lifecycle.engine.compat.utf8"] = function()
	return { install = function() fact("utf8 installed") end }
end
package.preload["core.logger.engine.shim"] = function()
	return { set_level = function(level) fact("level", level) end }
end
package.preload["luv"] = function() return { hrtime = function() return clock end } end
local TEXT_LENGTH, TIMED_KEYS = %d, %d
local function describe(mappings)
	local seen, duplicates, low, high, shaped, words, expanding, letters = {}, 0, 99, 0, true, 0, 0, {}
	for _, mapping in ipairs(mappings) do
		local trigger = mapping.trigger
		if seen[trigger] then duplicates = duplicates + 1 end
		seen[trigger] = true
		low, high = math.min(low, #trigger), math.max(high, #trigger)
		for index = 1, #trigger do
			local letter = trigger:sub(index, index)
			letters[letter] = true
			if (("aeiouy"):find(letter, 1, true) ~= nil) ~= (index %% 2 == 0) then shaped = false end
		end
		if mapping.is_word then words = words + 1 end
		if mapping.auto_expand then expanding = expanding + 1 end
		assert(mapping.replacement == trigger:upper(), "replacement")
		assert(mapping.is_case_sensitive == false and mapping.final_result == false, "flags")
		assert(mapping.group == "bench" and mapping.section == "bench" and mapping.priority == 0, "owner")
	end
	local used = {}
	for letter in pairs(letters) do used[#used + 1] = letter end
	table.sort(used)
	fact("catalogue", #mappings, duplicates, low, high, tostring(shaped), words, expanding, table.concat(used))
	for index = 1, 6 do
		local mapping = mappings[index]
		fact("mapping", mapping.trigger, tostring(mapping.is_word), tostring(mapping.auto_expand))
	end
end
package.preload["hotstrings.engine.matcher.init"] = function()
	return { new = function()
		local calls, timed, resets, typed = 0, 0, 0, {}
		local engine = {}
		function engine:load_mappings(mappings)
			describe(mappings)
			return LOAD_ANSWER
		end
		function engine:on_char(key, info)
			calls = calls + 1
			local pass = math.floor((calls - 1) / TEXT_LENGTH) + 1
			if pass == 1 then typed[#typed + 1] = key end
			assert(info.is_terminator == (key == " "), "terminator flag of " .. key)
			local match = key == "z"
			if pass > 10 and pass <= 30 and not match then
				timed = timed + 1
				clock = clock + (TIMED_KEYS + 1 - timed) * 1000
			else
				clock = clock + 1e9
			end
			if calls == 31 * TEXT_LENGTH then
				fact("typed", table.concat(typed))
				fact("calls", calls, "resets", resets)
			end
			return match or nil
		end
		function engine:reset(hard)
			assert(hard == true, "a match resets the whole buffer")
			resets = resets + 1
		end
		return engine
	end }
end
local heap = 1000
collectgarbage = function(option)
	if option == "count" then
		local value = heap
		heap = heap + 4 * TEXT_LENGTH
		return value
	end
	fact("gc", tostring(option))
end
function REPORT() for _, line in ipairs(facts) do print("FACT " .. line) end end
]]

local function run(args, load_answer)
	local setup = "LOAD_ANSWER = " .. tostring(load_answer) .. "\n" .. SETUP:format(#TEXT, TIMED_KEYS)
	return Spawned.run({ script = SCRIPT, args = args, setup = setup })
end

local function facts(out, name)
	local found = {}
	for line in out:gmatch("[^\n]+") do
		local rest = line:match("^FACT " .. name .. " (.*)$")
		if rest then found[#found + 1] = rest end
	end
	return found
end

--- The printed row of one size, for a median known in microseconds.
local function row(verdict, size)
	local function at(share) return (math.floor(share * TIMED_KEYS) + 1) end
	return string.format("%s %6d triggers: median %8.2f us, p95 %8.2f, p99 %8.2f, %4.0f bytes per key",
		verdict, size, at(0.5), at(0.95), at(0.99), 4096)
end
local MEDIAN = math.floor(0.5 * TIMED_KEYS) + 1

helpers.describe("trigger recognition bench", function()
	helpers.it("times only the keys that complete nothing, on seeded word-like catalogues", function()
		local result = run({}, true)
		helpers.assert_eq(result.status, 0, result.err)
		local lines = {}
		for line in result.out:gmatch("[^\n]+") do
			if not line:match("^FACT ") then lines[#lines + 1] = line end
		end
		local expected = {}
		for _, size in ipairs(SIZES) do expected[#expected + 1] = row("  ok  ", size) end
		helpers.assert_eq(table.concat(lines, "\n"), table.concat(expected, "\n"))
		helpers.assert_eq(facts(result.out, "level"), { "INFO" }, "a user's log level")
		helpers.assert_true(result.out:find("FACT utf8 installed", 1, true) ~= nil)
		helpers.assert_eq(facts(result.out, "typed"), { TEXT, TEXT, TEXT })
		local calls = string.format("%d resets %d", 31 * #TEXT, 31 * MATCHES)
		helpers.assert_eq(facts(result.out, "calls"), { calls, calls, calls })
		-- Memory is read around one more pass, with the collector held.
		local gc = facts(result.out, "gc")
		helpers.assert_eq({ gc[1], gc[2], gc[3] }, { "nil", "stop", "restart" })
		helpers.assert_eq(#gc, 9)

		local catalogues = facts(result.out, "catalogue")
		for index, size in ipairs(SIZES) do
			local count, duplicates, low, high, shaped, words, expanding, letters =
				catalogues[index]:match("^(%d+) (%d+) (%d+) (%d+) (%a+) (%d+) (%d+) (%a+)$")
			helpers.assert_eq(tonumber(count), size)
			helpers.assert_eq(tonumber(duplicates), 0)
			helpers.assert_eq({ tonumber(low), tonumber(high) }, { 3, 7 })
			helpers.assert_eq(shaped, "true", "consonants and vowels in turn")
			helpers.assert_eq(tonumber(words), math.ceil(size / 2))
			helpers.assert_eq(tonumber(expanding), size - math.ceil(size / 3))
			helpers.assert_eq(letters, "abcdefghijklmnopqrstuvwxyz")
		end
		-- The seed is fixed, so two runs measure the same triggers.
		local mappings = facts(result.out, "mapping")
		local first = {}
		for index = 1, 6 do first[index] = mappings[index] end
		helpers.assert_eq(first, FIRST_MAPPINGS)
	end)

	helpers.it("passes a median equal to the budget and fails a median above it", function()
		local held = run({ tostring(MEDIAN) }, true)
		helpers.assert_eq(held.status, 0, held.err)
		helpers.assert_true(held.out:find(row("  ok  ", 20000), 1, true) ~= nil, held.out)
		local broken = run({ tostring(MEDIAN - 1) }, true)
		helpers.assert_eq(broken.status, 1, broken.err)
		for _, size in ipairs(SIZES) do
			helpers.assert_true(broken.out:find(row("  FAIL", size), 1, true) ~= nil, broken.out)
		end
	end)

	helpers.it("stops when the matcher refuses the catalogue", function()
		local result = run({}, false)
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("the bench catalogue was refused", 1, true) ~= nil, result.err)
	end)
end)
