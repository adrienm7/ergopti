--- _shared/tests/lua/shortcuts/sequence_check_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Check Contract
--- DESCRIPTION:
--- Which scoped bindings can meet in an application, which scopes are refused
--- and what the check refuses as a call. macOS and Linux register it.
--- ==============================================================================

local function scoped(mode, apps) return { mode = mode, apps = apps } end

--- The problem kinds of two bindings of one trigger under two scopes.
local function kinds_of(Engine, first, second)
	local accepted, problems = Engine.check({
		{ trigger = "double-shift", action = "a1", scope = first },
		{ trigger = "double-shift", action = "a2", scope = second },
	})
	local kinds = {}
	for index, problem in ipairs(problems) do kinds[index] = problem.kind end
	return kinds, #accepted
end

--- Scopes.
local function scope_cases(helpers, Engine)
	--- Two scopes meet (or not) whichever binding is written first.
	local function meet(name, one, other, expected)
		helpers.it("(sequence-check) " .. name, function()
			for _, order in ipairs({ { one, other }, { other, one } }) do
				local kinds, kept = kinds_of(Engine, order[1], order[2])
				helpers.assert_eq(kinds, expected and { "duplicate" } or {})
				helpers.assert_eq(kept, expected and 1 or 2)
			end
		end)
	end

	helpers.describe("shortcut sequence check: scopes", function()
		meet("a global binding meets a scoped one", nil, scoped("only", { "code" }), true)
		meet("a scope written all is global", scoped("all"), scoped("only", { "code" }), true)
		meet("a global binding meets an exception", nil, scoped("except", { "code" }), true)
		meet("two exceptions of the same application still meet elsewhere",
			scoped("except", { "code" }), scoped("except", { "code" }), true)
		meet("two lists sharing an application meet",
			scoped("only", { "term", "Code" }), scoped("only", { "code" }), true)
		meet("two disjoint lists never meet", scoped("only", { "term" }), scoped("only", { "code" }), false)
		meet("a list inside the exceptions never meets them",
			scoped("only", { "code" }), scoped("except", { "code", "term" }), false)
		meet("a list reaching past the exceptions meets them",
			scoped("only", { "code", "term" }), scoped("except", { "code" }), true)

		helpers.it("(sequence-check) a scope whose application is no name is refused", function()
			for _, apps in ipairs({ { "" }, { "code", "" }, { false }, {} }) do
				local accepted, problems = Engine.check({
					{ trigger = "double-shift", action = "a1", scope = scoped("only", apps) } })
				helpers.assert_eq(#accepted, 0)
				helpers.assert_eq(problems[1].kind, "invalid_scope")
			end
		end)
	end)
end

--- Calls.
local function call_cases(helpers, Engine)
	helpers.describe("shortcut sequence check: the call", function()
		helpers.it("(sequence-check) bindings are required, options are not", function()
			local ok, message = pcall(Engine.check, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequences: bindings array required")
			local accepted = Engine.check({ { trigger = "double-shift", action = "a1" } })
			helpers.assert_eq(accepted[1].trigger, "double-shift")
		end)

		helpers.it("(sequence-check) an invalid leader is refused at the caller, by value and reason", function()
			local ok, message = pcall(function()
				local accepted = Engine.check({}, { leader = "s" })
				return accepted
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:match(
				"sequence_check_contract%.lua:%d+: sequences: invalid leader s: the leader is a shortcut or a lone modifier, not key$")
				~= nil, message)
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Engine table The shared engine (its check).
return function(helpers, Engine)
	scope_cases(helpers, Engine)
	call_cases(helpers, Engine)
end
