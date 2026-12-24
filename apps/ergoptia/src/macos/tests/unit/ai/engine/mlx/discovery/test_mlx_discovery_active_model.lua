--- tests/unit/ai/engine/mlx/discovery/test_mlx_discovery_active_model.lua

--- ==============================================================================
--- MODULE: MLX discovery — model identifiers
--- DESCRIPTION:
--- Pins which observations of the launcher's active-model file yield a model
--- argument, when its cached value is dropped, and how the Hugging Face path is
--- recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")





-- ====================================
-- ====================================
-- ======= 1/ Active-Model File =======
-- ====================================
-- ====================================

local rejected = {
	{ name = "an absent file", set = function(file) file.status = "absent" end },
	{ name = "an unreadable identity", set = function(file) file.identity = "file" end },
	{ name = "a directory", set = function(file) file.identity.mode = "directory" end },
}

helpers.describe("MLX active-model argument, part 1", function()
	helpers.it("returns the trimmed content and reuses it while the file is unchanged", function()
		World.discovery(function(world, discovery)
			world.publish_model("  /models/a b\n")
			helpers.assert_eq(discovery.read_active_model_arg(), "/models/a b")
			helpers.assert_eq(discovery.read_active_model_arg(), "/models/a b")
			helpers.assert_eq(world.model_file.reads, 1)
			helpers.assert_eq(world.model_file.classifications, 2)
		end)
	end)

	helpers.it("caches a blank file as no argument", function()
		World.discovery(function(world, discovery)
			world.publish_model(" \n")
			helpers.assert_nil(discovery.read_active_model_arg())
			helpers.assert_nil(discovery.read_active_model_arg())
			helpers.assert_eq(world.model_file.reads, 1)
		end)
	end)

	for _, field in ipairs({ "dev", "ino", "size", "modification", "change" }) do
		helpers.it("reads again when only " .. field .. " changes", function()
			World.discovery(function(world, discovery)
				world.publish_model("old")
				helpers.assert_eq(discovery.read_active_model_arg(), "old")
				world.model_file.content = "new"
				helpers.assert_eq(discovery.read_active_model_arg(), "old")
				world.model_file.identity[field] = world.model_file.identity[field] + 1
				helpers.assert_eq(discovery.read_active_model_arg(), "new")
				helpers.assert_eq(world.model_file.reads, 2)
			end)
		end)
	end

	for _, case in ipairs(rejected) do
		helpers.it("refuses " .. case.name .. " and forgets the cached value", function()
			World.discovery(function(world, discovery)
				world.publish_model("old")
				discovery.read_active_model_arg()
				local file = world.model_file
				local identity = file.identity
				file.identity = {}
				for key, value in pairs(identity) do file.identity[key] = value end
				case.set(file)
				helpers.assert_nil(discovery.read_active_model_arg())
				helpers.assert_eq(file.reads, 1, "a refused path is never opened")
				file.identity, file.status, file.content = identity, "ok", "restored"
				helpers.assert_eq(discovery.read_active_model_arg(), "restored")
			end)
		end)
	end

	for _, case in ipairs({ { "error", "partial" }, { "ok", false } }) do
		helpers.it("refuses a read answering " .. case[1] .. " with a " .. type(case[2]), function()
			World.discovery(function(world, discovery)
				world.publish_model("old")
				discovery.read_active_model_arg()
				local file = world.model_file
				file.identity.change = 99
				file.read_status, file.content = case[1], case[2]
				helpers.assert_nil(discovery.read_active_model_arg())
				file.identity.change = 1
				file.read_status, file.content = "ok", "restored"
				helpers.assert_eq(discovery.read_active_model_arg(), "restored",
					"a failed read must drop the value of the older file")
			end)
		end)
	end
end)

helpers.describe("MLX active-model argument, part 2", function()
	for _, path in ipairs({ "", false }) do
		helpers.it("asks the file system nothing for a " .. type(path) .. " path", function()
			World.discovery(function(world, discovery)
				helpers.assert_nil(discovery.read_active_model_arg())
				helpers.assert_eq(world.model_file.classifications, 0)
			end, { model_path = path })
		end)
	end

	helpers.it("reads again after a reset", function()
		World.discovery(function(world, discovery)
			world.publish_model("old")
			discovery.read_active_model_arg()
			discovery.reset()
			world.model_file.content = "new"
			helpers.assert_eq(discovery.read_active_model_arg(), "new")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Server Identifiers =======
-- =====================================
-- =====================================

helpers.describe("MLX server identifiers", function()
	helpers.it("records a Hugging Face path, refuses anything else and forgets it on reset", function()
		World.discovery(function(world, discovery)
			helpers.assert_nil(discovery.get_model_hf_path())
			discovery.set_model_hf_path("mlx-community/A")
			helpers.assert_eq(discovery.get_model_hf_path(), "mlx-community/A")
			helpers.assert_eq(world.logged("debug", "Model HF path set to 'mlx-community/A'."), 1)
			discovery.set_model_hf_path(42)
			helpers.assert_nil(discovery.get_model_hf_path())
			discovery.set_model_hf_path("mlx-community/B")
			discovery.reset()
			helpers.assert_nil(discovery.get_model_hf_path())
		end)
	end)

	helpers.it("never takes the cache list of /v1/models for the loaded model", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(0, '{"data":[{"id":"mlx-community/other"}]}')
			helpers.assert_nil(discovery.get_server_model_id())
			discovery.reset()
			helpers.assert_nil(discovery.get_server_model_id())
		end)
	end)
end)
