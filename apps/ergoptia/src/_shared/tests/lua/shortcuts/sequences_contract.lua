--- _shared/tests/lua/shortcuts/sequences_contract.lua

--- Replays the double-tap and chord-sequence corpus
--- (_shared/tests/corpus/shortcuts/sequence_vectors.json) and the multi-tap
--- corpus (_shared/tests/corpus/keyboard/multi_tap_vectors.json) through a
--- driver's unit gate. macOS and Linux register it; the AutoHotkey port and the
--- page script replay the same files, so the three engines cannot drift.
--- JSON null decodes to a sentinel in some decoders: read it as nil.
local function value(item)
	if item == nil or type(item) == "userdata" or (type(item) == "table" and next(item) == nil and getmetatable(item) ~= nil) then
		return nil
	end
	return item
end

--- The option table of a vector, its defaults filled in.
local function options(corpus, vector)
	local result = {}
	for key, item in pairs(corpus.defaults) do result[key] = item end
	for key, item in pairs(vector.options or {}) do result[key] = item end
	result.bindings = vector.bindings
	return result
end

--- What a decision sets, in the corpus's shape.
local function normalize(decision)
	local result = {}
	if decision == nil then return result end
	if decision.consume then result.consume = true end
	if decision.fire then result.fire = decision.fire.action end
	if decision.replay then result.replay = decision.replay end
	if decision.replay_times then result.replay_times = decision.replay_times end
	if decision.waiting then result.waiting = true end
	if decision.cancelled then result.cancelled = decision.cancelled end
	if decision.unknown then result.unknown = decision.unknown end
	return result
end

--- Plays one event of a behaviour vector.
--- @return table|nil decision
--- @return table expected
local function play(engine, event)
	local kind = event[1]
	if kind == "press" then
		local ctx = { app = value(event[4].app), is_repeat = event[4]["repeat"] == true }
		return engine:press(event[2], event[3], ctx), event[5]
	end
	if kind == "tick" then return engine:tick(event[2]), event[3] end
	if kind == "interrupt" then return engine:interrupt(), event[3] end
	if kind == "cancel" then return engine:cancel(), event[3] end
	error("unknown corpus event " .. tostring(kind))
end

--- The grammar.
local function grammar_cases(helpers, modules, fixture)
	local Grammar, corpus = modules.Grammar, fixture.corpus
	helpers.describe("shortcut sequences (" .. fixture.driver .. "): the grammar", function()
		for _, case in ipairs(corpus.grammar.valid) do
			helpers.it("(sequences) parses " .. case.trigger, function()
				local parsed, reason = Grammar.parse(case.trigger)
				helpers.assert_type(parsed, "table", tostring(reason))
				helpers.assert_eq(parsed.kind, case.kind)
				helpers.assert_eq(parsed.steps, case.steps)
				helpers.assert_eq(parsed.count, case.count)
				helpers.assert_eq(Grammar.id(parsed.kind, parsed.steps, parsed.count), case.trigger)
			end)
		end
		for _, trigger in ipairs(corpus.grammar.invalid) do
			helpers.it("(sequences) refuses '" .. trigger .. "'", function()
				local parsed, reason = Grammar.parse(trigger)
				helpers.assert_nil(parsed, trigger)
				helpers.assert_type(reason, "string", trigger)
			end)
		end
		for _, leader in ipairs(corpus.grammar.leaders.valid) do
			helpers.it("(sequences) accepts the leader '" .. leader .. "'", function()
				local accepted, reason = Grammar.leader(leader)
				helpers.assert_nil(reason, leader)
				helpers.assert_eq(accepted, leader ~= "" and leader or nil)
			end)
		end
		for _, leader in ipairs(corpus.grammar.leaders.invalid) do
			helpers.it("(sequences) refuses the leader '" .. leader .. "'", function()
				local accepted, reason = Grammar.leader(leader)
				helpers.assert_nil(accepted, leader)
				helpers.assert_type(reason, "string", leader)
			end)
		end
	end)
end

--- The check.
local function check_cases(helpers, modules, fixture)
	local Engine, corpus = modules.Engine, fixture.corpus
	helpers.describe("shortcut sequences (" .. fixture.driver .. "): the check", function()
		for _, case in ipairs(corpus.checks) do
			helpers.it("(sequences) check: " .. case.id, function()
				local opts = case.options or {}
				local accepted, problems = Engine.check(case.bindings, opts)
				local triggers = {}
				for index, binding in ipairs(accepted) do triggers[index] = binding.trigger end
				helpers.assert_eq(triggers, case.accepted)
				local shaped = {}
				for index, problem in ipairs(problems) do
					shaped[index] = { problem.trigger, problem.kind, problem.other }
				end
				local expected = {}
				for index, problem in ipairs(case.problems) do
					expected[index] = { problem[1], problem[2], value(problem[3]) }
				end
				helpers.assert_eq(shaped, expected)
				for _, problem in ipairs(problems) do
					helpers.assert_true(Engine.REFUSALS[problem.kind] or Engine.WARNINGS[problem.kind],
						"closed problem kind " .. problem.kind)
				end
			end)
		end
	end)
end

--- The behaviour.
local function vector_cases(helpers, modules, fixture)
	local Engine, corpus = modules.Engine, fixture.corpus
	helpers.describe("shortcut sequences (" .. fixture.driver .. "): the behaviour", function()
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(sequences) " .. vector.id, function()
				local engine = Engine.new(options(corpus, vector))
				helpers.assert_eq(#engine:problems(), 0, "a behaviour vector loads without problems")
				if vector.first_steps then helpers.assert_eq(engine:first_steps(), vector.first_steps) end
				for index, event in ipairs(vector.events) do
					local decision, expected = play(engine, event)
					helpers.assert_eq(normalize(decision), expected, vector.id .. " event " .. index)
				end
				if vector.hints then
					local hints = {}
					for index, hint in ipairs(engine:hints({})) do
						hints[index] = { step = hint.step, action = hint.action, trigger = hint.trigger, prefix = hint.prefix }
					end
					helpers.assert_eq(hints, vector.hints)
					helpers.assert_eq(engine:path_display(), vector.path)
				end
			end)
		end
	end)
end

--- The settings and the bindings read.
local function engine_cases(helpers, modules, fixture)
	local Engine, corpus = modules.Engine, fixture.corpus
	helpers.describe("shortcut sequences (" .. fixture.driver .. "): the settings and the bindings read", function()
		helpers.it("(sequences) fails fast on invalid timings and settings", function()
			helpers.assert_true(not pcall(Engine.new, { double_window_ms = 0, step_wait_ms = 1500, unknown = "pass" }))
			helpers.assert_true(not pcall(Engine.new, { double_window_ms = 300, step_wait_ms = 1.5, unknown = "pass" }))
			helpers.assert_true(not pcall(Engine.new, { double_window_ms = 300, step_wait_ms = 1500, unknown = "beep" }))
			helpers.assert_true(not pcall(Engine.new, { double_window_ms = 300, step_wait_ms = 1500, unknown = "pass", leader = "s" }))
		end)

		helpers.it("(sequences) an ordinary key never needs the engine", function()
			local engine = Engine.new(options(corpus, { bindings = { { trigger = "seq-primary_k-s", action = "a1" } } }))
			helpers.assert_true(not engine:is_hooked("primary_v"))
			helpers.assert_true(engine:is_hooked("primary_k"))
			engine:press("primary_k", 0, {})
			helpers.assert_true(engine:is_hooked("x"), "every key reaches a waiting sequence")
			helpers.assert_eq(engine:next_deadline(), 1500)
		end)

		for _, vector in ipairs(corpus.bindings) do
			helpers.it("(sequences) reads the bindings: " .. vector.id, function()
				local read = modules.Config.bindings({ shortcuts = { sequences = vector.table } },
					function(section)
						helpers.assert_eq(section, "shortcuts.sequences")
						return vector.rows
					end)
				local seen = {}
				for index, binding in ipairs(read) do seen[index] = { binding.trigger, binding.action } end
				helpers.assert_eq(seen, vector.expected, vector.id)
				if vector.problems then
					local _, problems = Engine.check(read, {})
					local named = {}
					for index, problem in ipairs(problems) do named[index] = { problem.trigger, problem.kind, problem.other } end
					helpers.assert_eq(named, vector.problems, vector.id)
				end
			end)
		end
	end)
end

--- The shared multi-tap counter.
local function multi_tap_cases(helpers, modules, fixture)
	local MultiTap = modules.MultiTap
	helpers.describe("shortcut sequences (" .. fixture.driver .. "): the multi-tap counter", function()
		for _, vector in ipairs(fixture.multi_tap.vectors) do
			helpers.it("(multi-tap) " .. vector.id, function()
				local counter = MultiTap.new({ window_ms = vector.window_ms, max_count = vector.max_count })
				for index, event in ipairs(vector.events) do
					local label = vector.id .. " event " .. index
					if event[1] == "tap" then
						helpers.assert_eq(counter:tap(event[2], event[3]), event[4], label)
					elseif event[1] == "interrupt" then
						counter:interrupt()
					elseif event[1] == "released" then
						counter:released(event[2])
					elseif event[1] == "repeat" then
						counter:repeat_seen(event[2])
					elseif event[1] == "pending" then
						local id, count, deadline = counter:pending(event[2])
						helpers.assert_eq(id, value(event[3]), label)
						helpers.assert_eq(count, event[4], label)
						helpers.assert_eq(deadline, value(event[5]), label)
					else
						error("unknown multi-tap event " .. tostring(event[1]))
					end
				end
			end)
		end
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param modules table { Grammar, Engine, MultiTap, Config }.
--- @param fixture table { driver = "macos"|"linux", corpus = table, multi_tap = table }.
return function(helpers, modules, fixture)
	local corpus = fixture.corpus
	assert(corpus.version == 1 and #corpus.vectors >= 25 and #corpus.checks >= 9
		and #corpus.bindings >= 5 and #corpus.grammar.valid >= 9 and #corpus.grammar.invalid >= 16,
		"sequence corpus must keep its independent inventory")
	assert(fixture.multi_tap.version == 1 and #fixture.multi_tap.vectors >= 5,
		"multi-tap corpus must keep its independent inventory")
	grammar_cases(helpers, modules, fixture)
	check_cases(helpers, modules, fixture)
	vector_cases(helpers, modules, fixture)
	engine_cases(helpers, modules, fixture)
	multi_tap_cases(helpers, modules, fixture)
end
