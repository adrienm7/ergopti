--- _shared/tests/lua/hotstrings/opportunity_contract.lua

--- Every vector of _shared/tests/corpus/hotstrings/opportunity_vectors.json,
--- then the reminder's own rules (matcher/reminder.lua): when it speaks, when
--- it erases, and how long a trigger stays silent. Windows replays the vectors
--- through its own port.

-- The silence of a reminded trigger in these cases, in milliseconds.
local PAUSE_MS = 1000

local LIMITS = { min_saved_chars = 2, max_closing_marks = 4, notice_max_chars = 40, pause_ms = PAUSE_MS }

local Reminder, Opportunity

local function vector_cases(helpers, document, index)
	for _, vector in ipairs(document.cases) do
		helpers.it("missed hotstring: " .. vector.name, function()
			local blocked = {}
			for _, code in ipairs(vector.blocked_languages or {}) do blocked[code] = true end
			local found = Opportunity.find(index, vector.buffer, vector.hand_typed, vector.start_is_boundary,
				function(entry)
					for _, code in ipairs(entry.conflicts or {}) do
						if blocked[code] then return true end
					end
					return false
				end)
			-- The decoder drops a null member, so an expected null reads as nil.
			local expected = vector.expected or {}
			for _, field in ipairs({ "trigger", "typed", "erase", "erasable" }) do
				helpers.assert_eq(found and found[field], expected[field], field)
			end
		end)
	end
end

--- A reminder over controlled ports.
local function harness(entries)
	local state = { now = 5, generation = 1, turns = {}, entries = entries, builds = 0 }
	local layer = Reminder.new({
		entries = function() state.builds = state.builds + 1; return state.entries end,
		generation = function() return state.generation end,
		now_ms = function() return state.now end,
		defer = function(fn) state.turns[#state.turns + 1] = fn end,
		limits = LIMITS,
	})
	local function run_turns()
		local turns = state.turns
		state.turns = {}
		for _, fn in ipairs(turns) do fn() end
	end
	local function ask(buffer, can_erase)
		if not layer.wants(" ") then return nil end
		return layer.ask({ buffer = buffer, hand_typed = #buffer, start_is_boundary = true,
			can_erase = function() return can_erase ~= false end })
	end
	return layer, state, run_turns, ask
end

local function build_cases(helpers, entries)
	helpers.it("the reminder is off until its mode is set, and builds nothing", function()
		local layer, state, run_turns = harness(entries)
		helpers.assert_eq(layer.wants(" "), false, "off")
		run_turns()
		helpers.assert_eq(state.builds, 0, "no index is built while it is off")
	end)

	helpers.it("the index is built on a later turn, and only a white space asks", function()
		local layer, state, run_turns, ask = harness(entries)
		layer.set_mode("reminder")
		helpers.assert_eq(ask("rendez-vous "), nil, "silent before the build")
		helpers.assert_eq(state.builds, 0, "nothing built inside the call")
		run_turns()
		helpers.assert_eq(layer.wants("a"), false, "a letter never asks")
		helpers.assert_eq(ask("rendez-vous ").action, "remind")
		layer.set_mode("off")
		run_turns()
		helpers.assert_eq(ask("bonjour "), nil, "off again")
		helpers.assert_eq(state.builds, 1, "one build")
	end)

	helpers.it("a trigger just reminded stays silent for its pause, another one speaks", function()
		local layer, state, run_turns, ask = harness(entries)
		layer.set_mode("reminder")
		run_turns()
		helpers.assert_eq(ask("rendez-vous ").trigger, "rd★")
		helpers.assert_eq(ask("rendez-vous "), nil, "within the pause")
		helpers.assert_eq(ask("bonjour ").trigger, "bjr2", "another trigger has its own pause")
		state.now = state.now + PAUSE_MS
		helpers.assert_eq(ask("rendez-vous ").trigger, "rd★", "after the pause")
	end)
end

local function mode_cases(helpers, entries)
	helpers.it("strict mode erases every time, until the user undoes it", function()
		local layer, state, run_turns, ask = harness(entries)
		layer.set_mode("strict")
		run_turns()
		helpers.assert_eq(ask("rendez-vous ").action, "erase")
		local again = ask("rendez-vous ")
		helpers.assert_eq(again.action, "erase", "no pause while the user accepts it")
		layer.declined(again)
		helpers.assert_eq(ask("rendez-vous "), nil, "the word typed back is the user's to keep")
		state.now = state.now + PAUSE_MS
		helpers.assert_eq(ask("rendez-vous ").action, "erase", "strict again after the pause")
	end)

	helpers.it("strict mode only reminds where erasing is unsafe", function()
		local layer, _, run_turns, ask = harness(entries)
		layer.set_mode("strict")
		run_turns()
		helpers.assert_eq(ask("rendez-vous ", false).action, "remind", "the driver refuses the erase")
		helpers.assert_eq(ask("bonjour\n").action, "remind", "Enter has submitted the line")
	end)

	helpers.it("a new catalogue silences the old index until the new one is built", function()
		local layer, state, run_turns, ask = harness(entries)
		layer.set_mode("reminder")
		run_turns()
		state.generation, state.entries = 2, {}
		helpers.assert_eq(ask("rendez-vous "), nil, "a section just switched off is not offered")
		run_turns()
		helpers.assert_eq(ask("rendez-vous "), nil, "nor after the new build")
		helpers.assert_eq(state.builds, 2, "one build per catalogue")
	end)
end

local function answer_cases(helpers, entries, index)
	helpers.it("the notice names the typed text and the trigger, and cuts a long text", function()
		local texts = { ["hotstring_reminder.notice"] = "« {1} » : {2}", ["hotstring_reminder.notice_erased"] = "x {1} : {2}" }
		local function t(key) return texts[key] end
		helpers.assert_eq(Reminder.notice({ action = "remind", typed = "c'était 100%", trigger = "ct★" }, t, LIMITS.notice_max_chars),
			"« c'était 100% » : ct★")
		helpers.assert_eq(Reminder.notice({ action = "erase", typed = "é", trigger = "%1" }, t, LIMITS.notice_max_chars), "x é : %1")
		helpers.assert_eq(Reminder.notice({ action = "remind", typed = ("é"):rep(41), trigger = "a" }, t, LIMITS.notice_max_chars),
			"« " .. ("é"):rep(40) .. "… » : a")
	end)

	helpers.it("the erased text is the typed text and its tail", function()
		local found = Opportunity.find(index, "rendez-vous. ", 13, true)
		helpers.assert_eq(found.typed .. found.tail, "rendez-vous. ")
	end)

	helpers.it("closing marks with no text before them are no missed hotstring", function()
		for _, marks in ipairs({ '" ', ") ", '!" ' }) do
			helpers.assert_eq(Opportunity.find(index, marks, #marks, true), nil, marks)
		end
	end)

	helpers.it("of two triggers equal in length and priority, the first registered is taught", function()
		local function entry(trigger, seq)
			return { trigger = trigger, output = "bonjour", mode = "fold", priority = 0, seq = seq }
		end
		for _, order in ipairs({ { 1, 2 }, { 2, 1 } }) do
			local entries = {}
			for at, seq in ipairs(order) do entries[at] = entry(seq == 1 and "bj" or "bo", seq) end
			local built = Opportunity.build(entries, LIMITS.min_saved_chars, LIMITS.max_closing_marks)
			helpers.assert_eq(Opportunity.find(built, "bonjour ", 8, true).trigger, "bj")
		end
	end)

	helpers.it("an index without a positive saving is refused", function()
		for _, saved in ipairs({ 0, "2" }) do
			local ok, reason = pcall(Opportunity.build, {}, saved, LIMITS.max_closing_marks)
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:find("min_saved must be a positive number", 1, true) ~= nil, reason)
		end
	end)

	helpers.it("an unknown mode is refused", function()
		local layer = harness(entries)
		helpers.assert_eq(pcall(layer.set_mode, "loud"), false)
	end)
end

return function(helpers)
	local Json = require("core.text.engine.json")
	local NativePath = require("core.fs.engine.native_path")
	Opportunity = require("hotstrings.engine.matcher.opportunity")
	Reminder = require("hotstrings.engine.matcher.reminder")
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	local shared = NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(source)))))))

	local handle = assert(io.open(shared .. "/tests/corpus/hotstrings/opportunity_vectors.json", "rb"))
	local document = assert(Json.decode(handle:read("*a")))
	handle:close()
	assert(#document.cases > 0, "the vector corpus must not be empty")
	local index = Opportunity.build(document.entries, document.min_saved_chars, document.max_closing_marks)
	helpers.assert_eq(document.min_saved_chars, LIMITS.min_saved_chars)

	vector_cases(helpers, document, index)
	build_cases(helpers, document.entries)
	mode_cases(helpers, document.entries)
	answer_cases(helpers, document.entries, index)
end
