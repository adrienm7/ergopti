--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_binding.lua

--- ==============================================================================
--- MODULE: Personal Source Binding Tests (Linux)
--- DESCRIPTION:
--- Captures a personal file's gate owner, moves each thing it was captured from
--- and checks it stops being current; then checks which metadata controls the
--- owner offers for the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID, OTHER = World.ID, World.OTHER

local function booted(body, options)
	World.personal(options or {}, body)
end

local function captured(body, options)
	booted(function(w, config)
		local binding = assert(config.personal_file_scope_binding(ID))
		helpers.assert_eq(binding.current(), true)
		body(w, config, binding)
	end, options)
end

--- Each way the captured owner can stop being the one on the machine.
local MOVES = {
	["the file changed"] = function(w) World.write(w.source, World.SOURCE .. "\n# edited\n") end,
	["the engine took another image"] = function(w) w.engine.generation = w.engine.generation + 1 end,
	["the categories were replaced"] = function(_, config) config._set_categories_for_test({ [ID] = {} }) end,
	["another folder was opened"] = function(w, config) assert(config.init(w.engine, w.dir)) end,
	["another engine took over"] = function(w, config)
		local engine = { generation = w.engine.generation, load_mappings = w.engine.load_mappings,
			mapping_state = function(self) return { generation = self.generation } end }
		assert(config.init(engine, w.hot))
	end,
	["a second file appeared"] = function(w) World.add(w, "mine/other.toml") end,
	["the file is no longer listed"] = function(w) w.found[w.hot] = {} end,
	["the folder cannot be listed"] = function(w) w.unlistable[w.hot] = "refused" end,
	["the file is listed under another spelling"] = function(w) w.found[w.hot] = { w.hot .. "//" .. World.FILE } end,
	["its earlier name gained an override"] = function(_, config) config._set_overrides_for_test({ words = {} }) end,
}

helpers.describe("a captured personal source owner", function()
	for name, move in pairs(MOVES) do
		helpers.it("is stale once " .. name, function()
			captured(function(w, config, binding)
				move(w, config)
				helpers.assert_eq(binding.current(), false)
			end)
		end)
	end

	helpers.it("is stale once a reload replaced the inventory alone", function()
		local kept = { sections = { hc = {} } }
		booted(function(w, config)
			w.catalogue_answer = { committed = true, errors = 0, categories = { [ID] = kept }, mappings = {} }
			config.load_all()
			local binding = assert(config.personal_file_scope_binding(ID))
			w.engine.load = function() return true end
			config.load_all()
			helpers.assert_eq(binding.current(), false)
		end)
	end)

	helpers.it("is not offered by an engine that gives no generation", function()
		booted(function(w, config)
			w.engine.mapping_state = false
			helpers.assert_nil(config.personal_file_scope_binding(ID))
		end)
	end)

	helpers.it("is stale while an override inverse is still owed", function()
		captured(function(w, config, binding)
			w.engine.load = function() return false end
			World.refuse_release(w, 2)
			helpers.assert_eq(config.set_override("rolls", nil, "priority", 7), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(binding.current(), false)
		end)
	end)

	helpers.it("is stale while a choice inverse is still owed", function()
		booted(function(w, config)
			local binding
			w.on.write = function() binding = assert(config.personal_file_scope_binding(ID)) end
			w.refuse.write = true
			w.engine.load = function(engine, mappings)
				if engine.loads > 1 then return false end
				engine.generation, engine.live = engine.generation + 1, mappings
				return true
			end
			helpers.assert_eq(config.toggle_section(ID, "hc"), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(binding.current(), false)
		end)
	end)
end)

helpers.describe("the metadata controls of a personal file", function()
	local BAD = "color = \"zz\"\n"

	local function unavailable(overrides, id)
		local answer
		booted(function(_, config) answer = config.personal_metadata_controls(id or ID) end,
			{ overrides = overrides })
		return answer and { answer.file.color, answer.sections.hc.color }
	end

	helpers.it("are all offered for a sound file", function()
		helpers.assert_eq(unavailable(nil), { false, false })
	end)

	helpers.it("are withdrawn by an unsound override of the file or its earlier name", function()
		helpers.assert_eq(unavailable("[\"" .. ID .. "\"]\n" .. BAD), { true, true })
		helpers.assert_eq(unavailable("[words]\n" .. BAD), { true, true })
	end)

	helpers.it("read the file's own override before the earlier name's", function()
		helpers.assert_eq(unavailable("[\"" .. ID .. "\"]\ncolor = \"#123456\"\n[words]\n" .. BAD), { false, false })
	end)

	helpers.it("are not offered for a stale or unknown source", function()
		booted(function(w, config)
			helpers.assert_nil(config.personal_metadata_controls(OTHER))
			World.write(w.source, World.SOURCE .. "\n# edited\n")
			helpers.assert_nil(config.personal_metadata_controls(ID))
		end)
	end)

	helpers.it("cover a file whose category lists no section", function()
		booted(function(_, config)
			config._set_categories_for_test({ [ID] = {} })
			helpers.assert_eq(config.personal_metadata_controls(ID).sections, {})
		end)
	end)
end)

return helpers
