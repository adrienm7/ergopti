--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_priority.lua

--- ==============================================================================
--- MODULE: Hotstring Priority Publication Tests (Linux)
--- DESCRIPTION:
--- Publishes a priority edit while the engine refuses it, moves underneath it or
--- cannot answer, and checks that the file and the live hotstrings stay or come
--- back as they were, held until the engine can take the previous catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local SOURCE = "[rolls]\ncolor = \"#111111\"\n"

local function booted(body)
	World.run(function(w)
		World.write(w.override_path, SOURCE)
		w.mappings = { { trigger = "pq", replacement = "r", group = "rolls", section = "hc",
			_catalogue_priority = true } }
		w.categories = { rolls = { sections = { hc = {} } } }
		w.hot = World.put(w, "rolls.toml", "")
		World.write(w.config_path, "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n")
		World.boot(w)
		w.engine.loads = 0
		body(w, w.config)
	end)
end

local function edit(config) return config.set_override("rolls", nil, "priority", 40) end

local function unchanged(w)
	helpers.assert_eq(World.read(w.override_path), SOURCE)
	helpers.assert_eq(w.changes, 0)
end

local function settled(w)
	unchanged(w)
	helpers.assert_eq(w.config.publication_pending(), false)
	local _, published = w.config.load_all()
	helpers.assert_true(published, "the owner must accept a later load")
end

local function advance(engine) engine.generation = engine.generation + 1 end

helpers.describe("priority publication", function()
	helpers.it("puts the new priority on the live hotstring and in the file", function()
		booted(function(w, config)
			helpers.assert_eq(edit(config), true)
			helpers.assert_eq(w.engine.live[1].priority, 40)
			helpers.assert_contains(World.read(w.override_path), "priority = 40")
			helpers.assert_eq(config.publication_pending(), false)
			local _, published = config.load_all()
			helpers.assert_true(published, "no reservation may outlive the edit")
		end)
	end)

	for _, case in ipairs({
		{ "has no generation port", function(w) w.engine.mapping_state = false end },
		{ "answers a generation that is not a number", function(w) w.engine.script({ "1" }) end },
		{ "answers a negative generation", function(w) w.engine.generation = -1 end },
		{ "answers a fractional generation", function(w) w.engine.generation = 1.5 end },
	}) do
		helpers.it("refuses an engine that " .. case[1], function()
			booted(function(w, config)
				case[2](w)
				helpers.assert_eq(edit(config), false)
				helpers.assert_eq(w.engine.loads, 0)
				unchanged(w)
			end)
		end)
	end

	helpers.it("refuses an engine that is not one, without raising", function()
		World.run(function(w)
			for _, engine in ipairs({ true, 7 }) do
				helpers.assert_true(w.config.init(engine, w.hot))
				helpers.assert_eq(edit(w.config), false)
			end
		end)
	end)

	helpers.it("yields to a scope that takes the configuration first", function()
		booted(function(w, config)
			w.engine.script({ function() config.acquire({}) end })
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(w.engine.loads, 0)
			unchanged(w)
		end)
	end)
end)

helpers.describe("a priority edit while the engine moves", function()
	helpers.it("publishes nothing when the engine moves before the load", function()
		booted(function(w, config)
			w.engine.script({ nil, 99 })
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(World.logged(w, "error", "its exact runtime inverse remains owned"), 1)
			helpers.assert_eq(w.engine.loads, 0)
			unchanged(w)
		end)
	end)

	helpers.it("writes nothing when the engine moves right after the load", function()
		booted(function(w, config)
			local writes = 0
			w.on.publish = function() writes = writes + 1 end
			w.engine.script({ nil, nil, nil, 99 })
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(writes, 0)
			settled(w)
		end)
	end)

	helpers.it("writes nothing when the engine moves while the file is prepared", function()
		booted(function(w, config)
			local writes = 0
			w.on.publish = function() writes = writes + 1 end
			w.on.prepare = function() advance(w.engine) end
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(writes, 0)
			unchanged(w)
		end)
	end)

	helpers.it("claims nothing when the engine looks moved just before the write", function()
		booted(function(w, config)
			w.engine.script({ nil, nil, nil, nil, 99 })
			helpers.assert_eq(edit(config), false)
			unchanged(w)
		end)
	end)

	helpers.it("restores the file when the engine moves after it was written", function()
		booted(function(w, config)
			w.engine.script({ nil, nil, nil, nil, nil, 99 })
			helpers.assert_eq(edit(config), false)
			settled(w)
		end)
	end)
end)

helpers.describe("a priority edit the engine refuses", function()
	helpers.it("releases at once an engine that simply refuses", function()
		booted(function(w, config)
			w.engine.load = function() w.engine.load = nil; return false end
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(w.engine.loads, 1)
			settled(w)
		end)
	end)

	helpers.it("releases at once an engine that accepts without advancing", function()
		booted(function(w, config)
			w.engine.load = function() w.engine.load = nil; return true end
			helpers.assert_eq(edit(config), false)
			settled(w)
		end)
	end)

	helpers.it("writes nothing when the engine refuses a load it applied", function()
		booted(function(w, config)
			local writes = 0
			w.on.publish = function() writes = writes + 1 end
			w.engine.load = function(engine) w.engine.load = nil; advance(engine); return false end
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(writes, 0)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)

	helpers.it("does not reload an engine whose refusal it could confirm before it went silent", function()
		booted(function(w, config)
			w.engine.load = function() w.engine.load = nil; return false end
			w.engine.script({ nil, nil, nil, 99, 99 })
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(w.engine.loads, 1)
			settled(w)
		end)
	end)

	helpers.it("reloads the previous catalogue when the engine never confirmed its refusal", function()
		booted(function(w, config)
			w.engine.load = function() w.engine.load = nil; return false end
			w.engine.script({ nil, nil, 99, 99, 99 })
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(w.engine.loads, 2)
			settled(w)
		end)
	end)

	helpers.it("forgets an unsettled edit at a new initialization once its lease is gone", function()
		booted(function(w, config)
			local owner
			local acquire = config.acquire
			config.acquire = function(candidate) owner = candidate; return acquire(candidate) end
			w.engine.load = function(engine) w.engine.load = nil; advance(engine); return false end
			helpers.assert_eq(edit(config), false)
			helpers.assert_true(config.release(owner))
			helpers.assert_true(config.init(w.engine, w.hot))
			helpers.assert_eq(config.publication_pending(), false)
			local _, published = config.load_all()
			helpers.assert_true(published)
		end)
	end)

	helpers.it("holds the edit until its release is acknowledged, then keeps what was written", function()
		booted(function(w, config)
			local release = config.release
			config.release = function() config.release = release; return false end
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(w.engine.loads, 1)
			helpers.assert_contains(World.read(w.override_path), "priority = 40")
			helpers.assert_eq(config.publication_pending(), false)
		end)
	end)
end)

helpers.describe("priority resolution at load", function()
	local ID = "rolls"
	local function priority_of(overrides, category, declared)
		local found
		World.run(function(w)
			World.write(w.override_path, overrides or "")
			World.write(w.config_path, "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n")
			w.categories = { [ID] = category or { sections = { hc = {} } } }
			w.mappings = { { trigger = "pq", group = ID, section = "hc", _catalogue_priority = true,
				_declared_priority = declared } }
			World.boot(w)
			found = w.engine.live[1].priority
		end)
		return found
	end
	local meta = { priority = 4, sections = { hc = { priority = 3 } } }
	local bare = { priority = 4, sections = { hc = {} } }
	local user = "[rolls]\npriority = 2\n[rolls.hc]\npriority = 1\n"

	helpers.it("takes the declared, user section, user, file section, then file rung", function()
		helpers.assert_eq(priority_of(user, meta, 9), 9)
		helpers.assert_eq(priority_of(user, meta), 1)
		helpers.assert_eq(priority_of("[rolls]\npriority = 2\n", meta), 2)
		helpers.assert_eq(priority_of("[rolls.hc]\ncolor = \"#111111\"\n", meta), 3)
		helpers.assert_eq(priority_of(nil, meta), 3)
		helpers.assert_eq(priority_of(nil, bare), 4)
		helpers.assert_eq(priority_of(nil, nil), 10)
	end)

	helpers.it("leaves a provider's own priority and gives a missing one its tier", function()
		World.run(function(w)
			w.config.set_extra_mappings_provider(function()
				return { { trigger = "a", group = "personal", priority = 77 }, { trigger = "b", group = "personal" } }
			end)
			World.boot(w)
			helpers.assert_eq(w.engine.live[1].priority, 77)
			helpers.assert_eq(w.engine.live[2].priority, 50)
		end)
	end)
end)

return helpers
