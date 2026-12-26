--- tests/unit/core/lifecycle/shutdown/test_coordinator_contract.lua

--- ==============================================================================
--- MODULE: Shutdown Coordinator Contract
--- DESCRIPTION:
--- The refusals and exact counts of one shutdown transaction: what an invalid
--- construction names, how often each owner is asked, which hook path stops the
--- input, when an observer is subscribed, and when a failing logger may stop
--- the transaction. The daemon's own flows are covered by test_coordinator.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.shutdown.coordinator"
local SHIM = "core.logger.engine.shim"
local THIS_FILE = "test_coordinator_contract.lua:"

--- Loads a private coordinator module whose log records are kept.
--- @param broken table|nil Levels whose log call raises.
--- @return table module
--- @return table records { { level, ...arguments after the text } }
local function load_coordinator(broken)
	local records, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		logger[level] = function(tag, _, ...)
			if broken and broken[level] then error("logger " .. level, 0) end
			-- A line under another tag is not this module's report.
			records[#records + 1] = { tag == MODULE and level or "untagged", ... }
		end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(module, 0) end
	return module, records
end

--- Complete options of an idle daemon, with some replaced.
--- @param changes table|nil
--- @return table opts
--- @return table seen { hook = calls, loops = number }
local function options(changes)
	local seen = { hook = {}, loops = 0 }
	local opts = {
		pre_wait = {}, final_wait = {},
		keyboard_hook = {
			isRunning = function() return false end,
			stop = function(...) seen.hook[#seen.hook + 1] = { "stop", ... } end,
			emergency_stop = function(...) seen.hook[#seen.hook + 1] = { "emergency", ... } end,
		},
		event_loop = { stop = function() seen.loops = seen.loops + 1 end },
	}
	for key, value in pairs(changes or {}) do opts[key] = value end
	return opts, seen
end

--- An owner that answers each stop in turn and counts them.
--- @param answers table One answer per stop; the last one repeats.
--- @param fields table|nil Extra registry fields.
--- @return table owner { calls = number, ... }
local function owner(answers, fields)
	local self = { name = "owner", calls = 0 }
	self.stop = function()
		self.calls = self.calls + 1
		local answer = answers[math.min(self.calls, #answers)]
		if answer == "raise" then error("owner refused", 0) end
		return answer
	end
	for key, value in pairs(fields or {}) do self[key] = value end
	return self
end

helpers.describe("shutdown coordinator: construction", function()
	helpers.it("names the invalid option and blames its caller", function()
		local Coordinator = load_coordinator()
		local hook = options().keyboard_hook
		--- A keyboard hook lacking one function.
		local function hook_without(name)
			local partial = {}
			for key, value in pairs(hook) do if key ~= name then partial[key] = value end end
			return partial
		end
		local cases = {
			{ false, "options must be a table" },
			{ options({ pre_wait = 7 }), "pre_wait registry must be a table" },
			{ options({ final_wait = 7 }), "final_wait registry must be a table" },
			{ options({ keyboard_hook = 7 }), "keyboard_hook contract is incomplete" },
			{ options({ keyboard_hook = hook_without("isRunning") }), "keyboard_hook contract is incomplete" },
			{ options({ keyboard_hook = hook_without("stop") }), "keyboard_hook contract is incomplete" },
			{ options({ keyboard_hook = hook_without("emergency_stop") }), "keyboard_hook contract is incomplete" },
			{ options({ event_loop = 7 }), "event_loop contract is incomplete" },
			{ options({ event_loop = {} }), "event_loop contract is incomplete" },
		}
		for _, registry in ipairs({ "pre_wait", "final_wait" }) do
			for _, invalid in ipairs({ 7, { stop = print }, { name = 7, stop = print }, { name = "", stop = print }, { name = "x" } }) do
				cases[#cases + 1] = { options({ [registry] = { owner({ true }), invalid } }), registry .. " owner 2 is invalid" }
			end
		end
		for _, case in ipairs(cases) do
			local ok, detail = pcall(function() local built = Coordinator.new(case[1]); return built end)
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_contains(detail, case[2])
			helpers.assert_contains(detail, THIS_FILE, "the error points at the caller")
		end
	end)

	helpers.it("needs no final registry", function()
		local opts, seen = options()
		opts.final_wait = nil
		helpers.assert_eq(load_coordinator().new(opts).request("quit"), true)
		helpers.assert_eq(seen.loops, 1)
	end)

	helpers.it("exits a run-time failure as a software error", function()
		-- EX_SOFTWARE of sysexits.h, which systemd's Restart=on-failure reads as a failure.
		helpers.assert_eq(load_coordinator().RUNTIME_FAILURE_EXIT_CODE, 70)
	end)
end)

helpers.describe("shutdown coordinator: input", function()
	helpers.it("stops a hook that holds or reclaims its sources, and no other", function()
		local function yes() return true end
		local function no() return false end
		for label, case in pairs({
			idle = { no, no, nil, {} }, ["no recovery"] = { no, nil, nil, {} }, ["odd recovery"] = { no, true, nil, {} },
			running = { yes, no, nil, { { "stop" } } }, recovering = { no, yes, nil, { { "stop" } } },
			["empty emergency"] = { yes, no, "", { { "stop" } } }, ["odd emergency"] = { yes, no, 7, { { "stop" } } },
			emergency = { yes, no, "lost device", { { "emergency", "lost device" } } },
		}) do
			local opts, seen = options()
			opts.keyboard_hook.isRunning, opts.keyboard_hook.isRecovering = case[1], case[2]
			load_coordinator().new(opts).request("quit", case[3])
			helpers.assert_eq({ seen.hook, seen.loops }, { case[4], 1 }, label)
		end
	end)
end)

helpers.describe("shutdown coordinator: owners", function()
	helpers.it("asks an ordinary owner once, whatever it answers", function()
		for _, answer in ipairs({ true, false, "raise" }) do
			local ordinary = owner({ answer })
			local opts, seen = options({ pre_wait = { ordinary } })
			local coordinator = load_coordinator().new(opts)
			helpers.assert_eq(coordinator.request("quit"), true)
			helpers.assert_eq({ coordinator.poll(), ordinary.calls, seen.loops }, { true, 1, 1 }, tostring(answer))
		end
	end)

	helpers.it("asks a retained owner again at each poll until it acknowledges", function()
		for _, registry in ipairs({ "pre_wait", "final_wait" }) do
			for _, refusal in ipairs({ false, "raise", 1 }) do
				local native = owner({ refusal, refusal, true }, { wait_for_ack = true })
				local opts, seen = options({ [registry] = { native } })
				local coordinator = load_coordinator().new(opts)
				coordinator.request("quit")
				helpers.assert_eq({ native.calls, seen.loops, coordinator.is_pending() }, { 1, 0, true }, registry)
				helpers.assert_eq({ coordinator.poll(), native.calls, seen.loops }, { false, 2, 0 }, registry)
				helpers.assert_eq({ coordinator.poll(), native.calls, seen.loops }, { true, 3, 1 }, registry)
				helpers.assert_eq({ coordinator.poll(), native.calls, seen.loops, coordinator.is_pending() }, { true, 3, 1, false },
					registry .. ": a finished shutdown asks nobody")
			end
		end
	end)

	helpers.it("subscribes to an owner only while it is unsettled", function()
		for _, registry in ipairs({ "pre_wait", "final_wait" }) do
			for _, settled in ipairs({ true, false }) do
				local subscribed = {}
				local native = owner({ settled, true }, { when_settled = function(done) subscribed[#subscribed + 1] = done end })
				local opts, seen = options({ [registry] = { native } })
				local coordinator = load_coordinator().new(opts)
				coordinator.request("quit")
				helpers.assert_eq({ #subscribed, seen.loops }, settled and { 0, 1 } or { 1, 0 }, registry)
				if not settled then
					subscribed[1]()
					helpers.assert_eq({ native.calls, seen.loops, coordinator.poll() }, { 2, 1, true }, registry)
					subscribed[1]()
					helpers.assert_eq({ native.calls, seen.loops }, { 2, 1 }, "a repeated notice changes nothing")
				end
			end
		end
	end)

	helpers.it("keeps the barrier when an observer cannot be subscribed or answers at once", function()
		for _, registry in ipairs({ "pre_wait", "final_wait" }) do
			local native = owner({ false, true }, { when_settled = function() error("no observer") end })
			local opts, seen = options({ [registry] = { native } })
			local coordinator = load_coordinator().new(opts)
			helpers.assert_eq({ coordinator.request("quit"), seen.loops, coordinator.poll(), seen.loops }, { true, 0, true, 1 }, registry)
			native = owner({ false, true }, { when_settled = function(done) done() end })
			opts, seen = options({ [registry] = { native } })
			coordinator = load_coordinator().new(opts)
			coordinator.request("quit")
			helpers.assert_eq({ native.calls, seen.loops, coordinator.is_pending() }, { 2, 1, false }, registry)
		end
	end)
end)

helpers.describe("shutdown coordinator: order of the owners", function()
	helpers.it("starts the final owners only after every earlier one acknowledged", function()
		local first, last = owner({ false, true }, { wait_for_ack = true }), owner({ true })
		local opts, seen = options({ pre_wait = { first }, final_wait = { last } })
		local coordinator = load_coordinator().new(opts)
		coordinator.request("quit")
		helpers.assert_eq({ last.calls, seen.loops }, { 0, 0 })
		helpers.assert_eq(coordinator.poll(), true)
		helpers.assert_eq({ first.calls, last.calls, seen.loops }, { 2, 1, 1 })
	end)

	helpers.it("ignores a poll or a request made by an owner while the owners are asked", function()
		local coordinator
		local answers = {}
		local native = owner({ false }, { wait_for_ack = true })
		local reentrant = { name = "reentrant", stop = function()
			answers = { coordinator.poll(), coordinator.request("again"), native.calls }
		end }
		coordinator = load_coordinator().new((options({ pre_wait = { native, reentrant } })))
		coordinator.request("quit")
		helpers.assert_eq({ answers, native.calls }, { { false, false, 1 }, 1 })
	end)

	helpers.it("asks each retained owner once per poll, even when one polls in its turn", function()
		local coordinator
		local second = owner({ false }, { wait_for_ack = true })
		local first = { name = "polling", wait_for_ack = true, stop = function() if coordinator then coordinator.poll() end; return false end }
		coordinator = load_coordinator().new((options({ pre_wait = { first, second } })))
		coordinator.request("quit")
		helpers.assert_eq({ second.calls, coordinator.poll(), second.calls }, { 1, false, 2 })
	end)
end)

helpers.describe("shutdown coordinator: reports", function()
	helpers.it("names the reason and each owner that failed", function()
		for label, fields in pairs({ ordinary = {}, native = { wait_for_ack = true } }) do
			fields.name = label
			local Coordinator, records = load_coordinator()
			local coordinator = Coordinator.new((options({ pre_wait = { owner({ true }), owner({ "raise", true }, fields) } })))
			coordinator.request("quit")
			coordinator.poll()
			helpers.assert_eq({ records[1], records[2][1], records[2][2], records[3], #records },
				{ { "start", "quit" }, "error", label, { "success" }, 3 })
			helpers.assert_contains(records[2][3], "owner refused")
		end
	end)

	helpers.it("reports a request without a reason", function()
		for _, final in ipairs({ {}, { owner({ true }) } }) do
			local Coordinator, records = load_coordinator()
			Coordinator.new((options({ final_wait = final }))).request()
			helpers.assert_eq(records, { { "start", "unspecified" }, { "success" } })
		end
	end)

	helpers.it("contains a failing logger while native debt is retained, and only then", function()
		local retained = { { pre_wait = { owner({ true }, { wait_for_ack = true }) } },
			{ pre_wait = { owner({ true }, { when_settled = function() end }) } }, { final_wait = { owner({ true }) } } }
		for index, changes in ipairs(retained) do
			local opts, seen = options(changes)
			helpers.assert_eq({ pcall(load_coordinator({ start = true }).new(opts).request, "quit") }, { true, true }, index)
			helpers.assert_eq(seen.loops, 1, index)
		end
		for index, changes in ipairs(retained) do
			changes.pre_wait = { owner({ "raise" }), (changes.pre_wait or {})[1] }
			local opts, seen = options(changes)
			helpers.assert_eq({ pcall(load_coordinator({ error = true }).new(opts).request, "quit") }, { true, true }, index)
			helpers.assert_eq(seen.loops, 1, index)
		end
		for level, answer in pairs({ start = true, error = "raise" }) do
			local opts = options({ pre_wait = { owner({ answer }) } })
			helpers.assert_eq({ pcall(load_coordinator({ [level] = true }).new(opts).request, "quit") }, { false, "logger " .. level },
				"nothing native would be lost, so the failure is not hidden")
		end
	end)
end)

helpers.describe("shutdown coordinator: requests", function()
	helpers.it("accepts the first request only", function()
		local opts, seen = options()
		local coordinator = load_coordinator().new(opts)
		helpers.assert_eq({ coordinator.is_requested(), coordinator.is_pending(), coordinator.poll() }, { false, false, false })
		helpers.assert_eq({ coordinator.request("quit"), coordinator.request("quit") }, { true, false })
		helpers.assert_eq({ coordinator.is_requested(), coordinator.is_pending(), seen.loops }, { true, false, 1 })
	end)

	helpers.it("records the failure that started the shutdown, and no later one", function()
		local opts, seen = options()
		opts.keyboard_hook.isRunning = function() return true end
		local coordinator = load_coordinator().new(opts)
		helpers.assert_nil(coordinator.failure())
		helpers.assert_eq(coordinator.request_failure("no input", "device lost"), true)
		helpers.assert_eq(seen.hook, { { "emergency", "device lost" } })
		helpers.assert_eq({ coordinator.request_failure("later"), coordinator.failure() }, { false, "no input" })
		coordinator = load_coordinator().new((options()))
		coordinator.request("quit")
		helpers.assert_eq({ coordinator.request_failure("later"), coordinator.failure() }, { false, nil })
	end)

	helpers.it("refuses a failure without a cause, and blames its caller", function()
		local coordinator = load_coordinator().new((options()))
		for _, reason in ipairs({ "", 7, false }) do
			local ok, detail = pcall(function() local started = coordinator.request_failure(reason); return started end)
			helpers.assert_eq({ ok, coordinator.is_requested() }, { false, false })
			helpers.assert_contains(detail, "names its cause")
			helpers.assert_contains(detail, THIS_FILE)
		end
	end)

	helpers.it("parks a request until the exact preparation is finished", function()
		local ordinary = owner({ true })
		local opts, seen = options({ pre_wait = { ordinary } })
		local coordinator = load_coordinator().new(opts)
		helpers.assert_eq(coordinator.finish_preparation(nil), false, "nothing is prepared")
		local token = coordinator.begin_preparation()
		helpers.assert_eq({ type(token), coordinator.begin_preparation() }, { "table", nil })
		helpers.assert_eq({ coordinator.request("quit"), coordinator.poll(), ordinary.calls }, { true, false, 0 })
		helpers.assert_eq({ coordinator.finish_preparation({}), ordinary.calls }, { false, 0 }, "another token releases nothing")
		helpers.assert_eq({ coordinator.finish_preparation(token), ordinary.calls, seen.loops }, { true, 1, 1 })
		helpers.assert_eq({ coordinator.finish_preparation(token), ordinary.calls }, { false, 1 })
		helpers.assert_nil(coordinator.begin_preparation(), "a requested shutdown admits no preparation")
	end)
end)
