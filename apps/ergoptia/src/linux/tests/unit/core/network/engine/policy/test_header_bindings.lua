--- tests/unit/core/network/engine/policy/test_header_bindings.lua

--- ==============================================================================
--- MODULE: HTTP Header, Redirect And Transport Policy Bindings
--- DESCRIPTION:
--- The three curl fences read a shared declaration and refuse whatever they
--- cannot read or validate. Cases replace only the installed file: its path, its
--- open, its bytes and its close, so every refusal comes from the binding.
---
--- FEATURES & RATIONALE:
--- 1. A refusal is never remembered: a repaired file is admitted on the next
---    request, while an admitted one is read once.
--- 2. Byte and token inventories come from RFC 9110 section 5.6.2, not from the
---    binding's own pattern.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local eq = helpers.assert_eq
local HEADER = "core.network.engine.http_header_policy"
local REDIRECT = "core.network.engine.http_redirect_policy"
local TRANSPORT = "core.network.engine.http_transport_policy"


-- =========================================
-- =========================================
-- ======= 1/ Installed File Double ========
-- =========================================
-- =========================================

--- Loads a private binding over one replaceable installed file.
--- @param module string Binding module name.
--- @param source table { bytes, path, unopened, close, decode }: path defaults to a
---   name, unopened refuses the open, close replaces the close result.
--- @return table binding
--- @return table trace { paths, opened, formats, closed }
local function bind(module, source)
	local trace = { paths = {}, opened = {}, formats = {}, closed = 0 }
	local restore = helpers.keep_loaded({ "core.fs.engine.paths", "core.fs.engine.regular_file_reader",
		"core.text.engine.json" })
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		trace.paths[#trace.paths + 1] = relative
		if source.path == false then return nil end
		return "/installed/" .. relative
	end }
	package.loaded["core.fs.engine.regular_file_reader"] = { open_source = function(path)
		trace.opened[#trace.opened + 1] = path
		if source.unopened then return nil, "refused", 13 end
		return {
			read = function(_, format) trace.formats[#trace.formats + 1] = format; return source.bytes end,
			close = function()
				trace.closed = trace.closed + 1
				if source.close == false then return nil, "EIO", 5 end
				return true
			end,
		}
	end }
	package.loaded["core.text.engine.json"] = { decode = function(bytes)
		return (source.decode or Json.decode)(bytes)
	end }
	local ok, binding = pcall(helpers.fresh_module, module)
	restore()
	if not ok then error(binding, 0) end
	return binding, trace
end

--- The bindings, one admitted request each and the declaration it needs.
local BINDINGS = {
	{ module = HEADER, relative = "core/network/data/http/header_policy.json", label = "HTTP header policy",
		field = "forbidden_bytes", valid = "[0,10,13]", call = function(policy) return policy.validate("Accept", "text/plain") end,
		admitted = true },
	{ module = REDIRECT, relative = "core/network/data/http/redirect_policy.json", label = "HTTP redirect policy",
		field = "sensitive_headers", valid = '["authorization"]', call = function(policy) return policy.allows_native_follow({}) end,
		admitted = true },
	{ module = TRANSPORT, relative = "core/network/data/http/transport_policy.json", label = "HTTP transport policy",
		field = "allowed_schemes", valid = '["http","https"]', call = function(policy) return policy.resolve("https://example.test") end,
		admitted = "=http,https" },
}

--- One declaration's JSON text.
--- @param binding table Entry of BINDINGS.
--- @param inventory string|nil JSON of the inventory, valid by default.
--- @return string
local function declaration(binding, inventory)
	return '{"' .. binding.field .. '":' .. (inventory or binding.valid) .. "}"
end


-- =========================================
-- =========================================
-- ======= 2/ Reading ======================
-- =========================================
-- =========================================

helpers.describe("HTTP policy bindings read their declaration", function()
	for _, binding in ipairs(BINDINGS) do
		helpers.it(binding.module .. " reads a valid declaration once and closes it", function()
			local policy, trace = bind(binding.module, { bytes = declaration(binding) })
			for _ = 1, 3 do
				local value, reason = binding.call(policy)
				eq(value, binding.admitted)
				eq(reason, nil)
			end
			eq(trace, { paths = { binding.relative }, opened = { "/installed/" .. binding.relative },
				formats = { "*a" }, closed = 1 })
		end)
		helpers.it(binding.module .. " refuses a file it cannot find, open, read or close", function()
			for _, case in ipairs({
				{ source = { path = false }, reason = " is unavailable", opened = 0, closed = 0 },
				{ source = { unopened = true }, reason = " is unavailable", opened = 1, closed = 0 },
				{ source = {}, reason = " cannot be read", opened = 1, closed = 1 },
				{ source = { bytes = declaration(binding), close = false }, reason = " cannot be read", opened = 1, closed = 1 },
			}) do
				local policy, trace = bind(binding.module, case.source)
				local value, reason = binding.call(policy)
				eq(value, nil)
				eq(reason, binding.label .. case.reason)
				eq(#trace.opened, case.opened)
				eq(trace.closed, case.closed)
			end
		end)
		helpers.it(binding.module .. " admits a declaration repaired after a refusal", function()
			local source = { bytes = "{" }
			local policy, trace = bind(binding.module, source)
			eq(binding.call(policy), nil)
			source.bytes = declaration(binding)
			eq(binding.call(policy), binding.admitted)
			eq(trace.closed, 2)
		end)
		helpers.it(binding.module .. " refuses a declaration without a dense inventory", function()
			local texts = { "{", "1", '"text"', "{}", "[]", declaration(binding, "1"), declaration(binding, "{}"),
				declaration(binding, "[]"), declaration(binding, '{"a":"b"}') }
			for _, text in ipairs(texts) do
				local value, reason = binding.call((bind(binding.module, { bytes = text })))
				eq(value, nil, text)
				eq(reason, binding.label .. " is invalid", text)
			end
		end)
		helpers.it(binding.module .. " refuses keys no JSON array has and a decoder that raises", function()
			local item = Json.decode(binding.valid)[1]
			local other = binding.module == HEADER and 65 or "ftp"
			for _, key in ipairs({ "extra", 0, -1, 0.5, 1.5, 7 }) do
				local inventory = { item, [key] = other }
				local value, reason = binding.call((bind(binding.module, { bytes = "x", decode = function()
					return { [binding.field] = inventory }
				end })))
				eq(value, nil, tostring(key))
				eq(reason, binding.label .. " is invalid", tostring(key))
			end
			local value, reason = binding.call((bind(binding.module, { bytes = "x", decode = function() error("depth") end })))
			eq(value, nil)
			eq(reason, binding.label .. " is invalid")
		end)
	end
end)


-- =========================================
-- =========================================
-- ======= 3/ Header Bytes =================
-- =========================================
-- =========================================

--- Loads the header policy over an inventory of forbidden bytes.
--- @param inventory string JSON array.
--- @return table policy
local function header_policy(inventory)
	return (bind(HEADER, { bytes = '{"forbidden_bytes":' .. inventory .. "}" }))
end

helpers.describe("HTTP header policy", function()
	helpers.it("admits exactly the byte values a header can hold", function()
		for _, case in ipairs({ { "[0]", true }, { "[255]", true }, { "[0,255]", true }, { "[-1]" }, { "[256]" },
			{ "[10.5]" }, { "[10,10]" }, { '["10"]' }, { "[[10]]" }, { "[true]" }, { "[13,-1]" }, { "[10,null,13]" } }) do
			local allowed, reason = header_policy(case[1]).validate("Accept", "text/plain")
			eq(allowed, case[2], case[1])
			eq(reason, not case[2] and "HTTP header policy is invalid" or nil, case[1])
		end
	end)
	helpers.it("refuses a name that is not one RFC 9110 token", function()
		local policy = header_policy("[0]")
		local token = {}
		for byte in ("!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"):gmatch(".") do
			token[byte] = true
		end
		for code = 0, 255 do
			local byte = string.char(code)
			for _, name in ipairs({ byte, "X" .. byte, byte .. "X" }) do
				local allowed, reason = policy.validate(name, "value")
				eq(allowed, token[byte] == true, string.format("byte %d in %q", code, name))
				eq(reason, not token[byte] and "HTTP header name is invalid" or nil)
			end
		end
		for _, name in ipairs({ "", 1, true, "Authorization: a\r\nX" }) do
			eq(policy.validate(name, "value"), false, tostring(name))
		end
		eq(policy.validate(nil, "value"), false)
	end)
	helpers.it("refuses every declared byte anywhere in the name or the value", function()
		-- 88 is "X" and 46 is ".", a pattern character that must be read literally.
		local policy = header_policy("[0,10,13,46,88,255]")
		for _, value in ipairs({ "\0", "a\0", "a\r\nInjected: b", "\n", "b\r", "a.b", "aXb", "\255" }) do
			local allowed, reason = policy.validate("Accept", value)
			eq(allowed, false, value)
			eq(reason, "HTTP header contains a forbidden byte", value)
		end
		for _, name in ipairs({ "X-Key", "a.b" }) do
			local allowed, reason = policy.validate(name, "value")
			eq(allowed, false, name)
			eq(reason, "HTTP header contains a forbidden byte", name)
		end
		for _, value in ipairs({ "", "plain", "\t \1\254" }) do
			local allowed, reason = policy.validate("Accept", value)
			eq(allowed, true, value)
			eq(reason, nil)
		end
	end)
end)


-- =========================================
-- =========================================
-- ======= 4/ Credential Headers ===========
-- =========================================
-- =========================================

helpers.describe("HTTP redirect policy", function()
	helpers.it("refuses an inventory with a name no header can match", function()
		for _, names in ipairs({ '["Cookie"]', '["1key"]', '["-key"]', '[""]', '["x key"]', '["x_key"]', '[" cookie"]',
			'["cookie "]', '["cookie","cookie"]', "[1]", "[true]", '["cookie",2]', '["cookie",null,"cookie2"]' }) do
			local policy = bind(REDIRECT, { bytes = '{"sensitive_headers":' .. names .. "}" })
			local allowed, reason = policy.allows_native_follow({})
			eq(allowed, nil, names)
			eq(reason, "HTTP redirect policy is invalid", names)
		end
	end)
	helpers.it("lets curl follow a redirect only without a credential header, whatever its case", function()
		local policy = bind(REDIRECT, { bytes = '{"sensitive_headers":["x-api-key2","cookie"]}' })
		for _, case in ipairs({ { {}, true }, { { Accept = "a", ["X-Api-Key"] = "a" }, true }, { { [1] = "cookie" }, true },
			{ { cookie = "a" }, false }, { { Cookie = "a" }, false }, { { ["X-API-KEY2"] = "a" }, false },
			{ { Accept = "a", COOKIE = "", ["User-Agent"] = "b" }, false } }) do
			local allowed, reason = policy.allows_native_follow(case[1])
			eq(allowed, case[2], helpers.inspect(case[1]))
			eq(reason, nil)
		end
	end)
	helpers.it("keeps every credential the shipped inventory names away from curl's own redirects", function()
		local policy = helpers.fresh_module(REDIRECT)
		for _, name in ipairs({ "Authorization", "Proxy-Authorization", "Cookie", "Cookie2", "Api-Key", "X-Api-Key",
			"X-Goog-Api-Key" }) do
			eq(policy.allows_native_follow({ [name] = "secret" }), false, name)
		end
		eq(policy.allows_native_follow({ Accept = "*/*" }), true)
	end)
end)


-- =========================================
-- =========================================
-- ======= 5/ Schemes ======================
-- =========================================
-- =========================================

helpers.describe("HTTP transport policy", function()
	helpers.it("refuses an inventory with a name no URL scheme can match", function()
		for _, names in ipairs({ '["HTTPS"]', '["1http"]', '[""]', '["ht tp"]', '["https:"]', '[" https"]',
			'["https","https"]', "[1]", '["https",false]', '["https",null,"http"]' }) do
			local protocols, reason = bind(TRANSPORT, { bytes = '{"allowed_schemes":' .. names .. "}" })
				.resolve("https://example.test")
			eq(protocols, nil, names)
			eq(reason, "HTTP transport policy is invalid", names)
		end
	end)
	helpers.it("answers curl's exact protocol fence in the declared order", function()
		local policy = bind(TRANSPORT, { bytes = '{"allowed_schemes":["https","http","a+b.c-1"]}' })
		for _, url in ipairs({ "https://example.test", "HTTP://example.test/a?b", "a+b.c-1://x" }) do
			local protocols, reason = policy.resolve(url)
			eq(protocols, "=https,http,a+b.c-1", url)
			eq(reason, nil)
			protocols, reason = policy.resolve(url, true)
			eq(protocols, "=https", url)
			eq(reason, nil)
			eq(policy.resolve(url, false), "=https,http,a+b.c-1", url)
		end
	end)
	helpers.it("refuses a URL whose scheme is absent or not declared", function()
		local policy = bind(TRANSPORT, { bytes = '{"allowed_schemes":["http","https"]}' })
		for _, url in ipairs({ "", "example.test", "//example.test", "://example.test", "https:/example.test",
			"file:///etc/passwd", "ftp://example.test", " https://example.test", "httpss://example.test",
			"file:///x?https://example.test", "1https://example.test" }) do
			for _, https_only in ipairs({ false, true }) do
				local protocols, reason = policy.resolve(url, https_only)
				eq(protocols, nil, url)
				eq(reason, "HTTP URL protocol is unsupported", url)
			end
		end
	end)
	helpers.it("refuses an HTTPS-only request when the declaration has no HTTPS", function()
		local policy = bind(TRANSPORT, { bytes = '{"allowed_schemes":["http"]}' })
		eq(policy.resolve("http://example.test"), "=http")
		local protocols, reason = policy.resolve("http://example.test", true)
		eq(protocols, nil)
		eq(reason, "HTTP transport policy does not allow HTTPS")
	end)
end)
