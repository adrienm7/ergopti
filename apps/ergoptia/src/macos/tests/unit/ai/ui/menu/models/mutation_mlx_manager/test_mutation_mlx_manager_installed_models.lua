--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_installed_models.lua

--- ==============================================================================
--- MODULE: MLX Installed Models Scan
--- DESCRIPTION:
--- Which preset models the MLX manager reports as installed from the Hugging
--- Face cache, what it refuses to count, and how long one scan is reused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world, model = Fixture.with_world, Fixture.model
local SNAPSHOTS = Fixture.HUB .. "models--org--repo/snapshots"

--- Scans a cache holding "org/repo", changed by the test before the scan.
--- @param change function|nil Receives the world.
--- @param inspect function|nil Receives the world after the scan.
--- @return table installed
local function scan(change, inspect)
	local installed
	with_world(function(world)
		world.cache_model("org/repo")
		if change then change(world) end
		installed = world.build({}, Fixture.presets(model("m", "org/repo"))).get_installed_models()
		if inspect then inspect(world) end
	end)
	return installed
end





-- =============================================
-- =============================================
-- ======= 1/ What Is An Installed Model =======
-- =============================================
-- =============================================

helpers.describe("MLX installed models scan", function()
	helpers.it("reports the presets whose weights are cached, across providers, families and URL schemes", function()
		with_world(function(world)
			world.cache_model("org/repo")
			world.cache_model("org/plain-http")
			world.cache_model("org/sub/deep")
			local manager = world.build({}, {
				{},
				{ families = {
					{},
					{ models = {
						{ name = "ollama only", urls = { ollama = "x" } },
						{ name = "no source" },
						model("m", "org/repo"),
						model("absent", "org/absent"),
					} },
				} },
				{ families = { { models = {
					{ name = "http", urls = { mlx = "http://huggingface.co/org/plain-http" } },
					{ name = "bare", urls = { mlx = "org/sub/deep" } },
				} } } },
			})
			helpers.assert_eq(manager.get_installed_models(), { m = true, http = true, bare = true })
			helpers.assert_true(world.logged("debug", "Scanning MLX"))
			helpers.assert_true(world.logged("debug", "detected in cache", "http"))
			helpers.assert_true(world.logged("debug", "scan complete", "3 model(s)"))
		end)
	end)

	helpers.it("a repository folder that is missing or is a file is not installed", function()
		helpers.assert_eq(scan(function(world) world.files[SNAPSHOTS] = nil end), {})
		helpers.assert_eq(scan(function(world) world.files[SNAPSHOTS] = { mode = "file" } end), {})
	end)

	helpers.it("a truncated weight or snapshot does not hide the complete one after it, and the first complete one ends the search",
		function()
			local installed = scan(function(world)
				world.folders[SNAPSHOTS] = { "partial", "commit", "older" }
				world.files[SNAPSHOTS .. "/partial"] = { mode = "directory" }
				world.folders[SNAPSHOTS .. "/partial"] = { "model.safetensors" }
				world.files[SNAPSHOTS .. "/partial/model.safetensors"] = { mode = "file", size = 1 }
				world.folders[SNAPSHOTS .. "/commit"] = { "config.json", "a.bin", "b.bin", "c.bin" }
				world.files[SNAPSHOTS .. "/commit/a.bin"] = { mode = "file", size = 1 }
				world.files[SNAPSHOTS .. "/commit/b.bin"] = { mode = "link" }
			end, function(world)
				helpers.assert_eq(world.listings, { SNAPSHOTS, SNAPSHOTS .. "/partial", SNAPSHOTS .. "/commit" })
				helpers.assert_eq(world.stats[#world.stats], SNAPSHOTS .. "/commit/b.bin",
					"nothing is read past the first complete weight")
			end)
			helpers.assert_eq(installed, { m = true })
		end)
end)

helpers.describe("MLX installed weights and snapshots", function()
	helpers.it("only a snapshot folder counts: not a file, a vanished entry, nor the folder and its parent", function()
		helpers.assert_eq(scan(function(world) world.files[SNAPSHOTS .. "/commit"] = { mode = "file" } end), {})
		helpers.assert_eq(scan(function(world) world.files[SNAPSHOTS .. "/commit"] = nil end), {})
		for _, special in ipairs({ ".", ".." }) do
			helpers.assert_eq(scan(function(world)
				local folder = SNAPSHOTS .. "/" .. special
				world.folders[SNAPSHOTS] = { special }
				world.files[folder] = { mode = "directory" }
				world.folders[folder] = { "stray.safetensors" }
				world.files[folder .. "/stray.safetensors"] = { mode = "file", size = 50000 }
			end), {}, special .. " is not a snapshot")
		end
	end)

	helpers.it("weights are .safetensors or .bin files, by exact extension", function()
		for name, expected in pairs({
			["model.safetensors"] = { m = true },
			["pytorch_model.bin"] = { m = true },
			["model.safetensors.index.json"] = {},
			["model.bin.lock"] = {},
			["model_safetensors"] = {},
			["modelbin"] = {},
			["config.json"] = {},
		}) do
			helpers.assert_eq(scan(function(world)
				world.folders[SNAPSHOTS .. "/commit"] = { name }
				world.files[SNAPSHOTS .. "/commit/" .. name] = { mode = "file", size = 50000 }
			end), expected, name)
		end
	end)

	helpers.it("a weight is a symlink of any size or a file above 10000 bytes", function()
		for _, case in ipairs({
			{ { mode = "link" }, { m = true } },
			{ { mode = "link", size = 12 }, { m = true } },
			{ { mode = "file", size = 10001 }, { m = true } },
			{ { mode = "file", size = 10000 }, {} },
			{ { mode = "file" }, {} },
		}) do
			helpers.assert_eq(scan(function(world) world.cache_model("org/repo", case[1]) end), case[2],
				helpers.inspect(case[1]))
		end
		helpers.assert_eq(scan(function(world) world.files[SNAPSHOTS .. "/commit/model.safetensors"] = nil end), {},
			"a dangling entry has no attributes")
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Scan Reuse =======
-- =============================
-- =============================

helpers.describe("MLX installed models cache", function()
	helpers.it("reuses one scan for less than 30 seconds, then reads the disk again", function()
		with_world(function(world)
			local manager = world.build({}, Fixture.presets(model("m", "org/repo")))
			local first = manager.get_installed_models()
			helpers.assert_eq(first, {})
			world.cache_model("org/repo")
			world.now = 1029.9
			helpers.assert_true(manager.get_installed_models() == first, "same scan, same table")
			world.now = 1030
			helpers.assert_eq(manager.get_installed_models(), { m = true })
			world.files = {}
			world.now = 1059.9
			helpers.assert_eq(manager.get_installed_models(), { m = true }, "the second scan is dated when it ran")
		end)
	end)

	helpers.it("a finished download invalidates the scan at once", function()
		with_world(function(world)
			world.now = 25
			local manager = world.build({}, Fixture.presets(model("m", "org/repo")))
			helpers.assert_eq(manager.get_installed_models(), {})
			world.cache_model("org/repo")
			world.now = 30
			helpers.assert_eq(manager.get_installed_models(), {}, "still within the reuse window")
			world.contexts.download.invalidate_installed_cache()
			helpers.assert_eq(manager.get_installed_models(), { m = true })
		end)
	end)

	helpers.it("a scan result without its date, or a date without its result, is not reused", function()
		with_world(function(world)
			world.now = 30
			world.cache_model("org/repo")
			local manager = world.build({}, Fixture.presets(model("m", "org/repo")))
			manager._installed_cache = { stale = true }
			helpers.assert_eq(manager.get_installed_models(), { m = true }, "never scanned: no date is recent")
			manager._installed_cache, manager._installed_cache_ts = { stale = true }, nil
			helpers.assert_eq(manager.get_installed_models(), { m = true })
			manager._installed_cache = "corrupted"
			helpers.assert_eq(manager.get_installed_models(), { m = true })
		end)
	end)

	helpers.it("without a home folder it reports nothing, says so, and scans once the folder is known", function()
		with_world(function(world)
			world.cache_model("org/repo")
			world.home = nil
			local manager = world.build({}, Fixture.presets(model("m", "org/repo")))
			helpers.assert_eq(manager.get_installed_models(), {})
			helpers.assert_true(world.logged("error", "HOME env var not set"))
			helpers.assert_eq(#world.listings, 0)
			world.home = Fixture.HOME
			helpers.assert_eq(manager.get_installed_models(), { m = true }, "the failure is not cached")
		end)
	end)
end)
