--- tests/unit/hotstrings/engine/dynamic/test_rest_b_scope_plan.lua

--- ==============================================================================
--- MODULE: Dynamic Bulk Selection Plan Guards (Linux)
--- DESCRIPTION:
--- What the dynamic bulk selection refuses to plan or prepare: a selection that
--- is not its own, a family list the shared planner rejects, a configuration
--- that could not be read, and the colon ids an extension owner may use.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_scope_world")
local Files = require("core.fs.adapters.file_system")
local Manifest = require("menu.engine.manifest_reader")
local Transaction = require("settings.engine.scope.transaction")
local Scope = require("hotstrings.engine.dynamic.scope")

local SOURCE = '[hotstrings.dynamic]\nenabled = true\n'

--- Replaces one field of a module for the length of `body`.
local function with_field(owner, name, value, body)
	local original = owner[name]
	owner[name] = value
	local ok, failure = pcall(body)
	owner[name] = original
	if not ok then error(failure, 0) end
end

--- Builds an owner over a fresh config file.
--- @param world table Switches of the recording owners.
--- @param files table|nil File adapter of the owner.
--- @param body function (owner, path)
local function with_owner(world, files, body)
	World.in_folder(function(directory)
		local path = directory .. "/config.toml"
		World.write(path, SOURCE)
		local config, preferences, dynamic = World.owners(world)
		body(Scope.new({ path = path, backup_path = directory .. "/backup.toml", files = files,
			config = config, preferences = preferences, dynamic = dynamic }), path)
	end)
end

--- Runs `body` with the manifest listing one more dynamic family per id.
local function with_families(ids, body)
	local features, default_for = Manifest.features, Manifest.default_for
	local extra, known = {}, {}
	for _, id in ipairs(ids) do
		local path = "hotstrings.dynamic." .. id
		extra[#extra + 1] = { section = "hotstrings.dynamic", type = "feature", id = id, path = path }
		known[path .. ".enabled"] = true
	end
	local listed = {}
	for _, entry in ipairs(features()) do listed[#listed + 1] = entry end
	for _, entry in ipairs(extra) do listed[#listed + 1] = entry end
	with_field(Manifest, "features", function() return listed end, function()
		with_field(Manifest, "default_for", function(path)
			if known[path] then return false end
			return default_for(path)
		end, body)
	end)
end

--- Every owned preference leaf, the added families included.
local function owned_with(ids)
	local paths = World.owned_paths()
	for _, id in ipairs(ids) do paths[#paths + 1] = "hotstrings.dynamic." .. id .. ".enabled" end
	return paths
end

helpers.describe("dynamic bulk selection plan", function()
	helpers.it("plans only its own two dynamic selections", function()
		local port
		local original = Transaction.new
		with_field(Transaction, "new", function(options)
			port = options.manifest
			return original(options)
		end, function()
			with_owner({}, nil, function()
				for _, mode in ipairs({ "enable_all", "disable_all" }) do
					helpers.assert_true(#port.scope_plan("dynamic", mode).operations > 0, mode)
				end
				for _, asked in ipairs({ { "dynamic", "clear" }, { "hotstrings", "enable_all" },
					{ "hotstrings", "disable_all" } }) do
					local ok, failure = pcall(port.scope_plan, asked[1], asked[2])
					helpers.assert_eq(ok, false, asked[1] .. " " .. asked[2])
					helpers.assert_contains(failure, ": invalid dynamic bulk selection")
				end
			end)
		end)
	end)

	helpers.it("names why the shared planner refused a family listed twice", function()
		with_families({ "date" }, function()
			with_owner({}, nil, function(owner, path)
				local committed, detail = owner.apply(true)
				helpers.assert_eq(committed, false)
				helpers.assert_contains(detail, "invalid-section")
				helpers.assert_eq(World.read(path), SOURCE)
			end)
		end)
	end)

	helpers.it("writes a family named with an extension owner's colon id", function()
		local ids = { "ext:dates" }
		with_families(ids, function()
			with_owner({ paths = owned_with(ids) }, nil, function(owner, path)
				helpers.assert_eq({ owner.apply(true) }, { true })
				helpers.assert_contains(World.read(path), '"ext:dates"')
			end)
		end)
	end)

	helpers.it("stops at a configuration it could not read, and says why", function()
		local reads = 0
		local files = setmetatable({ read_with_status = function(path)
			reads = reads + 1
			if reads == 1 then return nil, "error", "disk fault" end
			return Files.read_with_status(path)
		end }, { __index = Files })
		with_owner({}, files, function(owner, path)
			helpers.assert_eq({ owner.apply(true) }, { false, "disk fault" })
			helpers.assert_eq(reads, 1, "nothing is prepared from an unread file")
			helpers.assert_eq(World.read(path), SOURCE)
		end)
	end)
end)

return helpers
