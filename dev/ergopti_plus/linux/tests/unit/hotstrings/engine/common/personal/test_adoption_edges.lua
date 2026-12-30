--- tests/unit/hotstrings/engine/common/personal/test_adoption_edges.lua

--- ==============================================================================
--- MODULE: Personal Adoption and Scope Edges
--- DESCRIPTION:
--- Holed or keyed inventories, sources that share an owner with the published
--- one, rule identities no gate can own and the words a refused preference uses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")
local Scope = require("hotstrings.engine.catalogue.personal_scope")
local Adoption = require("hotstrings.engine.catalogue.personal_adoption")

local A, B = Files.describe({ "a.toml" }), Files.describe({ "b.toml" })
local TEXT = '[[words]]\n"a" = { output = "b" }\n'

--- A binding as a native owner records it.
local function record(source, overrides)
	local value = { source = source, owner = source.id, path = "/" .. source.label, admitted = true, exclusive = true }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

--- Ports over a disk of paths; `captured` lists what was read.
local function world(disk, primary)
	local captured = {}
	return { capture = function(path)
		captured[#captured + 1] = path
		return disk[path] and { physical = disk[path].physical, content = disk[path].content }
	end, physical = function() return primary end }, captured
end

helpers.describe("common personal inventories that are no list", function()
	helpers.it("refuses a hole filled by a key outside the list", function()
		for _, key in ipairs({ 0, 1.5, 3, "x" }) do
			helpers.assert_eq({ Scope.admit({ nil, record(A), [key] = record(B) }, record(A)) },
				{ nil, "invalid-request" }, tostring(key))
			helpers.assert_eq({ Adoption.plan_gates({}, { nil, A.id, [key] = A.id }, true) },
				{ nil, "invalid-request" }, tostring(key))
			local records = { nil, { source = A, path = "a" }, [key] = { source = B, path = "b" } }
			helpers.assert_eq({ Adoption.stage(records, {}, "main", (world({}))) },
				{ nil, "invalid-inventory" }, tostring(key))
		end
		helpers.assert_eq({ Adoption.stage({ nil, { source = A, path = "a" } }, {}, "main", (world({}))) },
			{ nil, "invalid-inventory" })
	end)

	helpers.it("reads no file for a record that names no path", function()
		for _, entry in ipairs({ 5, { source = A }, { source = A, path = 3 } }) do
			local ports, captured = world({})
			helpers.assert_eq({ Adoption.stage({ entry }, {}, "main", ports) }, { nil, "invalid-inventory" })
			helpers.assert_eq(captured, {})
		end
	end)
end)

helpers.describe("common personal adoption: what stays closed", function()
	local function staged(content, primary, unavailable)
		local ports = world({ a = { physical = "1", content = content }, b = { physical = "2", content = TEXT } }, primary)
		if unavailable then ports.primary_physical = function() return nil, "unavailable" end end
		return Adoption.stage({ { source = A, path = "a" }, { source = B, path = "b" } }, {}, "main", ports)
	end

	helpers.it("marks only the file that is the primary one, and gives it no capability", function()
		local out = staged(TEXT, "2")
		helpers.assert_eq({ out[1].admitted, out[2].reason }, { true, "primary-source-alias" })
		for _, entry in ipairs({ staged("[[words\nbroken")[1], staged(TEXT, nil, true)[1] }) do
			helpers.assert_eq({ entry.admitted, entry.exclusive }, { false, false }, entry.reason)
		end
	end)

	helpers.it("admits neither of two paths that are one file on disk", function()
		local ports = world({ a = { physical = "1", content = TEXT }, b = { physical = "1", content = TEXT } })
		local out = Adoption.stage({ { source = A, path = "a" }, { source = B, path = "b" } }, {}, "main", ports)
		helpers.assert_eq({ out[1].reason, out[2].admitted }, { "physical-alias", false })
	end)

	helpers.it("leaves unadmitted an array whose quoted name the reader cannot recover", function()
		for _, content in ipairs({ '[["a.b"]]\n', '[["words"]]\n"a" = { output = "b" }\n' }) do
			helpers.assert_eq(staged(content)[1].reason, "unsupported-rule-identity", content)
		end
	end)

	--- The published file A beside an unadmitted record that names the same owner.
	local function shared_owner(disk_b)
		local inventory = { record(A, { path = "a", physical = "1", content = TEXT }),
			record(B, { path = "b", owner = A.id, physical = "2", content = TEXT, admitted = false, exclusive = false }) }
		local selected = { source = A, owner = A.id, path = "a", physical = "1", content = TEXT }
		local ports = world({ a = { physical = "3", content = "new" }, b = disk_b or { physical = "2", content = TEXT } })
		return inventory, selected, ports
	end

	helpers.it("tells the published file from another record of the same owner by its path", function()
		helpers.assert_eq(Adoption.published_current(select(1, shared_owner()), select(2, shared_owner()), "new",
			select(3, shared_owner())), true)
		local inventory, selected, ports = shared_owner()
		helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), true)
		helpers.assert_eq({ inventory[1].content, inventory[2].content }, { "new", TEXT })
	end)

	helpers.it("refuses a published candidate whose sibling changed, or without a binding", function()
		local inventory, selected, ports = shared_owner({ physical = "2", content = "changed" })
		helpers.assert_eq(Adoption.published_current(inventory, selected, "new", ports), false)
		helpers.assert_eq(Adoption.published_current(inventory, nil, "new", ports), false)
		helpers.assert_eq(Adoption.advance(inventory, nil, "new", ports), false)
	end)
end)

helpers.describe("common personal preference rows: refusals", function()
	helpers.it("says what a refused row lacks", function()
		helpers.assert_contains(helpers.assert_throws(function() Adoption.preference_row(record(A), nil, true) end),
			"personal legacy preference needs its captured admitted owner")
		for _, row in ipairs({ { section = 1, key = "k", value = true, personal_choice = true },
			{ section = "hotstrings.groups", key = 1, value = true, personal_choice = true } }) do
			helpers.assert_contains(helpers.assert_throws(function() Adoption.is_preference_intent(row) end),
				"personal choice intent needs an exact nondelete canonical Boolean true leaf")
		end
	end)

	helpers.it("keeps a section name that starts with a dot as one key", function()
		local row = Adoption.preference_row(record(A, { legacy_name = "old" }), ".a", true)
		helpers.assert_eq(row.literal_key, true)
	end)

	helpers.it("recognizes an owner written with its colons unquoted", function()
		helpers.assert_eq(Adoption.is_preference_intent({ section = "hotstrings.modules." .. A.id, key = "s",
			value = true, personal_choice = true }), true)
	end)
end)
