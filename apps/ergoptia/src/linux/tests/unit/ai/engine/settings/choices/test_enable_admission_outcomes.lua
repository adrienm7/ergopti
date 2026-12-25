--- tests/unit/ai/engine/settings/choices/test_enable_admission_outcomes.lua

--- ==============================================================================
--- MODULE: Owned AI Enable Probe Outcomes (Linux)
--- DESCRIPTION:
--- Drives the probe owner over a hand-operated HTTP operation, so that start,
--- receipt, settlement and cancellation can each be ordered and refused.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME, HTTP = "ai.engine.settings.enable_admission", "core.network.adapters.http_client"
local GOOD = { ok = true, status = 200, body = '{"version":"0.12.3"}' }
local BAD = { ok = false, status = 0 }

--- One owned operation the test settles by hand.
local function operation(world, options)
	local op = { started = options.started ~= false, done = options.settled ~= false, cancels = 0 }
	function op.cancel()
		op.cancels = op.cancels + 1
		if op.cancel_raises then error("cancel refused") end
	end
	function op.is_settled(received)
		helpers.assert_true(received == op, "settlement is asked of the exact operation")
		if op.settled_raises then error("unobservable") end
		return op.done
	end
	function op.on_settled(received, callback)
		helpers.assert_true(received == op, "the listener is attached to the exact operation")
		op.listener = callback
		if options.answer_on_listen then world.callback(options.answer_on_listen) end
		if options.settle_immediately then
			if options.move_first then world.live.generation = 2 end
			callback()
		end
	end
	world.op = op
	return op
end

local function with(options, body)
	local previous = { [NAME] = package.loaded[NAME], [HTTP] = package.loaded[HTTP] }
	local world = { commits = {}, rejects = {}, changes = 0, gets = {}, snapshots = 0 }
	world.live = { backend = "ollama", model = "m:2b", origin = "http://127.0.0.1:11434/", generation = 1,
		enabled = false, paused = false, blocked = false, source = { status = "absent" } }
	package.loaded[HTTP] = { get_owned = function(url, headers, request, callback)
		world.gets[#world.gets + 1] = { url = url, headers = headers, request = request }
		world.callback = callback
		if options.synchronous then
			world.authorized_during_dispatch = request.authorized()
			callback(options.synchronous)
		end
		if options.get_raises then error("constructor unwound") end
		if options.operation ~= nil then return options.operation end
		return operation(world, options)
	end }
	package.loaded[NAME] = nil
	world.owner = require(NAME).new({
		snapshot = function()
			world.snapshots = world.snapshots + 1
			if world.on_snapshot then world.on_snapshot() end
			if world.unreadable then error("unreadable") end
			if world.not_table then return "snapshot" end
			local copy = {}
			for key, value in pairs(world.live) do copy[key] = value end
			return copy
		end,
		commit = function(source)
			world.commits[#world.commits + 1] = source
			if world.on_commit then world.on_commit() end
			return world.commit_answer == nil and true or world.commit_answer
		end,
		reject = function(origin, reason, receipt, snapshot, still, cleanup_only)
			world.rejects[#world.rejects + 1] = { origin = origin, reason = reason, receipt = receipt,
				snapshot = snapshot, still = still(), cleanup_only = cleanup_only }
			local choice = world.choices and table.remove(world.choices, 1)
			return choice
		end,
		changed = options.no_changed ~= true and function() world.changes = world.changes + 1 end or nil,
	})
	local ok, err = xpcall(function() body(world, world.owner) end, debug.traceback)
	package.loaded[NAME], package.loaded[HTTP] = previous[NAME], previous[HTTP]
	if not ok then error(err, 0) end
end

local function it(name, options, body)
	helpers.it(name, function() with(options, body) end)
end

helpers.describe("enable probe: construction", function()
	it("requires the snapshot, commit and rejection owners", {}, function()
		local new = require(NAME).new
		local full = { snapshot = function() end, commit = function() end, reject = function() end }
		helpers.assert_type(new(full).enable, "function")
		for _, missing in ipairs({ "snapshot", "commit", "reject" }) do
			local context = {}
			for key, value in pairs(full) do context[key] = value end
			context[missing] = nil
			helpers.assert_eq(pcall(new, context), false, missing)
		end
		helpers.assert_eq(pcall(new, nil), false)
	end)
end)

helpers.describe("enable probe: dispatch and admission", function()
	it("asks the version of the snapshot origin without following redirects", {}, function(world, owner)
		helpers.assert_eq(owner.enable(), true)
		local get = world.gets[1]
		helpers.assert_eq(get.url, "http://127.0.0.1:11434/api/version")
		helpers.assert_eq(get.headers, {})
		helpers.assert_eq(get.request.owner, "llm_enable_admission")
		helpers.assert_eq(get.request.follow_redirects, false)
		helpers.assert_eq(get.request.timeout_ms,
			require("core.timing.engine.timings").ms("llm", "local_server_probe_timeout_ms"))
		helpers.assert_eq(get.request.authorized(), true)
		world.live.model = "other"
		helpers.assert_eq(get.request.authorized(), false)
		helpers.assert_eq(owner.pending(), true)
		helpers.assert_eq(owner.enable(), false, "one probe at a time")
		helpers.assert_eq(#world.gets, 1)
	end)

	it("commits the captured source once, then reports the change and is free again", {}, function(world, owner)
		owner.enable()
		world.callback(GOOD)
		helpers.assert_eq(world.commits, { { status = "absent" } })
		helpers.assert_eq(world.changes, 1)
		helpers.assert_eq(owner.pending(), false)
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 1, "a second receipt is ignored")
	end)

	it("does not announce a change the writer refused", {}, function(world, owner)
		world.commit_answer = "yes"
		owner.enable()
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 1)
		helpers.assert_eq(world.changes, 0)
	end)

	it("accepts a context without a change listener", { no_changed = true }, function(world, owner)
		owner.enable()
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 1)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("rejects an unreachable server with its reason and receipt", {}, function(world, owner)
		owner.enable()
		world.callback(BAD)
		helpers.assert_eq(#world.commits, 0)
		helpers.assert_eq(#world.rejects, 1)
		local reject = world.rejects[1]
		helpers.assert_eq(reject.origin, world.live.origin)
		helpers.assert_eq(reject.reason, "ollama_unreachable")
		helpers.assert_true(reject.receipt == BAD)
		helpers.assert_eq(reject.still, true)
		helpers.assert_eq(reject.cleanup_only, false)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("probes again only when the person chooses retry", {}, function(world, owner)
		world.choices = { "retry", "close" }
		owner.enable()
		world.callback(BAD)
		helpers.assert_eq(#world.gets, 2)
		world.callback(BAD)
		helpers.assert_eq(#world.gets, 2)
		helpers.assert_eq(#world.rejects, 2)
	end)
end)

helpers.describe("enable probe: dispatch and admission (2)", function()
	it("keeps the receipt until the operation has settled", { settled = false }, function(world, owner)
		owner.enable()
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 0)
		helpers.assert_eq(owner.pending(), true)
		world.op.done = true
		world.op.listener()
		helpers.assert_eq(#world.commits, 1)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("treats unobservable settlement as unsettled", {}, function(world, owner)
		owner.enable()
		world.op.settled_raises = true
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 0)
		helpers.assert_eq(owner.pending(), true)
	end)

	it("does nothing on settlement before any receipt", {}, function(world, owner)
		owner.enable()
		world.op.listener()
		helpers.assert_eq(#world.commits + #world.rejects, 0)
		helpers.assert_eq(owner.pending(), true)
	end)

	it("defers a receipt delivered during dispatch until the operation exists", { synchronous = GOOD },
		function(world, owner)
			helpers.assert_eq(owner.enable(), true)
			helpers.assert_eq(world.authorized_during_dispatch, true)
			helpers.assert_eq(#world.commits, 1)
			helpers.assert_eq(owner.pending(), false)
		end)

	it("drops a receipt whose configuration moved, without rejecting", {}, function(world, owner)
		owner.enable()
		world.live.generation = 2
		world.callback(GOOD)
		helpers.assert_eq(#world.commits + #world.rejects, 0)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("cancels the probe when it settles for a moved configuration", { settled = false }, function(world, owner)
		owner.enable()
		world.live.paused = true
		world.op.done = true
		world.op.listener()
		helpers.assert_eq(world.op.cancels, 1)
		helpers.assert_eq(owner.pending(), false)
	end)
end)

local complete = { cancel = function() end, is_settled = function() return true end,
	on_settled = function() end, started = true }

helpers.describe("enable probe: refusals before and during dispatch", function()
	it("refuses an unreadable or malformed snapshot and stays free", {}, function(world, owner)
		world.unreadable = true
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(owner.pending(), false)
		world.unreadable, world.not_table = false, true
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(owner.pending(), false)
		helpers.assert_eq(#world.gets, 0)
	end)

	it("obeys a cancellation that arrives while the snapshot is read", {}, function(world, owner)
		local cancelled
		world.on_snapshot = function()
			world.on_snapshot = nil
			cancelled = owner.cancel()
		end
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(cancelled, false, "a frame under construction cannot be acknowledged")
		helpers.assert_eq(#world.gets, 0)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("sends nothing when the AI is already enabled", {}, function(world, owner)
		world.live.enabled = true
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(#world.gets, 0)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("commits an API backend without a probe", {}, function(world, owner)
		world.live.backend = "api"
		helpers.assert_eq(owner.enable(), true)
		helpers.assert_eq(world.commits, { { status = "absent" } })
		helpers.assert_eq(world.changes, 1)
		helpers.assert_eq(#world.gets, 0)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("refuses an API commit for an enabled, paused, blocked or unknown backend", {}, function(world, owner)
		for _, case in ipairs({ { "enabled", true }, { "paused", true }, { "blocked", true }, { "backend", "other" } }) do
			world.live.backend, world.live.enabled, world.live.paused, world.live.blocked = "api", false, false, false
			world.live[case[1]] = case[2]
			helpers.assert_eq(owner.enable(), false, case[1])
			helpers.assert_eq(owner.pending(), false)
		end
		helpers.assert_eq(#world.commits, 0)
		helpers.assert_eq(world.changes, 0)
	end)

	it("reports failure when the API commit is cancelled from inside the writer", {}, function(world, owner)
		world.live.backend = "api"
		local cancelled
		world.on_commit = function() cancelled = owner.cancel() end
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(cancelled, false)
		helpers.assert_eq(world.changes, 0)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("keeps the debt when the constructor unwinds", { get_raises = true }, function(world, owner)
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(owner.pending(), true)
		helpers.assert_eq(owner.cancel(), false)
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(#world.gets, 1)
	end)
end)

helpers.describe("enable probe: refusals before and during dispatch (2)", function()
	for _, field in ipairs({ "cancel", "is_settled", "on_settled", "started" }) do
		local broken = {}
		for key, value in pairs(complete) do broken[key] = value end
		broken[field] = nil
		it("refuses an operation without " .. field, { operation = broken }, function(_, owner)
			helpers.assert_eq(owner.enable(), false)
			helpers.assert_eq(owner.pending(), true)
		end)
	end
	it("refuses an operation that is not a table", { operation = false }, function(_, owner)
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(owner.pending(), true)
	end)

	it("rejects a probe that never started and is free again", { started = false }, function(world, owner)
		helpers.assert_eq(owner.enable(), false)
		helpers.assert_eq(#world.rejects, 1)
		helpers.assert_eq(world.rejects[1].reason, "ollama_unreachable")
		helpers.assert_nil(world.rejects[1].receipt)
		helpers.assert_eq(world.rejects[1].cleanup_only, false)
		helpers.assert_eq(world.op.cancels, 1)
		helpers.assert_eq(owner.pending(), false)
	end)

	it("says only cleanup remains when a probe that never started cannot retire", { started = false, settled = false },
		function(world, owner)
			helpers.assert_eq(owner.enable(), false)
			helpers.assert_eq(world.rejects[1].cleanup_only, true)
			helpers.assert_eq(owner.pending(), true)
		end)

	it("never settles the receipt of a probe that did not start", { started = false, synchronous = GOOD },
		function(world, owner)
			helpers.assert_eq(owner.enable(), false)
			world.op.listener()
			helpers.assert_eq(#world.commits, 0)
		end)

	it("stays silent about a probe that never started for a moved configuration", { started = false },
		function(world, owner)
			world.on_snapshot = function() if #world.gets > 0 then world.live.paused = true end end
			helpers.assert_eq(owner.enable(), false)
			helpers.assert_eq(#world.rejects, 0)
		end)
end)

helpers.describe("enable probe: cancellation", function()
	it("succeeds with nothing pending", {}, function(_, owner)
		helpers.assert_eq(owner.cancel(), true)
	end)

	it("retires the exact operation and ignores its late receipt", {}, function(world, owner)
		owner.enable()
		helpers.assert_eq(owner.cancel(), true)
		helpers.assert_eq(world.op.cancels, 1)
		helpers.assert_eq(owner.pending(), false)
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 0)
	end)

	it("keeps the probe until retirement is acknowledged", {}, function(world, owner)
		owner.enable()
		world.op.cancel_raises = true
		helpers.assert_eq(owner.cancel(), false)
		world.op.cancel_raises, world.op.done = false, false
		helpers.assert_eq(owner.cancel(), false)
		world.op.settled_raises = true
		helpers.assert_eq(owner.cancel(), false)
		helpers.assert_eq(owner.pending(), true)
		world.callback(GOOD)
		helpers.assert_eq(#world.commits, 0, "a cancelled probe publishes nothing")
		world.op.settled_raises, world.op.done = false, true
		helpers.assert_eq(owner.cancel(), true)
		helpers.assert_eq(owner.pending(), false)
	end)
end)

helpers.describe("enable probe: late and reentrant notifications", function()
	it("commits nothing when a probe that never started answers on listen",
		{ started = false, answer_on_listen = GOOD }, function(world, owner)
			helpers.assert_eq(owner.enable(), false)
			helpers.assert_eq(#world.commits, 0)
		end)

	it("reports no dispatch when the listener already finds a moved configuration",
		{ settle_immediately = true, move_first = true }, function(world, owner)
			helpers.assert_eq(owner.enable(), false)
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(#world.commits + #world.rejects, 0)
		end)

	it("stays owned when a receipt follows a refused cancellation", {}, function(world, owner)
		owner.enable()
		world.op.cancel_raises = true
		helpers.assert_eq(owner.cancel(), false)
		world.callback(GOOD)
		helpers.assert_eq(owner.pending(), true)
		helpers.assert_eq(#world.commits, 0)
	end)

	it("reads nothing for a listener of a finished probe", {}, function(world, owner)
		owner.enable()
		world.callback(GOOD)
		local reads = world.snapshots
		world.op.listener()
		helpers.assert_eq(world.snapshots, reads)
	end)

	it("does not cancel a successor started while the listener reads the configuration", {}, function(world, owner)
		owner.enable()
		local first = world.op
		world.on_snapshot = function()
			world.on_snapshot = nil
			owner.cancel()
			owner.enable()
		end
		first.listener()
		helpers.assert_true(world.op ~= first, "a successor was dispatched")
		helpers.assert_eq(world.op.cancels, 0)
		helpers.assert_eq(owner.pending(), true)
	end)
end)
