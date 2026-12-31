--- common/tests/lua/layouts/emulation/emulation_switch_contract.lua

--- ==============================================================================
--- MODULE: Emulated Layout Switch Contract
--- DESCRIPTION:
--- Replays emulation_switch_vectors.json through layouts/engine/emulation/
--- switch.lua, then pins what one press does: the menu's own write, one reload,
--- one notice that names the new layout, and nothing written when the layout is
--- already in force, when there is none to go to or when the write is refused.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.emulation.switch"
local Json = require("core.text.engine.json")
local FileHead = require("core.fs.engine.file_head")
local Recents = require("layouts.engine.emulation.recents")

local function vectors(helpers)
	local path = helpers.driver_root() .. "/../common/tests/corpus/layouts/emulation_switch_vectors.json"
	return Json.decode(assert(FileHead.read(path)))
end

local function vector_cases(helpers)
	helpers.it("changes to the layout every shared case expects", function()
		local Switch, shared = require(MODULE), vectors(helpers)
		helpers.assert_eq(#shared.targets > 0, true)
		for _, case in ipairs(shared.targets) do
			local choice, reason = Switch.target(case.request,
				{ catalogue = shared.catalogue, current = case.current, recents = case.recents }, case.id)
			helpers.assert_eq(choice and choice.value, case.expected, case.name)
			helpers.assert_eq(reason, case.reason, case.name)
		end
	end)

	helpers.it("records the layout left as every shared case expects", function()
		local shared = vectors(helpers)
		helpers.assert_eq(#shared.replacing > 0, true)
		for _, case in ipairs(shared.replacing) do
			helpers.assert_eq(table.concat(Recents.replacing(case.recents, case.current, case.choice), " "),
				table.concat(case.expected, " "), case.name)
		end
	end)

	helpers.it("refuses a request it does not know and a layout missing from its own menu", function()
		local Switch, shared = require(MODULE), vectors(helpers)
		local state = { catalogue = shared.catalogue, current = "none", recents = {} }
		local ran, detail = pcall(Switch.target, "sideways", state)
		helpers.assert_eq(ran, false)
		helpers.assert_contains(tostring(detail), "sideways")
		ran, detail = pcall(Switch.target, "next", { catalogue = shared.catalogue, current = "gone", recents = { "bepo" } })
		helpers.assert_eq(ran, false)
		helpers.assert_contains(tostring(detail), "gone")
	end)
end

--- Runs a case over an installed switch whose driver is a journal.
--- @param helpers table The driver's test helpers.
--- @param changes table|nil Port answers to replace: settings, choose, reload.
--- @param body function body(Switch, journal)
local function with_switch(helpers, changes, body)
	changes = changes or {}
	local Switch, journal = require(MODULE), {}
	local function log(text) journal[#journal + 1] = text end
	Switch._reset_for_test()
	Switch.install({
		settings = function() return changes.settings or { id = "bepo", recents = { "bepo", "ergol" } } end,
		registry = { snapshot = function()
			return { index = { layouts = { { id = "bepo", name = "Bépo" }, { id = "ergol", name = "Ergo-L" },
				{ id = "far", name = "Far", distribution = "download" } } }, installed = {} }
		end },
		read = FileHead.read, shared = require("core.fs.engine.paths").shared,
		translate = function(key) return key end,
		choose = function(id) log("choose " .. id) return changes.choose == nil and true or changes.choose end,
		emulation = { reload_if_started = function()
			log("reload")
			if changes.reload == nil then return true end
			return changes.reload
		end },
		redraw = function() log("redraw") end,
		notify = function(text, level) log(level .. ": " .. text) end,
	})
	local ran, detail = pcall(body, Switch, journal)
	Switch._reset_for_test()
	if not ran then error(detail, 0) end
end

local function press_cases(helpers)
	helpers.it("writes, reloads, then names the new layout once", function()
		with_switch(helpers, nil, function(Switch, journal)
			helpers.assert_eq(Switch.run("next"), true)
			helpers.assert_eq(#journal, 4)
			helpers.assert_eq(table.concat(journal, " | ", 1, 3), "choose ergol | reload | redraw")
			helpers.assert_contains(journal[4], "info: ")
			helpers.assert_contains(journal[4], "Ergo-L")
		end)
	end)

	helpers.it("says the layout in force again without writing it", function()
		with_switch(helpers, nil, function(Switch, journal)
			helpers.assert_eq(Switch.run("given", "bepo"), true)
			helpers.assert_eq(#journal, 1)
			helpers.assert_contains(journal[1], "Bépo")
		end)
	end)

	helpers.it("says why nothing changed", function()
		with_switch(helpers, { settings = { id = nil, recents = {} } }, function(Switch, journal)
			helpers.assert_eq(Switch.run("next"), false)
			helpers.assert_eq(Switch.run("given", "far"), false)
			helpers.assert_eq(table.concat(journal, " | "),
				"warning: notify.emulated_layout_alone | warning: notify.emulated_layout_absent")
		end)
	end)

	helpers.it("keeps the layout in force when the choice cannot be saved", function()
		with_switch(helpers, { choose = false }, function(Switch, journal)
			helpers.assert_eq(Switch.run("next"), false)
			helpers.assert_eq(table.concat(journal, " | "), "choose ergol | error: menu.layout.emulation_not_saved")
		end)
	end)

	helpers.it("says that the new layout cannot be emulated", function()
		with_switch(helpers, { reload = false }, function(Switch, journal)
			helpers.assert_eq(Switch.run("last"), false)
			helpers.assert_contains(journal[#journal], "error: ")
			helpers.assert_contains(journal[#journal], "Ergo-L")
			helpers.assert_contains(journal[#journal], "menu.layout.emulation_failed")
		end)
	end)

	helpers.it("offers a binding the layouts that can be emulated now, None first", function()
		with_switch(helpers, nil, function(Switch)
			local ids = {}
			for index, choice in ipairs(Switch.choices()) do ids[index] = choice.value end
			helpers.assert_eq({ ids[1], ids[2], #ids }, { "none", "ergopti", 5 }, "both built-in ones follow None")
			helpers.assert_eq({ ids[4], ids[5] }, { "bepo", "ergol" }, "one to download first is not offered")
		end)
	end)

	helpers.it("refuses a missing port, and to run without them", function()
		with_switch(helpers, nil, function(Switch)
			local ran, detail = pcall(Switch.install, { settings = function() end })
			helpers.assert_eq(ran, false)
			helpers.assert_contains(tostring(detail), "choose")
			local ports = {}
			for _, name in ipairs({ "settings", "choose", "read", "shared", "translate", "redraw", "notify" }) do
				ports[name] = function() end
			end
			for _, registry in ipairs({ false, {}, { snapshot = function() end } }) do
				ports.registry = registry or nil
				ran, detail = pcall(Switch.install, ports)
				helpers.assert_eq(ran, false)
				helpers.assert_contains(tostring(detail), registry and registry.snapshot and "emulation" or "needs its ")
			end
			Switch._reset_for_test()
			ran, detail = pcall(Switch.run, "next")
			helpers.assert_eq(ran, false)
			helpers.assert_contains(tostring(detail), "not installed")
		end)
	end)
end

--- Registers the contract in a driver's suite.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("emulated layout switch: shared cases", function() vector_cases(helpers) end)
	helpers.describe("emulated layout switch: one press", function() press_cases(helpers) end)
end

return M
