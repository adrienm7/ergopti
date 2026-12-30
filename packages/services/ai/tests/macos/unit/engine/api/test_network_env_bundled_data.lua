--- tests/unit/ai/engine/api/test_network_env_bundled_data.lua

--- ==============================================================================
--- MODULE: Network Environment Bundled Data Refusals
--- DESCRIPTION:
--- Loads the real module source as if it were installed in a scratch bundle
--- whose shared JSON files are written by each case, so every unreadable or
--- invalid declaration is refused by name instead of read as a default.
--- ==============================================================================

local helpers = require("tests.helpers")

local POSIX = package.config:sub(1, 1) == "/"
local DATA = "/_shared/core/network/data/"

local OVERRIDE = '{"schema_version":1,"storage_key":"network.proxy_override","default":"","direct":"direct"}'

local function write(path, bytes)
	local file = assert(io.open(path, "wb"))
	file:write(bytes)
	file:close()
end

-- Named from the module so a moved file moves the scratch bundle with it.
local MODULE_FILE = ("ai.engine.api.network_env"):gsub("%.", "/") .. ".lua"

local function source()
	local path = assert(package.searchpath("ai.engine.api.network_env", package.path))
	local file = assert(io.open(path, "rb"))
	local bytes = file:read("*a")
	file:close()
	return bytes
end

local function load_at(chunkname)
	return assert(load(source(), chunkname, "t"))()
end

--- Builds a scratch bundle and hands the module loaded from it to `callback`.
--- @param files table Data file name to bytes; "policy" creates the shell policy.
--- @param callback function fn(NetworkEnv, root)
local function with_bundle(files, callback)
	local top = os.tmpname()
	os.remove(top)
	local root = top .. "/drv"
	assert(os.execute("mkdir -p '" .. root .. "/ai/engine/api' '" .. root .. "/core/network/adapters' '"
		.. top .. DATA .. "'"))
	for name, bytes in pairs(files) do
		if name == "policy" then write(root .. "/ai/engine/network-retry.sh", bytes)
		elseif name == "receiver" then write(root .. "/core/network/adapters/native_http.py", bytes)
		else write(top .. DATA .. name, bytes) end
	end
	local ok, err = pcall(function() callback(load_at("@" .. root .. "/" .. MODULE_FILE), root) end)
	os.execute("rm -rf '" .. top .. "'")
	if not ok then error(err, 0) end
end

local function refusal(expected, value, why)
	helpers.assert_nil(value, expected)
	helpers.assert_eq(why, expected, expected)
end

helpers.describe("network environment bundled data", function()
	if not POSIX then return end

	helpers.it("finds the policy of the bundle it was loaded from", function()
		with_bundle({ policy = "" }, function(env, root)
			helpers.assert_eq(env.policy_path(), root .. "/ai/engine/network-retry.sh")
		end)
		with_bundle({}, function(env) helpers.assert_nil(env.policy_path()) end)
	end)

	helpers.it("accepts a chunk name without the file marker", function()
		local path = assert(package.searchpath("ai.engine.api.network_env", package.path))
		local plain = load_at(path)
		helpers.assert_eq(plain.policy_path(), require("ai.engine.api.network_env").policy_path())
	end)

	helpers.it("refuses every bundled owner when loaded from another layout", function()
		local env = load_at("@/elsewhere/bundle")
		helpers.assert_nil(env.policy_path())
		refusal("the bundled route inventory owner is missing", env.route_origins("uv"))
		refusal("the bundled route inventory owner is missing", env.route_lookup_budget_seconds())
		refusal("the bundled relay contract owner is missing", env.proxy_auth_relay())
		refusal("the bundled proxy override owner is missing", env.proxy_override_setting())
		refusal("the bundled proxy override owner is missing", env.proxy_override_value())
		refusal("the bundled proxy policy owner is missing", env.https_route_expansion())
		refusal("the bundled proxy override owner is missing", env.uses_managed_transport())
		refusal("the bundled proxy override owner is missing", env.managed_http_prelude("TEST"))
		refusal("the bundled proxy override owner is missing", env.bootstrap_prelude("TEST", "/usr/bin/python3"))
	end)

	helpers.it("refuses an unreadable route inventory", function()
		for label, bytes in pairs({ absent = false, broken = "{", scalar = "3" }) do
			with_bundle(bytes and { ["route_origins.json"] = bytes } or {}, function(env)
				local origins, why = env.route_origins("uv")
				helpers.assert_nil(origins, label)
				helpers.assert_eq(why, "the shared route inventory is unreadable", label)
				refusal("the shared route inventory is unreadable", env.route_lookup_budget_seconds())
			end)
		end
	end)

	helpers.it("answers why a folder stands where a data file should be, and logs no path itself", function()
		with_bundle({}, function(env, root)
			local folder = root .. "/.." .. DATA
			for _, name in ipairs({ "route_origins.json", "proxy_auth_relay.json" }) do
				assert(os.execute("mkdir -p '" .. folder .. name .. "'"))
			end
			local Logger = require("core.logger.engine.logger")
			local log, errors = Logger.error, 0
			Logger.error = function() errors = errors + 1 end
			local ok, err = pcall(function()
				refusal("the shared route inventory is unreadable", env.route_origins("uv"))
				refusal("the relay contract is unreadable", env.proxy_auth_relay())
			end)
			Logger.error = log
			if not ok then error(err, 0) end
			helpers.assert_eq(errors, 0, "the caller words the refusal")
		end)
	end)

	helpers.it("takes only a positive number as the lookup budget", function()
		for _, case in ipairs({ { "0.5", 0.5 }, { "7", 7 }, { "0" }, { "-1" }, { '"20"' }, { "null" } }) do
			with_bundle({ ["route_origins.json"] = '{"route_lookup_budget_seconds":' .. case[1] .. "}" }, function(env)
				local seconds, why = env.route_lookup_budget_seconds()
				helpers.assert_eq(seconds, case[2], case[1])
				helpers.assert_eq(why, (case[2] == nil) and "the route inventory names no lookup budget" or nil, case[1])
			end)
		end
	end)
end)

helpers.describe("network environment route origins and relay", function()
	if not POSIX then return end

	helpers.it("names the client whose origins are missing", function()
		for _, inventory in ipairs({ '{}', '{"clients":3}', '{"clients":{}}', '{"clients":{"uv":"https://a.example"}}',
			'{"clients":{"uv":[]}}' }) do
			with_bundle({ ["route_origins.json"] = inventory }, function(env)
				refusal("the route inventory names no origin for uv", env.route_origins("uv"))
			end)
		end
		with_bundle({ ["route_origins.json"] = '{"clients":{"uv":["https://a.example"]}}' }, function(env)
			local origins, why = env.route_origins("uv")
			helpers.assert_eq(#origins, 1)
			helpers.assert_eq(origins[1], "https://a.example")
			helpers.assert_nil(why)
		end)
	end)

	helpers.it("refuses a listed origin that is not a plain https origin", function()
		for _, bad in ipairs({ '"http://b.example"', '"https://b.example/"', '"https://b.example/p"', '" https://b.example"',
			'"https://"', "7" }) do
			with_bundle({ ["route_origins.json"] = '{"clients":{"uv":["https://a.example",' .. bad .. "]}}",
				["proxy_override.json"] = OVERRIDE, policy = "" }, function(env)
				local prelude, why = env.prelude("TEST", { pac_probe_client = "uv" })
				helpers.assert_nil(prelude, bad)
				helpers.assert_eq(why, "an automatic-route origin is not a plain https origin", bad)
			end)
		end
	end)

	helpers.it("refuses a missing or invalid relay contract", function()
		with_bundle({}, function(env) refusal("the relay contract is unreadable", env.proxy_auth_relay()) end)
		for _, bytes in ipairs({ "{", "{}" }) do
			with_bundle({ ["proxy_auth_relay.json"] = bytes }, function(env)
				refusal("proxy-auth-relay-contract-invalid", env.proxy_auth_relay())
			end)
		end
	end)

	helpers.it("refuses every prelude without a usable override declaration", function()
		local cases = {
			{ false, "the shared proxy override declaration is unreadable" },
			{ "{", "the shared proxy override declaration is invalid (proxy-override-declaration-invalid)" },
			{ "{}", "the shared proxy override declaration is invalid (proxy-override-declaration-invalid)" },
		}
		for _, case in ipairs(cases) do
			with_bundle({ ["proxy_override.json"] = case[1] or nil, policy = "", receiver = "" }, function(env)
				refusal(case[2], env.proxy_override_setting())
				refusal(case[2], env.proxy_override_value())
				refusal(case[2], env.prelude("TEST"))
				refusal(case[2], env.opaque_prelude("TEST"))
				refusal(case[2], env.managed_http_prelude("TEST"))
				refusal(case[2], env.uses_managed_transport())
				refusal(case[2], env.bootstrap_prelude("TEST", "/usr/bin/python3"))
			end)
		end
	end)
end)

helpers.describe("network environment proxy policy and receiver", function()
	if not POSIX then return end

	helpers.it("builds the HTTPS expansion only from two or more valid variable names", function()
		local function policy(list)
			return { ["proxy_policy.json"] = '{"environment_precedence":{"https":' .. list .. "}}" }
		end
		with_bundle(policy('["a","B_2"]'), function(env)
			helpers.assert_eq(env.https_route_expansion(), "${a:-${B_2:-}}")
		end)
		for _, list in ipairs({ "[]", '["only"]', '"a"', "null" }) do
			with_bundle(policy(list), function(env)
				refusal("the shared proxy policy names no HTTPS precedence", env.https_route_expansion())
			end)
		end
		for _, list in ipairs({ '["a","2b"]', '["a b","c"]', '["a",7]', '["a","b;c"]', '["a",""]' }) do
			with_bundle(policy(list), function(env)
				refusal("the shared proxy policy names an invalid variable", env.https_route_expansion())
			end)
		end
		with_bundle({}, function(env) refusal("the shared proxy policy is unreadable", env.https_route_expansion()) end)
		for _, bytes in ipairs({ "{", "3", "{}", '{"environment_precedence":1}' }) do
			with_bundle({ ["proxy_policy.json"] = bytes }, function(env)
				refusal("the shared proxy policy names no HTTPS precedence", env.https_route_expansion())
			end)
		end
	end)

	helpers.it("stores one canonical override form", function()
		local Storage = package.loaded["core.fs.adapters.storage"]
		local stored = "  DIRECT "
		package.loaded["core.fs.adapters.storage"] = { get = function() return stored end }
		local ok, err = pcall(with_bundle, { ["proxy_override.json"] = OVERRIDE }, function(env)
			helpers.assert_eq(env.proxy_override_value(), "direct")
			stored = " http://relay.example:8080 "
			helpers.assert_eq(env.proxy_override_value(), "http://relay.example:8080")
		end)
		package.loaded["core.fs.adapters.storage"] = Storage
		assert(ok, err)
	end)

	helpers.it("refuses the managed receiver without its policy or script", function()
		local files = { ["proxy_override.json"] = OVERRIDE, receiver = "" }
		with_bundle(files, function(env)
			refusal("the bundled managed network policy is missing", env.managed_http_prelude("TEST"))
		end)
		with_bundle({ ["proxy_override.json"] = OVERRIDE, policy = "" }, function(env)
			refusal("the bundled managed network receiver is missing", env.managed_http_prelude("TEST"))
		end)
	end)

	helpers.it("propagates the opaque and route refusals of the bootstrap", function()
		with_bundle({ ["proxy_override.json"] = OVERRIDE }, function(env)
			refusal("the shared network policy ai/engine/network-retry.sh is missing",
				env.bootstrap_prelude("TEST", "/usr/bin/python3"))
		end)
		with_bundle({ ["proxy_override.json"] = OVERRIDE, policy = "" }, function(env)
			refusal("the shared proxy policy is unreadable", env.bootstrap_prelude("TEST", "/usr/bin/python3"))
		end)
	end)
end)

return true
