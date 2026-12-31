--- _shared/tests/lua/metrics/typing/trigger_roi_edge_contract.lua

--- ==============================================================================
--- MODULE: Trigger Accounting Edge Contract
--- DESCRIPTION:
--- What the accounting refuses, what each editing key does to the word in
--- progress, its length bound in UTF-16 units, which words survive a prune, and
--- when a long unused trigger is said.
--- ==============================================================================

local M = {}

local Roi = require("metrics.engine.privacy.trigger_roi")

local DAY = 86400000
local WHEN = "2026-11-07 10:00:00.000"

local function context(over)
	local result = { app = "Editor", window = 1, title = "Document", timestamp = WHEN }
	for name, value in pairs(over or {}) do result[name] = value end
	return result
end

local function unknown() return false end

local function type_text(state, text) return Roi.text(state, text, context(), unknown) end

local function events(state)
	local result = {}
	Roi.drain(state, function(event) result[#result + 1] = event return true end)
	return result
end

--- How often a word was counted.
local function counted(state, word) return state.words[word] or 0 end

--- What construction and the entry points refuse.
local function refusal_cases(helpers)
	helpers.describe("metrics.engine.privacy.trigger_roi: what it refuses", function()
		helpers.it("takes a finite start time from zero and an explicit policy", function()
			Roi.new(0, true)
			local function refused(why, operation, ...)
				local ok, failure = pcall(operation, ...)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			for _, now in ipairs({ -1, 0 / 0, math.huge, "1" }) do
				refused("ROI requires a monotonic start time", Roi.new, now, true)
			end
			refused("ROI requires an explicit textual capture policy", Roi.new, 0, "yes")
			refused("ROI requires an explicit textual capture policy", Roi.set_text_enabled, Roi.new(0, true), 1)
			refused("ROI requires admitted mappings", Roi.trigger_index, "mappings")
			refused("ROI requires valid admitted trigger text", Roi.trigger_index, { { trigger = 4 } })
			helpers.assert_nil(Roi.utf16_length(12))
		end)

		helpers.it("observes only a whole context", function()
			local state = Roi.new(0, true)
			helpers.assert_true(Roi.observe(state, context({ timestamp = 0 })))
			for index, over in ipairs({ { timestamp = "" }, { timestamp = -1 }, { timestamp = 0 / 0 },
				{ timestamp = math.huge }, { timestamp = {} }, { app = "" }, { app = "Unknown" }, { window = "" },
				{ window = 0 }, { window = {} }, { title = 4 } }) do
				helpers.assert_eq(Roi.observe(state, context(over)), false, index)
				helpers.assert_eq(Roi.key(state, "Tab", context(over), unknown), false, index)
			end
		end)

		helpers.it("counts no expansion it cannot date or measure", function()
			local state = Roi.new(0, true)
			for index, args in ipairs({ { "\255", "x", false, 1, "App", WHEN }, { "x", "\255", false, 1, "App", WHEN },
				{ "x", "yy", false, "1", "App", WHEN }, { "x", "yy", false, 0 / 0, "App", WHEN },
				{ "x", "yy", false, -1, "App", WHEN }, { "x", "yy", false, math.huge, "App", WHEN },
				{ "x", "yy", false, 1, 5, WHEN }, { "x", "yy", false, 1, "", WHEN },
				{ "x", "yy", false, 1, "App", "" } }) do
				helpers.assert_eq(Roi.hotstring(state, args[1], args[2], args[3], args[4], args[5], args[6]), false, index)
			end
			helpers.assert_eq({ state.saved, state.fired }, { 0, 0 })
			helpers.assert_eq(Roi.hotstring(state, "x", "yy", false, 0, "App", 0), true)
		end)

		helpers.it("closes with a snapshot only when something fired, and only a dated one", function()
			local state = Roi.new(0, true)
			helpers.assert_eq(Roi.finish(state, "", ""), true)
			helpers.assert_eq(events(state), {})
			Roi.hotstring(state, "x", "yy", false, 1, "App", WHEN)
			helpers.assert_eq(Roi.finish(state, "", WHEN), false)
			helpers.assert_eq(Roi.finish(state, 7, WHEN), false)
			helpers.assert_eq(Roi.finish(state, "App", ""), false)
			helpers.assert_eq(events(state), {})
			helpers.assert_eq(Roi.finish(state, "App", WHEN), true)
			helpers.assert_eq(events(state)[1].session_fired, 1)
		end)
	end)
end

--- The word in progress.
local function word_cases(helpers)
	local function finished(steps)
		local state = Roi.new(0, true)
		type_text(state, steps)
		return state
	end

	helpers.describe("metrics.engine.privacy.trigger_roi: the word in progress", function()
		helpers.it("is completed by Enter and Tab, kept by another key", function()
			local state = finished("abcd")
			Roi.key(state, "Shift", context(), unknown)
			Roi.key(state, "Enter", context(), unknown)
			type_text(state, "abcd")
			Roi.key(state, "Tab", context(), unknown)
			helpers.assert_eq(counted(state, "abcd"), 2)
		end)

		helpers.it("goes on over a key that neither ends nor discards it", function()
			local state = finished("abcd")
			Roi.key(state, "Shift", context(), unknown)
			type_text(state, "ef ")
			helpers.assert_eq(state.words, { abcdef = 1 })
		end)

		helpers.it("counts nothing when its lease was renewed while the trigger was looked up", function()
			local state = Roi.new(0, true)
			Roi.text(state, "abcd ", context(), function()
				Roi.observe(state, context())
				return false
			end)
			helpers.assert_eq(state.words, {})
		end)

		helpers.it("is dropped by an expansion and by the end of a session", function()
			local state = finished("abcd")
			Roi.hotstring(state, "x", "y", false, 1, "App", WHEN)
			type_text(state, " abcd")
			Roi.finish(state, "App", WHEN)
			type_text(state, " ")
			helpers.assert_eq(counted(state, "abcd"), 0)
		end)

		helpers.it("loses one character a Backspace, and none when it is empty", function()
			local state = Roi.new(0, true)
			helpers.assert_eq(Roi.key(state, "Backspace", context(), unknown), true)
			type_text(state, string.rep("a", 64))
			Roi.key(state, "Backspace", context(), unknown)
			type_text(state, "b ")
			helpers.assert_eq(counted(state, string.rep("a", 63) .. "b"), 1)
		end)

		helpers.it("holds 64 UTF-16 units, and nothing of a longer word", function()
			local bmp, astral = "\239\191\191", "\240\144\128\128"
			helpers.assert_eq(counted(finished(string.rep("a", 63) .. bmp .. " "), string.rep("a", 63) .. bmp), 1)
			helpers.assert_eq(counted(finished(astral .. astral .. " "), astral .. astral), 1, "four units")
			helpers.assert_eq(finished(string.rep("a", 65) .. " ").words, {}, "one unit too long")
			for _, long in ipairs({ string.rep("a", 63) .. astral, string.rep("a", 65) }) do
				local state = finished(long .. "tail")
				helpers.assert_eq(#state.word, 0, "nothing of it is retained")
				type_text(state, " ")
				helpers.assert_eq(state.words, {})
			end
		end)

		helpers.it("keeps its counts while text capture stays allowed", function()
			local state = finished("abcd abcd ")
			Roi.set_text_enabled(state, true)
			helpers.assert_eq(counted(state, "abcd"), 2)
			Roi.set_text_enabled(state, false)
			helpers.assert_eq({ state.words, state.word_count }, { {}, 0 })
			helpers.assert_eq(type_text(state, "abcd "), false)
			helpers.assert_eq(Roi.tick(state, 10 * DAY, "App", WHEN), false)
			Roi.set_text_enabled(state, true)
			helpers.assert_eq(type_text(state, "abcd "), true)
		end)
	end)
end

--- The word in progress when its place or its text is refused.
local function refused_word_cases(helpers)
	helpers.describe("metrics.engine.privacy.trigger_roi: the word a refusal interrupts", function()
		helpers.it("is dropped by a place it cannot name and by text it cannot read", function()
			for name, interrupt in pairs({
				place = function(state) return Roi.observe(state, context({ app = "" })) end,
				text = function(state) return type_text(state, "\255") end,
			}) do
				local state = Roi.new(0, true)
				type_text(state, "abcd")
				helpers.assert_eq(interrupt(state), false, name)
				type_text(state, "efgh ")
				helpers.assert_eq(state.words, { efgh = 1 }, name)
			end
		end)
	end)
end

--- Words of one count at the cut of a prune, in the order the Windows owner sorts them.
local function prune_cases(helpers)
	local UTF16_ASCENDING = {
		"zz\195\191z", "zz\196\129z",
		"\228\183\191aaa", "\228\184\128aaa", "\228\185\142aaa",
		"\237\159\191\238\128\128aa", "\240\144\128\128aa", "\240\144\143\191aa", "\240\144\144\168aa",
		"\240\144\159\191aa", "\240\144\160\128aa", "\240\144\160\130aa",
		"\244\143\191\191aa", "\238\128\128aaa", "\239\189\129aaa",
	}

	--- Fills the table past its bound with `low` and `high` competing for one place.
	local function pruned(low, high)
		local state = Roi.new(0, true)
		local words = {}
		for index = 1, 249 do words[#words + 1] = string.rep(string.format("f%03d ", index), 3) end
		words[#words + 1] = string.rep(high .. " ", 2) .. string.rep(low .. " ", 2)
		for index = 1, 250 do words[#words + 1] = string.format("s%03d ", index) end
		type_text(state, table.concat(words))
		return state
	end

	helpers.describe("metrics.engine.privacy.trigger_roi: the words a prune keeps", function()
		helpers.it("keeps the most repeated, then the later in UTF-16 order", function()
			for index = 1, #UTF16_ASCENDING - 1 do
				local low, high = UTF16_ASCENDING[index], UTF16_ASCENDING[index + 1]
				local state = pruned(low, high)
				helpers.assert_eq({ counted(state, high), counted(state, low) }, { 2, 0 }, "pair " .. index)
				helpers.assert_eq({ counted(state, "f001"), counted(state, "f249"), state.word_count }, { 3, 3, 250 })
			end
		end)
	end)
end

--- The warning about a trigger long unused.
local function halflife_cases(helpers)
	local function used()
		local state = Roi.new(0, true)
		Roi.hotstring(state, "brb", "be right back", false, 0, "App", WHEN)
		return state
	end

	helpers.describe("metrics.engine.privacy.trigger_roi: unused triggers", function()
		helpers.it("says a trigger from thirty days on, to a tenth of a day", function()
			local state = used()
			helpers.assert_eq(Roi.tick(state, 30 * DAY - 1, "App", WHEN), true)
			helpers.assert_eq(events(state), {})
			state = used()
			Roi.tick(state, 30 * DAY, "App", WHEN)
			local said = events(state)
			helpers.assert_eq({ said[1].type, said[1].trigger, said[1].days_since_use }, { "trigger_halflife", "brb", 30 })
			helpers.assert_true(Roi.is_text_event(said[1]))
			state = used()
			Roi.tick(state, 30 * DAY + DAY / 4, "App", WHEN)
			helpers.assert_eq(events(state)[1].days_since_use, 30.3)
		end)

		helpers.it("counts the days from the use, not from the start", function()
			local state = Roi.new(0, true)
			Roi.hotstring(state, "brb", "be right back", false, 10 * DAY, "App", WHEN)
			Roi.tick(state, 30 * DAY, "App", WHEN)
			helpers.assert_eq(events(state), {}, "twenty days only")
		end)

		helpers.it("looks once an hour, at a dated and monotonic time", function()
			local state = Roi.new(5000, true)
			for index, args in ipairs({ { 3604999, "App", WHEN }, { 100, "App", WHEN }, { "x", "App", WHEN },
				{ 0 / 0, "App", WHEN }, { math.huge, "App", WHEN }, { 1e9, "", WHEN }, { 1e9, 5, WHEN },
				{ 1e9, "App", "" } }) do
				helpers.assert_eq(Roi.tick(state, args[1], args[2], args[3]), false, index)
			end
			helpers.assert_eq(Roi.tick(state, 3605000, "App", WHEN), true)
		end)
	end)
end

--- A history purge.
local function purge_cases(helpers)
	helpers.describe("metrics.engine.privacy.trigger_roi: a history purge", function()
		helpers.it("forgets every word, trigger, total and queued row", function()
			local state = Roi.new(0, true)
			type_text(state, string.rep("abcd ", 4))
			for _ = 1, 10 do Roi.hotstring(state, "brb", "be right back", false, 0, "App", WHEN) end
			type_text(state, string.rep("wxyz ", 5) .. "half")
			helpers.assert_eq(#state.pending, 2, "a snapshot and a candidate wait")
			Roi.forget(state)
			helpers.assert_eq(events(state), {})
			type_text(state, " abcd ")
			helpers.assert_eq(state.words, { abcd = 1 }, "nothing typed before counts")
			helpers.assert_eq(state.word_count, 1)
			Roi.tick(state, 40 * DAY, "App", WHEN)
			Roi.finish(state, "App", WHEN)
			helpers.assert_eq(events(state), {}, "no old trigger, no old total")
		end)

		helpers.it("keeps counting afterwards, under the same capture policy", function()
			local state = Roi.new(0, true)
			Roi.forget(state)
			helpers.assert_eq(type_text(state, "abcd "), true)
			Roi.hotstring(state, "x", "yyy", false, 0, "App", WHEN)
			helpers.assert_eq({ state.saved, state.fired }, { 2, 1 })
			local closed = Roi.new(0, false)
			Roi.forget(closed)
			helpers.assert_eq(type_text(closed, "abcd "), false)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	refusal_cases(helpers)
	word_cases(helpers)
	refused_word_cases(helpers)
	prune_cases(helpers)
	halflife_cases(helpers)
	purge_cases(helpers)
end

return M
