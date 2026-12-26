--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_resolve.lua

--- ==============================================================================
--- MODULE: Hotstring Resolution Tests (Linux)
--- DESCRIPTION:
--- Reads the delays, colours and priorities the owner answers: the shared
--- defaults it boots from, the base expansion delay, the values a category's
--- file declares and the memo that must never outlive what it was built from.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local DEFAULTS = "hotstrings/data/catalogue/defaults.toml"

local function shared_defaults()
	local Reader = require("core.text.engine.toml.reader")
	local parsed = Reader.parse(require("core.fs.engine.paths").shared(DEFAULTS))
	return parsed.sections, require("menu.engine.manifest_reader").default_for("hotstrings.expansion_delay")
end

--- Boots and reads the base delay once, so a later answer can only change
--- because the owner dropped its memo, not because the preferences loaded.
local function booted(body)
	World.run(function(w)
		World.boot(w)
		w.config.get_base_delay()
		body(w, w.config)
	end)
end

helpers.describe("hotstring resolution: the shared defaults", function()
	helpers.it("answers the colours and the delay of the shared file", function()
		booted(function(_, config)
			local sections, delay = shared_defaults()
			local colors = sections.colors
			local global = colors.global_default or colors.entries.global_default
			local personal = colors.personal or colors.entries.personal
			local neutral = colors.neutral or colors.entries.neutral
			helpers.assert_eq(config.resolve("rolls").color, global)
			helpers.assert_eq(config.resolve("personal").color, personal)
			helpers.assert_eq(config.get_neutral_color(), neutral)
			helpers.assert_eq(config.get_base_delay(), tonumber(delay))
			helpers.assert_eq(config.get_global_default_delay_ms(), math.floor(tonumber(delay) * 1000 + 0.5))
		end)
	end)

	helpers.it("refuses to load without them, naming the file", function()
		local READER = "core.text.engine.toml.reader"
		local real = package.loaded[READER]
		package.loaded[READER] = { parse = function() return nil end }
		local ok, err = pcall(World.run, function() end)
		package.loaded[READER] = real
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "[hotstrings_config] shared defaults not readable: ")
		helpers.assert_contains(tostring(err), DEFAULTS)
	end)
end)

helpers.describe("hotstring resolution: the base expansion delay", function()
	local PATH = "hotstrings.expansion_delay"

	helpers.it("reports a stored delay its declaration refuses and applies the default", function()
		World.run(function(w)
			local _, delay = shared_defaults()
			World.write(w.config_path, "[hotstrings]\nexpansion_delay = -5\n")
			World.boot(w)
			helpers.assert_eq(w.config.get_base_delay(), tonumber(delay))
			helpers.assert_eq(World.logged(w, "warn", "'" .. PATH .. "' ignored (-5 is refused"), 1)
		end)
	end)

	helpers.it("stores an accepted delay, asks for one redraw and answers it at once", function()
		booted(function(w, config)
			local before = config.resolve("rolls").delay
			helpers.assert_eq(config.set_base_delay(before + 1), true)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(config.resolve("rolls").delay, before + 1)
			helpers.assert_contains(World.read(w.config_path), "expansion_delay = ")
			helpers.assert_eq(config.set_base_delay(nil), true)
			helpers.assert_eq(config.resolve("rolls").delay, before)
		end)
	end)

	helpers.it("refuses a negative delay without writing", function()
		booted(function(w, config)
			helpers.assert_eq(config.set_base_delay(-1), false)
			helpers.assert_eq(World.logged(w, "error", "set_base_delay(): -1 is refused ("), 1)
			helpers.assert_nil(World.read(w.config_path))
			helpers.assert_eq(w.changes, 0)
		end)
	end)

	helpers.it("names a delay it could not persist", function()
		booted(function(w, config)
			World.write(w.config_path, "[hotstrings\n= =\n")
			helpers.assert_eq(config.set_base_delay(2), false)
			helpers.assert_eq(World.logged(w, "error", "set_base_delay(): not persisted: "), 1)
			helpers.assert_eq(w.changes, 0)
		end)
	end)
end)

helpers.describe("hotstring resolution: the memo", function()
	helpers.it("does not confuse two identities that concatenate alike", function()
		booted(function(_, config)
			config._set_categories_for_test({
				ab = { sections = { c = { color = "#111111" } } },
				a = { sections = { bc = { color = "#222222" } } },
			})
			helpers.assert_eq(config.resolve("ab", "c").color, "#111111")
			helpers.assert_eq(config.resolve("a", "bc").color, "#222222")
		end)
	end)

	helpers.it("keeps a category apart from each of its sections", function()
		booted(function(_, config)
			config._set_categories_for_test({
				rolls = { color = "#111111", sections = { mutated = { color = "#222222" } } },
			})
			helpers.assert_eq(config.resolve("rolls").color, "#111111")
			helpers.assert_eq(config.resolve("rolls", "mutated").color, "#222222")
		end)
	end)

	helpers.it("is dropped when the categories or the overrides are replaced", function()
		booted(function(_, config)
			config._set_categories_for_test({ rolls = { color = "#111111" } })
			helpers.assert_eq(config.resolve("rolls").color, "#111111")
			config._set_categories_for_test({ rolls = { color = "#222222" } })
			helpers.assert_eq(config.resolve("rolls").color, "#222222")
			config._set_overrides_for_test({ rolls = { color = "#333333" } })
			helpers.assert_eq(config.resolve("rolls").color, "#333333")
		end)
	end)

	helpers.it("is dropped when another catalogue is loaded", function()
		booted(function(w, config)
			w.categories = { rolls = { color = "#111111" } }
			config.load_all()
			helpers.assert_eq(config.resolve("rolls").color, "#111111")
			w.categories = { rolls = { color = "#222222" } }
			config.load_all()
			helpers.assert_eq(config.resolve("rolls").color, "#222222")
		end)
	end)

	helpers.it("is dropped when the configuration is read again", function()
		booted(function(w, config)
			local before = config.resolve("rolls").delay
			World.write(w.config_path, "[hotstrings]\nexpansion_delay = 2\n")
			helpers.assert_true(require("hotstrings.engine.matcher.preferences").refresh())
			helpers.assert_eq(config.resolve("rolls").delay, 2)
			helpers.assert_true(before ~= 2, "the fixture delay must differ from the default")
		end)
	end)

	helpers.it("names a glyph the category declares and the row cannot show", function()
		booted(function(w, config)
			config._set_categories_for_test({ rolls = { glyph = "a whole word" } })
			config.resolve("rolls")
			helpers.assert_eq(World.logged(w, "warn", "Category 'rolls' declares glyph = 'a whole word'"), 1)
		end)
	end)
end)

helpers.describe("hotstring resolution: the values a category file declares", function()
	local declared = { delay = 1, color = "#111111", show_tooltip = false, priority = 7 }
	local section = { delay = 2, color = "#222222", show_tooltip = true, priority = 8 }

	helpers.it("answers the category's and the section's own, or nothing", function()
		booted(function(_, config)
			local category = { sections = { hc = section } }
			for key, value in pairs(declared) do category[key] = value end
			config._set_categories_for_test({ rolls = category })
			helpers.assert_eq(config.get_toml_defaults("rolls"), declared)
			helpers.assert_eq(config.get_toml_defaults("rolls", "hc"), section)
			helpers.assert_eq(config.get_toml_defaults("absent"), {})
			helpers.assert_eq(config.get_toml_defaults("rolls", "absent"), {})
		end)
	end)
end)

helpers.describe("hotstring resolution: the isolation seams", function()
	for _, name in ipairs({ "_set_override_config_dir_for_test", "_set_config_file_for_test" }) do
		helpers.it(name .. " takes an absolute path or nil only", function()
			booted(function(_, config)
				helpers.assert_eq(config[name]("relative/path"), false)
				helpers.assert_eq(config[name](3), false)
				helpers.assert_eq(config[name]("/absolute/path"), true)
				helpers.assert_eq(config[name](nil), true)
			end)
		end)
	end
end)

return helpers
