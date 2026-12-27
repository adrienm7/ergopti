--- tests/unit/keyboard/engine/rule_modules/test_runtime_variables_walk.lua

--- ==============================================================================
--- MODULE: The Variables A Rule Graph Names
--- DESCRIPTION:
--- Every variable a rule sets, tests or computes is visited with its place;
--- the driver's own take the generation's token, and a graph that keeps a bare or
--- foreign one is refused with the name and the place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Variables = require("keyboard.engine.runtime.runtime_variables")
local Lease = require("keyboard.adapters.karabiner.lease_contract")

local TOKEN, OTHER = ("0123456789abcdef"):rep(2), ("fedcba9876543210"):rep(2)
local HELD = "ke_held_tab"

--- The name a variable has in one generation.
local function scoped(name, token) return assert(Lease.runtime_variable_name(name, token or TOKEN)) end

--- Every place and name visited, sorted.
local function visited(graph, path)
	local seen = {}
	local ok, err = Variables.walk(graph, function(holder, name, at)
		helpers.assert_eq(holder.name, name)
		seen[#seen + 1] = at .. " " .. name
		return true
	end, path)
	helpers.assert_eq({ ok, err }, { true })
	table.sort(seen)
	return seen
end

helpers.describe("Runtime variables: the walk (runtime-variables-walk)", function()
	helpers.it("names each variable set, tested or computed, and where", function()
		helpers.assert_eq(visited({ { to = { { set_variable = { name = "a", value = 1, expression = "b.c + _d1 * 2" } } },
			conditions = { { type = "variable_if", name = "e" }, { type = "variable_unless", name = "f" },
				{ type = "expression_if", expression = "g>=1" }, { type = "device_if", name = "no" }, { type = "variable_if", name = 3 } },
			set_variable = "no", description = "no", name = "no", expression = 3 }, { set_variable = { value = 1 } } }),
			{ "rules.1.conditions.1.condition e", "rules.1.conditions.2.condition f", "rules.1.conditions.3.expression g",
				"rules.1.to.1.set_variable a", "rules.1.to.1.set_variable.expression _d1", "rules.1.to.1.set_variable.expression b.c" })
		helpers.assert_eq(visited({ set_variable = { name = "a" } }, "here"), { "here.set_variable a" })
		helpers.assert_eq({ visited("text"), visited(nil) }, { {}, {} })
	end)

	helpers.it("visits a shared table once and ends on a cycle", function()
		local event = { set_variable = { name = "a" } }
		local graph = { event, event }
		graph.self = graph
		helpers.assert_eq(#visited(graph), 1)
	end)

	helpers.it("stops at the first refusal, whatever holds the name", function()
		for _, graph in ipairs({ { set_variable = { name = "a", expression = "b" } }, { type = "variable_if", name = "a", expression = "b" },
			{ expression = "a + b" }, { { { set_variable = { name = "a" } } } } }) do
			local calls = 0
			local answer = table.pack(Variables.walk(graph, function() calls = calls + 1 return false, "no a" end))
			helpers.assert_eq({ answer[1], answer[2], calls }, { false, "no a", 1 })
		end
	end)

	helpers.it("rewrites a name inside an expression, and only the names", function()
		local holder = { expression = "a1 + 12 >= system.now.milliseconds" }
		helpers.assert_eq(Variables.walk(holder, function(reference, name)
			if name == "a1" then reference.name = "%1" end
			return true
		end), true)
		helpers.assert_eq(holder.expression, "%1 + 12 >= system.now.milliseconds")
	end)
end)

helpers.describe("Runtime variables: one generation (runtime-variables-walk)", function()
	local function graph(name)
		return { { conditions = { { type = "variable_if", name = name, value = 1 }, { type = "expression_if", expression = name .. " > stock" } },
			to = { { set_variable = { name = name, value = 0 } }, { set_variable = { name = "stock", value = 0 } } } } }
	end

	helpers.it("scopes the driver's names and leaves the others", function()
		local rules = graph(HELD)
		helpers.assert_eq({ Variables.scope(rules, TOKEN) }, { true })
		helpers.assert_eq(rules, graph(scoped(HELD)))
		helpers.assert_eq({ Variables.validate_scoped(rules, TOKEN) }, { true })
	end)

	helpers.it("refuses a name another generation reserved, and a token that is none", function()
		local claimed = scoped(HELD, OTHER)
		helpers.assert_eq({ Variables.scope({ { set_variable = { name = claimed } } }, TOKEN) },
			{ false, "rules.1.set_variable already claims reserved generation variable '" .. claimed .. "'" })
		local ok, err = Variables.scope({ { set_variable = { name = HELD } } }, "short")
		helpers.assert_eq({ ok, err }, { false, "rules.1.set_variable: " .. select(2, Lease.runtime_variable_name(HELD, "short")) })
	end)

	helpers.it("refuses a bare or foreign name in a rule to deploy", function()
		helpers.assert_eq({ Variables.validate_scoped({ { set_variable = { name = HELD } } }, TOKEN) },
			{ false, "rules.1.set_variable retains bare Ergopti runtime variable '" .. HELD .. "'" })
		for _, name in ipairs({ scoped(HELD, OTHER), Lease.RUNTIME_VARIABLE_PREFIX .. HELD }) do
			helpers.assert_eq({ Variables.validate_scoped({ { set_variable = { name = name } } }, TOKEN) },
				{ false, "rules.1.set_variable contains foreign or malformed Ergopti runtime variable '" .. name .. "'" })
		end
		helpers.assert_eq({ Variables.validate_scoped({ { set_variable = { name = "stock" } } }, TOKEN) }, { true })
	end)
end)
