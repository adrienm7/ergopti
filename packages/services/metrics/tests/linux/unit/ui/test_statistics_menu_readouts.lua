--- tests/unit/metrics/ui/test_statistics_menu_readouts.lua

--- ==============================================================================
--- MODULE: Statistics Submenu Readouts (Linux)
--- DESCRIPTION:
--- The excluded applications, migration progress and unmeasured metrics rows of
--- the statistics submenu, and a submenu whose description changes under it.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Menu = require("tests.support.metrics.menu_world")
local I18n = require("core.i18n.engine.i18n")

H.describe("statistics submenu excluded applications", function()
	H.it("counts and lists them while collecting (menu-excluded)", function()
		Menu.with({ apps = { "kate", "gimp" } }, function(menu)
			H.assert_true(menu.row("2 applications") ~= nil)
			H.assert_true(menu.row("kate") ~= nil)
			H.assert_true(menu.row("gimp") ~= nil)
		end)
		Menu.with({ apps = { "kate" }, keystats = { is_enabled = false } }, function(menu)
			H.assert_eq(menu.row("1 application").disabled, true, "grayed with the category")
		end)
	end)

	H.it("adds the last or a typed application and rebuilds (menu-excluded-add)", function()
		Menu.with({ apps = { "kate" }, last_app = "gimp", typed = "  vlc " }, function(menu)
			menu.row("gimp").fn()
			H.assert_eq(menu.calls, { { "apps", { "kate", "gimp" } } })
			H.assert_eq(menu.changes(), 1)
			local add = menu.row(I18n.get("app_picker.add_another_app"))
			add.fn()
			H.assert_eq(menu.calls[2], { "apps", { "kate", "vlc" } })
			H.assert_eq(menu.prompt.title, I18n.get("menu.metrics.exclude_apps"))
			H.assert_eq(menu.prompt.text, "plain:" .. I18n.get("app_picker.search_placeholder"))
			H.assert_eq({ menu.prompt.initial, menu.prompt.hidden }, { "", false })
			H.assert_eq(type(menu.prompt.choices), "table")
		end)
		Menu.with({ apps = {}, last_app = "gimp", context = { on_menu_changed = false } }, function(menu)
			menu.row("gimp").fn()
			H.assert_eq(menu.calls, { { "apps", { "gimp" } } })
		end)
	end)
end)

H.describe("statistics submenu migration row", function()
	local function progress(value)
		return { keystats = { get_migration_progress = function() return value end } }
	end

	H.it("says the progress and cancels on a click (menu-migration)", function()
		local spec = progress({ running = true, scanned = 3, total = 8 })
		spec.enabled = true
		Menu.with(spec, function(menu)
			local row = menu.row("3 / 8") or menu.row("3/8")
			H.assert_true(row ~= nil, "the label carries the progress")
			row.fn()
			H.assert_eq(menu.calls, { { "cancel" } })
		end)
		spec.keystats.cancel_migration = false
		Menu.with(spec, function(menu)
			local row = menu.row("3 / 8") or menu.row("3/8")
			row.fn()
			H.assert_eq(menu.calls, {})
		end)
	end)

	H.it("draws the idle or unavailable row of the shared menu (menu-migration-idle)", function()
		local function labels(key)
			local rows = require("menu.engine.manifest_menu").template_rows(key)
			return rows[1].title or rows[1].label
		end
		Menu.with(progress({ running = false }), function(menu)
			H.assert_true(menu.row(labels("metrics_migration_idle_rows")) ~= nil)
		end)
		Menu.with({ keystats = { get_migration_progress = false } }, function(menu)
			H.assert_true(menu.row(labels("metrics_migration_unavailable_rows")) ~= nil)
		end)
	end)
end)

H.describe("statistics submenu unmeasured metrics", function()
	local function prefix(name_key)
		return string.format(I18n.get("menu.metrics.not_measured"), I18n.get(name_key))
	end

	H.it("names each unmeasured metric with its reason (menu-unmeasured)", function()
		local unmeasured = { measured = false, reason = "menu.metrics.wpm_unit" }
		World.with({
			["metrics.engine.system.metrics"] = { space_change_availability = function() return unmeasured end },
			["metrics.engine.system.topology_metrics"] = { window_topology_availability = function() return unmeasured end },
		}, {}, function()
			Menu.with({ keystats = { pointer_distance_availability = function() return unmeasured end,
				tap_click_availability = function() return unmeasured end } }, function(menu)
				for _, key in ipairs({ "menu.metrics.pointer_distance", "menu.metrics.touchpad_taps",
					"menu.metrics.space_changes", "menu.metrics.window_topology" }) do
					local row = menu.row(prefix(key))
					H.assert_true(row ~= nil, key)
					H.assert_eq(row.disabled, true)
					H.assert_eq(row.tooltip, I18n.get("menu.metrics.wpm_unit"))
				end
			end)
		end)
	end)

	H.it("lists no measured metric and no metric it cannot ask about (menu-measured)", function()
		local measured = function() return { measured = true } end
		for _, stand_in in ipairs({ { space_change_availability = measured, window_topology_availability = measured },
			{}, { space_change_availability = function() return nil end,
				window_topology_availability = function() return nil end } }) do
			World.with({ ["metrics.engine.system.metrics"] = stand_in,
				["metrics.engine.system.topology_metrics"] = stand_in }, {}, function()
				Menu.with({ keystats = { pointer_distance_availability = measured } }, function(menu)
					for _, key in ipairs({ "menu.metrics.pointer_distance", "menu.metrics.touchpad_taps",
						"menu.metrics.space_changes", "menu.metrics.window_topology" }) do
						H.assert_nil(menu.row(prefix(key)), key)
					end
				end)
			end)
		end
	end)

	H.it("survives a system sampler that cannot load (menu-unloadable)", function()
		Menu.with({ absent = { "metrics.engine.system.metrics", "metrics.engine.system.topology_metrics" } },
			function(menu)
				H.assert_nil(menu.row(prefix("menu.metrics.space_changes")))
				H.assert_true(menu.row("Activer les métriques") ~= nil)
			end)
	end)
end)

--- The submenu over a description that is not the same at its `at`th reading.
local function changing(part, at, keystats, body)
	local Source = require("menu.engine.frames.parent_source")
	local reads, checks = 0, 0
	local double = {
		dense = function(...) if part == "dense" then return false end return Source.dense(...) end,
		read = function(renderer, platform, section)
			H.assert_eq({ platform, section }, { "linux", "metrics" })
			reads = reads + 1
			local out = { Source.read(renderer, platform, section) }
			if reads == at and type(part) == "number" then out[part] = part == 1 and nil or {} end
			return unpack(out, 1, 5)
		end,
		unchanged = function(...)
			checks = checks + 1
			if part == "fields" and checks == at then return false end
			return Source.unchanged(...)
		end,
	}
	World.with({ ["menu.engine.frames.parent_source"] = double }, {}, function()
		Menu.with({ keystats = keystats }, function(menu) body(menu) end)
	end)
end

H.describe("statistics submenu over a changing description", function()
	H.it("is left out when its description changed while it was built (menu-changed)", function()
		for _, keystats in ipairs({ true, false }) do
			local state
			if not keystats then state = false end
			for _, case in ipairs({ { 1, 1 }, { 1, 2 }, { 2, 2 }, { 3, 2 }, { 4, 2 }, { 1, 3 }, { 2, 3 }, { 3, 3 },
				{ 4, 3 }, { "fields", 1 }, { "fields", 2 } }) do
				changing(case[1], case[2], state, function(menu)
					H.assert_nil(menu.build(), tostring(keystats) .. " " .. case[1] .. " " .. case[2])
				end)
			end
			changing("dense", 0, state, function(menu) H.assert_nil(menu.build()) end)
		end
		changing(0, 0, false, function(menu) H.assert_true(menu.build() ~= nil) end)
	end)
end)

--- Runs body while one function of the shared renderer is replaced.
local function renderer_with(name, replacement, body)
	Menu.with({}, function(menu)
		local Manifest = require("menu.engine.manifest_menu")
		local original = Manifest[name]
		Manifest[name] = replacement
		local ok, failure = pcall(body, menu)
		Manifest[name] = original
		if not ok then error(failure, 0) end
	end)
end

H.describe("statistics submenu admission", function()
	H.it("is left out when its rows are not rows (menu-not-rows)", function()
		renderer_with("build", function() return { "row" } end, function(menu)
			H.assert_nil(menu.build())
		end)
		Menu.with({ keystats = false }, function(menu)
			local Manifest = require("menu.engine.manifest_menu")
			local render, template = Manifest.render_rows, Manifest.template_rows
			Manifest.render_rows = function() return { "row" } end
			local ok, out = pcall(menu.build)
			Manifest.render_rows = render
			Manifest.template_rows = function() return nil end
			local ok2, out2 = pcall(menu.build)
			Manifest.template_rows = template
			H.assert_eq({ ok, out }, { true })
			H.assert_eq({ ok2, out2 }, { true })
		end)
	end)

	H.it("is left out, not a crash, when the renderer cannot load (menu-no-renderer)", function()
		Menu.with({ absent = { "menu.engine.manifest_menu" } }, function(menu)
			H.assert_nil(menu.build())
		end)
	end)

	H.it("hands the tray's own context to the renderer (menu-context)", function()
		Menu.with({ context = { section_label = function() return "Ma section" end } }, function(menu)
			H.assert_true(menu.row("Ma section") ~= nil)
		end)
	end)

	H.it("one metric it cannot ask about leaves the others named (menu-partial)", function()
		local unmeasured = function() return { measured = false, reason = "menu.metrics.wpm_unit" } end
		local function named(menu, key)
			return menu.row(string.format(I18n.get("menu.metrics.not_measured"), I18n.get(key))) ~= nil
		end
		World.with({ ["metrics.engine.system.metrics"] = {}, ["metrics.engine.system.topology_metrics"] = {} }, {},
			function()
				Menu.with({ keystats = { pointer_distance_availability = unmeasured } }, function(menu)
					H.assert_true(named(menu, "menu.metrics.pointer_distance"))
				end)
				Menu.with({ keystats = { tap_click_availability = unmeasured } }, function(menu)
					H.assert_true(named(menu, "menu.metrics.touchpad_taps"))
				end)
			end)
	end)
end)
