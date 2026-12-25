--- tests/unit/hotstrings/engine/common/personal/test_adoption_and_scope.lua

--- Which additional personal files a scope may change: exclusive bindings,
--- ambiguous candidates and the source bytes an admitted owner still holds.
local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")
local Scope = require("hotstrings.engine.catalogue.personal_scope")
local Adoption = require("hotstrings.engine.catalogue.personal_adoption")

local A, B = Files.describe({ "a.toml" }), Files.describe({ "b.toml" })

local function record(source, overrides)
	local value = { source = source, owner = source.id, path = "/" .. source.label, admitted = true, exclusive = true }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

helpers.describe("common personal scope admission", function()
	local function admit(inventory, selected)
		local found, reason = Scope.admit(inventory, selected or record(A))
		return reason or found
	end

	helpers.it("admits one exact exclusive binding, detached", function()
		local out = admit({ record(A), record(B) })
		helpers.assert_eq(out, { source = A, owner = A.id, path = "/a" })
		helpers.assert_true(out.source ~= A)
	end)

	helpers.it("names why a binding is refused", function()
		for _, case in ipairs({
			{ "invalid-request", 1 }, { "invalid-request", { record(A), x = 1 } },
			{ "invalid-request", { nil, record(A), x = 1 } },
			{ "invalid-inventory", { record(A, { owner = "" }) } }, { "invalid-inventory", { record(A, { path = "" }) } },
			{ "invalid-inventory", { record(A, { admitted = 1 }) } },
			{ "invalid-inventory", { record(A, { exclusive = 1 }) } }, { "invalid-inventory", { "x" } },
			{ "duplicate-source", { record(A), record(A) } }, { "unknown-source", { record(B) } },
			{ "stale-binding", { record(A, { owner = "o" }) } }, { "stale-binding", { record(A, { path = "p" }) } },
			{ "unadmitted-source", { record(A, { admitted = false }) } },
			{ "unavailable-owner", { record(A, { exclusive = false }) } },
			{ "shared-owner", { record(A), record(B, { owner = A.id }) } },
		}) do
			helpers.assert_eq(admit(case[2]), case[1], case[1])
		end
		helpers.assert_eq(admit({ record(A) }, { source = A }), "invalid-request")
		helpers.assert_eq(admit({ record(A), record(B, { owner = A.id, admitted = false }) }).path, "/a")
	end)

	helpers.it("admits no candidate that shares an identity with another", function()
		local function reasons(a, b)
			local one = { source = A, path = "/a", physical = "1" }
			local two = { source = B, path = "/b", physical = "2" }
			for key, field in pairs(a) do one[key] = field end
			for key, field in pairs(b) do two[key] = field end
			local out = assert(Scope.plan_adoption({ one, two }))
			return { out[1].reason or "ok", out[2].admitted, out[2].exclusive }
		end
		helpers.assert_eq(reasons({}, {}), { "ok", true, true })
		helpers.assert_eq(reasons({}, { source = A }), { "duplicate-source", false, false })
		helpers.assert_eq(reasons({}, { path = "/a" }), { "path-alias", false, false })
		helpers.assert_eq(reasons({}, { physical = "1" }), { "physical-alias", false, false })
		helpers.assert_eq(reasons({ legacy_owner = "l" }, { legacy_owner = "l" }), { "ambiguous-legacy-owner", false, false })
		helpers.assert_eq({ Scope.plan_adoption(1) }, { nil, "invalid-request" })
		for _, bad in ipairs({ "x", { source = {}, path = "p" }, { source = A, path = "" }, { source = A, path = 1 },
			{ source = A, path = "p", physical = "" }, { source = A, path = "p", physical = 1 },
			{ source = A, path = "p", legacy_owner = "" }, { source = A, path = "p", legacy_owner = 1 } }) do
			helpers.assert_eq({ Scope.plan_adoption({ bad }) }, { nil, "invalid-inventory" })
		end
	end)
end)

helpers.describe("common personal adoption plans", function()
	helpers.it("plans the gates and declared sections of personal files", function()
		helpers.assert_eq(Adoption.plan_gates({ [A.id] = { "s" } }, { A.id }, false),
			{ { group = A.id, enabled = false }, { group = A.id, section = "s", enabled = false } })
		for _, case in ipairs({ { "invalid-request", 1, { A.id }, true }, { "invalid-request", {}, 1, true },
			{ "invalid-request", {}, { A.id }, 1 }, { "invalid-request", {}, { A.id, x = 1 }, true },
			{ "empty-scope", {}, {}, true }, { "invalid-category", { rolls = {} }, { "rolls" }, true },
			{ "invalid-category", { [A.id] = {} }, { A.id, A.id }, true }, { "unknown-category", {}, { A.id }, true },
			{ "invalid-section", { [A.id] = { "s", "s" } }, { A.id }, true },
			{ "invalid-section", { [A.id] = { "-" } }, { A.id }, true },
			{ "invalid-section", { [A.id] = { "" } }, { A.id }, true },
			{ "invalid-section", { [A.id] = { 1 } }, { A.id }, true } }) do
			helpers.assert_eq({ Adoption.plan_gates(case[2], case[3], case[4]) }, { nil, case[1] })
		end
	end)

	helpers.it("composes generic and personal categories", function()
		local inventory = { rolls = { "r" }, [A.id] = { "a.b" } }
		helpers.assert_eq(#Adoption.plan_selection(inventory, { "rolls", A.id }, true), 4)
		for _, case in ipairs({ { "invalid-request", 1 }, { "empty-scope", {} },
			{ "invalid-category", { "rolls", "rolls" } }, { "unknown-category", { "rolls", "no" } } }) do
			helpers.assert_eq({ Adoption.plan_selection(inventory, case[2], true) }, { nil, case[1] })
		end
	end)

	helpers.it("takes legacy choices for an admitted file only", function()
		local entry = record(A, { legacy_name = "old" })
		local choices = { groups = { old = false }, modules = { old = { s = true } } }
		helpers.assert_eq({ Adoption.preferences(entry, choices) }, { false, { s = true } })
		choices.groups[A.id], choices.modules[A.id] = true, { s = false }
		helpers.assert_eq({ Adoption.preferences(entry, choices) }, { true, { s = false } })
		helpers.assert_eq({ Adoption.preferences(record(A), {}) }, { true, {} })
		helpers.assert_eq({ Adoption.preferences(entry, {}) }, { false, {} })
		helpers.assert_eq({ Adoption.preferences(record(A, { admitted = false }), choices) }, { false, {} })
	end)

	helpers.it("writes an explicit preference leaf and recognises its intent", function()
		local entry = record(A, { legacy_name = "old" })
		local group = Adoption.preference_row(entry, nil, true)
		helpers.assert_eq(group, { section = "hotstrings.groups", key = A.id, value = true, personal_choice = true })
		local section = Adoption.preference_row(entry, "a.b", false)
		helpers.assert_eq({ section.key, section.value, section.literal_key, section.personal_choice },
			{ "a.b", false, true })
		helpers.assert_contains(section.section, "hotstrings.modules.")
		helpers.assert_nil(Adoption.preference_row(entry, "plain", true).literal_key)
		helpers.assert_eq(Adoption.is_preference_intent(group), true)
		helpers.assert_eq(Adoption.is_preference_intent({}), false)
		for _, change in ipairs({ { "personal_choice", false }, { "value", false }, { "delete", true },
			{ "key", "rolls" }, { "section", 1 } }) do
			local row = Adoption.preference_row(entry, nil, true)
			row[change[1]] = change[2]
			helpers.assert_throws(function() Adoption.is_preference_intent(row) end, change[1])
		end
		for _, args in ipairs({ { record(A) }, { record(A, { legacy_name = "o", admitted = 1 }) },
			{ record(A, { legacy_name = "o", owner = "x" }) }, { entry, "" }, { entry, 1 }, { entry, nil, "yes" } }) do
			helpers.assert_throws(function()
				Adoption.preference_row(args[1], args[2], args[3] == nil and true or args[3])
			end)
		end
	end)

	helpers.it("captures a file only when it was not replaced while read", function()
		local function capture(ids, content, status)
			local index = 0
			return Adoption.capture("p", function() index = index + 1; return ids[index] end,
				function() return content, status end)
		end
		helpers.assert_eq(capture({ "1", "1" }, "c", "ok"), { physical = "1", content = "c" })
		helpers.assert_nil(capture({ "1", "2" }, "c", "ok"))
		helpers.assert_nil(capture({}, "c", "ok"))
		helpers.assert_nil(capture({ "1", "1" }, "c", "error"))
		helpers.assert_nil(capture({ "1", "1" }, 3, "ok"))
	end)
end)
