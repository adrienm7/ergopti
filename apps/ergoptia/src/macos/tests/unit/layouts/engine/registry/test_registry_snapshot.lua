--- tests/unit/layouts/engine/registry/test_registry_snapshot.lua

--- ==============================================================================
--- MODULE: Layout Registry: What the Menu and the Manager Show (macOS)
--- DESCRIPTION:
--- The menu's picker and the layout manager's page over an in-memory Mac: which
--- layouts are listed, which one types now by its identifiers before its names,
--- when that is ambiguous, and what is shown while a file cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.registry_fixture")

--- Records layouts as installed, with their files.
--- @param mac table
--- @param entries table { { id, name, keyboard_name } }
local function record(mac, entries)
	local layouts = {}
	for _, item in ipairs(entries) do
		layouts[item[1]] = Fixture.entry(mac.text, { id = item[1], name = item[2], keyboard_name = item[3] or 0,
			file = item[1] .. "/" .. item[1] .. ".keylayout" })
		mac.files[Fixture.INSTALLED .. item[1] .. ".keylayout"] = mac.text
	end
	mac.files[Fixture.RECORD] = Json.encode({ schema_version = 1, layouts = layouts })
end

local INSTALLED = { { "bepo", "Zed", "Bepo Keys" }, { "azerty", "Alpha", "Azerty Keys" }, { "colemak", "Mid", "Colemak Keys" } }

local function picker_cases()
	helpers.it("lists the installed layouts by name and the selected one", function()
		Fixture.run({}, function(registry, deps, mac)
			record(mac, INSTALLED)
			mac.active = { { id = "Azerty Keys", selected = false }, { id = "Bepo Keys", selected = true }, { id = "ABC", selected = true } }
			local picker = registry.picker(deps)
			local names = {}
			for index, entry in ipairs(picker.layouts) do names[index] = entry.name end
			helpers.assert_eq(names, { "Alpha", "Mid", "Zed" })
			helpers.assert_eq(picker.active, "bepo")
			mac.files[Fixture.INSTALLED .. "bepo.keylayout"] = nil
			picker = registry.picker(deps)
			helpers.assert_eq({ #picker.layouts, picker.active }, { 2, "" }, "a layout whose file is gone is not offered")
			record(mac, { { "older", "Older", false } })
			helpers.assert_eq(#registry.picker(deps).layouts, 1, "a record of a version without keyboard names")
		end)
	end)

	helpers.it("lists nothing, with an error, from an unreadable record, and no active one from an unreadable list", function()
		Fixture.run({}, function(registry, deps, mac, lines)
			record(mac, INSTALLED)
			for _, active in ipairs({ function() error("TIS refused") end, function() return 0 end }) do
				deps.active_sources = active
				local picker = registry.picker(deps)
				helpers.assert_eq({ #picker.layouts, picker.active }, { 3, "" })
			end
			mac.files[Fixture.RECORD] = "{"
			helpers.assert_eq(registry.picker(deps), { layouts = {}, active = "" })
			helpers.assert_eq(Scope.count(lines, "error"), 1)
		end)
	end)
end

local function page_cases()
	helpers.it("shows the shipped index, then the refreshed one", function()
		Fixture.run({ shipped = true }, function(registry, deps, mac)
			local snapshot = registry.snapshot(deps)
			helpers.assert_eq({ snapshot.source, snapshot.index.layouts[1].id, snapshot.platform, snapshot.active }, { "bundled", "shipped", "macos", "" })
			helpers.assert_eq({ snapshot.installed, snapshot.provided, snapshot.busy, snapshot.record_error }, { {}, {} })
			helpers.assert_eq(snapshot.capabilities, { install_system = { scope = "none",
				reason = "layout_manager.reason_system_install_macos" }, add_source = { scope = "all" } })
			local outcome
			helpers.assert_eq(registry.refresh(function(value) outcome = value end, deps), true)
			helpers.assert_eq(outcome.source, "network")
			mac.provided = { ["Demo Keyboard"] = true }
			snapshot = registry.snapshot(deps)
			helpers.assert_eq({ snapshot.source, snapshot.index.layouts[1].id }, { "network", "demo" })
			helpers.assert_eq(snapshot.provided, { demo = "bundle" })
			mac.provided = nil
			helpers.assert_eq(registry.snapshot(deps).provided, {})
			mac.served = {}
			registry.refresh(nil, deps)
			helpers.assert_eq(registry.snapshot(deps).error.detail, "could not connect")
			registry._reset()
			helpers.assert_eq(registry.snapshot(deps).source, "bundled")
		end)
	end)

	helpers.it("shows no source for an index nothing gives", function()
		Fixture.run({}, function(registry, deps)
			local snapshot = registry.snapshot(deps)
			helpers.assert_eq({ snapshot.index, snapshot.source ~= "bundled" }, { nil, true })
		end)
	end)

	helpers.it("shows the installed layouts whose file is there, and why the record is unusable", function()
		Fixture.run({ shipped = true }, function(registry, deps, mac, lines)
			record(mac, INSTALLED)
			mac.files[Fixture.INSTALLED .. "bepo.keylayout"] = nil
			local installed = registry.snapshot(deps).installed
			helpers.assert_eq({ installed.azerty.name, installed.colemak.name, installed.bepo }, { "Alpha", "Mid", nil })
			mac.files[Fixture.RECORD] = "{"
			local snapshot = registry.snapshot(deps)
			helpers.assert_eq({ snapshot.installed, type(snapshot.record_error) }, { {}, "string" })
			helpers.assert_eq(Scope.count(lines, "error"), 1)
		end)
	end)
end

--- The selected source records, then the active layout, or false for an ambiguous one.
local ACTIVE = {
	{ { { id = "Bepo Keys", selected = true } }, "bepo" },
	{ { { id = "x", name = "Bepo Keys", selected = true } }, "bepo" },
	{ { { id = "x", name = "Zed", selected = true } }, "bepo" },
	{ { { id = "Zed", name = "x", selected = true } }, "bepo" },
	{ { { id = "Zed", name = "Alpha", selected = true } }, false },
	{ { { id = "Zed", name = "Zed", selected = true } }, "bepo" },
	{ { { id = "Bepo Keys", name = "Alpha", selected = true } }, "bepo" },
	{ { { id = "x", name = "Azerty Keys", selected = true } }, "azerty" },
	{ { { id = "Bepo Keys", selected = false } }, "" },
	{ { { id = "ABC", name = "ABC", selected = true } }, "" },
	{ { { id = "Bepo Keys", selected = true }, { id = "Azerty Keys", selected = true } }, false },
	{ { { id = "Bepo Keys", selected = true }, { id = "x", name = "Zed", selected = true } }, "bepo" },
	{ { { id = "Bepo Keys", selected = true }, { id = "ABC", selected = true } }, "bepo" },
	{ { { id = "Shared Keys", selected = true } }, false },
	{ { { id = "x", name = "Shared", selected = true } }, false },
	{ { { id = "Shared Keys", selected = true }, { id = "Bepo Keys", selected = true } }, false },
	{ { { id = "x", name = "Ergopti v2.2.2", selected = true } }, "plus" },
	{ { { id = "x", name = "", selected = true } }, "" },
}

local function active_cases()
	helpers.it("names the layout typing now by its identifier, then its names, never by guess", function()
		Fixture.run({ shipped = true }, function(registry, deps, mac)
			local entries = { { "one", "Shared", "Shared Keys" }, { "two", "Shared", "Shared Keys" },
				{ "plus", "Sample", "Ergopti_v2_2_2" }, { "blank", "", "Blank Keys" } }
			for _, entry in ipairs(INSTALLED) do entries[#entries + 1] = entry end
			record(mac, entries)
			for index, case in ipairs(ACTIVE) do
				mac.active = case[1]
				local snapshot = registry.snapshot(deps)
				helpers.assert_eq({ snapshot.active, snapshot.active_error },
					{ case[2] or "", case[2] == false and "ambiguous_input_source" or nil }, "case " .. index)
			end
			for _, active in ipairs({ function() error("TIS refused") end, function() return 0 end }) do
				deps.active_sources = active
				helpers.assert_eq(registry.snapshot(deps).active, "")
			end
		end)
	end)

	helpers.it("recognizes an installed layout the catalogue lists too", function()
		Fixture.run({ installed = true }, function(registry, deps, mac)
			registry.refresh(nil, deps)
			for _, source in ipairs({ { id = "Demo Keyboard" }, { id = "x", name = "Demo" } }) do
				source.selected = true
				mac.active = { source }
				local snapshot = registry.snapshot(deps)
				helpers.assert_eq({ snapshot.active, snapshot.active_error }, { "demo" })
			end
		end)
	end)

	helpers.it("recognizes a layout of the catalogue that is not recorded as installed", function()
		Fixture.run({ shipped = true }, function(registry, deps, mac)
			for _, source in ipairs({ { id = "Shipped Keyboard" }, { id = "x", name = "Shipped" } }) do
				source.selected = true
				mac.active = { source }
				helpers.assert_eq(registry.snapshot(deps).active, "shipped")
			end
		end)
	end)
end

helpers.describe("layout registry (macOS): the menu's picker", picker_cases)
helpers.describe("layout registry (macOS): the manager's page", page_cases)
helpers.describe("layout registry (macOS): the layout typing now", active_cases)
