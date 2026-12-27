--- tests/unit/keyboard/engine/layers/test_nav_layer_import.lua

--- ==============================================================================
--- MODULE: Recommended Navigation Layer Import (macOS)
--- DESCRIPTION:
--- A key set to hold the layer brings the layer with it. These tests hold what
--- the person is told of it, and the order that protects their file: the layer
--- first, then the setting, and the created file taken back when the setting is
--- refused, before any other hold may change.
---
--- COVERAGE:
--- 1. Where the import reads and writes, what it answers and what it logs.
--- 2. An undo or a wheel owner that refuses or raises.
--- 3. The debt of a refused cleanup, one record after the other.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local LAYER = "keyboard.engine.layers.nav_layer"
local OWN_FILES = { name = "the driver's file adapter" }





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- Runs a scenario with doubles for the preset, the folders and the wheel.
--- @param scenario function(layer, world, log)
local function with_layer(scenario)
	local world = { imports = {}, undone = {}, reconciles = 0 }
	world.import = function() return { status = "imported", path = "/config/layers.toml" } end
	world.undo = function() return true end
	world.reconcile = function() return true end
	Recorded.with(LAYER, {
		["core.fs.engine.paths"] = { shared_root = function() return "/shared" end,
			shared = function(rel) return helpers.shared(rel) end },
		["settings.engine.paths"] = { get_config_dir = function() return "/config" end },
		["core.fs.adapters.file_system"] = OWN_FILES,
		["layouts.engine.layers.preset"] = {
			IMPORTED = "imported", KEPT = "kept",
			import_if_absent = function(opts)
				world.imports[#world.imports + 1] = opts
				return world.import()
			end,
			undo = function(record, adapter)
				world.undone[#world.undone + 1] = { record, adapter }
				return world.undo(record)
			end,
		},
		["shortcuts.engine.layer_wheel"] = { reconcile = function()
			world.reconciles = world.reconciles + 1
			return world.reconcile()
		end },
	}, function(layer, log) scenario(layer, world, log) end)
end





-- ==================================
-- ==================================
-- ======= 2/ Import and undo =======
-- ==================================
-- ==================================

helpers.describe("Recommended navigation layer import", function()
	helpers.it("writes where it is told, the driver's own folders by default", function()
		with_layer(function(layer, world)
			local decode = require("core.text.engine.toml_codec").decode
			layer.import_recommended()
			layer.import_recommended({ shared_root = "/other", config_dir = "/wizard", file_adapter = "adapter" })
			helpers.assert_true(world.imports[1].file_adapter == OWN_FILES)
			helpers.assert_eq({ world.imports[1].shared_root, world.imports[1].config_dir }, { "/shared", "/config" })
			helpers.assert_eq(world.imports[2], { shared_root = "/other", config_dir = "/wizard", toml_decode = decode,
				file_adapter = "adapter" })
			helpers.assert_true(world.imports[1].toml_decode == decode)
		end)
	end)

	helpers.it("answers and logs whether the layer was created, kept or refused", function()
		local failed = { path = "/config/layers.toml" }
		local cases = {
			{ import = function() return { status = "imported", path = "/config/layers.toml" } end,
				level = "success", says = "Recommended navigation layer imported into '/config/layers.toml'." },
			{ import = function() return { status = "kept", path = "/config/layers.toml" } end,
				level = "success", says = "'/config/layers.toml' is kept as the user's own layer." },
			{ import = function() return { status = "kept", path = "/config/layers.toml", detail = "a link" } end,
				level = "success", says = "'/config/layers.toml' is kept as the user's own layer (a link)." },
			{ import = function() return nil, "disk full", failed end, answer = { nil, "disk full", failed },
				level = "error", says = "The recommended navigation layer was not imported: disk full." },
			{ import = function() error("no preset", 0) end, answer = { nil, "no preset" },
				level = "error", says = "The recommended navigation layer was not imported: no preset." },
		}
		for _, case in ipairs(cases) do
			with_layer(function(layer, world, log)
				world.import = case.import
				local answer = { layer.import_recommended() }
				helpers.assert_eq(answer, case.answer or { (case.import()) })
				helpers.assert_eq(log.text(case.level), case.says)
				helpers.assert_eq(log.count("success") + log.count("error"), 1, "one outcome")
				helpers.assert_contains(log.text("start"), "'/config'")
				helpers.assert_eq(log.lines[1].channel, "karabiner.nav_layer")
			end)
		end
	end)
end)

helpers.describe("Recommended navigation layer undo", function()
	helpers.it("undoes an import through its adapter, and names a file it could not remove", function()
		with_layer(function(layer, world, log)
			local record = { path = "/config/layers.toml" }
			helpers.assert_eq(layer.undo_import(record), true)
			helpers.assert_eq(layer.undo_import(record, "adapter"), true)
			helpers.assert_true(world.undone[1][2] == OWN_FILES)
			helpers.assert_eq(world.undone[2], { record, "adapter" })
			helpers.assert_eq(log.count("error"), 0)
			world.undo = function() return false, "busy" end
			helpers.assert_eq(layer.undo_import(record), false)
			helpers.assert_eq(log.text("error"),
				"The navigation layer '/config/layers.toml' could not be removed again: busy.")
			log.clear()
			helpers.assert_eq(layer.undo_import(nil), false)
			helpers.assert_contains(log.text("error"), "'nil'")
			world.undo = function() return "done" end
			helpers.assert_eq(layer.undo_import(record), false, "only an acknowledged undo counts")
		end)
	end)

	helpers.it("says when the scroll wheel does not follow yet", function()
		with_layer(function(layer, world, log)
			layer.reconcile_wheel("Wizard")
			helpers.assert_eq({ world.reconciles, log.count("warn") }, { 1, 0 })
			for _, case in ipairs({
				{ function() return false end, "(its owner refused them)" }, { function() return nil end, "(its owner refused them)" },
				{ function() error("tap lost", 0) end, "(tap lost)" },
			}) do
				log.clear()
				world.reconcile = case[1]
				layer.reconcile_wheel("Wizard")
				helpers.assert_eq(log.count("warn"), 1)
				helpers.assert_contains(log.text("warn"), "Wizard: ")
				helpers.assert_contains(log.text("warn"), case[2])
			end
		end)
	end)

	helpers.it("knows which recommended keys enter the layer", function()
		with_layer(function(layer)
			local presets = { tab = { "tab", "layer" }, caps = { "layer", "none" }, bad = "layer" }
			local cases = { { { "tab" }, true }, { { "caps", "tab" }, true }, { { "caps" }, false }, { { "bad" }, false },
				{ { "ghost" }, false }, { {}, false } }
			for _, case in ipairs(cases) do
				helpers.assert_eq(layer.recommendation_enters_layer(case[1], presets), case[2])
			end
			for _, inputs in ipairs({ { "tab", presets }, { { "tab" }, "presets" } }) do
				local ok, err = pcall(function()
					local enters = layer.recommendation_enters_layer(inputs[1], inputs[2])
					return enters
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "nav_layer.recommendation_enters_layer needs the key ids and the presets")
				helpers.assert_contains(tostring(err), "test_nav_layer_import", "the message points at the caller")
			end
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ A hold committed =======
-- ===================================
-- ===================================

helpers.describe("Navigation layer hold commit", function()
	helpers.it("imports the layer before the setting, only for a key that enters it", function()
		for _, case in ipairs({
			{ action = "layer", status = "imported", imports = 1, reconciles = 1 },
			{ action = "layer", status = "kept", imports = 1, reconciles = 0 },
			{ action = "none", status = "imported", imports = 0, reconciles = 0 },
		}) do
			with_layer(function(layer, world)
				world.import = function() return { status = case.status, path = "/config/layers.toml" } end
				local imported
				local committed = layer.commit_hold("Tab", case.action, function()
					imported = #world.imports
					return true
				end)
				helpers.assert_eq(committed, true)
				helpers.assert_eq({ imported, world.reconciles, #world.undone }, { case.imports, case.reconciles, 0 })
			end)
		end
	end)

	helpers.it("takes the created file back when the setting is refused", function()
		with_layer(function(layer, world)
			for _, refusal in ipairs({ false, "later" }) do
				helpers.assert_eq(layer.commit_hold("Tab", "layer", function() return refusal end), refusal)
			end
			helpers.assert_eq(#world.undone, 2)
			helpers.assert_eq(world.undone[1][1], { status = "imported", path = "/config/layers.toml" })
			helpers.assert_eq(layer.commit_hold("Tab", "none", function() return false end), false)
			helpers.assert_eq({ #world.undone, world.reconciles }, { 2, 0 })
		end)
	end)

	helpers.it("refuses the setting when the layer cannot be imported", function()
		with_layer(function(layer, world, log)
			local commits, failed = 0, { path = "/config/layers.toml" }
			local function commit() commits = commits + 1; return true end
			world.import = function() return nil, "disk full" end
			helpers.assert_eq(layer.commit_hold("Tab", "layer", commit), false)
			helpers.assert_contains(log.text("error"),
				"Tab refused: the recommended navigation layer cannot be imported (disk full).")
			helpers.assert_eq(#world.undone, 0, "nothing was written, nothing is cleaned")
			world.import = function() return nil, "lock refused", failed end
			helpers.assert_eq(layer.commit_hold("Tab", "layer", commit), false)
			helpers.assert_true(world.undone[1][1] == failed)
			helpers.assert_eq(commits, 0)
		end)
	end)
end)

helpers.describe("Navigation layer hold cleanup debt", function()
	helpers.it("cleans one refused import after the other before any hold may change", function()
		with_layer(function(layer, world, log)
			local first, second, refused = { path = "first" }, { path = "second" }, nil
			world.undo = function(record)
				if record == refused then error("lock lost", 0) end
				return true
			end
			refused = first
			helpers.assert_eq(layer.undo_owned(first), false)
			helpers.assert_contains(log.text("error"), "cleanup remains pending; hold change refused")
			refused = second
			helpers.assert_eq(layer.undo_owned(second), false, "the first is settled, the second is not")
			helpers.assert_eq(layer.commit_hold("Tab", "none", function() error("must not run", 0) end), false)
			helpers.assert_eq({ layer.import_owned() }, { nil, "navigation layer cleanup remains pending" })
			helpers.assert_eq(#world.imports, 0)
			refused = nil
			helpers.assert_eq(layer.undo_owned(nil), true)
			local settled = #world.undone
			helpers.assert_eq(layer.commit_hold("Tab", "none", function() return true end), true)
			helpers.assert_eq(#world.undone, settled, "a settled record is forgotten")
			helpers.assert_true(world.undone[settled][1] == second)
		end)
	end)

	helpers.it("refuses a hold asked from inside a cleanup, then serves the next one", function()
		with_layer(function(layer, world)
			local inner = {}
			world.undo = function()
				inner[#inner + 1] = layer.commit_hold("Tab", "none", function() return true end)
				return true
			end
			helpers.assert_eq(layer.undo_owned({ path = "first" }), true)
			helpers.assert_eq(inner, { false })
			helpers.assert_eq(layer.commit_hold("Tab", "none", function() return true end), true)
			helpers.assert_eq(layer.undo_owned({ path = "second" }), true, "a later cleanup runs as the first did")
		end)
	end)

	helpers.it("answers the wizard's import, and cleans the one that failed", function()
		with_layer(function(layer, world)
			local failed = { path = "/wizard/layers.toml" }
			helpers.assert_eq({ layer.import_owned({ config_dir = "/wizard" }) },
				{ { status = "imported", path = "/config/layers.toml" } })
			helpers.assert_eq(world.imports[1].config_dir, "/wizard")
			world.import = function() return nil, "disk full" end
			helpers.assert_eq({ layer.import_owned() }, { nil, "disk full" })
			helpers.assert_eq(#world.undone, 0)
			world.import = function() return nil, "lock refused", failed end
			helpers.assert_eq({ layer.import_owned() }, { nil, "lock refused" })
			helpers.assert_true(world.undone[1][1] == failed)
		end)
	end)
end)
