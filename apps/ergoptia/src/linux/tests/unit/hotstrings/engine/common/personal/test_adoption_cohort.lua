--- tests/unit/hotstrings/engine/common/personal/test_adoption_cohort.lua

--- A staged cohort of personal files stays valid only while every captured
--- route, physical identity and byte is unchanged.
local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")
local Adoption = require("hotstrings.engine.catalogue.personal_adoption")

local A, B = Files.describe({ "a.toml" }), Files.describe({ "b.toml" })
local TEXT = '[[words]]\n"a" = { output = "b" }\n'

--- A disk of paths; `primary` answers for the primary file.
local function world(primary)
	local disk = { a = { physical = "1", content = TEXT }, b = { physical = "2", content = TEXT } }
	local ports = {
		capture = function(path) return disk[path] and { physical = disk[path].physical, content = disk[path].content } end,
		physical = function() return primary, primary == nil and "absent" or nil end,
	}
	local records = { { source = A, path = "a" }, { source = B, path = "b" } }
	local function stage(choices) return Adoption.stage(records, choices or {}, "main", ports) end
	return disk, ports, stage, records
end

local function reasons(inventory)
	return { inventory[1].reason or "ok", inventory[2].reason or "ok" }
end

helpers.describe("common personal adoption: staging", function()
	helpers.it("admits readable distinct files with their captured bytes", function()
		local _, _, stage = world()
		local out = stage()
		helpers.assert_eq(reasons(out), { "ok", "ok" })
		helpers.assert_eq({ out[1].physical, out[1].content, out[1].primary_path, out[1].admitted },
			{ "1", TEXT, "main", true })
		helpers.assert_nil(out[1].legacy_name)
	end)

	helpers.it("keeps a legacy owner only when a preference is stored for it", function()
		local _, _, stage, records = world()
		records[1].legacy_name, records[2].legacy_name = "l1", "l2"
		helpers.assert_nil(stage()[1].legacy_name)
		helpers.assert_eq(stage({ groups = { l1 = true } })[1].legacy_name, "l1")
		helpers.assert_eq(stage({ modules = { l2 = {} } })[2].legacy_name, "l2")
		records[1].legacy_stored = true
		helpers.assert_eq(stage()[1].legacy_name, "l1")
	end)

	helpers.it("leaves an unreadable, unsupported or primary file unadmitted", function()
		local disk, _, stage = world("2")
		disk.a = nil
		local out = stage()
		helpers.assert_eq(reasons(out), { "unreadable-source", "primary-source-alias" })
		helpers.assert_eq({ out[1].admitted, out[1].exclusive, out[2].admitted, out[2].exclusive },
			{ false, false, false, false })
		local disk2, ports, stage2 = world()
		disk2.a.content = '[["a.b"]]\n'
		ports.primary_physical = function() return nil, "unavailable" end
		helpers.assert_eq(reasons(stage2()), { "unsupported-rule-identity", "unavailable-primary-identity" })
	end)

	helpers.it("admits a damaged file for its readable lines", function()
		for _, content in ipairs({ '[[words]]\n"a" = { output = "b" }\n"cut" = { outp', "[[words\nbroken" }) do
			local disk, _, stage = world()
			disk.a.content = content
			local out = stage()[1]
			helpers.assert_eq({ out.admitted, out.exclusive, out.content }, { true, true, content })
		end
		local disk, _, stage = world()
		disk.a.content = '[["a.b"]]\n"cut" = { outp'
		helpers.assert_eq(stage()[1].reason, "unsupported-rule-identity", "damage hides no unsupported name")
	end)

	helpers.it("refuses a malformed request", function()
		local _, ports, _, records = world()
		local function refused(reason, ...) helpers.assert_eq({ Adoption.stage(...) }, { nil, reason }) end
		refused("invalid-preferences", records, nil, "main", ports)
		refused("invalid-native-owner", records, {}, "main", nil)
		refused("invalid-native-owner", records, {}, "main", { capture = ports.capture })
		refused("invalid-native-owner", records, {}, "main", { physical = ports.physical })
		refused("invalid-request", 1, {}, "main", ports)
		refused("invalid-request", records, {}, "", ports)
		refused("invalid-request", records, {}, 1, ports)
		refused("invalid-inventory", { records[1], x = 1 }, {}, "main", ports)
		refused("invalid-inventory", { nil, records[1], x = 1 }, {}, "main", ports)
		refused("invalid-inventory", { "a" }, {}, "main", ports)
		refused("invalid-inventory", { { source = A } }, {}, "main", ports)
		refused("invalid-inventory", { { source = {}, path = "a" } }, {}, "main", ports)
	end)
end)

helpers.describe("common personal adoption: later checks", function()
	local function staged(primary)
		local disk, ports, stage = world(primary)
		local inventory = stage()
		local selected = { source = A, owner = A.id, path = "a", physical = "1", content = TEXT }
		return disk, ports, inventory, selected
	end

	helpers.it("is current until a route, identity or byte changes", function()
		local disk, ports, inventory, selected = staged()
		helpers.assert_eq(Adoption.current(inventory, selected, ports), true)
		helpers.assert_eq(Adoption.current(inventory, {}, ports), false)
		for _, change in ipairs({ { "content", "x" }, { "physical", "9" } }) do
			local before = disk.b[change[1]]
			disk.b[change[1]] = change[2]
			helpers.assert_eq(Adoption.current(inventory, selected, ports), false, change[1])
			disk.b[change[1]] = before
		end
		ports.physical = function() return "2" end
		helpers.assert_eq(Adoption.current(inventory, selected, ports), false, "became the primary")
		ports.physical = function() return nil, "unavailable" end
		helpers.assert_eq(Adoption.current(inventory, selected, ports), false)
		ports.physical = function() return nil end
		disk.b = nil
		helpers.assert_eq(Adoption.current(inventory, selected, ports), false)
	end)

	helpers.it("expects an unreadable sibling to stay absent", function()
		local disk, ports, stage = world()
		disk.b = nil
		local inventory, selected = stage(), { source = A, owner = A.id, path = "a" }
		helpers.assert_eq(Adoption.current(inventory, selected, ports), true)
		helpers.assert_eq(Adoption.advance(inventory, selected, TEXT, ports), true)
		disk.b = { physical = "2", content = TEXT }
		helpers.assert_eq(Adoption.current(inventory, selected, ports), false)
		helpers.assert_eq(Adoption.advance(inventory, selected, TEXT, ports), false)
	end)

	helpers.it("probes a published candidate without moving the cohort", function()
		local disk, ports, inventory, selected = staged()
		disk.a = { physical = "3", content = "new" }
		helpers.assert_eq(Adoption.published_current(inventory, selected, "new", ports), true)
		helpers.assert_eq(inventory[1].content, TEXT)
		helpers.assert_eq(Adoption.published_current(inventory, selected, "other", ports), false)
		helpers.assert_eq(Adoption.published_current(inventory, selected, 1, ports), false)
		helpers.assert_eq(Adoption.published_current(inventory, {}, "new", ports), false)
		for _, stale in ipairs({ { "physical", "0" }, { "content", "earlier" } }) do
			local old = { source = A, owner = A.id, path = "a", physical = "1", content = TEXT }
			old[stale[1]] = stale[2]
			helpers.assert_eq(Adoption.published_current(inventory, old, "new", ports), false, stale[1])
		end
		disk.a.physical = "2"
		helpers.assert_eq(Adoption.published_current(inventory, selected, "new", ports), false, "alias")
		disk.a = nil
		helpers.assert_eq(Adoption.published_current(inventory, selected, "new", ports), false)
	end)

	helpers.it("advances only its own acknowledged publication", function()
		local disk, ports, inventory, selected = staged()
		disk.a = { physical = "3", content = "new" }
		helpers.assert_eq(Adoption.advance(inventory, selected, "other", ports), false)
		helpers.assert_eq(Adoption.advance(inventory, {}, "new", ports), false)
		helpers.assert_eq(Adoption.advance(inventory, selected, 1, ports), false)
		for _, sibling in ipairs({ { physical = "9", content = TEXT }, { physical = "2", content = "x" } }) do
			disk.b = sibling
			helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), false)
		end
		disk.b = { physical = "2", content = TEXT }
		disk.a.physical = "2"
		helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), false, "alias")
		disk.a.physical = "3"
		ports.physical = function() return "3" end
		helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), false, "primary")
		ports.physical = function() return nil, "unavailable" end
		helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), false)
		ports.physical = function() return nil end
		helpers.assert_eq(Adoption.advance(inventory, selected, "new", ports), true)
		helpers.assert_eq({ inventory[1].physical, inventory[1].content }, { "3", "new" })
	end)
end)
