--- _shared/tests/lua/settings_scope/participants/fenced_mutation_contract.lua

--- ==============================================================================
--- MODULE: Fenced Configuration Transaction Boundary Contract
--- DESCRIPTION:
--- Replays the fenced transaction against scripted ports that log every call, so
--- each claim order and each kind of retained debt has one exact trace.
--- ==============================================================================

local Fenced = require("settings.engine.scope.fenced_transaction")
local Refusal = require("tests.lua.settings_scope.participants.refusal_fixture")

--- A primary transaction and its claims, all logging into one trace.
local function build(options)
	options = options or {}
	local world = { calls = {}, refuse = {}, raise = {}, debt = false, committed = false, available = true, owner = {} }
	local function log(...) world.calls[#world.calls + 1] = table.concat({ ... }, " ") end
	local function claim(name)
		local function port(verb)
			return function(token)
				log(verb, name)
				world.token = token
				local key = verb .. " " .. name
				if world.hook and world.hook[key] then world.hook[key]() end
				if world.raise[key] then error("native fault", 0) end
				if world.refuse[key] ~= nil then return world.refuse[key] end
				return true
			end
		end
		return { acquire = port("acquire"), release = port("release") }
	end
	local function mutate(answer)
		world.committed = answer == true
		return answer, "primary detail"
	end
	world.transaction = {
		apply = function(scope, mode)
			log("apply", scope, mode)
			if world.on_apply then world.on_apply() end
			return mutate(world.answer == nil or world.answer)
		end,
		apply_updates = function(scope, updates) log("updates", scope, #updates); return mutate(true) end,
		revert = function()
			log("revert")
			if world.refuse_revert then return false, "revert refused" end
			world.committed = false
			if world.revert_debt then world.debt = true; return false, "revert owes" end
			return true, "reverted"
		end,
		release = function() log("forget"); world.committed = false end,
		committed = function() return world.committed end,
		pending = function() return world.debt end,
		retry_restore = function()
			log("retry")
			if world.refuse_retry then return false end
			world.debt = false
			return true
		end,
	}
	world.options = { owner = world.owner, transaction = world.transaction, scope = "llm", native_token = options.native_token,
		available = function() log("available"); if world.available == "raise" then error("gone", 0) end; return world.available end,
		fences = { claim("a"), claim("b") } }
	world.owner = Fenced.new(world.options)
	function world.take() local calls = world.calls; world.calls = {}; return calls end
	return world
end

local function declaration_cases(helpers)
	local eq = helpers.assert_eq
	local refuses = Refusal(helpers)
	helpers.it("refuses an incomplete declaration", function()
		local message = "a fenced transaction requires its exact owner, primary transaction and native ports"
		refuses(message, function() Fenced.new("options") end)
		for label, change in pairs({
			owner = function(options) options.owner = "owner" end, transaction = function(options) options.transaction = nil end,
			scope = function(options) options.scope = 3 end, blank = function(options) options.scope = "" end,
			available = function(options) options.available = true end, fences = function(options) options.fences = "x" end,
			unfenced = function(options) options.fences = {} end,
		}) do
			local world = build()
			change(world.options)
			refuses(message, function() Fenced.new(world.options) end, label)
		end
		local world = build()
		world.options.native_token = "token"
		refuses("a native claim token must be a table", function() Fenced.new(world.options) end)
		for _, name in ipairs({ "apply", "revert", "release", "committed", "pending", "retry_restore" }) do
			world = build()
			world.transaction[name] = nil
			refuses("primary transaction lacks " .. name, function() Fenced.new(world.options) end)
		end
		for label, index in pairs({ named = "extra", zero = 0, fraction = 1.5, beyond = 9 }) do
			world = build()
			world.options.fences[index] = world.options.fences[1]
			refuses("configuration claims require a dense ordered list", function() Fenced.new(world.options) end, label)
		end
		for label, port in pairs({ scalar = "x", unreleased = { acquire = function() end }, unacquired = { release = function() end } }) do
			world = build()
			world.options.fences[2] = port
			refuses("configuration claims require explicit acquisition and release", function() Fenced.new(world.options) end, label)
		end
		world = build()
		eq(rawequal(Fenced.new(world.options), world.options.owner), true, "the public owner is the caller's table")
	end)

end

local function claim_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("claims in order, commits and releases in reverse", function()
		local world = build()
		eq({ world.owner.apply("clear") }, { true, "primary detail" })
		eq(world.take(), { "available", "acquire a", "acquire b", "apply llm clear", "release b", "release a" })
		eq(rawequal(world.token, world.owner), true, "the public owner is the default token")
		eq(world.owner.pending(), false)
		eq({ world.owner.apply_updates({ 1, 2 }) }, { true, "primary detail" })
		eq(world.take(), { "available", "acquire a", "acquire b", "updates llm 2", "release b", "release a" })
		eq({ world.owner.revert() }, { true, "reverted" })
		eq(world.take(), { "available", "acquire a", "acquire b", "revert", "release b", "release a" })
		eq(world.owner.release(), true)
		eq(world.take(), { "forget" })
		local token = {}
		world = build({ native_token = token })
		world.owner.apply("recommended")
		eq(world.take()[4], "apply llm recommended")
		eq(rawequal(world.token, token), true)
	end)

	helpers.it("accepts a single claim and reports a debt its primary holds on its own", function()
		local world = build()
		table.remove(world.options.fences)
		local owner = Fenced.new(world.options)
		eq({ owner.apply("clear") }, { true, "primary detail" })
		eq(world.take(), { "available", "acquire a", "apply llm clear", "release a" })
		eq(rawget(_G, "committed"), nil, "the operation leaks no global")
		world.debt = true
		eq(owner.pending(), true)
		eq({ owner.apply("clear") }, { false })
		eq({ owner.retry_restore() }, { true })
		eq(world.take(), { "acquire a", "retry", "release a" })
	end)

	helpers.it("refuses a mode, an edit and an admission without any claim", function()
		local world = build()
		eq({ world.owner.apply("edit") }, { false })
		world.transaction.apply_updates = nil
		eq({ world.owner.apply_updates({}) }, { false })
		eq(world.take(), {})
		for _, available in ipairs({ false, 1, "raise" }) do
			world.available = available
			eq({ world.owner.apply("clear") }, { false, "configuration admission refused" })
			eq({ world.owner.revert() }, { false, "configuration admission refused" })
			eq(world.owner.pending(), false)
		end
		eq(world.take(), { "available", "available", "available", "available", "available", "available" })
	end)
end

local function refusal_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("gives back the claims it holds when a later one refuses", function()
		for _, refusal in ipairs({ "refuse", "raise" }) do
			local world = build()
			world[refusal]["acquire b"] = refusal == "raise" or false
			eq({ world.owner.apply("clear") }, { false, "configuration acquisition remains pending" })
			eq(world.take(), { "available", "acquire a", "acquire b", "release a" })
			eq(world.owner.pending(), false)
			world.refuse["release a"] = 1
			eq({ world.owner.apply("clear") }, { false, "configuration acquisition remains pending" })
			eq(world.owner.pending(), true, "a claim that could not be released is owed")
			eq({ world.owner.apply("clear") }, { false })
			eq({ world.owner.release() }, { false })
			eq({ world.owner.revert() }, { false, "configuration is already owned" })
			world.take()
			world.refuse["release a"] = nil
			eq({ world.owner.retry_restore() }, { true })
			eq({ world.take(), world.owner.pending() }, { { "release a" }, false })
		end
		local world = build()
		world.refuse["acquire b"] = 1
		eq(world.owner.apply("clear"), false, "only a literal true acquires")
	end)

	helpers.it("returns the primary's refusal and keeps its claims while it owes a rollback", function()
		local world = build()
		world.answer = false
		eq({ world.owner.apply("clear") }, { false, "primary detail" })
		eq({ world.take(), world.owner.pending() },
			{ { "available", "acquire a", "acquire b", "apply llm clear", "release b", "release a" }, false })
		world.on_apply = function() world.debt = true end
		eq({ world.owner.apply("clear") }, { false, "primary detail" })
		eq({ world.take(), world.owner.pending() }, { { "available", "acquire a", "acquire b", "apply llm clear" }, true })
		world.refuse_retry = true
		eq({ world.owner.retry_restore() }, { false, "configuration rollback remains pending" })
		eq(world.take(), { "retry" }, "the claims it holds are not acquired twice")
		world.refuse_retry = false
		eq({ world.owner.retry_restore() }, { true })
		eq({ world.take(), world.owner.pending() }, { { "retry", "release b", "release a" }, false })
	end)
end

local function release_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("undoes a commit whose claims could not be released", function()
		local world = build()
		world.refuse["release b"] = false
		eq({ world.owner.apply("clear") }, { false, "configuration release remains pending" })
		eq(world.take(), { "available", "acquire a", "acquire b", "apply llm clear", "release b", "revert", "retry", "release b" })
		eq({ world.owner.pending(), world.committed }, { true, false })
		world.refuse["release b"] = nil
		eq({ world.owner.retry_restore() }, { true })
		eq({ world.take(), world.owner.pending() }, { { "release b", "release a" }, false })
	end)

	helpers.it("keeps an unreleased refusal without inventing an inverse", function()
		local world = build()
		world.answer, world.raise["release b"] = false, true
		eq({ world.owner.apply("clear") }, { false, "configuration release remains pending" })
		eq(world.take(), { "available", "acquire a", "acquire b", "apply llm clear", "release b" })
		eq(world.owner.pending(), true)
	end)

	helpers.it("closes the gates it already opened when a sibling release refuses", function()
		local world = build()
		world.answer, world.refuse["release a"] = false, false
		eq({ world.owner.apply("clear") }, { false, "configuration release remains pending" })
		eq(world.take(), { "available", "acquire a", "acquire b", "apply llm clear", "release b", "release a", "acquire b" })
		world.refuse["acquire b"] = false
		eq({ world.owner.retry_restore() }, { false, "configuration release remains pending" })
		eq(world.take(), { "release b", "release a", "acquire b" })
		eq({ world.owner.retry_restore() }, { false, "configuration release ownership remains pending" })
		eq({ world.take(), world.owner.pending() }, { { "acquire b" }, true })
		world.refuse = {}
		eq({ world.owner.retry_restore() }, { true })
		eq({ world.take(), world.owner.pending() }, { { "acquire b", "release b", "release a" }, false })
		eq({ world.owner.retry_restore() }, { true })
		eq(world.take(), {}, "a settled cohort is not claimed again")
	end)
end

local function inverse_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("retains a refused inverse of its commit until it settles", function()
		local world = build()
		world.owner.apply("clear")
		world.take()
		world.refuse["acquire a"] = false
		eq({ world.owner.revert() }, { false, "configuration rollback ownership remains pending" })
		eq({ world.take(), world.owner.pending() }, { { "available", "acquire a" }, true })
		eq({ world.owner.retry_restore() }, { false, "configuration rollback ownership remains pending" })
		eq(world.take(), { "acquire a" })
		world.refuse, world.refuse_revert = {}, true
		eq({ world.owner.retry_restore() }, { false, "configuration rollback remains pending" })
		eq(world.take(), { "acquire a", "acquire b", "revert" }, "nothing is retried while the commit stands")
		world.refuse_revert = false
		eq({ world.owner.retry_restore() }, { true })
		eq({ world.take(), world.owner.pending() }, { { "revert", "retry", "release b", "release a" }, false })
	end)

	helpers.it("keeps its claims while an explicit inverse is refused or owes", function()
		local world = build()
		world.owner.apply("clear")
		world.take()
		world.refuse_revert = true
		eq({ world.owner.revert() }, { false, "revert refused" })
		eq({ world.take(), world.owner.pending() }, { { "available", "acquire a", "acquire b", "revert" }, true })
		world = build()
		world.owner.apply("clear")
		world.take()
		world.revert_debt = true
		eq({ world.owner.revert() }, { false, "revert owes" })
		eq({ world.take(), world.owner.pending() }, { { "available", "acquire a", "acquire b", "revert" }, true })
		eq({ world.owner.retry_restore() }, { true })
		eq(world.take(), { "retry", "release b", "release a" })
		world = build()
		world.owner.apply("clear")
		world.take()
		world.refuse["release b"] = false
		eq({ world.owner.revert() }, { false, "configuration release remains pending" })
		eq({ world.take(), world.owner.pending() }, { { "available", "acquire a", "acquire b", "revert", "release b" }, true })
	end)

	helpers.it("refuses every entry while one of its steps runs", function()
		for _, stage in ipairs({ "acquire a", "release a" }) do
			for _, entry in ipairs({ "apply", "revert", "retry_restore" }) do
				local world = build()
				world.owner.apply("clear")
				if entry == "retry_restore" then world.debt = true end
				world.take()
				local seen
				world.hook = { [stage] = function()
					world.hook = nil
					seen = { world.owner.pending(), { world.owner.apply("clear") }, { world.owner.apply_updates({}) },
						{ world.owner.revert() }, { world.owner.retry_restore() }, { world.owner.release() } }
				end }
				eq(world.owner[entry]("clear"), true, stage .. " during " .. entry)
				eq(seen, { true, { false }, { false }, { false, "configuration is already owned" }, { false }, { false } },
					stage .. " during " .. entry)
				eq(world.owner.pending(), false)
			end
		end
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("fenced configuration transaction (boundaries)", function()
		declaration_cases(helpers)
		claim_cases(helpers)
		refusal_cases(helpers)
		release_cases(helpers)
		inverse_cases(helpers)
	end)
end
