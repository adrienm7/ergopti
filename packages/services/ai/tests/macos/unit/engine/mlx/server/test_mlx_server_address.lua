--- tests/unit/ai/engine/mlx/server/test_mlx_server_address.lua

--- ==============================================================================
--- MODULE: MLX controller — server address resolution and port change
--- DESCRIPTION:
--- Pins where the server host and port come from (user override, shared
--- registry, built-in default), the exact accepted bounds, and that a port
--- change is published only after the old address is fully released.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

local PORT_KEY = "llm.mlx_port"

--- Loads the controller and returns its resolved base URL.
local function resolved(options)
	local url
	World.run(options, function(_, api, discovery)
		url = api.get_base_url()
		helpers.assert_eq(url, string.format("http://%s:%d", api.get_host(), api.get_port()))
		helpers.assert_eq(discovery.get_completions_endpoint(), url .. "/v1/completions")
		helpers.assert_eq({ api.DEFAULT_PORT, api.get_default_port() }, { 3460, 3460 })
	end)
	return url
end





-- =============================
-- =============================
-- ======= 1/ Resolution =======
-- =============================
-- =============================

helpers.describe("MLX server address resolution", function()
	helpers.it("reads host and port from the shared registry", function()
		helpers.assert_eq(resolved({ registry = '{"host":"localhost","port":5000}' }), "http://localhost:5000")
		helpers.assert_eq(resolved({ registry = '{"port":5000}' }), "http://127.0.0.1:5000")
		helpers.assert_eq(resolved({ registry = '{"host":"localhost"}' }), "http://localhost:3460")
	end)

	helpers.it("keeps the default host for an empty or non-text one", function()
		helpers.assert_eq(resolved({ registry = '{"host":"","port":5000}' }), "http://127.0.0.1:5000")
		helpers.assert_eq(resolved({ registry = '{"host":7,"port":5000}' }), "http://127.0.0.1:5000")
	end)

	helpers.it("uses the default address without a readable registry", function()
		helpers.assert_eq(resolved({}), World.BASE_URL)
		helpers.assert_eq(resolved({ registry_path = "" }), World.BASE_URL)
		helpers.assert_eq(resolved({ registry_path = "/fixture/absent/mlx_server.json" }), World.BASE_URL)
		helpers.assert_eq(resolved({ registry = "{broken" }), World.BASE_URL)
		helpers.assert_eq(resolved({ registry = "42" }), World.BASE_URL)
	end)

	helpers.it("accepts both bounds and floors a fractional port", function()
		helpers.assert_eq(resolved({ registry = '{"port":1024}' }), "http://127.0.0.1:1024")
		helpers.assert_eq(resolved({ registry = '{"port":65535}' }), "http://127.0.0.1:65535")
		helpers.assert_eq(resolved({ registry = '{"port":5000.9}' }), "http://127.0.0.1:5000")
	end)

	for _, port in ipairs({ "1023", "65536", '"5000"' }) do
		helpers.it("refuses to load with registry port " .. port, function()
			local world
			local options = {
				registry = '{"port":' .. port .. "}",
				on_world = function(created) world = created end,
			}
			local loaded, detail = pcall(World.run, options, function() end)
			local expected = "Shared MLX registry port '" .. port:gsub('"', "") .. "' is outside [1024, 65535]."
			helpers.assert_eq(loaded, false)
			helpers.assert_eq(detail:sub(1, #expected), expected, "the message carries no source position")
			helpers.assert_eq(world.logged("error", expected), 1)
		end)
	end

	helpers.it("lets a valid user override win and ignores an invalid one", function()
		local registry = '{"port":5000}'
		helpers.assert_eq(resolved({ registry = registry, stored = { [PORT_KEY] = 6000 } }), "http://127.0.0.1:6000")
		helpers.assert_eq(resolved({ registry = registry, stored = { [PORT_KEY] = "6001" } }), "http://127.0.0.1:6001")
		helpers.assert_eq(resolved({ registry = registry, stored = { [PORT_KEY] = 80 } }), "http://127.0.0.1:5000")
		helpers.assert_eq(resolved({ registry = registry, stored = { [PORT_KEY] = "x" } }), "http://127.0.0.1:5000")
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Port Change =======
-- ==============================
-- ==============================

helpers.describe("MLX server port change", function()
	helpers.it("publishes and stores the new address, then discovers there", function()
		World.run(nil, function(world, api, discovery)
			World.complete_discovery(world, discovery)
			helpers.assert_eq(api.set_port("6001"), true)
			helpers.assert_eq(api.get_port(), 6001)
			helpers.assert_eq(api.get_base_url(), "http://127.0.0.1:6001")
			helpers.assert_eq(world.stored[PORT_KEY], 6001)
			helpers.assert_eq(discovery.get_chat_endpoint(), "http://127.0.0.1:6001/v1/chat/completions")
			helpers.assert_eq(discovery.is_discovered(), false)
			helpers.assert_eq(world.logged("info", "MLX server port set to 6001 (base URL http://127.0.0.1:6001)."), 1)
			api.check_availability("m")
			helpers.assert_eq(world.check_client.requests[1].url, "http://127.0.0.1:6001/v1/models")
		end)
	end)

	helpers.it("accepts both bounds and refuses everything outside", function()
		World.run(nil, function(world, api)
			helpers.assert_eq({ api.get_port_bounds() }, { 1024, 65535 })
			helpers.assert_eq(api.set_port(1024), true)
			helpers.assert_eq(api.set_port(65535), true)
			for _, port in ipairs({ 1023, 65536, "x", 0 / 0 }) do
				helpers.assert_eq(api.set_port(port), false)
			end
			helpers.assert_eq(api.get_port(), 65535)
			helpers.assert_eq(world.stored[PORT_KEY], 65535)
			helpers.assert_eq(world.logged("error", "set_port: '1023' is out of range [1024, 65535]"), 1)
		end)
	end)

	helpers.it("changes nothing when the port is already the current one", function()
		local double = World.known_discovery()
		World.run({ discovery = double }, function(world, api)
			helpers.assert_eq(api.set_port(3460), true)
			helpers.assert_nil(double.calls.reset)
			helpers.assert_nil(world.stored[PORT_KEY])
			helpers.assert_eq(world.logged("debug", "already on 3460"), 1)
		end)
	end)

	for name, reset in pairs({
		["false"] = function() return false end,
		["nil"] = function() return nil end,
		["throw"] = function() error("RESET") end,
	}) do
		helpers.it("keeps the old address when the release answers " .. name, function()
			local double = World.known_discovery()
			World.run({ discovery = double }, function(world, api)
				double.reset = reset
				helpers.assert_eq(api.set_port(6000), false)
				helpers.assert_eq(api.get_port(), 3460)
				helpers.assert_eq(api.get_base_url(), World.BASE_URL)
				helpers.assert_eq(double.base_url, World.BASE_URL)
				helpers.assert_nil(world.stored[PORT_KEY])
				helpers.assert_eq(world.logged("error", "predecessor endpoint reset refused"), 1)
			end)
		end)
	end
end)
