--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_commit.lua

--- ==============================================================================
--- MODULE: Hotstring Choice Publication Tests (Linux)
--- DESCRIPTION:
--- Publishes category and section choices and checks what reaches config.toml,
--- what each refusal answers, and what a refused publication leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID
local CHOICES = "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n"
local LEGACY_ON = "[hotstrings.groups]\nwords = true\n[hotstrings.modules.words]\nhc = true\n"
local LEGACY_OFF = "[hotstrings.groups]\nwords = false\n[hotstrings.modules.words]\nhc = false\n"

local function categories()
	return { rolls = { sections = { hc = {} } }, sfb = {} }
end

local function common(body, choices)
	World.booted({ choices = choices or CHOICES, categories = categories() }, body)
end

local function personal(choices, body, options)
	options = options or {}
	options.choices = choices
	options.categories = options.categories or { [ID] = { sections = { hc = {}, ["x.y"] = {} } } }
	World.personal(options, body)
end

helpers.describe("choices of an adopted personal file", function()
	helpers.it("keep an explicit true over the earlier false of its old name", function()
		personal(LEGACY_OFF, function(w, config)
			helpers.assert_eq(config.enable_group(ID), true)
			helpers.assert_eq(config.toggle_section(ID, "hc"), true)
			helpers.assert_eq(World.written(w).hotstrings.groups[ID], true)
			helpers.assert_eq(World.written(w).hotstrings.modules[ID].hc, true)
			helpers.assert_true(config.init(w.engine, w.hot))
			config.load_all()
			helpers.assert_eq(config.is_group_enabled(ID), true)
			helpers.assert_eq(config.is_section_checked(ID, "hc"), true)
		end)
	end)

	helpers.it("store false over the earlier true of its old name", function()
		personal(LEGACY_ON, function(w, config)
			helpers.assert_eq(config.disable_group(ID), true)
			helpers.assert_eq(config.toggle_section(ID, "hc"), true)
			helpers.assert_eq(World.written(w).hotstrings.groups[ID], false)
			helpers.assert_eq(World.written(w).hotstrings.modules[ID].hc, false)
		end)
	end)

	helpers.it("address a section whose name holds a dot", function()
		personal(nil, function(w, config)
			helpers.assert_eq(config.toggle_section(ID, "x.y"), true)
			helpers.assert_eq(World.written(w).hotstrings.modules[ID]["x.y"], false)
			helpers.assert_eq(config.toggle_section(ID, "x.y"), true)
			helpers.assert_eq(config.is_section_checked(ID, "x.y"), true)
		end, { prepare = function(w) w.blind = true end })
	end)

	helpers.it("are refused when the file changes while the engine takes them", function()
		personal(nil, function(w, config)
			w.engine.load = function(engine, mappings)
				if engine.loads == 1 then World.write(w.source, World.SOURCE .. "\n# edited\n") end
				engine.generation, engine.live = engine.generation + 1, mappings
				return true
			end
			local before = World.read(w.config_path)
			local committed, reason = config.toggle_section(ID, "hc")
			helpers.assert_eq(committed, false)
			helpers.assert_eq(World.read(w.config_path), before)
			local enabled, why = config.set_all_sections(ID, false)
			helpers.assert_eq({ enabled, why == nil }, { false, true })
		end)
	end)

	helpers.it("name the stale source that refused them", function()
		personal(nil, function(w, config)
			w.engine.load = function(engine, mappings)
				if engine.loads == 1 then World.write(w.source, World.SOURCE .. "\n# edited\n") end
				engine.generation, engine.live = engine.generation + 1, mappings
				return true
			end
			local committed, reason = config.enable_new_sections(ID, { "hc" })
			helpers.assert_eq({ committed, reason }, { false, "stale-personal-source" })
		end)
	end)
end)

--- The same boot, with the writer pruning every value equal to its default, so
--- only a choice marked as the user's own stays explicit.
local function pruning(choices, body)
	personal(choices, function(w, config)
		require("core.text.engine.toml_codec.writer").set_sparse_defaults(w.config_path,
			require("menu.engine.manifest_reader"))
		body(w, config)
	end)
end

helpers.describe("an adopted file under a writer that prunes default values", function()
	helpers.it("still stores the true the user chose over the earlier false", function()
		pruning(LEGACY_OFF, function(w, config)
			helpers.assert_eq(config.enable_group(ID), true)
			helpers.assert_eq(config.toggle_section(ID, "hc"), true)
			helpers.assert_eq(World.written(w).hotstrings.groups[ID], true)
			helpers.assert_eq(World.written(w).hotstrings.modules[ID].hc, true)
		end)
	end)

	helpers.it("lets it prune the same value of a file with no earlier name", function()
		pruning("[hotstrings.groups]\n\"" .. ID .. "\" = false\n", function(w, config)
			helpers.assert_eq(config.enable_group(ID), true)
			helpers.assert_nil((World.written(w).hotstrings.groups or {})[ID])
		end)
	end)
end)

helpers.describe("a configuration folder that does not exist yet", function()
	local function elsewhere(body)
		common(function(w, config)
			local path = w.dir .. "/fresh/config.toml"
			helpers.assert_true(config._set_config_file_for_test(path))
			body(w, config, path)
		end)
	end

	helpers.it("is created for the first choice", function()
		elsewhere(function(_, config, path)
			helpers.assert_eq(config.enable_group("sfb"), true)
			helpers.assert_true(World.read(path):find("sfb", 1, true) ~= nil)
		end)
	end)

	helpers.it("refuses the choice when it cannot be created", function()
		elsewhere(function(w, config, path)
			w.refuse.shell = true
			local committed, reason = config.enable_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, "the configuration folder cannot be created" })
			helpers.assert_nil(World.read(path))
			helpers.assert_eq(config.is_group_enabled("sfb"), false)
		end)
	end)
end)

helpers.describe("a refused publication", function()
	local function answers(prepare, expected)
		common(function(w, config)
			prepare(w, config)
			local committed, reason = config.enable_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, expected })
			helpers.assert_eq(World.logged(w, "error", "Category 'sfb' enable refused: " .. expected .. "."), 1)
		end)
	end

	helpers.it("answers the engine's refusal", function()
		answers(function(w)
			w.engine.load = function(engine) return engine.loads > 1 end
		end, "engine-publication-refused")
	end)

	helpers.it("answers an engine that stops giving its generation", function()
		common(function(w, config)
			w.engine.script({ [2] = "unknown" })
			local committed, reason = config.enable_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, "native-generation-unavailable" })
			helpers.assert_nil((World.written(w).hotstrings.groups or {}).sfb)
		end)
	end)

	helpers.it("answers the refused write", function()
		answers(function(w) w.refuse.write = true end, "injected write refusal")
	end)

	helpers.it("answers the error that broke it", function()
		common(function(w, config)
			World.write(w.config_path, "[hotstrings\n")
			local committed, reason = config.enable_group("sfb")
			helpers.assert_eq(committed, false)
			helpers.assert_true(type(reason) == "string" and reason:find("hotstring configuration is malformed", 1, true) ~= nil)
			helpers.assert_eq(World.logged(w, "error", "hotstring configuration is malformed"), 1)
		end)
	end)

	helpers.it("answers a lease it cannot give back", function()
		common(function(w, config)
			World.refuse_release(w, 1)
			local committed, reason = config.enable_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, "scope-release-refused" })
		end)
	end)

	helpers.it("lets the next reload publish", function()
		common(function(w, config)
			w.engine.load = function() return false end
			helpers.assert_eq(config.enable_group("sfb"), false)
			w.engine.load = nil
			local _, published = config.load_all()
			helpers.assert_eq(published, true)
		end)
	end)

	helpers.it("keeps the parse count of the catalogue still in use", function()
		common(function(w, config)
			w.catalogue_answer = { committed = false, errors = 3 }
			helpers.assert_eq(config.enable_group("sfb"), false)
			helpers.assert_eq(config.parse_error_count(), 0)
		end)
	end)

	helpers.it("logs a committed choice with its count", function()
		common(function(w, config)
			helpers.assert_eq(config.enable_group("sfb"), true)
			helpers.assert_eq(World.logged(w, "info", "Category 'sfb' enable committed (1 choice(s))."), 1)
		end)
	end)
end)

return helpers
