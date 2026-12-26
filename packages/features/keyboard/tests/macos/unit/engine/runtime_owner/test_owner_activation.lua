--- tests/unit/keyboard/engine/runtime_owner/test_owner_activation.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Activation
--- DESCRIPTION:
--- What keyboard/adapters/runtime/activation.lua answers, asks of the owner and
--- logs for each owner state, and how it remembers and gives back the user's own
--- Karabiner when a port fails or answers twice.
---
--- ROOT CAUSE ENCODED: a Karabiner closed without a record, or restored without
--- one being cleared, is a change to the user's Mac nothing would explain later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_activation"

--- Loads the module inside the current scope.
--- @return table Activation
local function load() return require("keyboard.adapters.runtime.activation") end

--- Builds the rule over ports that answer what the world says.
--- @param overrides table|nil World fields.
--- @return table activation
--- @return table world
local function fake(overrides)
	local world = { state = "idle", spent = false, accepts = true, admits = true, marker = false, clears = true,
		starts = {}, observers = {}, restores = {}, cleared = 0, reloads = 0 }
	for key, value in pairs(overrides or {}) do world[key] = value end
	world.ports = {
		owner = {
			status = function() return { state = world.state, capture_spent = world.spent } end,
			start = function(options, settled)
				world.starts[#world.starts + 1] = options.close_other_instances
				if world.accepts == true then settled(world.admits) end
				return world.accepts
			end,
			stop = function(observer) world.observers[#world.observers + 1] = observer end,
		},
		restore = function(done) world.restores[#world.restores + 1] = done end,
		marker = {
			get = function() return world.marker end,
			clear = function()
				world.cleared = world.cleared + 1
				if world.clears then world.marker = false end
				return world.clears
			end,
		},
		reload = function() world.reloads = world.reloads + 1 end,
		close_other_instances = function() return world.consent end,
	}
	return load().new(world.ports), world
end





-- ===========================================
-- ===========================================
-- ======= 1/ Every State Of The Owner =======
-- ===========================================
-- ===========================================

--- Per owner state: the answers to « run » and to « stop », by whether the capture was spent.
local TABLE = {
	{ "idle", run = "start", spent_run = "reload", pause = "idle" },
	{ "stopped", run = "start", spent_run = "reload", pause = "idle" },
	{ "unavailable", run = "start", spent_run = "reload", pause = "stop" },
	{ "failed", run = "start", spent_run = "stopping", pause = "stop" },
	{ "starting", run = "starting", spent_run = "starting", pause = "stop" },
	{ "admitted", run = "starting", spent_run = "starting", pause = "stop" },
	{ "peers_starting", run = "starting", spent_run = "starting", pause = "stop" },
	{ "ready", run = "starting", spent_run = "starting", pause = "stop" },
	{ "stopping", run = "stopping", spent_run = "stopping", pause = "stop" },
}

helpers.describe("owned runtime activation: what each owner state calls for", function()
	--- Asserts the effects that go with one action.
	--- @param world table World.
	--- @param action string Answered action.
	--- @param label string Case name.
	local function assert_effects(world, action, label)
		helpers.assert_eq({ #world.starts, #world.observers, world.reloads }, {
			action == "start" and 1 or 0, (action == "stop" or action == "stopping") and 1 or 0,
			action == "reload" and 1 or 0 }, label)
	end

	for _, row in ipairs(TABLE) do
		Scope.it("runs and pauses while the owner is " .. row[1], function(logs)
			for _, spent in ipairs({ false, true }) do
				local label = row[1] .. (spent and " (spent)" or "")
				local expected = spent and row.spent_run or row.run
				local activation, world = fake({ state = row[1], spent = spent })
				logs.clear()
				helpers.assert_eq(activation.reconcile(true), expected, label)
				assert_effects(world, expected, label)
				helpers.assert_eq(logs.count("info"), (expected == "start" or expected == "reload") and 1 or 0, label)

				local paused, paused_world = fake({ state = row[1], spent = spent })
				logs.clear()
				helpers.assert_eq(paused.reconcile(false), row.pause, label)
				assert_effects(paused_world, row.pause, label)
				helpers.assert_eq(logs.count("info"), row.pause == "stop" and 1 or 0, label)
				helpers.assert_eq(logs.count("error"), 0, label)
			end
		end)
	end

	Scope.it("wants the runtime only while Ergopti says it runs", function()
		local Activation = load()
		helpers.assert_eq({ Activation.wanted({ running = "yes" }), Activation.wanted("running"), Activation.wanted({}) },
			{ false, false, false })
	end)
end)

helpers.describe("owned runtime activation: a start", function()
	Scope.it("closes the user's Karabiner only on a consent that is true", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			local activation, world = fake({ consent = case[1] })
			activation.reconcile(true)
			helpers.assert_eq(world.starts, { case[2] }, tostring(case[1]))
		end
	end)

	Scope.it("tells its caller about an admission, and about nothing else", function(logs)
		for _, case in ipairs({ { admits = true, calls = 1 }, { admits = false, calls = 0 }, { admits = "yes", calls = 0 } }) do
			local calls = 0
			fake({ admits = case.admits }).reconcile(true, function() calls = calls + 1 end)
			helpers.assert_eq(calls, case.calls, tostring(case.admits))
		end
		helpers.assert_eq(logs.count("error"), 0)
	end)

	Scope.it("logs a start the owner refuses, with the state it was in", function(logs)
		local activation = fake({ accepts = false, state = "unavailable" })
		helpers.assert_eq(activation.reconcile(true), "start")
		logs.one("error", LOG, "refused to start", "unavailable")
	end)
end)





-- ================================================
-- ================================================
-- ======= 2/ The User's Karabiner Restored =======
-- ================================================
-- ================================================

helpers.describe("owned runtime activation: giving the user's Karabiner back", function()
	Scope.it("restores once, clears the record, then answers", function(logs)
		local activation, world = fake({ marker = true })
		local answers = {}
		activation.restore_if_closed(function(...) answers[#answers + 1] = { ... } end)
		logs.one("start", LOG, "Restoring")
		activation.restore_if_closed(function(restored) answers[#answers + 1] = { "second", restored } end)
		helpers.assert_eq({ #world.restores, answers }, { 1, { { "second" } } }, "one restore at a time")
		world.restores[1](true)
		helpers.assert_eq({ answers[2], world.marker }, { { true }, false })
		logs.one("success", LOG, "Restored")
		helpers.assert_eq(logs.count("error"), 0)
		world.restores[1](true)
		helpers.assert_eq({ #answers, world.cleared }, { 2, 1 }, "a second answer changes nothing")
		helpers.assert_eq(#world.starts, 0, "nobody asked for Ergopti's own runtime")
	end)

	Scope.it("has nothing to restore without a record", function(logs)
		for _, marker in ipairs({ false, "yes" }) do
			local activation, world = fake({ marker = marker })
			local answer = "none"
			activation.restore_if_closed(function(restored) answer = restored end)
			helpers.assert_nil(answer)
			helpers.assert_eq(#world.restores, 0)
		end
		helpers.assert_eq(logs.count("start"), 0)
	end)

	Scope.it("keeps the record of a Karabiner it could not restore, and says it stays closed", function(logs)
		for index, refusal in ipairs({ false, "yes" }) do
			local activation, world = fake({ marker = true })
			local answer
			activation.restore_if_closed(function(restored) answer = restored end)
			world.restores[1](refusal)
			helpers.assert_eq({ answer, world.marker, world.cleared }, { false, true, 0 })
			helpers.assert_eq({ logs.count("error"), logs.count("success") }, { index, 0 })
			activation.restore_if_closed()
			helpers.assert_eq(#world.restores, 2, "a later try is possible")
		end
	end)

	Scope.it("logs a record it could not clear", function(logs)
		local activation, world = fake({ marker = true, clears = false })
		activation.restore_if_closed()
		world.restores[1](true)
		logs.one("error", LOG, "marker could not be cleared")
		logs.one("success", LOG, "Restored")
	end)
end)

helpers.describe("owned runtime activation: a resume during a restore", function()
	Scope.it("waits for the restore, then starts for the caller that asked first", function()
		local activation, world = fake({ marker = true })
		local admitted = 0
		helpers.assert_eq(activation.reconcile(false), "idle")
		helpers.assert_eq(activation.reconcile(true, function() admitted = admitted + 1 end), "restoring")
		helpers.assert_eq(activation.reconcile(true), "restoring", "a repeated look keeps the first caller")
		helpers.assert_eq({ #world.starts, admitted }, { 0, 0 })
		world.restores[1](true)
		helpers.assert_eq({ #world.starts, admitted }, { 1, 1 })
	end)

	Scope.it("starts nothing after a restore nobody wants to follow", function()
		local activation, world = fake({ marker = true })
		activation.reconcile(false)
		world.restores[1](true)
		helpers.assert_eq(#world.starts, 0)
	end)

	Scope.it("starts once when the restore's own caller resumes", function()
		local activation, world = fake({ marker = true })
		activation.reconcile(true)
		activation.restore_if_closed(function() activation.reconcile(true) end)
		world.restores[1](true)
		helpers.assert_eq(#world.starts, 2, "one before the restore, one after it")
	end)

	Scope.it("starts for the first caller once a pending stop settles", function()
		local activation, world = fake({ state = "stopping" })
		local admitted = 0
		activation.reconcile(true, function() admitted = admitted + 1 end)
		world.state = "stopped"
		world.observers[1](true)
		helpers.assert_eq({ #world.starts, admitted, #world.restores }, { 1, 1, 0 })
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Port Failures =======
-- ================================
-- ================================

helpers.describe("owned runtime activation: a close that is remembered", function()
	--- Closes through the wrapper.
	--- @param answer any Karabiner's own answer.
	--- @param recorded boolean What the marker answers.
	--- @param announce function|nil Notice to the user.
	--- @return any forwarded
	--- @return integer sets
	local function close(answer, recorded, announce)
		local sets, forwarded = 0, "nothing"
		load().remembering_close(function(done) done(answer) end,
			{ set = function() sets = sets + 1; return recorded end }, announce)(function(ok) forwarded = ok end)
		return forwarded, sets
	end

	Scope.it("records a close that succeeded", function(logs)
		helpers.assert_eq({ close(true, true) }, { true, 1 })
		logs.one("info", LOG, "closed the user's Karabiner")
		helpers.assert_eq(logs.count("error"), 0)
	end)

	Scope.it("records nothing for an answer that is not true", function(logs)
		helpers.assert_eq({ close("yes", true, function() error("no notice is due") end) }, { "yes", 0 })
		helpers.assert_eq(#logs.lines, 0)
	end)

	Scope.it("warns that a close without a record is not given back, and still tells the user", function(logs)
		local shown = 0
		helpers.assert_eq({ close(true, false, function() shown = shown + 1 end) }, { true, 1 })
		helpers.assert_eq({ shown, logs.count("info"), logs.count("error") }, { 1, 0, 1 })
		logs.one("error", LOG, "marker could not be written", "not be restored")
	end)

	Scope.it("goes on when the notice to the user raises", function(logs)
		helpers.assert_eq({ close(true, true, function() error("no notification center") end) }, { true, 1 })
		logs.one("error", LOG, "notice failed", "no notification center")
	end)

	Scope.it("names each argument that is wrong", function()
		local wrap, marker, fn = load().remembering_close, { set = function() end }, function() end
		Scope.raises("Missing Karabiner closer", function() wrap(nil, marker) end)
		for _, wrong in ipairs({ "text", {} }) do
			Scope.raises("Missing closed-Karabiner marker", function() wrap(fn, wrong) end)
		end
		Scope.raises("Missing closed-Karabiner marker", function() wrap(fn, nil) end)
		Scope.raises("Invalid closed-Karabiner announcement", function() wrap(fn, marker, "text") end)
	end)
end)

helpers.describe("owned runtime activation: its ports", function()
	Scope.it("names each port that is missing", function()
		local _, world = fake()
		local ports = world.ports
		local cases = {
			{ "Missing runtime owner", ports, "owner" }, { "Missing runtime owner", ports.owner, "start" },
			{ "Missing runtime owner", ports.owner, "stop" }, { "Missing runtime owner", ports.owner, "status" },
			{ "Missing Karabiner restore port", ports, "restore" }, { "Missing closed-Karabiner marker", ports, "marker" },
			{ "Missing closed-Karabiner marker", ports.marker, "get" },
			{ "Missing closed-Karabiner marker", ports.marker, "clear" }, { "Missing driver reload port", ports, "reload" },
			{ "Missing close consent port", ports, "close_other_instances" },
		}
		for _, case in ipairs(cases) do
			local group, name = case[2], case[3]
			local kept = group[name]
			for _, wrong in ipairs({ false, "text" }) do
				group[name] = wrong or nil
				Scope.raises(case[1], function() load().new(ports) end)
			end
			group[name] = kept
		end
		Scope.raises("Missing activation ports", function() load().new(nil) end)
		helpers.assert_eq(load().new(ports).reconcile(false), "idle")
	end)
end)
