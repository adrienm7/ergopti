--- _shared/tests/lua/settings_scope/scope_composition_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Composition Boundary Contract
--- DESCRIPTION:
--- Replays the all-or-nothing composition against scripted participants. Every
--- vector states the whole trace of participant calls, the whole report and the
--- whole log, so a skipped, repeated or reordered step cannot pass.
--- ==============================================================================

local Composition = require("settings.engine.scope.composition")

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end

--- The refusal assertion of one suite.
--- @param helpers table Driver test API.
--- @return function refuses
local function asserter(helpers)
	local eq = helpers.assert_eq
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return refuses
end

--- Builds a composite "whole" of three scopes a, b, c and scripted
--- participants. script["a.apply"] answers a port: { ok, detail }, "raise",
--- "defer" (settled later through world.settle) or "twice".
local function build(names)
	local world = { calls = {}, logs = {}, script = {}, debt = {}, settle = {}, reports = {} }
	local function log(line) world.calls[#world.calls + 1] = line end
	world.scopes = { a = {}, b = {}, c = {}, whole = { includes = { "a", "b", "c" } } }
	function world.participant(name)
		local function port(verb)
			return function(...)
				local arguments = { ... }
				local done = arguments[#arguments]
				log(name .. "." .. verb .. (verb == "apply" and " " .. tostring(arguments[1]) or ""))
				local answer = world.script[name .. "." .. verb]
				if type(answer) == "function" then answer = answer() end
				if answer == "raise" then error("native fault", 0) end
				if answer == "defer" then world.settle[name .. "." .. verb] = done; return end
				if answer == "twice" then done(true); done(true); return end
				if answer == "late" then done(true); error("late fault", 0) end
				if answer == nil then return done(true) end
				return done(answer[1], answer[2])
			end
		end
		return {
			apply = port("apply"), revert = port("revert"), retry_restore = port("retry_restore"),
			release = function()
				log(name .. ".release")
				local answer = world.script[name .. ".release"]
				if type(answer) == "function" then answer = answer() end
				if answer == "raise" then error("native fault", 0) end
				if answer then return answer[1], answer[2] end
			end,
			pending = function()
				if world.debt[name] == nil then return false end
				return world.debt[name]
			end,
		}
	end
	world.registry = {}
	for _, name in ipairs(names or { "a", "b", "c" }) do world.registry[name] = world.participant(name) end
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			world.tag = tag
			world.logs[#world.logs + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	world.options = { scope = "whole", logger = logger, manifest = { scopes = function() return world.scopes end },
		participants = function() return world.registry end }
	world.owner = Composition.new(world.options)
	--- Applies and returns whether it was accepted; reports collect on world.
	function world.apply(mode)
		return world.owner.apply(mode or "clear", function(ok, report) world.reports[#world.reports + 1] = { ok, report } end)
	end
	function world.retry()
		local settled = {}
		local accepted = world.owner.retry_restore(function(...) settled[#settled + 1] = { ... } end)
		return { accepted, settled }
	end
	--- Returns and clears the calls, logs and reports observed so far.
	function world.take()
		local seen = { world.calls, world.logs, world.reports }
		world.calls, world.logs, world.reports = {}, {}, {}
		return seen
	end
	return world
end

local function report(fields)
	local base = { scope = "whole", mode = "clear", applied = {}, skipped = {} }
	for key, value in pairs(fields) do base[key] = value end
	return base
end
local STARTED = "start: Scope whole clear started (3 participant(s))."


--- Refused owners, tags, composites and modes.
local function declaration_vectors(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	helpers.it("refuses an incomplete owner", function()
		local function broken(change)
			local world = build()
			change(world.options)
			return function() Composition.new(world.options) end
		end
		refuses("scope composition requires the manifest reader", function() Composition.new("options") end)
		refuses("scope composition requires the manifest reader", broken(function(options) options.manifest = nil end))
		refuses("scope composition requires the manifest reader", broken(function(options) options.manifest = {} end))
		for _, scope in ipairs({ 3, "" }) do
			refuses("scope composition requires a scope id", broken(function(options) options.scope = scope end))
		end
		refuses("scope composition requires a participant registry", broken(function(options) options.participants = {} end))
		refuses("scope composition requires the host logger", broken(function(options) options.logger = nil end))
		for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
			refuses("scope composition logger lacks " .. level, broken(function(options) options.logger[level] = nil end))
		end
	end)

	helpers.it("logs under its own tag unless the driver names one", function()
		local world = build()
		world.apply()
		eq(world.tag, "config_scope_composition")
		world.options.log = "global_scope"
		world.owner = Composition.new(world.options)
		world.apply()
		eq(world.tag, "global_scope")
	end)

	helpers.it("reports an unresolved composite before any participant runs", function()
		local cases = {
			{ "unknown composite configuration scope: whole", function(world) world.scopes.whole = nil end },
			{ "configuration scope whole composes no scope", function(world) world.scopes.whole.includes = nil end },
			{ "configuration scope whole composes no scope", function(world) world.scopes.whole.includes = {} end },
			{ "composite scope includes an unknown scope: b", function(world) world.scopes.b = nil end },
			{ "participant registered for a scope outside whole: other", function(world) world.registry.other = world.registry.a end },
			{ "participant registered for a scope outside whole: whole", function(world) world.registry.whole = world.registry.a end },
			{ "participant registered for a scope outside whole: whole", function(world)
				world.registry.whole, world.scopes.whole.prefixes = world.registry.a, {}
			end },
			{ "invalid participant for scope b", function(world) world.registry.b = "b" end },
			{ "invalid participant for scope b", function(world) world.registry.b = { world.registry.b, 3 } end },
		}
		for _, port in ipairs({ "revert", "release", "pending", "retry_restore" }) do
			cases[#cases + 1] = { "participant for scope b lacks " .. port, function(world) world.registry.b[port] = nil end }
		end
		cases[#cases + 1] = { "participant for scope b lacks apply", function(world)
			local listed = world.registry.b
			listed.apply = nil
			world.registry.b = { listed }
		end }
		for _, case in ipairs(cases) do
			local world = build()
			case[2](world)
			eq(world.apply(), false, case[1])
			local seen = world.take()
			eq(seen[1], {}, case[1])
			eq(#seen[2], 1, case[1])
			helpers.assert_contains(seen[2][1], "error: Scope whole cannot be composed: ")
			eq(seen[2][1]:sub(-#case[1] - 1), case[1] .. ".")
			local refused = seen[3][1]
			eq(reason(refused[2].detail), case[1])
			refused[2].detail = nil
			eq(refused, { false, report({ point = "commit", kind = "unresolved" }) }, case[1])
			eq(world.owner.pending(), false)
		end
	end)

	helpers.it("refuses an unknown mode without a log", function()
		local world = build()
		eq(world.apply("edit"), false)
		eq(world.take(), { {}, {}, { { false, report({ mode = "edit", point = "commit", kind = "unknown_mode", detail = "unknown scope mode" }) } } })
		eq(world.owner.apply("edit"), false, "the continuation is optional")
		eq(world.apply("recommended"), true)
		eq(world.take()[1], { "a.apply recommended", "b.apply recommended", "c.apply recommended", "a.release", "b.release", "c.release" })
	end)
end


--- Order, skips, debts and deferred participants.
local function commit_vectors(helpers)
	local eq = helpers.assert_eq
	helpers.it("applies in manifest order, then forgets each inverse in the same order", function()
		local world = build()
		eq(world.apply(), true)
		eq(world.take(), { { "a.apply clear", "b.apply clear", "c.apply clear", "a.release", "b.release", "c.release" },
			{ STARTED, "info: Scope whole inverse releases settled.", "success: Scope whole clear committed: a, b, c." },
			{ { true, report({ applied = { "a", "b", "c" } }) } } })
		eq(world.owner.pending(), false)
		eq(world.owner.apply("clear"), true, "the continuation is optional")
	end)

	helpers.it("skips and names the scopes without participant, and orders a list and the composite's own rows", function()
		local world = build({ "b" })
		world.registry.b = { world.participant("b1"), world.participant("b2") }
		world.registry.c = {}
		world.registry.whole = world.participant("own")
		world.scopes.whole.prefixes = { "script" }
		eq(world.apply(), true)
		eq(world.take(), { { "b1.apply clear", "b2.apply clear", "own.apply clear", "b1.release", "b2.release", "own.release" },
			{ "warn: Scope whole clear skips a: no participant is registered.", "warn: Scope whole clear skips c: no participant is registered.",
				STARTED, "info: Scope whole inverse releases settled.", "success: Scope whole clear committed: b, b, whole." },
			{ { true, report({ applied = { "b", "b", "whole" }, skipped = { "a", "c" } }) } } })
	end)

	helpers.it("composes a single included scope", function()
		local world = build({ "a" })
		world.scopes.whole.includes = { "a" }
		world.apply()
		eq(world.take()[1], { "a.apply clear", "a.release" })
	end)

	helpers.it("refuses to start while a participant holds a debt of any kind", function()
		for _, debt in ipairs({ true, 1 }) do
			local world = build({ "b", "c" })
			world.debt.c = debt
			eq(world.apply(), false)
			eq(world.take(), { {}, { "warn: Scope whole refused: participant c retains unsettled debt." },
				{ { false, report({ skipped = { "a" }, point = "acquire", kind = "retained_debt", failed = "c",
					detail = "participant c retains unsettled debt" }) } } })
			eq(world.owner.pending(), false)
		end
	end)

	helpers.it("waits for a deferred participant and refuses any other request meanwhile", function()
		local world = build()
		world.script["b.apply"] = "defer"
		eq(world.apply(), true)
		eq(world.take(), { { "a.apply clear", "b.apply clear" }, { STARTED }, {} })
		eq(world.owner.pending(), true)
		eq(world.apply(), false)
		eq(world.take(), { {}, {}, { { false, report({ point = "acquire", kind = "pending",
			detail = "a composed configuration transaction is still pending" }) } } })
		eq(world.retry(), { false, { { false } } })
		eq(world.owner.retry_restore(), false, "the continuation is optional")
		world.settle["b.apply"](true)
		eq(world.take()[3], { { true, report({ applied = { "a", "b", "c" } }) } })
		world.settle["b.apply"](true)
		eq(world.take(), { {}, { "warn: Duplicate settlement ignored: apply b." }, {} })
		eq(world.owner.pending(), false)
	end)

	helpers.it("ignores a second settlement and reports a raise after the first one", function()
		local world = build({ "a" })
		world.script["a.apply"] = "twice"
		world.apply()
		local seen = world.take()
		eq(seen[1], { "a.apply clear", "a.release" })
		eq(seen[2][#seen[2]], "warn: Duplicate settlement ignored: apply a.")
		eq(#seen[3], 1)
		world.script["a.apply"] = "late"
		world.apply()
		seen = world.take()
		eq(seen[2][#seen[2]], "error: Continuation after apply a raised: late fault.")
		eq({ #seen[3], seen[3][1][1] }, { 1, true })
	end)
end


--- Newest first, the refuser's own debt before it.
local function rollback_order(helpers)
	local eq = helpers.assert_eq
	helpers.it("reverts the committed participants newest first", function()
		local refusals = { { { false, "busy" }, "busy" }, { { false }, "participant refused" }, { { 1, "truthy" }, "truthy" }, { "raise", "native fault" } }
		for _, refusal in ipairs(refusals) do
			local world = build()
			world.script["c.apply"] = refusal[1]
			eq(world.apply(), true)
			eq(world.take(), { { "a.apply clear", "b.apply clear", "c.apply clear", "b.revert", "a.revert" },
				{ STARTED, "info: Scope whole rollback settled.", "error: Scope whole clear refused at c: " .. refusal[2] .. "." },
				{ { false, report({ applied = { "a", "b" }, failed = "c", detail = refusal[2], reverted = true, point = "commit", kind = "refused" }) } } })
			eq(world.owner.pending(), false)
		end
	end)

	helpers.it("settles the refusing participant's own debt first", function()
		local world = build()
		world.script["c.apply"] = function() world.debt.c = true; return { false, "busy" } end
		world.script["c.retry_restore"] = function() world.debt.c = nil; return { true } end
		world.apply()
		eq(world.take()[1], { "a.apply clear", "b.apply clear", "c.apply clear", "c.retry_restore", "b.revert", "a.revert" })
		eq(world.owner.pending(), false)
		world.script["c.apply"] = function() world.debt.c = 1; return { false, "busy" } end
		world.apply()
		eq(world.take()[1], { "a.apply clear", "b.apply clear", "c.apply clear", "b.revert", "a.revert" },
			"only a literal pending owes a repair")
	end)
end


--- Retained and self-settled repairs.
local function rollback_resumption(helpers)
	local eq = helpers.assert_eq
	helpers.it("retains a refused repair and resumes exactly there", function()
		local world = build()
		world.script["c.apply"] = function() world.debt.c = true; return { false, "busy" } end
		world.script["c.retry_restore"] = { false }
		world.apply()
		eq(world.take(), { { "a.apply clear", "b.apply clear", "c.apply clear", "c.retry_restore" },
			{ STARTED, "error: Scope whole clear refused at c: busy; rollback remains pending." },
			{ { false, report({ applied = { "a", "b" }, failed = "c", detail = "busy; rollback remains pending", reverted = false,
				point = "rollback", kind = "rollback_pending" }) } } })
		eq(world.owner.pending(), true)
		eq(world.apply(), false)
		eq(world.take()[3][1][2].kind, "pending")
		world.script["c.retry_restore"] = { 1 }
		eq(world.retry(), { true, { { false } } }, "only a literal true settles")
		eq(world.owner.pending(), true)
		world.script["c.retry_restore"], world.script["b.revert"] = nil, "raise"
		eq(world.retry(), { true, { { false } } })
		eq(world.take()[1], { "c.retry_restore", "c.retry_restore", "b.revert" })
		world.debt.b = true
		world.script["b.retry_restore"] = "defer"
		local settled = {}
		eq(world.owner.retry_restore(function(ok) settled[#settled + 1] = ok end), true)
		eq({ settled, world.owner.pending(), world.retry() }, { {}, true, { false, { { false } } } })
		world.script["a.revert"] = { 1 }
		world.settle["b.retry_restore"](true)
		eq(settled, { false })
		eq(world.take(), { { "b.retry_restore", "a.revert" }, {}, {} }, "a participant in debt is repaired, not reverted again")
		world.script["a.revert"] = nil
		eq(world.retry(), { true, { { true } } })
		eq(world.take(), { { "a.revert" }, { "info: Scope whole rollback settled." }, {} })
		eq(world.owner.pending(), false)
		eq(world.retry(), { true, { { true } } })
		eq(world.take(), { {}, {}, {} }, "nothing is owed any more")
		eq(world.owner.retry_restore(), true, "the continuation is optional")
	end)

	helpers.it("skips a repair that settled on its own before the retry", function()
		local world = build()
		world.script["b.apply"] = function() world.debt.b = true; return { false, "busy" } end
		world.script["b.retry_restore"] = { false }
		world.apply()
		world.take()
		world.debt.b = nil
		eq(world.retry(), { true, { { true } } })
		eq(world.take()[1], { "a.revert" })
		world = build()
		world.script["b.apply"] = function() world.debt.b = true; return { false, "busy" } end
		world.script["b.retry_restore"], world.script["a.revert"] = { false }, { false }
		world.apply()
		world.debt.b = nil
		eq(world.retry(), { true, { { false } } })
		world.take()
		world.debt.b, world.script["a.revert"] = true, nil
		eq(world.retry(), { true, { { true } } })
		eq(world.take()[1], { "a.revert" }, "a debt taken after the repair is another request's")
	end)
end


--- Owner isolation and late settlements.
local function rollback_isolation(helpers)
	local eq = helpers.assert_eq
	helpers.it("keeps the state of each owner apart", function()
		local first, second = build(), build()
		first.script["b.apply"] = "defer"
		first.apply()
		eq({ first.owner.pending(), second.owner.pending() }, { true, false })
		first.script["a.revert"] = { false }
		first.settle["b.apply"](false, "busy")
		eq({ first.owner.pending(), second.owner.pending() }, { true, false })
		eq(second.apply(), true)
		eq(second.reports[1][1], true)
		eq(first.owner.pending(), true)
	end)

	helpers.it("names the ports whose duplicate or late settlement it ignores", function()
		local world = build()
		world.script["c.apply"] = function() world.debt.c = true; return { false, "busy" } end
		world.script["c.retry_restore"], world.script["b.revert"] = "defer", "defer"
		world.apply()
		world.take()
		world.debt.c = nil
		world.settle["c.retry_restore"](true)
		world.settle["c.retry_restore"](true)
		world.settle["b.revert"](true)
		world.settle["b.revert"](true)
		eq(world.take()[2], { "warn: Duplicate settlement ignored: retry c.", "info: Scope whole rollback settled.",
			"error: Scope whole clear refused at c: busy.", "warn: Duplicate settlement ignored: revert b." })
	end)
end


--- Releases that refuse.
local function finalization_vectors(helpers)
	local eq = helpers.assert_eq
	helpers.it("retains the inverses a release refused, without reverting anything", function()
		local refusals = {
			{ { false, "lease held" }, "lease held" }, { { false }, "inverse release refused" }, { { 1, "truthy" }, "truthy" }, { "raise", "native fault" },
		}
		for _, refusal in ipairs(refusals) do
			local world = build()
			world.script["b.release"] = refusal[1]
			eq(world.apply(), true)
			eq(world.take(), { { "a.apply clear", "b.apply clear", "c.apply clear", "a.release", "b.release" },
				{ STARTED, "error: Scope whole clear refused at b: " .. refusal[2] .. "." },
				{ { false, report({ applied = { "a", "b", "c" }, failed = "b", detail = refusal[2], point = "finalize", kind = "release_refused",
					phase = "finalization", committed = true, finalization_pending = true }) } } })
			eq(world.owner.pending(), true)
			eq(world.apply(), false)
			eq(world.retry(), { true, { { false } } })
			world.take()
			world.script["b.release"] = { true }
			eq(world.retry(), { true, { { true } } })
			eq(world.take(), { { "b.release", "c.release" }, { "info: Scope whole inverse releases settled." }, {} },
				"an acknowledged release is not repeated")
			eq(world.owner.pending(), false)
		end
	end)
end


--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope composition declaration (boundaries)", function()
		declaration_vectors(helpers)
	end)

	helpers.describe("scope composition commit (boundaries)", function()
		commit_vectors(helpers)
	end)

	helpers.describe("scope composition rollback (boundaries)", function()
		rollback_order(helpers)
		rollback_resumption(helpers)
		rollback_isolation(helpers)
	end)

	helpers.describe("scope composition finalization (boundaries)", function()
		finalization_vectors(helpers)
	end)
end
