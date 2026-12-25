--- tests/unit/ai/ui/menu/panels_small/test_trigger_panel_privacy.lua

--- ==============================================================================
--- MODULE: Trigger Panel Privacy Rows Behaviour
--- DESCRIPTION:
--- Each fact the two field filters prove before offering a click, broken one at
--- a time, and the guarded transaction an admitted click publishes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu.panels_small_fixture")

local URL = {
	row = "menu.llm.disable_url_bars", key = "llm_url_bar_filter_enabled",
	fn = "set_llm_url_bar_filter_enabled", path = "llm.trigger.url_bar_filter_enabled",
}
local SECURE = {
	row = "menu.llm.disable_password_fields", key = "llm_secure_field_filter_enabled",
	fn = "set_llm_secure_field_filter_enabled", path = "llm.trigger.secure_filter_enabled",
}

local function build(world, overrides)
	return world.panel("trigger").build(world.ctx(overrides))
end

local function row_of(rows, filter)
	return assert(Fixture.row(rows, filter.row), filter.row .. " is absent")
end

local function greyed(row)
	return row.disabled == true and row.fn == nil
end

local BROKEN = {
	{ "a menu that does not say it is enabled", function(_, ctx) ctx.is_disabled = "unknown" end },
	{ "a blocked engine", function(world) world.core.blocked = true end },
	{ "an engine that does not say it is free", function(world) world.core.blocked = "unknown" end },
	{ "a pending settings recovery", function(world) world.idle = false end },
	{ "an absent runtime owner", function(world) world.runtime[URL.key] = false end },
	{ "a foreign runtime owner", function(world) world.runtime[URL.key] = { owner = {} } end },
	{ "a runtime holding another value", function(world) world.runtime[URL.key] = { value = true } end },
	{ "an engine with another master", function(world) world.core.enabled = false end },
	{ "an engine with another backend", function(world) world.core.backend = "mlx" end },
	{ "a file that changed under the view", function(world) world.view_content = "bytes-2" end },
	{ "a saved filter that differs", function(world) world.canonical[URL.key] = true end },
	{ "a saved master that differs", function(world) world.canonical.llm_enabled = false end },
	{ "a saved backend that differs", function(world) world.canonical.llm_backend = "mlx" end },
}

local RETIRED = {
	{ "the file was rewritten", function(world) world.content = "bytes-2" end },
	{ "the engine was replaced", function(world) world.core.generation = 6 end },
	{ "the value already flipped", function(world) world.set(URL.key, true) end },
	{ "the filter became unavailable", function(world) world.idle = false end },
}

helpers.describe("trigger panel field filters", function()
	for _, filter in ipairs({ URL, SECURE }) do
		helpers.it("publishes " .. filter.key .. " under a guard on the rendered source", function()
			Fixture.run(function(world)
				local value = world.state[filter.key]
				local row = row_of(build(world), filter)
				helpers.assert_eq(row.checked, value)
				helpers.assert_eq(row.disabled, nil)
				helpers.assert_eq(row.fn(), "committed")
				helpers.assert_eq(#world.transactions, 1)
				local options = world.transactions[1]
				helpers.assert_eq(world.guards[options.publication_guard],
					{ path = Fixture.CONFIG_PATH, content = "bytes-1" })
				options.publication_guard = nil
				helpers.assert_eq(options, {
					key = filter.key, value = not value, runtime_fn = filter.fn, publish_setting = false,
				})
				helpers.assert_eq(world.log, {})
			end)
		end)

		helpers.it("reads an unsaved " .. filter.key .. " as its own manifest default", function()
			Fixture.run(function(world)
				world.state[filter.key] = world.manifest_defaults[filter.path]
				world.canonical[filter.key] = nil
				helpers.assert_eq(row_of(build(world), filter).disabled, nil)
				world.state[filter.key] = not world.manifest_defaults[filter.path]
				helpers.assert_eq(greyed(row_of(build(world), filter)), true)
			end)
		end)
	end

end)

helpers.describe("trigger panel unprovable filters", function()
	for _, case in ipairs(BROKEN) do
		helpers.it("greys the URL filter for " .. case[1], function()
			Fixture.run(function(world)
				local ctx = world.ctx()
				case[2](world, ctx)
				local rows = world.panel("trigger").build(ctx)
				helpers.assert_eq(greyed(row_of(rows, URL)), true)
				helpers.assert_eq(world.log, {})
			end)
		end)
	end

	helpers.it("greys both filters, without a warning, when the file cannot be read", function()
		Fixture.run(function(world)
			world.on_view = function(_, _, content) return nil, content end
			local rows = build(world)
			helpers.assert_eq(greyed(row_of(rows, URL)), true)
			helpers.assert_eq(greyed(row_of(rows, SECURE)), true)
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("greys and warns when the pause owner is missing", function()
		Fixture.run(function(world)
			local ctx = world.ctx()
			ctx.is_paused = nil
			local rows = world.panel("trigger").build(ctx)
			helpers.assert_eq(greyed(row_of(rows, URL)), true)
			helpers.assert_eq(greyed(row_of(rows, SECURE)), true)
			helpers.assert_eq(#world.log, 2)
			helpers.assert_true(world.log[1]:find("warn menu_llm.trigger_panel: Privacy row source is unavailable: ", 1, true) == 1)
		end)
	end)

	helpers.it("stays usable while paused, reading the file with outdated entries tolerated", function()
		Fixture.run(function(world)
			world.paused = true
			local row = row_of(build(world), URL)
			helpers.assert_eq(row.disabled, nil)
			helpers.assert_eq(world.view_tolerates, { true, true })
			helpers.assert_eq(row.fn(), "committed")
		end)
	end)

	helpers.it("accepts a sparse file at the shipped master and no saved backend", function()
		Fixture.run(function(world)
			world.canonical.llm_backend = nil
			world.canonical.llm_enabled = nil
			world.defaults.llm_enabled = true
			helpers.assert_eq(row_of(build(world), URL).disabled, nil)
			world.defaults.llm_enabled = false
			helpers.assert_eq(greyed(row_of(build(world), URL)), true)
		end)
	end)

end)

helpers.describe("trigger panel retired filter clicks", function()
	helpers.it("counts the runtime generation into the revision", function()
		Fixture.run(function(world)
			world.core.generation = 1
			world.runtime_generation = 4
			local row = row_of(build(world), URL)
			helpers.assert_eq(row.disabled, nil)
			world.runtime_generation = 5
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	for _, case in ipairs(RETIRED) do
		helpers.it("refuses a held URL click after " .. case[1], function()
			Fixture.run(function(world)
				local row = row_of(build(world), URL)
				case[2](world)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(world.transactions, {})
			end)
		end)
	end
end)
