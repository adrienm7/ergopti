--- tests/unit/ai/engine/remote/api_remote/test_api_remote_storage_behaviour.lua

--- ==============================================================================
--- MODULE: Refused Thinking Fields On Disk And Shared Data Files
--- DESCRIPTION:
--- The refusal store is published only after every write step is confirmed,
--- read once and reported when unreadable; unreadable shared data files turn
--- features off with an error instead of guessing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MODEL = "gpt-oss-20b"

--- Runs body with one module replaced.
--- @param name string
--- @param double table
--- @param body function
local function with_module(name, double, body)
	local previous = package.loaded[name]
	package.loaded[name] = double
	local ok, err = pcall(body)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

--- Refuses the reasoning field of one request.
--- @param remote table
--- @return boolean retry
local function refuse_field(remote)
	local body, added = remote.complete_body("openai", MODEL, {})
	assert(body.reasoning_effort ~= nil)
	return remote.thinking_refusal("openai", MODEL, { status = 400,
		error_body = '{"message":"reasoning_effort is not supported"}' }, added, body)
end

--- Saves one refusal over a writer whose named step fails.
--- @param step string
--- @return table seen { removed, closed, renamed, logged }
local function save_with_failing(step)
	local seen = { removed = 0, closed = 0 }
	World.run(function(remote, world)
		local handle = {
			write = function(self)
				if step == "write_raises" then error("disk") end
				if step == "write" then return nil end
				return self
			end,
			close = function()
				seen.closed = seen.closed + 1
				if step == "close_raises" then error("disk") end
				return step ~= "close" or nil
			end,
		}
		local writer = { open = function(path, mode)
			seen.path, seen.mode = path, mode
			if step == "open_raises" then error("denied") end
			local remove = function() seen.removed = seen.removed + 1 end
			local image = function(text)
				seen.image = text
				if step == "image_raises" then error("gone") end
				return step ~= "image"
			end
			if step == "no_handle" then return nil, nil, nil, remove, image end
			if step == "no_remove" then return handle, nil, nil, nil, image end
			if step == "no_image" then return handle, nil, nil, remove, nil end
			return handle, nil, nil, remove, image
		end }
		local rename = os.rename
		os.rename = function(from, to)
			seen.renamed = { from, to }
			if step == "rename" then return nil, "busy" end
			if step == "rename_raises" then error("busy") end
			return true
		end
		local ok, err = pcall(with_module, "core.fs.engine.regular_file_writer", writer, function()
			seen.retry = refuse_field(remote)
		end)
		os.rename = rename
		if not ok then error(err, 0) end
		seen.logged = World.logged(world, "error", "could not be saved")
		seen.file = world.refused_file
	end)
	return seen
end

helpers.describe("api_remote storage: publishing the refusal store", function()

	helpers.it("stages beside the file exclusively, checks it, then renames", function()
		local seen = save_with_failing("none")
		helpers.assert_eq(seen.path, seen.file .. ".tmp")
		helpers.assert_eq(seen.mode, "wx")
		helpers.assert_true(Json.decode(seen.image)["openai|" .. MODEL].reasoning_effort ~= nil)
		helpers.assert_eq(seen.renamed[1], seen.file .. ".tmp")
		helpers.assert_eq(seen.renamed[2], seen.file)
		helpers.assert_eq(seen.removed, 0)
		helpers.assert_eq(seen.logged, false)
		helpers.assert_eq(seen.retry, true)
	end)

	helpers.it("renames nothing and reports each failed step, removing what it staged", function()
		local removes = {
			open_raises = 0, no_handle = 0, no_remove = 0, no_image = 1, write = 1, write_raises = 1,
			close = 1, close_raises = 1, image = 0, image_raises = 0, rename = 1, rename_raises = 1,
		}
		for step, removed in pairs(removes) do
			local seen = save_with_failing(step)
			helpers.assert_eq(seen.logged, true, step)
			helpers.assert_eq(seen.removed, removed, step)
			helpers.assert_eq(seen.retry, true, step .. ": the field is still dropped")
			if step:sub(1, 6) ~= "rename" then helpers.assert_nil(seen.renamed, step) end
		end
		helpers.assert_eq(save_with_failing("no_remove").closed, 1, "a half-opened handle is closed")
	end)

	helpers.it("reads the store once and warns about malformed entries", function()
		World.run(function(remote, world)
			local function write(text)
				local file = assert(io.open(world.refused_file, "w"))
				file:write(text)
				file:close()
			end
			write(Json.encode({ broken = 1, ["openai|" .. MODEL] = { reasoning_effort = os.time() - 1 } }))
			helpers.assert_nil(remote.complete_body("openai", MODEL, {}).reasoning_effort)
			helpers.assert_true(World.logged(world, "warn", "1 malformed refused thinking field"))
			write("{}")
			helpers.assert_nil(remote.complete_body("openai", MODEL, {}).reasoning_effort, "not read again")
		end)
	end)

	helpers.it("warns about nothing for a clean or absent store", function()
		World.run(function(remote, world)
			remote.complete_body("openai", MODEL, {})
			helpers.assert_eq(World.logged(world, "warn", "malformed"), false)
			helpers.assert_eq(World.logged(world, "error", "refused thinking fields"), false)
		end)
	end)

	helpers.it("reports a store that exists but cannot be read", function()
		World.run(function(remote, world)
			local real = require("core.fs.engine.regular_file_reader")
			local reader = setmetatable({ open_source = function(path)
				if path == world.refused_file then return nil, "denied", 13 end
				return real.open_source(path)
			end }, { __index = real })
			with_module("core.fs.engine.regular_file_reader", reader, function()
				remote.complete_body("openai", MODEL, {})
			end)
			helpers.assert_true(World.logged(world, "error", "could not be read; they are learned again"))
		end)
	end)

end)

--- Runs body with chosen shared files replaced or unreadable, counting reads.
--- @param replace table file name -> text, or false for unreadable.
--- @param body function body(remote, world, reads)
local function with_shared(replace, body)
	local name = "core.text.engine.toml_codec.writer"
	local real = require(name)
	local reads = {}
	local double = setmetatable({ read_classified = function(path)
		local file = path:match("([^/]+)$")
		reads[file] = (reads[file] or 0) + 1
		if replace[file] == false then return nil, "unreadable" end
		if replace[file] then return replace[file], "ok" end
		return real.read_classified(path)
	end }, { __index = real })
	with_module(name, double, function()
		World.run(function(remote, world) body(remote, world, reads) end)
	end)
end

helpers.describe("api_remote storage: shared data files", function()

	helpers.it("reads the families and the catalogue once each", function()
		with_shared({}, function(remote, _, reads)
			for _ = 1, 3 do
				remote.ollama_think("plain")
				remote.provider("openai")
			end
			helpers.assert_eq(reads["thinking_off.json"], 1)
			helpers.assert_eq(reads["api_providers.json"], 1)
		end)
	end)

	helpers.it("turns thinking off nowhere when the families are unreadable, and says so", function()
		with_shared({ ["thinking_off.json"] = false }, function(remote, world)
			helpers.assert_eq(remote.ollama_think("gpt-oss:20b"), false)
			helpers.assert_nil(remote.complete_body("openai", MODEL, {}).reasoning_effort)
			helpers.assert_true(World.logged(world, "error", "thinking_off.json is unreadable"))
		end)
	end)

	helpers.it("logs a level sent to Ollama and an applied family, only then", function()
		World.run(function(remote, world)
			remote.ollama_think("plain-model")
			remote.complete_body("openai", "plain-model", {})
			helpers.assert_eq(World.logged(world, "debug", "Ollama think for"), false)
			helpers.assert_eq(World.logged(world, "debug", "Thinking off:"), false)
			remote.ollama_think("gpt-oss:20b")
			remote.complete_body("openai", MODEL, {})
			helpers.assert_true(World.logged(world, "debug", "Ollama think for model gpt-oss:20b: low"))
			helpers.assert_true(World.logged(world, "debug", "applies to model " .. MODEL))
		end)
	end)

	helpers.it("publishes no configuration identities when a catalogue owner fails", function()
		local name = "ai.engine.local_servers.catalogue"
		local calls = 0
		with_module(name, { load = function() calls = calls + 1; error("broken") end }, function()
			World.run(function(remote, world)
				local receipt = remote.provider_config_receipt()
				helpers.assert_eq(receipt.published, false)
				helpers.assert_nil(next(receipt.ids))
				helpers.assert_true(World.logged(world, "error", "could not publish configuration identities"))
				local again = remote.provider_config_receipt()
				helpers.assert_eq(again.published, false)
				helpers.assert_nil(next(again.ids), "the partial cache gains no authority")
				helpers.assert_eq(calls, 1)
				remote._reset_for_test(world.refused_file)
				remote.provider_config_receipt()
				helpers.assert_eq(calls, 2, "the reset forgets the failure")
			end)
		end)
	end)

end)

helpers.describe("api_remote storage: shared data files (2)", function()

	helpers.it("answers a key test of either kind with an invalid list when the probes are missing", function()
		local path = require("core.fs.engine.paths").shared("ai/data/api_providers.json")
		local file = assert(io.open(path, "r"))
		local root = Json.decode(file:read("*a"))
		file:close()
		local text = Json.encode({ providers = root.providers, provider_order = root.provider_order })
		with_shared({ ["api_providers.json"] = text }, function(remote, world)
			local done = {}
			local function on_done(...) done[#done + 1] = { ... } end
			helpers.assert_eq(remote.test({ provider = "typesafe", token = "k" }, on_done), false)
			helpers.assert_eq(done[1][1], false)
			helpers.assert_eq(done[1][2], "the API provider list is invalid")
			helpers.assert_eq(done[1][3], 0)
			local allowed = 1
			helpers.assert_eq(remote.test({ provider = "typesafe", token = "k" }, on_done, function()
				allowed = allowed - 1
				return allowed >= 0
			end), false)
			helpers.assert_eq(#done, 1, "a withdrawn caller hears nothing")
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

end)
