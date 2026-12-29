--- tests/unit/ai/engine/remote/api_remote/test_api_remote_edges_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Provider Client At The Edges
--- DESCRIPTION:
--- Shared files whose read is refused or whose path is unknown, and catalogues
--- of a single provider.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local PATHS, READER = "core.fs.engine.paths", "core.text.engine.toml_codec.writer"

--- Runs body with one module's fields replaced, the others kept.
--- @param name string
--- @param fields table
--- @param body function
local function with_fields(name, fields, body)
	local previous = package.loaded[name] or require(name)
	package.loaded[name] = setmetatable(fields, { __index = previous })
	local ok, err = pcall(body)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

--- @return string A catalogue of one provider.
local function one_provider()
	return Json.encode({ provider_order = { "p" }, providers = { p = { label = "Label",
		base_url = "https://host.example/v1", default_model = "model-a", format = "openai" } } })
end

helpers.describe("api_remote edges: the shared files", function()

	helpers.it("admits a catalogue of one provider", function()
		World.run(function(remote)
			local catalogue, admitted = remote.parse_catalogue(one_provider())
			helpers.assert_eq(#catalogue.order, 1)
			helpers.assert_eq(admitted, true)
		end)
	end)

	helpers.it("uses nothing of a file whose read was refused, even when text came with it", function()
		local real = require(READER)
		with_fields(READER, { read_classified = function(path)
			local text, status = real.read_classified(path)
			local refused = path:find("api_providers.json", 1, true) or path:find("thinking_off.json", 1, true)
			return text, refused and "io_error" or status
		end }, function()
			World.run(function(remote, world)
				helpers.assert_nil(remote.provider("openai"))
				helpers.assert_eq(remote.ollama_think("gpt-oss:20b"), false)
				helpers.assert_true(World.logged(world, "error", "thinking_off.json is unreadable"))
				helpers.assert_eq(remote.provider_config_receipt().published, false)
			end)
		end)
	end)

	helpers.it("proves no saved entry retired by a cloud catalogue that holds no provider", function()
		local real = require(READER)
		for _, text in ipairs({ '{"provider_order":[],"providers":{}}', "{" }) do
			with_fields(READER, { read_classified = function(path)
				if path:find("api_providers.json", 1, true) then return text, "ok" end
				return real.read_classified(path)
			end }, function()
				World.run(function(remote)
					local receipt = remote.provider_config_receipt()
					helpers.assert_eq(receipt.ids.lmstudio, true, "the local servers are known")
					helpers.assert_eq(receipt.published, false, text)
				end)
			end)
		end
	end)

	helpers.it("routes System 1 by the default model when an entry leaves its model empty", function()
		local text = Json.encode({ provider_order = { "bb" }, providers = { bb = { label = "Label",
			base_url = "https://host.example/v1", default_model = "typesafe/jev-1", format = "backboard" } } })
		with_fields(READER, { read_classified = function() return text, "ok" end }, function()
			World.run(function(remote)
				helpers.assert_eq(remote.is_decision_entry({ provider = "bb", model = "" }), true)
				helpers.assert_eq(remote.is_decision_entry({ provider = "bb", model = "openai/gpt-4o" }), false)
			end)
		end)
	end)

	helpers.it("reads nothing when the shared folder is unknown", function()
		local reads = {}
		with_fields(PATHS, { shared = function() return nil end }, function()
			with_fields(READER, { read_classified = function(path)
				reads[#reads + 1] = tostring(path)
				return nil, "missing"
			end }, function()
				World.run(function(remote, world)
					helpers.assert_nil(remote.provider("openai"))
					helpers.assert_eq(remote.ollama_think("gpt-oss:20b"), false)
					helpers.assert_true(World.logged(world, "error", "api_providers.json is missing"))
				end)
			end)
		end)
		helpers.assert_eq(table.concat(reads, " "), "", "no read without a path")
	end)

end)
