--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_rule_validation.lua

--- ==============================================================================
--- MODULE: Programmable Rule Admission
--- DESCRIPTION:
--- Which factory results, source receipts and native ports the owner admits.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("hotstrings.engine.dynamic.user_code_core")

local function rule(changes)
	local out = { id = "clock_1", suffix = "@c", preview = "Clock", callback = print }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

local function reason(rules)
	local owned, why = Core.validate(rules)
	helpers.assert_nil(owned)
	return why
end

local PORTS = { "capture", "current", "invoke", "commit", "report" }

local function ports(changes)
	local out = {}
	for _, name in ipairs(PORTS) do out[name] = function() return true end end
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

helpers.describe("programmable rules: admission", function()
	helpers.it("returns a detached copy in order", function()
		local rules = { rule(), rule({ id = "b", suffix = "@b" }) }
		local owned = Core.validate(rules)
		helpers.assert_eq(#owned, 2)
		helpers.assert_eq(owned[1].id, "clock_1")
		helpers.assert_eq(owned[2].suffix, "@b")
		helpers.assert_eq(owned[1].preview, "Clock")
		helpers.assert_eq(owned[1].callback, print)
		rules[1].suffix = "changed"
		helpers.assert_eq(owned[1].suffix, "@c")
		helpers.assert_eq(#Core.validate({}), 0)
	end)

	helpers.it("refuses what is no plain ordered list", function()
		helpers.assert_eq(reason("x"), "invalid-rules")
		helpers.assert_eq(reason(nil), "invalid-rules")
		helpers.assert_eq(reason(setmetatable({}, {})), "invalid-rules")
		helpers.assert_eq(reason({ rule(), extra = rule() }), "invalid-rule-order")
		helpers.assert_eq(reason({ [0] = rule() }), "invalid-rule-order")
		helpers.assert_eq(reason({ rule(), [1.5] = rule() }), "invalid-rule-order")
		helpers.assert_eq(reason({ [2] = rule() }), "invalid-rule-order")
		helpers.assert_eq(reason({ rule(), nil, rule({ id = "b", suffix = "@b" }) }), "invalid-rule-order")
	end)

	helpers.it("refuses a stray key that hides a hole", function()
		for _, key in ipairs({ "extra", 0, 2.5, 5 }) do
			local rules = { rule(), nil, rule({ id = "c", suffix = "@c2" }) }
			rules[key] = rule({ id = "b", suffix = "@b" })
			helpers.assert_eq(reason(rules), "invalid-rule-order", tostring(key))
		end
	end)

	helpers.it("refuses a malformed rule", function()
		for _, id in ipairs({ "", "A", "1a", "a-b", "_a", "a\n", 4 }) do
			helpers.assert_eq(reason({ rule({ id = id }) }), "invalid-rule", tostring(id))
		end
		for _, field in ipairs({ "suffix", "preview" }) do
			for _, value in ipairs({ "", "a\0", "a\n", "a\r", "\255", 3 }) do
				helpers.assert_eq(reason({ rule({ [field] = value }) }), "invalid-rule", field)
			end
		end
		helpers.assert_eq(reason({ rule({ callback = "x" }) }), "invalid-rule")
		helpers.assert_eq(reason({ "x" }), "invalid-rule")
		helpers.assert_eq(reason({ setmetatable(rule(), {}) }), "invalid-rule")
		helpers.assert_eq(reason({ rule({ extra = 1 }) }), "unknown-rule-field")
		helpers.assert_eq(reason({ rule(), rule({ suffix = "@b" }) }), "duplicate-rule")
		helpers.assert_eq(reason({ rule(), rule({ id = "b" }) }), "duplicate-rule")
	end)

	helpers.it("needs every native port", function()
		helpers.assert_true(Core.new(ports()) ~= nil)
		for _, name in ipairs(PORTS) do
			local broken = ports()
			broken[name] = nil
			local ok, failure = pcall(Core.new, broken)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(tostring(failure), "port missing: " .. name)
		end
		for _, name in ipairs({ "publication_current", "publication_cached" }) do
			local ok, failure = pcall(Core.new, ports({ [name] = 1 }))
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "publication port: " .. name)
		end
		for _, bad in ipairs({ "x", setmetatable(ports(), {}) }) do
			local ok, failure = pcall(Core.new, bad)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "require native ports")
		end
	end)
end)

helpers.describe("programmable rules: the source receipt", function()
	local RECEIPT = { path = "/p", present = true, content = "c" }

	local function reload(receipt, candidate)
		local reports = {}
		local owner = Core.new(ports({ report = function(kind, id) reports[#reports + 1] = kind .. " " .. id end }))
		return owner.reload(candidate or { rule() }, receipt), reports[1], owner
	end

	helpers.it("publishes a present source", function()
		local ok, report, owner = reload(RECEIPT)
		helpers.assert_eq(ok, true)
		helpers.assert_nil(report)
		helpers.assert_eq(owner.count(), 1)
		helpers.assert_eq(owner.admitted_count(), 1)
		helpers.assert_eq(reload({ path = "/p", present = true, content = "" }), true)
	end)

	helpers.it("refuses a malformed receipt, an absent source or a bad list", function()
		for _, receipt in ipairs({ "x", { path = "", present = true, content = "" },
			{ present = true, content = "" }, { path = "/p", present = 1, content = "" },
			{ path = "/p", present = true }, { path = "/p", present = false, content = "x" },
			setmetatable({ path = "/p", present = true, content = "" }, {}) }) do
			local ok, report, owner = reload(receipt)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(report, "invalid-source load")
			helpers.assert_eq(owner.admitted_count(), 0)
		end
		local ok, report = reload({ path = "/p", present = false, content = "" })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(report, "source-absent load")
		ok, report = reload(RECEIPT, "x")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(report, "invalid-rules load")
	end)
end)
