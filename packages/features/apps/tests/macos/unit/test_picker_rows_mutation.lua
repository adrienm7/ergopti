--- tests/unit/apps/test_picker_rows_mutation.lua

--- ==============================================================================
--- MODULE: Application Picker Exclusion Row Mutation Guards
--- DESCRIPTION:
--- The exclusion rows and the frontmost offer of apps/engine/picker.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.picker_mutation_fixture")

local with_picker = Fixture.with_picker
local messages = Fixture.messages
local build = Fixture.build





-- =================================
-- =================================
-- ======= 1/ Exclusion Rows =======
-- =================================
-- =================================

local ROW_STYLE = { paragraphStyle = { tabStops = { { location = 260, alignment = "right" } } } }

local function listing_cases()
	helpers.it("offers only the add row for an unusable list", function()
		for _, apps in ipairs({ "junk", {}, false }) do
			with_picker(function(picker, world)
				local rows = build(picker, world, apps or nil)
				helpers.assert_eq(#rows, 1)
				helpers.assert_eq(rows[1].label, "t:app_picker.add_another_app")
				helpers.assert_eq(messages(world, "debug"), { "Building application exclusion menu…" })
				helpers.assert_eq(messages(world, "info"),
					{ "Application exclusion menu built successfully (0 excluded app(s), 2.5 ms)." })
			end)
		end
	end)

	helpers.it("lists exclusions alphabetically, then a separator and the add row", function()
		with_picker(function(picker, world)
			local image = { setSize = function(self, size) self.size = size end }
			world.icons = { ["id.b"] = image, ["id.c"] = "raise" }
			local rows = build(picker, world, { { name = "beta", bundleID = "id.b" }, "Zed", "alpha",
				{ name = "Charlie", bundleID = "id.c" }, { appPath = "/p" }, "", 5 })
			local labels = {}
			for index, row in ipairs(rows) do
				labels[index] = row.title or (type(row.label) == "table" and row.label.text or row.label)
			end
			helpers.assert_eq(labels, { "?\t✗", "alpha\t✗", "beta\t✗", "Charlie\t✗", "Zed\t✗", "-",
				"t:app_picker.add_another_app" })
			helpers.assert_eq(rows[2].label.style, ROW_STYLE)
			helpers.assert_eq(rows[3].label.style, ROW_STYLE)
			helpers.assert_true(rows[3].image == image)
			helpers.assert_eq(image.size, { w = 16, h = 16 })
			helpers.assert_eq(rows[1].image, nil)
			helpers.assert_eq(rows[2].image, nil)
			helpers.assert_eq(rows[4].image, nil)
			helpers.assert_eq(world.icon_requests, { "id.b", "id.c" })
			helpers.assert_eq(messages(world, "info"),
				{ "Application exclusion menu built successfully (7 excluded app(s), 2.5 ms)." })
		end)
	end)
end

local function removal_cases()
	helpers.it("removes a string entry and keeps every other one", function()
		with_picker(function(picker, world)
			local record = { name = "rec" }
			local rows = build(picker, world, { "a", "b", "a", record })
			rows[1].action()
			helpers.assert_eq(world.changes, { { "b", record } })
		end)
	end)

	helpers.it("removes a table entry by path, else bundle, else identity", function()
		with_picker(function(picker, world)
			local by_path = { name = "a", appPath = "/a", bundleID = "x" }
			local twin = { name = "b", appPath = "/b", bundleID = "x" }
			local by_bundle = { name = "c", appPath = "", bundleID = "y" }
			local bundle_twin = { name = "d", bundleID = "y" }
			local bare = { name = "e", appPath = 3, bundleID = "" }
			local bare_twin = { name = "f", bundleID = "" }
			local apps = { by_path, twin, by_bundle, bundle_twin, bare, bare_twin, "kept" }
			local rows = build(picker, world, apps)
			local function remove(name)
				for _, row in ipairs(rows) do
					if type(row.label) == "table" and row.label.text == name .. "\t✗" then row.action() end
				end
				return world.changes[#world.changes]
			end
			helpers.assert_eq(remove("a"), { twin, by_bundle, bundle_twin, bare, bare_twin, "kept" })
			helpers.assert_eq(remove("c"), { by_path, twin, bare, bare_twin, "kept" })
			helpers.assert_eq(remove("e"), { by_path, twin, by_bundle, bundle_twin, bare_twin, "kept" })
		end)
	end)

	helpers.it("ignores entries with neither text nor a table", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, { 5, "" })
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(#build(picker, world, { "one" }), 3, "one exclusion keeps its separator")
			helpers.assert_eq(build(picker, world, { "one" })[2], { title = "-" })
		end)
	end)
end

helpers.describe("picker exclusion rows", function()
	listing_cases()
	removal_cases()
end)





-- ======================================
-- ======================================
-- ======= 2/ Frontmost Exclusion =======
-- ======================================
-- ======================================

--- A frontmost application double.
local function front(name, path, bundle, pid)
	return {
		name = function() return name end,
		path = function() return path end,
		bundleID = function() return bundle end,
		pid = function() return pid end,
	}
end

local function offer_cases()
	helpers.it("offers to exclude the frontmost application and appends it", function()
		with_picker(function(picker, world)
			local image = { setSize = function(self, size) self.size = size end }
			world.icons = { ["id.f"] = image }
			world.front = front("Front", "/F.app", "id.f", 5)
			local kept = { name = "k", appPath = "/k" }
			local rows = build(picker, world, { kept })
			local row = rows[#rows]
			helpers.assert_eq(row.label, "Exclude Front (Front)")
			helpers.assert_true(row.image == image)
			helpers.assert_eq(image.size, { w = 16, h = 16 })
			row.action()
			helpers.assert_eq(world.changes, { { kept, { name = "Front", appPath = "/F.app", bundleID = "id.f" } } })
		end)
	end)

	helpers.it("shows no icon without a bundle or a loadable image", function()
		with_picker(function(picker, world)
			world.front = front("Front", nil, nil, 5)
			local rows = build(picker, world, {})
			helpers.assert_eq(rows[2].image, nil)
			world.front = front("Front", nil, "id.x", 5)
			world.icons["id.x"] = "raise"
			helpers.assert_eq(build(picker, world, {})[2].image, nil)
		end)
	end)
end

local function hidden_offer_cases()
	helpers.it("hides the offer for an excluded app, the engine, or an unnamed one", function()
		local cases = {
			{ front("F", "/f", "b", 1), { { appPath = "/f" } } },
			{ front("F", "/f", "b", 1), { { bundleID = "b" } } },
			{ front("F", "/f", "b", 77), {} },
			{ front("Hammerspoon", "/f", "b", 1), {} },
			{ front(nil, "/f", "b", 1), {} },
			{ {}, {} },
		}
		for index, case in ipairs(cases) do
			with_picker(function(picker, world)
				world.front = case[1]
				local rows = build(picker, world, case[2])
				for _, row in ipairs(rows) do
					helpers.assert_true(type(row.label) ~= "string" or not row.label:find("Exclude", 1, true),
						"case " .. index)
				end
			end)
		end
	end)

	helpers.it("does not treat missing identities as a match", function()
		with_picker(function(picker, world)
			world.front = front("F", nil, nil, 1)
			local rows = build(picker, world, { { name = "x" }, "F" })
			helpers.assert_eq(rows[#rows].label, "Exclude F (F)")
		end)
		with_picker(function(picker, world)
			world.front = front("F", "/other", "other", 1)
			local rows = build(picker, world, { { appPath = "/f", bundleID = "b" } })
			helpers.assert_eq(rows[#rows].label, "Exclude F (F)")
		end)
	end)

	helpers.it("offers an application that exposes no pid or bundle accessors", function()
		with_picker(function(picker, world)
			world.front = { name = function() return "Bare" end }
			world.own_pid = nil
			local rows = build(picker, world, {})
			helpers.assert_eq(rows[2].label, "Exclude Bare (Bare)")
			helpers.assert_eq(world.icon_requests, {})
			rows[2].action()
			helpers.assert_eq(world.changes, { { { name = "Bare" } } })
		end)
	end)
end

helpers.describe("picker frontmost exclusion", function()
	offer_cases()
	hidden_offer_cases()
end)
