--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_restore.lua

--- ==============================================================================
--- MODULE: Refused Choice Restore Tests (Linux)
--- DESCRIPTION:
--- Refuses a choice after the engine took it and requires every part of the
--- previous runtime back, including the loader's own source snapshots.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID

--- A loader that can capture the source snapshots an inverse republishes.
local function with_snapshots(body)
	World.personal({}, function(w, config)
		local receipt = { "held" }
		package.loaded["hotstrings.engine.loader"].capture_source_snapshots = function() return receipt end
		w.refuse.write = true
		body(w, config, receipt)
	end)
end

local function toggle(config) return config.toggle_section(ID, "hc") end

helpers.describe("a refused write after publication", function()
	helpers.it("brings back the sources, the parse count and the choices", function()
		local common = { choices = "[hotstrings.groups]\nrolls = true\n", categories = { rolls = {}, sfb = {} } }
		World.personal(common, function(w, config)
			World.add(w, "mine/other.toml")
			w.errors = 2
			w.refuse.write = true
			helpers.assert_eq(config.enable_group("sfb"), false)
			helpers.assert_eq(#config.personal_file_sources(), 1)
			helpers.assert_eq(config.parse_error_count(), 0)
			helpers.assert_eq(config.is_group_enabled("sfb"), false)
			helpers.assert_eq(config.publication_pending(), false)
		end)
	end)

	helpers.it("republishes the loader's source snapshots", function()
		with_snapshots(function(w, config, receipt)
			helpers.assert_eq(toggle(config), false)
			helpers.assert_eq(w.committed_receipts, { receipt })
		end)
	end)

	helpers.it("raises when the loader refuses those snapshots", function()
		with_snapshots(function(w, config)
			w.refuse.receipt = true
			local ok, err = pcall(toggle, config)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("inverse source receipt refused", 1, true) ~= nil)
		end)
	end)

	helpers.it("asks for no snapshot when none was captured", function()
		World.personal({}, function(w, config)
			w.refuse.write, w.refuse.receipt = true, true
			helpers.assert_eq(toggle(config), false)
			helpers.assert_eq(config.publication_pending(), false)
		end)
	end)
end)

helpers.describe("an engine that will not take the previous image back", function()
	--- Refuses the write, then answers the restoring reload as told.
	local function held(restoring)
		World.personal({}, function(w, config)
			w.refuse.write = true
			w.engine.load = function(engine, mappings)
				if engine.loads > 1 then return restoring(engine) end
				engine.generation, engine.live = engine.generation + 1, mappings
				return true
			end
			helpers.assert_eq(toggle(config), false)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end

	helpers.it("keeps the lease when it raises", function()
		held(function() error("refused") end)
	end)

	helpers.it("keeps the lease when it moves and still refuses", function()
		held(function(engine) engine.generation = engine.generation + 1; return false end)
	end)

	helpers.it("keeps the lease when it accepts without a new image", function()
		held(function() return true end)
	end)

	helpers.it("keeps the lease when its generation cannot be read first", function()
		World.personal({}, function(w, config)
			w.refuse.write = true
			w.engine.load = function(engine, mappings)
				if engine.loads > 1 then return false end
				engine.generation, engine.live = engine.generation + 1, mappings
				return true
			end
			helpers.assert_eq(toggle(config), false)
			w.engine.load = nil
			local loads = w.engine.loads
			w.engine.script({ [2] = "unknown" })
			helpers.assert_eq(config.retry_personal_gate_cleanup(), false)
			helpers.assert_eq(w.engine.loads, loads)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)
end)

return helpers
