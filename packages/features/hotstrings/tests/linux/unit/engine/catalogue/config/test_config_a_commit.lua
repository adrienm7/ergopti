--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_commit.lua

--- ==============================================================================
--- MODULE: Hotstring Choice Commit Tests (Linux)
--- DESCRIPTION:
--- Changes a category or section choice and checks what is refused before the
--- engine is touched, how a publication that could not be written is taken back,
--- and who may still use the configuration while that is unsettled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")
local Files = require("hotstrings.engine.catalogue.personal_files")

local ID = Files.describe({ "mine", "words.toml" }).id
local CHOICES = "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n"

local function booted(body, source)
	World.run(function(w)
		World.write(w.config_path, source or CHOICES)
		local path = World.put(w, "hotstrings/mine/words.toml", "[[hc]]\n\"pq\" = { output = \"r\" }\n")
		w.found[w.hot], w.personal = { path }, path
		w.categories = { rolls = { sections = { hc = {}, ["a.b"] = {} } }, sfb = {},
			[ID] = { sections = { hc = {}, [""] = {}, ["x.y"] = {} } } }
		w.mappings = { { trigger = "a", group = "rolls", section = "hc" }, { trigger = "c", group = "sfb" } }
		World.boot(w)
		w.engine.loads = 0
		body(w, w.config)
	end)
end

--- The refusal, with the file and the engine left as they were.
local function refused(w, reason, call)
	local before = World.read(w.config_path)
	local committed, why = call()
	helpers.assert_eq({ committed, why }, { false, reason })
	helpers.assert_eq(World.read(w.config_path), before)
	helpers.assert_eq(w.engine.loads, 0)
end

--- Leaves a published choice whose write and whose inverse were both refused.
local function unsettled(w)
	local owner
	local acquire = w.config.acquire
	w.config.acquire = function(candidate) owner = candidate; return acquire(candidate) end
	w.refuse.write = true
	w.engine.load = function(engine, mappings)
		if engine.loads > 1 then return false end
		engine.generation, engine.live = engine.generation + 1, mappings
		return true
	end
	helpers.assert_eq(w.config.enable_group("sfb"), false)
	w.config.acquire = acquire
	return owner
end

local function recovered(w)
	w.engine.load = nil
	w.refuse.write = false
	helpers.assert_eq(w.config.retry_personal_gate_cleanup(), true)
	helpers.assert_eq(w.config.publication_pending(), false)
end

helpers.describe("a choice refused before the engine", function()
	helpers.it("answers nothing is pending once settled", function()
		booted(function(_, config)
			helpers.assert_eq(config.publication_pending(), false)
			helpers.assert_true(config.acquire({}))
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)

	helpers.it("names the scope that holds the configuration", function()
		booted(function(w, config)
			config.acquire({})
			refused(w, "scope-pending", function() return config.enable_group("sfb") end)
			helpers.assert_eq(World.logged(w, "error", "scope-pending"), 0)
		end)
	end)

	helpers.it("answers a scope even for a category already on", function()
		booted(function(w, config)
			config.acquire({})
			refused(w, "scope-pending", function() return config.enable_group("rolls") end)
		end)
	end)

	helpers.it("names an inverse that became pending before the commit", function()
		booted(function(w, config)
			local asked = 0
			config.retry_personal_gate_cleanup = function() asked = asked + 1; return asked == 1 end
			refused(w, "personal-gate-inverse-pending", function() return config.enable_group("sfb") end)
			helpers.assert_eq(World.logged(w, "error",
				"Category 'sfb' enable refused: personal-gate-inverse-pending."), 1)
		end)
	end)

	helpers.it("yields to a scope that takes the configuration meanwhile", function()
		booted(function(w, config)
			w.engine.script({ function() config.acquire({}) end })
			refused(w, "scope-pending", function() return config.enable_group("sfb") end)
		end)
	end)
end)

helpers.describe("a choice the engine or a file cannot take", function()
	helpers.it("needs an engine", function()
		World.run(function(w)
			helpers.assert_true(w.config.init(nil, w.hot))
			local committed, reason = w.config.enable_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, "engine-not-initialized" })
			helpers.assert_eq(World.logged(w, "error", "Category 'sfb' enable refused: engine not initialized."), 1)
		end)
	end)

	helpers.it("needs an engine that answers its generation", function()
		booted(function(w, config)
			w.engine.mapping_state = false
			refused(w, "native-generation-unavailable", function() return config.enable_group("sfb") end)
		end)
	end)

	helpers.it("needs the personal file it was chosen for", function()
		booted(function(w, config)
			World.write(w.personal, "[[hc]]\n\"zz\" = { output = \"r\" }\n")
			refused(w, "stale-personal-source", function() return config.disable_group(ID) end)
			helpers.assert_eq(World.logged(w, "error", "the personal source binding is unavailable or stale."), 1)
		end)
	end)

	for _, case in ipairs({
		{ "a section no key path can name", function(c) return c.enable_new_sections("rolls", { "a.b" }) end },
		{ "an unnamed personal section", function(c) return c.enable_new_sections(ID, { "" }) end },
	}) do
		helpers.it("never writes " .. case[1], function()
			booted(function(w, config)
				local before = World.read(w.config_path)
				helpers.assert_eq(case[2](config), false)
				helpers.assert_eq(World.logged(w, "error", "invalid hotstring choice"), 1)
				helpers.assert_eq(World.read(w.config_path), before)
				helpers.assert_eq(w.engine.loads, 0)
			end)
		end)
	end

	helpers.it("refuses a personal preference spelled twice under another case", function()
		booted(function(w, config)
			refused(w, "ambiguous-personal-preference-owner", function() return config.disable_group(ID) end)
		end, CHOICES .. "[Hotstrings.Groups]\n\"" .. ID:upper() .. "\" = true\n")
	end)

	helpers.it("still writes an ordinary choice beside another spelling of it", function()
		booted(function(w, config)
			helpers.assert_eq(config.enable_group("sfb"), true)
		end, "[hotstrings.groups]\nSFB = true\nrolls = true\n")
	end)
end)

helpers.describe("what a committed choice leaves", function()
	helpers.it("drops a category's section table once every section is neutral", function()
		booted(function(_, config)
			helpers.assert_eq(config.toggle_section("rolls", "hc"), true)
			helpers.assert_nil(config.configuration_snapshot().choices.modules.rolls)
		end)
	end)

	helpers.it("keeps a dotted personal section as one literal key", function()
		booted(function(w, config)
			helpers.assert_eq(config.toggle_section(ID, "x.y"), true)
			helpers.assert_contains(World.read(w.config_path), "\"x.y\" = false")
			helpers.assert_true(config.init(w.engine, w.hot))
			config.load_all()
			helpers.assert_eq(config.is_section_checked(ID, "x.y"), false)
		end)
	end)
end)

helpers.describe("a published choice that could not be written", function()
	helpers.it("is taken back by the same engine before anything else runs", function()
		booted(function(w, config)
			unsettled(w)
			helpers.assert_eq(config.publication_pending(), true)
			local committed, reason = config.disable_group("rolls")
			helpers.assert_eq({ committed, reason }, { false, "personal-gate-inverse-pending" })
			recovered(w)
			helpers.assert_eq(w.engine.live[1].trigger, "a")
			helpers.assert_eq(#w.engine.live, 1)
			helpers.assert_eq(config.is_group_enabled("sfb"), false)
			helpers.assert_eq(config.enable_group("sfb"), true)
		end)
	end)

	helpers.it("stays owned while its lease was given away", function()
		booted(function(w, config)
			local owner = unsettled(w)
			w.engine.load = nil
			helpers.assert_true(config.release(owner))
			local loads = w.engine.loads
			helpers.assert_eq(config.retry_personal_gate_cleanup(), false)
			helpers.assert_eq(w.engine.loads, loads)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)

	helpers.it("is forgotten by a new initialization once its lease is gone", function()
		booted(function(w, config)
			local owner = unsettled(w)
			w.engine.load, w.refuse.write = nil, false
			helpers.assert_true(config.release(owner))
			helpers.assert_true(config.init(w.engine, w.hot))
			helpers.assert_eq(config.publication_pending(), false)
			local _, published = config.load_all()
			helpers.assert_true(published)
		end)
	end)

	helpers.it("is not reloaded again while only its release is owed", function()
		booted(function(w, config)
			unsettled(w)
			w.engine.load = nil
			local release = config.release
			config.release = function() return false end
			local loads = w.engine.loads
			helpers.assert_eq(config.retry_personal_gate_cleanup(), false)
			helpers.assert_eq(w.engine.loads, loads + 1)
			helpers.assert_eq(config.publication_pending(), true)
			config.release = release
			recovered(w)
			helpers.assert_eq(w.engine.loads, loads + 1)
		end)
	end)
end)

return helpers
