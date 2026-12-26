--- tests/unit/ai/engine/api/test_network_env_installed_refusals.lua

--- ==============================================================================
--- MODULE: Network Environment — Shared Data Refusals
--- DESCRIPTION:
--- Every shared declaration that cannot be read, decoded or believed is refused
--- with its own reason, and no prelude is built over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.api.network_env_world")

--- Asserts a call refused with exactly this reason.
local function refused(reason, value, why)
	helpers.assert_nil(value, reason)
	helpers.assert_eq(why, reason)
end

--- Loads over one scripted file and hands the module to each check.
local function over(files, check)
	World.with(files, check)
end

helpers.describe("route inventory and relay contract", function()
	helpers.it("names an inventory it cannot read or decode", function()
		for _, bytes in ipairs({ false, "raise", "{ nope", "5" }) do
			over({ ["route_origins.json"] = bytes }, function(env)
				local reason = "the shared route inventory is unreadable"
				refused(reason, env.route_origins("uv"))
				refused(reason, env.route_lookup_budget_seconds())
			end)
		end
	end)

	helpers.it("takes one origin as enough and names a client with none", function()
		local inventory = '{"clients":{"one":["https://a.example"],"none":[]},"route_lookup_budget_seconds":3}'
		over({ ["route_origins.json"] = inventory }, function(env)
			helpers.assert_eq(env.route_origins("one"), { "https://a.example" })
			refused("the route inventory names no origin for none", env.route_origins("none"))
		end)
	end)

	helpers.it("names a relay contract it cannot read or decode", function()
		for bytes, reason in pairs({
			[false] = "the relay contract is unreadable",
			["raise"] = "the relay contract is unreadable",
			["{ nope"] = "proxy-auth-relay-contract-invalid",
		}) do
			over({ ["proxy_auth_relay.json"] = bytes }, function(env)
				refused(reason, env.proxy_auth_relay())
			end)
		end
	end)
end)

helpers.describe("proxy override and proxy policy", function()
	helpers.it("closes and refuses an override declaration it cannot use", function()
		for bytes, reason in pairs({
			[false] = "the shared proxy override declaration is unreadable",
			["{ nope"] = "the shared proxy override declaration is invalid (proxy-override-declaration-invalid)",
		}) do
			over({ ["proxy_override.json"] = bytes }, function(env, world)
				refused(reason, env.proxy_override_setting())
				refused(reason, env.proxy_override_value())
				refused(reason, env.uses_managed_transport())
				refused(reason, env.managed_http_prelude("t"))
				refused(reason, env.bootstrap_prelude("t", "/usr/bin/python3"))
				helpers.assert_eq(world.closed, 1)
			end)
		end
	end)

	helpers.it("needs two HTTPS variables and refuses a name that is none", function()
		local function precedence(names) return { ["proxy_policy.json"] = '{"environment_precedence":{"https":' .. names .. "}}" } end
		over(precedence('["A_1","b"]'), function(env, world)
			local before = world.closed
			helpers.assert_eq(env.https_route_expansion(), "${A_1:-${b:-}}")
			helpers.assert_eq(world.closed, before + 1)
		end)
		for names, reason in pairs({
			['["A"]'] = "the shared proxy policy names no HTTPS precedence",
			['["A","1B"]'] = "the shared proxy policy names an invalid variable",
			['["A",5]'] = "the shared proxy policy names an invalid variable",
		}) do
			over(precedence(names), function(env)
				refused(reason, env.https_route_expansion())
				refused(reason, env.bootstrap_prelude("t", "/usr/bin/python3"))
			end)
		end
		over({ ["proxy_policy.json"] = false }, function(env)
			refused("the shared proxy policy is unreadable", env.https_route_expansion())
		end)
	end)
end)

helpers.describe("a module that cannot find its bundle", function()
	helpers.it("names what is missing in each case", function()
		over({}, function(env)
			for reason, call in pairs({
				["the bundled route inventory owner is missing"] = function() return env.route_origins("uv") end,
				["the bundled relay contract owner is missing"] = env.proxy_auth_relay,
				["the bundled proxy policy owner is missing"] = env.https_route_expansion,
				["the bundled managed network policy is missing"] = function() return env.managed_http_prelude("t") end,
				["the bundled bootstrap owner is missing"] = function() return env.bootstrap_prelude("t", "/p") end,
			}) do
				refused(reason, World.without_bundle(call))
			end
		end)
	end)

	helpers.it("finds its policy where it is installed", function()
		over({}, function(env)
			local below = ("ai.engine.api.network_env"):gsub("%.", "/") .. ".lua"
			local own = assert(package.searchpath("ai.engine.api.network_env", package.path))
			local root = own:sub(1, #own - #below - 1)
			helpers.assert_eq(env.policy_path(), root .. "/ai/engine/network-retry.sh")
		end)
	end)
end)

helpers.describe("prelude refusals", function()
	helpers.it("refuses an inventory origin that is no plain https origin", function()
		for _, origin in ipairs({ '"http://a.example"', '"https://a.example/x"', "5" }) do
			over({ ["route_origins.json"] = '{"clients":{"c":[' .. origin .. "]}}" }, function(env)
				refused("an automatic-route origin is not a plain https origin",
					env.opaque_prelude("t", { pac_probe_client = "c" }))
			end)
		end
	end)

	helpers.it("names a missing policy or receiver", function()
		over({}, function(env, world)
			world.absent = { "native_http.py" }
			refused("the bundled managed network receiver is missing", env.managed_http_prelude("t"))
		end)
		World.with({}, function(env, world)
			world.absent = { "network-retry.sh" }
			package.loaded["ai.engine.api.network_env"] = nil
			local fresh = require("ai.engine.api.network_env")
			refused("the bundled managed network policy is missing", fresh.managed_http_prelude("t"))
			refused("the shared network policy ai/engine/network-retry.sh is missing",
				fresh.bootstrap_prelude("t", "/p"))
		end)
	end)

	helpers.it("passes an unusable stored override on by name", function()
		over({}, function(env, world)
			world.stored = "not a proxy"
			local reason = "the proxy override in the settings is not valid"
			refused(reason, env.uses_managed_transport())
			refused(reason, env.managed_http_prelude("t"))
			refused(reason, env.bootstrap_prelude("t", "/p"))
			refused(reason, env.opaque_prelude("t"))
		end)
	end)
end)

return true
