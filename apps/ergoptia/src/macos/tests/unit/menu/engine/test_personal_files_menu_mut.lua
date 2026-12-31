--- tests/unit/menu/engine/test_personal_files_menu_mut.lua

--- ==============================================================================
--- MODULE: Personal File Menu Policy Behaviour
--- DESCRIPTION:
--- The commands and state getters handed to the renderer, what each click does
--- with the native ports, and which rows are closed when a source is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys")
local Files = require("menu.engine.personal_files")

local IDS = { "personal_file_delay", "personal_file_priority", "personal_file_color", "personal_file_tooltip" }

--- A renderer double: records each build and answers one row per declared id.
local function manifest_double()
	local double = { builds = {}, arrays = {
		personal_file_controls = { { id = "personal_file_delay" }, { id = "personal_file_priority" },
			{ id = "personal_file_color" }, { id = "personal_file_tooltip" }, { id = "other" } },
		hotstring_category_menu = {
			{ id = "hotstring_category_enable_all", i18n = "k.enable" },
			{ id = "hotstring_category_disable_all", i18n = "k.disable" },
			{ id = "another", i18n = "k.other" },
		},
	} }
	function double.build(key, group, a, b, options)
		double.builds[#double.builds + 1] = { key = key, group = group, a = a, b = b, options = options }
		if key == "personal_file_controls" then
			local rows = {}
			for index, item in ipairs(double.arrays.personal_file_controls) do
				rows[index] = { title = item.id, fn = function() end }
			end
			return rows
		end
		return { { title = "U:" .. key } }
	end
	function double.get_array(name) return double.arrays[name] end
	return double
end

--- Ports over a mutable state; records every native call in order.
local function ports_double()
	local state = { current = true, unavailable = {}, enabled = true, tooltip = false, calls = {}, answer = true }
	local function record(name)
		return function(value)
			state.calls[#state.calls + 1] = { name, value }
			if state.raise then error("native") end
			return state.answer
		end
	end
	local manifest = manifest_double()
	state.manifest = manifest
	state.ports = {
		manifest = manifest,
		current = function() return state.current end,
		available = function(field)
			assert(type(field) == "string", "availability is asked for a named field only")
			return not state.unavailable[field]
		end,
		enabled = function() return state.enabled end,
		tooltip_enabled = function() return state.tooltip end,
		enable = record("enable"), edit = record("edit"), tooltip = record("tooltip"),
		changed = function() state.calls[#state.calls + 1] = { "changed" } end,
		metadata_reason = function() return "REASON" end,
	}
	return state
end

local function command(state, id)
	return state.manifest.builds[1].options.commands[id]
end





-- =============================
-- =============================
-- ======= 1/ Build ============
-- =============================
-- =============================

helpers.describe("personal file menu: build", function()
	helpers.it("renders the declared controls with their commands and getters", function()
		local state = ports_double()
		local rows = Files.build(state.ports)
		local build = state.manifest.builds[1]
		helpers.assert_eq({ build.key, build.group, build.a, build.b }, { "personal_file_controls", "Hotstrings" })
		helpers.assert_eq(#state.manifest.builds, 1)
		helpers.assert_eq(#rows, 5)
		local getters = build.options.state_getters
		helpers.assert_eq(getters.personal_file_owner_ready(), true)
		helpers.assert_true(getters[Keys.COMMAND.PERSONAL_FILE_ENABLED] == state.ports.enabled)
		helpers.assert_true(getters[Keys.COMMAND.PERSONAL_FILE_TOOLTIP] == state.ports.tooltip_enabled)
		state.current = false
		helpers.assert_eq(getters.personal_file_owner_ready(), false)
		state.current = 1
		helpers.assert_eq(getters.personal_file_owner_ready(), false)
	end)

	helpers.it("routes each command to its native owner with its argument", function()
		local state = ports_double()
		Files.build(state.ports)
		local expected = {
			personal_file_enabled = { "enable", false },
			personal_file_delay = { "edit", "delay" },
			personal_file_priority = { "edit", "priority" },
			personal_file_color = { "edit", "color" },
			personal_file_tooltip = { "tooltip", true },
		}
		for id, call in pairs(expected) do
			state.calls = {}
			helpers.assert_eq(command(state, id)(), true, id)
			helpers.assert_eq(state.calls, { call, { "changed" } }, id)
		end
		state.enabled, state.tooltip, state.calls = false, true, {}
		command(state, "personal_file_enabled")()
		command(state, "personal_file_tooltip")()
		helpers.assert_eq(state.calls, { { "enable", true }, { "changed" }, { "tooltip", false }, { "changed" } })
	end)

	helpers.it("refuses a command without a redraw when the native owner refuses", function()
		for _, answer in ipairs({ false, "yes", 1 }) do
			local state = ports_double()
			Files.build(state.ports)
			state.answer = answer
			helpers.assert_eq(command(state, "personal_file_delay")(), false)
			helpers.assert_eq(state.calls, { { "edit", "delay" } })
		end
		local state = ports_double()
		Files.build(state.ports)
		state.raise = true
		helpers.assert_eq(command(state, "personal_file_color")(), false)
		helpers.assert_eq(state.calls, { { "edit", "color" } })
	end)

	helpers.it("does not reach the native owner when the source or field is not ready", function()
		local state = ports_double()
		Files.build(state.ports)
		state.unavailable.delay = true
		helpers.assert_eq(command(state, "personal_file_delay")(), false)
		state.unavailable = { priority = true, color = true, show_tooltip = true }
		helpers.assert_eq(command(state, "personal_file_priority")(), false)
		helpers.assert_eq(command(state, "personal_file_color")(), false)
		helpers.assert_eq(command(state, "personal_file_tooltip")(), false)
		helpers.assert_eq(state.calls, {})
		helpers.assert_eq(command(state, "personal_file_delay")(), true, "other fields stay live")
		helpers.assert_eq(command(state, "personal_file_enabled")(), true, "enable needs no field")
		state.current, state.calls = false, {}
		for _, id in ipairs({ "personal_file_enabled", "personal_file_delay" }) do
			helpers.assert_eq(command(state, id)(), false)
		end
		helpers.assert_eq(state.calls, {})
	end)
end)

helpers.describe("personal file menu: build", function()
	helpers.it("greys only the blocked field rows with their reason", function()
		local state = ports_double()
		state.unavailable = { delay = true, color = true }
		local rows = Files.build(state.ports)
		helpers.assert_eq(rows[1].title, "personal_file_delay — REASON")
		helpers.assert_eq(rows[1].disabled, true)
		helpers.assert_nil(rows[1].fn)
		helpers.assert_eq(rows[3].title, "personal_file_color — REASON")
		helpers.assert_eq(rows[3].disabled, true)
		for _, index in ipairs({ 2, 4, 5 }) do
			helpers.assert_nil(rows[index].disabled)
			helpers.assert_not_nil(rows[index].fn)
		end
		helpers.assert_eq(rows[2].title, "personal_file_priority")
		helpers.assert_eq(#rows, 5)
		state = ports_double()
		state.unavailable = { priority = true, show_tooltip = true }
		rows = Files.build(state.ports)
		helpers.assert_eq(rows[2].title, "personal_file_priority — REASON")
		helpers.assert_eq(rows[4].title, "personal_file_tooltip — REASON")
		helpers.assert_eq(rows[1].title, "personal_file_delay")
	end)

	helpers.it("appends the unavailable diagnostic instead of greying when the source is gone", function()
		local state = ports_double()
		state.current = false
		state.unavailable = { delay = true }
		local rows = Files.build(state.ports)
		helpers.assert_eq(rows[1].title, "personal_file_delay")
		helpers.assert_nil(rows[1].disabled)
		helpers.assert_eq(#rows, 6)
		helpers.assert_eq(rows[6].title, "U:personal_file_unavailable")
		helpers.assert_eq(state.manifest.builds[2].key, "personal_file_unavailable")
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Diagnostics ============
-- ===================================
-- ===================================

helpers.describe("personal file menu: diagnostics", function()

	helpers.it("builds each disabled diagnostic with refusing owners", function()
		for _, case in ipairs({
			{ Files.unavailable, "personal_file_unavailable", "personal_file_owner_ready" },
			{ Files.directory_unavailable, "personal_directory_unavailable", "personal_directory_ready" },
		}) do
			local manifest = manifest_double()
			local rows = case[1](manifest)
			local build = manifest.builds[1]
			helpers.assert_eq(rows, { { title = "U:" .. case[2] } })
			helpers.assert_eq({ build.key, build.group, build.a, build.b }, { case[2], "Hotstrings" })
			helpers.assert_eq(build.options.commands[case[2]](), false)
			helpers.assert_eq(build.options.state_getters[case[3]](), false)
		end
	end)

	local function category_rows()
		local function fn() end
		return {
			{ title = "T:k.enable", fn = fn }, { title = "T:k.disable", fn = fn },
			{ title = "T:k.other", fn = fn }, { title = "Keep", fn = fn },
		}
	end

	local function ports(fields)
		local base = { manifest = manifest_double(), translate = function(key) return "T:" .. key end }
		for key, value in pairs(fields) do base[key] = value end
		return base
	end

	helpers.it("closes only the two scope commands when ownership refuses", function()
		for _, fields in ipairs({ { readonly = true }, { current = function() return false end },
			{ readonly = true, current = function() return true end }, { current = function() return 1 end } }) do
			local rows = category_rows()
			local same = Files.apply_category_admission(rows, ports(fields))
			helpers.assert_true(same == rows)
			helpers.assert_eq({ rows[1].disabled, rows[2].disabled }, { true, true })
			helpers.assert_nil(rows[1].fn)
			helpers.assert_nil(rows[2].fn)
			helpers.assert_nil(rows[3].disabled)
			helpers.assert_not_nil(rows[3].fn)
			helpers.assert_not_nil(rows[4].fn)
		end
	end)

	helpers.it("leaves every row when the source is admitted or unguarded", function()
		for _, fields in ipairs({ {}, { current = function() return true end }, { readonly = false } }) do
			local rows = category_rows()
			local same = Files.apply_category_admission(rows, ports(fields))
			helpers.assert_true(same == rows)
			for _, row in ipairs(rows) do
				helpers.assert_nil(row.disabled)
				helpers.assert_not_nil(row.fn)
			end
		end
	end)
end)
