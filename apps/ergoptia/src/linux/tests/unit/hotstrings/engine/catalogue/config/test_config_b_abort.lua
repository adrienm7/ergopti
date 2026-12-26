--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_abort.lua

--- ==============================================================================
--- MODULE: Personal Metadata Abort Tests (Linux)
--- DESCRIPTION:
--- Breaks a metadata edit at each step, from the engine reload to the last
--- check, and requires the file, the override file and the live image back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID
local LEGACY = "[words]\ncolor = \"#111111\"\n[words.hc]\ncolor = \"#222222\"\n"
local CHOSEN = "[hotstrings.groups]\nwords = true\n[hotstrings.modules.words]\nhc = true\n"

local function booted(body, options)
	options = options or { overrides = LEGACY, choices = CHOSEN }
	World.personal(options, function(w, config)
		World.add(w, "mine/other.toml")
		config.load_all()
		w.engine.loads = 0
		body(w, config)
	end)
end

local function edit(config, color)
	return config.set_personal_metadata(ID, "hc", "color", color or "#333333")
end

--- Counts the publications of either file, from here on.
local function publications(w)
	local seen = { n = 0 }
	World.on_publish(w, w.source, function() seen.n = seen.n + 1 end)
	World.on_publish(w, w.override_path, function() seen.n = seen.n + 1 end)
	return seen
end

--- The edit answers false and leaves both files and the catalogue as before.
local function aborted(w, config)
	local source, overrides = World.read(w.source), World.read(w.override_path)
	local live = config.palette_mappings()[1].record
	helpers.assert_eq(edit(config), false)
	helpers.assert_eq(World.read(w.source), source)
	helpers.assert_eq(World.read(w.override_path), overrides)
	helpers.assert_eq(config.publication_pending(), false)
	helpers.assert_eq(config.palette_mappings()[1].record, live)
	helpers.assert_eq(w.changes, 0)
end

local function other(w) World.write(w.hot .. "/mine/other.toml", World.SOURCE .. "\n# edited\n") end

--- Runs a hook inside the first engine reload, which then answers as told.
local function on_reload(w, hook, answer, hold)
	w.engine.load = function(engine, mappings)
		if engine.loads > 1 then
			engine.generation, engine.live = engine.generation + 1, mappings
			return true
		end
		if not hold then engine.generation, engine.live = engine.generation + 1, mappings end
		if hook then hook() end
		return answer
	end
end

helpers.describe("an edit the reload does not confirm", function()
	helpers.it("goes through in this world when nothing breaks", function()
		booted(function(w, config)
			helpers.assert_eq(edit(config), true)
			helpers.assert_true(World.read(w.source):find("#333333", 1, true) ~= nil)
			helpers.assert_nil(World.read(w.override_path):find("#222222", 1, true))
		end)
	end)

	-- The colour the file and its override already give: it matches even when the
	-- reload did not take, so only the reload's own checks can stop the edit.
	local COLOURED = "[_meta.sections.hc]\ncolor = \"#222222\"\n\n" .. World.SOURCE
	for name, reload in pairs({ ["a refused publication that moved the engine"] = { false },
		["an engine that accepted without a new image"] = { true, true } }) do
		helpers.it("stops at " .. name, function()
			booted(function(w, config)
				on_reload(w, nil, reload[1], reload[2])
				local writes = publications(w)
				helpers.assert_eq(edit(config, "#222222"), false)
				helpers.assert_eq(writes.n, 0)
				-- That engine state is nobody's: the lease stays held, and the
				-- owner claims no override bytes it never wrote.
				helpers.assert_eq(config.publication_pending(), true)
				helpers.assert_eq(config.configuration_snapshot().override_source.content, World.read(w.override_path))
			end, { overrides = LEGACY, choices = CHOSEN, source = COLOURED })
		end)
	end

	helpers.it("writes nothing when another source moved during the reload", function()
		booted(function(w, config)
			on_reload(w, function() other(w) end, true)
			local writes = publications(w)
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(writes.n, 0)
		end)
	end)

	helpers.it("writes nothing when the published value is not the chosen one", function()
		booted(function(w, config)
			w.blind = true
			aborted(w, config)
		end)
	end)

	helpers.it("writes nothing once the runtime is no longer the one it staged", function()
		booted(function(w, config)
			on_reload(w, function() w.engine.script({ [3] = "unknown" }) end, true)
			local writes = publications(w)
			aborted(w, config)
			helpers.assert_eq(writes.n, 0)
		end)
	end)
end)

helpers.describe("an edit broken between its two writes", function()
	helpers.it("stops when the override file refuses", function()
		booted(function(w, config)
			World.on_publish(w, w.override_path, function() w.refuse.publish = true end)
			local source = World.read(w.source)
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(World.read(w.source), source)
			helpers.assert_eq(config.publication_pending(), false)
		end)
	end)

	helpers.it("takes the override back when the runtime moved", function()
		booted(function(w, config)
			World.on_publish(w, w.override_path, function() w.engine.script({ "unknown" }) end)
			aborted(w, config)
		end)
	end)

	helpers.it("takes the override back when another source moved", function()
		booted(function(w, config)
			World.on_publish(w, w.override_path, function() other(w) end)
			aborted(w, config)
		end)
	end)

	helpers.it("takes the override back when the source refuses", function()
		booted(function(w, config)
			World.on_publish(w, w.source, function() w.refuse.publish = true end)
			World.on_publish(w, w.override_path, false, function() w.refuse.publish = false end)
			aborted(w, config)
		end)
	end)

end)

helpers.describe("an edit broken between its two writes, continued", function()
	helpers.it("leaves the source alone once the overrides were replaced under it", function()
		booted(function(w, config)
			local before, writes = World.read(w.source), 0
			World.on_publish(w, w.override_path, function() config._set_overrides_for_test({}) end)
			World.on_publish(w, w.source, function() writes = writes + 1 end)
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(writes, 0)
			helpers.assert_eq(World.read(w.source), before)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)

	helpers.it("does not commit when the overrides are replaced during the source write", function()
		booted(function(w, config)
			World.on_publish(w, w.source, function() config._set_overrides_for_test({}) end)
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(config.publication_pending(), true)
		end, {})
	end)

	helpers.it("takes both files back when the runtime moved after the source", function()
		booted(function(w, config)
			World.on_publish(w, w.source, function() w.engine.script({ "unknown" }) end)
			aborted(w, config)
		end)
	end)

	helpers.it("does not commit an edit that changes no byte once the runtime moved", function()
		booted(function(w, config)
			World.on_publish(w, w.source, function() w.engine.script({ "unknown" }) end)
			helpers.assert_eq(edit(config, "#222222"), false)
			helpers.assert_eq(config.publication_pending(), false)
		end, { source = "[_meta.sections.hc]\ncolor = \"#222222\"\n\n" .. World.SOURCE })
	end)

	helpers.it("keeps the inverse owed while another source stays moved", function()
		booted(function(w, config)
			local before = World.read(w.source)
			World.on_publish(w, w.source, function() other(w) end)
			helpers.assert_eq(edit(config), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(World.read(w.source), before)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			World.write(w.hot .. "/mine/other.toml", World.SOURCE)
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(config.publication_pending(), false)
		end)
	end)
end)

return helpers
