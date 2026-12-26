--- tests/unit/shortcuts/actions/test_catalogue_projection.lua

--- ==============================================================================
--- MODULE: Action Catalogue Projection Tests
--- DESCRIPTION:
--- What a Lua driver receives from the shared catalogue: only the entries that
--- name it, tables of its own, its extras, and a refusal of anything that would
--- replace shared data. The shared data is a fixture, so the expected catalogue
--- is stated here rather than derived from the module.
--- ==============================================================================

local helpers = require("tests.helpers")

local DATA = "shortcuts.engine.actions.catalogue_data"

local function fixture()
	return {
		sg_items = {
			{ kind = "heading", id = "h_mac", platforms = { "hs" } },
			{ kind = "action", id = "both", level = 2, platforms = { "hs", "linux" } },
			{ kind = "action", id = "pc_only", platforms = { "linux" } },
		},
		ax_items = {
			{ id = "axis_mac", platforms = { "hs" } },
			{ id = "axis_both", platforms = { "linux", "hs" } },
		},
		actions = {
			both = { family = "f", label_key = "k.both", parameter = "url", confirm = true,
				platforms = { "hs", "linux" }, requires = { linux = { "xdotool", "wmctrl" } }, note = "private" },
			mac = { family = "g", label_key = "k.mac", platforms = { "hs" } },
		},
	}
end

--- Runs `body` with a freshly loaded projection over the fixture data.
local function with_catalogue(body)
	local saved = package.loaded[DATA]
	local data = fixture()
	package.loaded[DATA] = data
	local ok, err = pcall(function()
		body(helpers.fresh_module("shortcuts.engine.actions.catalogue"), data)
	end)
	package.loaded[DATA] = saved
	if not ok then error(err, 0) end
end

helpers.describe("action catalogue projection", function()

	helpers.it("catalogue-projection: linux keeps only the entries naming it", function()
		with_catalogue(function(Catalogue)
			local result = Catalogue.for_platform("linux")
			helpers.assert_eq(result.platform, "linux")
			helpers.assert_eq(result.sg_items, {
				{ kind = "action", id = "both", level = 2 },
				{ kind = "action", id = "pc_only" },
			})
			helpers.assert_eq(result.ax_items, { "axis_both" })
			helpers.assert_eq(result.actions, {
				both = { family = "f", label_key = "k.both", parameter = "url", confirm = true,
					requires = { "xdotool", "wmctrl" } },
			})
		end)
	end)

	helpers.it("catalogue-projection: macOS keeps its own entries and no foreign requirement", function()
		with_catalogue(function(Catalogue)
			local result = Catalogue.for_platform("hs")
			helpers.assert_eq(result.platform, "hs")
			helpers.assert_eq(result.sg_items, {
				{ kind = "heading", id = "h_mac" },
				{ kind = "action", id = "both", level = 2 },
			})
			helpers.assert_eq(result.ax_items, { "axis_mac", "axis_both" })
			helpers.assert_eq(result.actions.both.requires, nil)
			helpers.assert_eq(result.actions.mac, { family = "g", label_key = "k.mac" })
		end)
	end)

	helpers.it("catalogue-projection: editing a catalogue never edits the shared data", function()
		with_catalogue(function(Catalogue, data)
			local result = Catalogue.for_platform("linux")
			result.sg_items[1].level = 99
			result.actions.both.requires[1] = "changed"
			result.actions.both.family = "changed"
			helpers.assert_eq(data.sg_items[2].level, 2)
			helpers.assert_eq(data.actions.both.requires.linux[1], "xdotool")
			helpers.assert_eq(data.actions.both.family, "f")
			local again = Catalogue.for_platform("linux")
			helpers.assert_eq(again.actions.both.requires, { "xdotool", "wmctrl" })
		end)
	end)

	helpers.it("catalogue-projection: a driver extra is added beside the shared fields", function()
		with_catalogue(function(Catalogue)
			local aliases = { old = "both" }
			local result = Catalogue.for_platform("hs", { aliases = aliases })
			helpers.assert_eq(result.aliases, aliases)
			helpers.assert_eq(result.ax_items, { "axis_mac", "axis_both" })
		end)
	end)

end)

helpers.describe("action catalogue projection refusals", function()

	helpers.it("catalogue-projection: an extra may not replace a shared field", function()
		with_catalogue(function(Catalogue)
			for _, field in ipairs({ "platform", "sg_items", "ax_items", "actions" }) do
				local ok, err = pcall(function()
					local result = Catalogue.for_platform("linux", { [field] = {} })
					return result
				end)
				helpers.assert_eq(ok, false, field)
				helpers.assert_contains(err, "a driver extra may not replace " .. field)
				helpers.assert_contains(err, "test_catalogue_projection", "blamed on the caller")
			end
		end)
	end)

	helpers.it("catalogue-projection: an unknown driver is refused at the caller", function()
		with_catalogue(function(Catalogue)
			for _, driver in ipairs({ "windows", "macos" }) do
				local ok, err = pcall(function()
					local result = Catalogue.for_platform(driver)
					return result
				end)
				helpers.assert_eq(ok, false, driver)
				helpers.assert_contains(err, "unknown driver " .. driver)
				helpers.assert_contains(err, "test_catalogue_projection", "blamed on the caller")
			end
		end)
	end)

end)
