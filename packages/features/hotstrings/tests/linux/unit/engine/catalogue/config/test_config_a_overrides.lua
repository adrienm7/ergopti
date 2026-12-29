--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_overrides.lua

--- ==============================================================================
--- MODULE: Hotstring Override Editing Tests (Linux)
--- DESCRIPTION:
--- Sets and clears one override field at a time and checks what the override
--- file holds afterwards, which edits are refused and why, and that a refused
--- publication never leaves a partial or unreadable file behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local function booted(body, source)
	World.run(function(w)
		if source then World.write(w.override_path, source) end
		World.boot(w)
		body(w, w.config)
	end)
end

local function refused(source, call, fragment)
	booted(function(w, config)
		helpers.assert_eq(call(config), false)
		if fragment then helpers.assert_eq(World.logged(w, "error", fragment), 1) end
		helpers.assert_eq(World.read(w.override_path), source)
		helpers.assert_eq(w.changes, 0)
	end, source)
end

local KEPT = "[rolls]\ncolor = \"#111111\"\n"

helpers.describe("set_override: refusals", function()
	helpers.it("refuses a category that is not named", function()
		for _, category in ipairs({ "", 3 }) do
			refused(KEPT, function(config) return config.set_override(category, nil, "color", "#222222") end)
		end
		booted(function(_, config) helpers.assert_eq(config.set_override(nil, nil, "color", "#222222"), false) end)
	end)

	helpers.it("accepts a category whose name is any other word", function()
		booted(function(_, config)
			helpers.assert_eq(config.set_override("mutated", nil, "color", "#222222"), true)
		end)
	end)

	helpers.it("refuses while a configuration scope holds the file", function()
		refused(KEPT, function(config)
			helpers.assert_true(config.acquire({}))
			return config.set_override("rolls", nil, "color", "#222222")
		end, "set_override() refused: a hotstring configuration scope is still pending.")
	end)

	for _, case in ipairs({
		{ "an unknown field", "glyph", "x", "set_override(): 'glyph' is not an overridable field." },
		{ "a priority out of range", "priority", 101, "set_override(): priority '101' is refused" },
		{ "a tooltip choice that is a text", "show_tooltip", "[", "set_override(): show_tooltip must be true or false" },
		{ "a tooltip choice that is a number", "show_tooltip", 1, "set_override(): show_tooltip must be true or false" },
		{ "a delay above the schema", "delay", 1000000, "set_override(): delay '1000000' is refused" },
		{ "a delay that is not a number", "delay", "2", "set_override(): delay '2' is refused" },
		{ "a negative delay", "delay", -1, "set_override(): delay '-1' is refused" },
		{ "an infinite delay", "delay", math.huge, "set_override(): delay" },
	}) do
		helpers.it("refuses " .. case[1], function()
			refused(KEPT, function(config) return config.set_override("rolls", nil, case[2], case[3]) end, case[4])
		end)
	end
end)

helpers.describe("set_override: what is stored", function()
	helpers.it("changes a category whose header carries a note, and keeps the note", function()
		for _, header in ipairs({ "[rolls] # mine", '[rolls.hc]  # a "note" [x]' }) do
			booted(function(w, config)
				local section = header:find("rolls.hc", 1, true) and "hc" or nil
				helpers.assert_eq(config.set_override("rolls", section, "color", "#222222"), true, header)
				helpers.assert_eq(World.read(w.override_path), header .. '\ncolor = "#222222"\n')
			end, header .. '\ncolor = "#111111"\n')
		end
	end)

	helpers.it("replaces an unlimited delay by an offset, and clears it", function()
		booted(function(w, config)
			local base = config.get_base_delay()
			helpers.assert_eq(config.set_override("rolls", "hc", "delay", 0), true)
			helpers.assert_contains(World.read(w.override_path), "delay_unlimited = true")
			helpers.assert_eq(config.set_override("rolls", "hc", "delay", base + 1), true)
			helpers.assert_eq(config.get_user_override("rolls", "hc").delay, base + 1)
			helpers.assert_eq(World.read(w.override_path):find("delay_unlimited", 1, true), nil)
			helpers.assert_eq(config.set_override("rolls", "hc", "delay", nil), true)
			helpers.assert_nil(config.get_user_override("rolls", "hc").delay)
			helpers.assert_eq(w.changes, 3)
		end)
	end)
end)

helpers.describe("clear_override", function()
	local FULL = "[rolls]\ncolor = \"#111111\"\nshow_tooltip = false\npriority = 5\n"

	helpers.it("clears one field and keeps the others", function()
		for _, field in ipairs({ "color", "show_tooltip", "priority" }) do
			booted(function(w, config)
				helpers.assert_eq(config.clear_override("rolls", nil, field), true)
				helpers.assert_nil(config.get_user_override("rolls")[field])
				local left = 0
				for _ in pairs(config.get_user_override("rolls")) do left = left + 1 end
				helpers.assert_eq(left, 2)
				helpers.assert_eq(w.changes, 1)
			end, FULL)
		end
	end)

	helpers.it("leaves a section that has no override alone", function()
		booted(function(w, config)
			helpers.assert_eq(config.clear_override("rolls", "absent", "color"), true)
			helpers.assert_eq(World.read(w.override_path), FULL)
		end, FULL)
	end)

	helpers.it("refuses an unknown field", function()
		refused(KEPT, function(config) return config.clear_override("rolls", nil, "glyph") end,
			"clear_override(): 'glyph' is not an overridable field.")
	end)

	helpers.it("refuses while a configuration scope holds the file", function()
		refused(KEPT, function(config)
			helpers.assert_true(config.acquire({}))
			return config.clear_override("rolls")
		end, "clear_override() refused: a hotstring configuration scope is still pending.")
	end)
end)

helpers.describe("override publication refusals", function()
	local function edit(w, config, fragment)
		helpers.assert_eq(config.set_override("rolls", nil, "color", "#222222"), false)
		if fragment then helpers.assert_eq(World.logged(w, "error", fragment), 1) end
		helpers.assert_eq(config.get_user_override("rolls").color, "#111111")
		helpers.assert_eq(World.read(w.override_path), KEPT)
	end

	for _, case in ipairs({
		{ "prepare", "Cannot prepare override leaves: injected prepare refusal." },
		{ "publish", "Cannot publish override leaves: injected publish refusal." },
		{ "shell", "Cannot create " },
	}) do
		helpers.it("keeps the file when " .. case[1] .. " is refused", function()
			booted(function(w, config)
				w.refuse[case[1]] = true
				edit(w, config, case[2])
			end, KEPT)
		end)
	end

	helpers.it("never prepares over a file it could not read", function()
		booted(function(w, config)
			helpers.assert_eq(World.logged(w, "error", "is unreadable or malformed"), 1)
			helpers.assert_eq(config.set_override("rolls", nil, "color", "#222222"), false)
			helpers.assert_eq(World.logged(w, "error", "Cannot prepare override leaves"), 0)
			helpers.assert_eq(config.configuration_snapshot().override_source.status, "error")
		end, "[rolls\n= =\n")
	end)

	helpers.it("forgets the previous file when a second read fails", function()
		booted(function(w, config)
			config.get_base_delay()
			helpers.assert_eq(config.resolve("rolls").color, "#111111")
			World.write(w.override_path, "[rolls\n= =\n")
			helpers.assert_true(config.init(w.engine, w.hot))
			helpers.assert_eq(config.configuration_snapshot().override_source.status, "error")
			helpers.assert_true(config.resolve("rolls").color ~= "#111111")
		end, KEPT)
	end)
end)

return helpers
