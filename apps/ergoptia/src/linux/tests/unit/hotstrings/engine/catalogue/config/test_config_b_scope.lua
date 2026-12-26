--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_scope.lua

--- ==============================================================================
--- MODULE: Hotstring Scope Entry Tests (Linux)
--- DESCRIPTION:
--- Rereads the choices, publishes and restores a candidate configuration, and
--- checks what each refusal leaves in memory and says in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local CHOICES = "[hotstrings.groups]\nrolls = true\n"

local function booted(body)
	World.booted({ choices = CHOICES, overrides = "[rolls]\ncolor = \"#111111\"\n",
		categories = { rolls = { sections = { hc = {} } }, sfb = {} } }, body)
end

local function held(body)
	booted(function(w, config)
		local owner = {}
		assert(config.acquire(owner))
		body(w, config, owner, config.configuration_snapshot())
	end)
end

local DOCUMENT = { hotstrings = { groups = { sfb = true } } }
local BYTES = "[rolls]\ncolor = \"#222222\"\n"

local function candidate(content) return { status = "ok", content = content } end

helpers.describe("rereading the choices", function()
	helpers.it("publishes what the file now says and redraws", function()
		booted(function(w, config)
			World.write(w.config_path, "[hotstrings.groups]\nsfb = true\n")
			helpers.assert_eq(config.refresh_choices(), true)
			helpers.assert_eq(config.is_group_enabled("sfb"), true)
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("waits for the scope that holds the configuration", function()
		held(function(w, config)
			local committed, reason = config.refresh_choices()
			helpers.assert_eq({ committed, reason }, { false, "scope-pending" })
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)

	helpers.it("answers why the file cannot be read", function()
		booted(function(w, config)
			World.write(w.config_path, "[hotstrings\n")
			local committed, reason = config.refresh_choices()
			helpers.assert_eq(committed, false)
			helpers.assert_true(reason:find("malformed", 1, true) ~= nil)
			helpers.assert_eq(World.logged(w, "error", "Hotstring choices refresh refused: "), 1)
			helpers.assert_eq(config.is_group_enabled("rolls"), true)
		end)
	end)

	helpers.it("keeps the previous choices when the engine refuses", function()
		booted(function(w, config)
			World.write(w.config_path, "[hotstrings.groups]\nsfb = true\n")
			w.engine.load = function() return false end
			local committed, reason = config.refresh_choices()
			helpers.assert_eq({ committed, reason }, { false, "engine-publication-refused" })
			helpers.assert_eq(config.is_group_enabled("sfb"), false)
			helpers.assert_eq(w.changes, 0)
		end)
	end)
end)

helpers.describe("applying a candidate configuration", function()
	helpers.it("takes its choices, overrides and source", function()
		held(function(_, config, owner)
			helpers.assert_eq(config.apply_configuration(owner, DOCUMENT, BYTES, candidate(BYTES)), true)
			helpers.assert_eq(config.configuration_snapshot().override_source, candidate(BYTES))
			helpers.assert_eq(config.resolve("rolls").color, "#222222")
		end)
		held(function(_, config, owner)
			helpers.assert_eq(config.apply_configuration(owner, DOCUMENT, "", { status = "absent" }), true)
		end)
	end)

	helpers.it("refuses a caller without the lease or a source that does not match", function()
		held(function(w, config, owner)
			local cases = {
				{ {}, BYTES, candidate(BYTES) },
				{ owner, BYTES, nil },
				{ owner, 5, { status = "ok", content = 5 } },
				{ owner, BYTES, candidate("other") },
				{ owner, BYTES, { status = "lost", content = BYTES } },
				{ owner, BYTES, { status = "absent" } },
				{ owner, "", { status = "absent", content = "x" } },
				{ owner, "", { status = "lost" } },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(config.apply_configuration(case[1], DOCUMENT, case[2], case[3]), false)
			end
			helpers.assert_eq(w.engine.loads, 0)
			helpers.assert_eq(World.logged(w, "error", ""), 0)
		end)
	end)

	helpers.it("names what is wrong in a document or an override file", function()
		held(function(w, config, owner, before)
			helpers.assert_eq(config.apply_configuration(owner, 5, BYTES, candidate(BYTES)), false)
			helpers.assert_eq(World.logged(w, "error", "hotstring configuration must be a table"), 1)
			helpers.assert_eq(config.apply_configuration(owner, DOCUMENT, "[broken", candidate("[broken")), false)
			helpers.assert_eq(World.logged(w, "error", "Candidate hotstring configuration refused: "), 2)
			helpers.assert_eq(World.logged(w, "error", "refused: true."), 0)
			helpers.assert_eq(World.logged(w, "error", "refused: table: "), 0)
			helpers.assert_eq(config.configuration_snapshot(), before)
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)

	helpers.it("puts the previous configuration back when the engine refuses", function()
		for _, republished in ipairs({ true, false }) do
			held(function(w, config, owner, before)
				w.engine.load = function(engine, mappings)
					if engine.loads == 1 or not republished then return false end
					engine.generation, engine.live = engine.generation + 1, mappings
					return true
				end
				helpers.assert_eq(config.apply_configuration(owner, DOCUMENT, BYTES, candidate(BYTES)), false)
				helpers.assert_eq(config.configuration_snapshot(), before)
				helpers.assert_eq(World.logged(w, "error", "refused (engine-publication-refused); previous catalogue "
					.. (republished and "republished." or "NOT republished.")), 1)
			end)
		end
	end)

	helpers.it("restores a snapshot only for the owner who holds it", function()
		held(function(_, config, owner, before)
			helpers.assert_eq(config.restore_configuration({}, before), false)
			helpers.assert_eq(config.restore_configuration(owner, "snapshot"), false)
			helpers.assert_eq(config.restore_configuration(owner, before), true)
		end)
	end)
end)

helpers.describe("the lease of a scope", function()
	helpers.it("is one at a time and released only by its owner", function()
		booted(function(_, config)
			local owner = {}
			helpers.assert_eq(config.acquire("owner"), false)
			helpers.assert_eq(config.acquire(owner), true)
			helpers.assert_eq(config.acquire({}), false)
			helpers.assert_eq(config.release({}), false)
			helpers.assert_eq(config.release(owner), true)
			helpers.assert_eq(config.release(owner), false)
		end)
	end)
end)

return helpers
