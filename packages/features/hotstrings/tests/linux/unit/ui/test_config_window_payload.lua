--- tests/unit/hotstrings/ui/test_config_window_payload.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Payload Test (Linux driver)
--- DESCRIPTION:
--- What the settings page receives: every category and section with its
--- effective, declared and overridden values, the family it belongs to, and the
--- answers a partial install still gives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.config_window_world")

--- The category of an id in a payload.
local function category(payload, name)
	for _, entry in ipairs(payload.categories) do
		if entry.name == name then return entry end
	end
end

--- Pushes the page once and returns what it received.
local function ready(world)
	helpers.assert_eq(world.send("ready", world.context()), true, "an acknowledged render is reported")
	return World.payload(world)
end

local ROLLS = { rolls = { sections_order = { "hc" }, description = { en = "Rolls", fr = "Roulements" } } }

local function values(world)
	local config = world.config
	config.resolved.rolls = { delay = 0.5004, color = "#111111", show_tooltip = false }
	config.declared.rolls = { delay = 1, color = "#222222", priority = 10 }
	config.overrides.rolls = { delay = 0.5004, color = "#111111", show_tooltip = false, priority = 63 }
	config.resolved["rolls/hc"] = { delay = 0.2505 }
	config.declared["rolls/hc"] = { priority = 12 }
end

helpers.describe("config window payload: values", function()
	helpers.it("carries effective, declared and overridden values in milliseconds", function()
		World.run(ROLLS, function(world)
			values(world)
			local rolls = category(ready(world), "rolls")
			helpers.assert_eq({ rolls.delay_ms, rolls.delay_default_ms, rolls.delay_overridden }, { 500, 1000, true })
			helpers.assert_eq({ rolls.color, rolls.color_default, rolls.color_overridden }, { "#111111", "#222222", true })
			helpers.assert_eq({ rolls.show_tooltip, rolls.show_tooltip_overridden }, { false, true })
			helpers.assert_eq({ rolls.priority, rolls.priority_default, rolls.priority_overridden }, { 63, 10, true })
			local section = rolls.sections[1]
			helpers.assert_eq({ section.name, section.title }, { "hc", "hc" })
			helpers.assert_eq(section.delay_ms, 251, "half a millisecond rounds up")
			helpers.assert_eq({ section.delay_overridden, section.color_overridden, section.priority_overridden },
				{ false, false, false })
			helpers.assert_eq({ section.priority, section.priority_default }, { 12, 12 })
			helpers.assert_eq({ section.show_tooltip, section.show_tooltip_overridden }, { true, false })
		end)
	end)

	helpers.it("answers with defaults for a category the resolver knows nothing about", function()
		World.run({ bare = {} }, function(world)
			local bare = category(ready(world), "bare")
			helpers.assert_eq(bare.show_tooltip, true, "the preview is shown unless something hides it")
			helpers.assert_nil(bare.delay_ms)
			helpers.assert_nil(bare.priority)
			helpers.assert_eq({ bare.name, bare.title, bare.group }, { "bare", "bare", "common" })
			helpers.assert_eq(#bare.sections, 0)
		end)
	end)

	helpers.it("titles a category in the user's language, then English, then its stem", function()
		for _, case in ipairs({
			{ get_locale = function() return "fr" end, want = "Roulements" },
			{ get_locale = function() return "de" end, want = "Rolls" },
			{ get_locale = function() return "" end, want = "Rolls" },
			{ get_locale = function() return 7 end, want = "Rolls" },
			{ want = "Rolls" },
		}) do
			World.run(ROLLS, function(world)
				helpers.assert_eq(category(ready(world), "rolls").title, case.want)
			end, { [World.I18N] = { get_locale = case.get_locale, get = function(key) return key end } })
		end
		World.run({ odd = { description = { fr = "Seul" } }, plain = { description = "text" } }, function(world)
			local payload = ready(world)
			helpers.assert_eq(category(payload, "odd").title, "odd")
			helpers.assert_eq(category(payload, "plain").title, "plain")
		end, { [World.I18N] = { get_locale = function() return "de" end, get = function(key) return key end } })
		World.run(ROLLS, function(world)
			helpers.assert_eq(category(ready(world), "rolls").title, "Rolls", "no locale module at all")
		end, { [World.I18N] = false })
	end)
end)

helpers.describe("config window payload: page chrome", function()
	helpers.it("labels the color presets, falling back to their keys", function()
		local presets = require("core.ui._generated.native_theme_data").hotstring_palette
		local first = presets[1]
		for _, case in ipairs({
			{ stub = { get = function(key) return "translated " .. key end }, want = "translated " .. first.i18n },
			{ stub = { get = function() return "" end }, want = first.i18n },
			{ stub = { get = function() return 3 end }, want = first.i18n },
			{ stub = {}, want = first.i18n },
			{ stub = false, want = first.i18n },
		}) do
			World.run({}, function(world)
				local payload = ready(world)
				helpers.assert_eq(#payload.presets, #presets)
				helpers.assert_eq(payload.presets[1], { label = case.want, hex = first.hex })
			end, { [World.I18N] = case.stub })
		end
	end)

	helpers.it("carries the global default delay and the disabled entries", function()
		World.run({}, function(world)
			world.language.list = { "french_autocorrection/accents/diner" }
			local payload = ready(world)
			helpers.assert_eq(payload.global_default_delay_ms, 750)
			helpers.assert_eq(payload.disabled_entries.entries[1].key, "french_autocorrection/accents/diner")
			world.config.get_global_default_delay_ms = nil
			helpers.assert_eq(ready(world).global_default_delay_ms, 0)
		end)
	end)

	helpers.it("lists one group per family that has members, in the declared order", function()
		local personal = World.personal_id("mine.toml")
		local categories = { rolls = {}, accents = {}, personal = {}, [personal] = {},
			["ext:pack:one"] = {}, ["ext:other:two"] = {} }
		World.run(categories, function(world)
			world.config.get_category_order = function()
				return { "rolls", "ext:pack:one", "missing", "personal", personal, "accents", "ext:other:two" }
			end
			local payload = ready(world)
			local names, groups = {}, {}
			for index, entry in ipairs(payload.categories) do names[index], groups[index] = entry.name, entry.group end
			helpers.assert_eq(names, { "rolls", "ext:pack:one", "personal", personal, "accents", "ext:other:two" })
			helpers.assert_eq(groups, { "common", "ext:pack", "personal", "personal", "common", "ext:other" })
			local keys = {}
			for index, group in ipairs(payload.groups) do keys[index] = group.key end
			helpers.assert_eq(keys, { "common", "ext:pack", "personal", "ext:other" })
			helpers.assert_eq(payload.groups[1].label, "L:hs_config.group_common")
			helpers.assert_eq(payload.groups[2].label, "L:hs_config.group_extensions")
			helpers.assert_eq(payload.groups[3].label, "L:hs_config.group_personal")
		end, { [World.I18N] = { get = function(key) return "L:" .. key end } })
	end)

	helpers.it("falls back to the sorted ids when no order is declared", function()
		for _, order in ipairs({ false, {}, "bad" }) do
			World.run({ zeta = {}, alpha = {} }, function(world)
				world.config.get_category_order = order ~= false and function() return order end or nil
				local payload = ready(world)
				helpers.assert_eq({ payload.categories[1].name, payload.categories[2].name }, { "alpha", "zeta" })
			end)
		end
		World.run({}, function(world)
			world.config.get_categories = function() return nil end
			helpers.assert_eq(#ready(world).categories, 0)
		end)
	end)
end)

helpers.describe("config window payload: partial install", function()
	helpers.it("says why the window has nothing to show and still draws it", function()
		for _, state in ipairs({ {}, { config = "none" }, { config = {} } }) do
			World.run({}, function(world)
				world.state = state
				local lines = Seams.logs(function() ready(world) end)
				helpers.assert_eq(#Seams.level(lines, "error"), 1)
				helpers.assert_eq(#World.payload(world).categories, 0)
			end)
		end
		World.run({}, function(world)
			helpers.assert_eq(world.bridge.on_message("ready", nil, world.context()), true)
			helpers.assert_eq(#World.payload(world).categories, 0)
		end)
	end)

	helpers.it("reports a page that could not be rendered", function()
		local json = "core.text.engine.json"
		for _, case in ipairs({
			{ [json] = {} },
			{ [json] = false },
			{ [json] = { encode = function() error("cannot encode", 0) end } },
			{ [json] = { encode = function() return nil end } },
			{ [World.MANAGER] = {} },
			{ [World.MANAGER] = false },
		}) do
			World.run({}, function(world)
				local result
				local lines = Seams.logs(function() result = world.send("ready", world.context()) end)
				helpers.assert_eq(result, false)
				helpers.assert_eq(#Seams.level(lines, "error"), 1)
				helpers.assert_eq(#world.pushes, 0)
			end, case)
		end
	end)

	helpers.it("answers on its own bridge and logs under its own name", function()
		World.run({}, function(world)
			helpers.assert_eq(world.bridge.bridge_name, "hotstrings_config_bridge")
			helpers.assert_eq(Seams.tags(function() ready(world) end), { "bridge.hotstrings_config" })
		end)
		World.run({}, function(world)
			local lines = Seams.logs(function() world.send("ready", world.context()) end)
			helpers.assert_true(Seams.level(lines, "error")[1]:find("json module", 1, true) ~= nil)
		end, { ["core.text.engine.json"] = {} })
	end)

	helpers.it("answers ready and refresh, and ignores any other word", function()
		World.run({}, function(world)
			local lines = Seams.logs(function() ready(world) end)
			helpers.assert_eq(#Seams.level(lines, "info"), 1)
			helpers.assert_eq(world.send("refresh", world.context()), true)
			helpers.assert_eq(#world.pushes, 2)
			helpers.assert_eq(world.pushes[2].app, World.APP)
			helpers.assert_nil(world.send("reload", world.context()))
			helpers.assert_nil(world.send(12, world.context()))
			helpers.assert_eq(#world.pushes, 2)
			world.ack = false
			helpers.assert_eq(world.send("ready", world.context()), false)
		end)
	end)
end)
