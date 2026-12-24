--- tests/unit/core/network/engine/policy/test_declaration_bindings.lua

--- ==============================================================================
--- MODULE: Once-Read Network Declaration Bindings
--- DESCRIPTION:
--- The proxy, proxy override, relay, route origin and managed redirect bindings
--- each read a bounded shared declaration exactly once per session. Cases replace
--- the installed files only, so every admission and refusal is the binding's own.
---
--- FEATURES & RATIONALE:
--- 1. The size bound is met exactly by padding a valid declaration with spaces,
---    which JSON ignores: only the bound can refuse the longer one.
--- 2. A refused read is remembered: the declaration ships with the driver, so a
---    second read could only hide a broken installation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

local eq = helpers.assert_eq
local MANAGED = "core.network.engine.managed_redirect_policy"
local ORIGINS = "core.network.engine.route_origins"
local PROXY = "core.network.engine.proxy_policy"
local RELAY = "core.network.engine.proxy_auth_relay"
local OVERRIDE_REASON = "proxy-override-declaration-invalid"


-- ==========================================
-- ==========================================
-- ======= 1/ Installed Files Double ========
-- ==========================================
-- ==========================================

--- Reads one shipped declaration.
--- @param relative string Path under the shared tree.
--- @return string
local function shipped(relative)
	local file = assert(io.open(assert(Paths.shared(relative)), "rb"))
	local bytes = assert(file:read("*a"))
	assert(file:close())
	return bytes
end

--- Loads a private binding over replaceable installed files.
--- @param module string Binding module name.
--- @param world table { files = map of relative path to bytes, shared, open, read, close,
---   decode, modules }: each function replaces that native step, modules adds doubles.
--- @return table binding
--- @return table trace { opened, sizes, closed, handles }
local function bind(module, world)
	local trace = { opened = {}, sizes = {}, closed = 0, handles = setmetatable({}, { __mode = "k" }) }
	local doubles = {
		["core.fs.engine.paths"] = { shared = world.shared or function(relative) return "/installed/" .. relative end },
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			trace.opened[#trace.opened + 1] = tostring(path)
			if world.open then return world.open(path) end
			local bytes = world.files[path:match("^/installed/(.*)$")]
			if not bytes then return nil, "ENOENT", 2 end
			local file = {}
			function file.read(_, size)
				trace.sizes[#trace.sizes + 1] = size
				if world.read then return world.read() end
				return bytes:sub(1, size)
			end
			function file.close()
				trace.closed = trace.closed + 1
				if world.close then return world.close() end
				return true
			end
			trace.handles[file] = true
			return file
		end },
		["core.text.engine.json"] = { decode = function(bytes) return (world.decode or Json.decode)(bytes) end },
	}
	for name, double in pairs(world.modules or {}) do doubles[name] = double end
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, binding = pcall(helpers.fresh_module, module)
	restore()
	if not ok then error(binding, 0) end
	return binding, trace
end

local REDIRECT_FILE = "core/network/data/http/redirect_policy.json"
local TRANSPORT_FILE = "core/network/data/http/transport_policy.json"

--- The once-read bindings: declaration, byte bound, refusals and one request.
local BINDINGS = {
	{ module = PROXY, file = "core/network/data/proxy_policy.json", limit = 32768, unavailable = "proxy-policy-unavailable",
		invalid = "proxy-policy-invalid", call = function(binding) return binding.load() end },
	{ module = PROXY, file = "core/network/data/proxy_override.json", limit = 32768, unavailable = "proxy-override-unavailable",
		invalid = OVERRIDE_REASON, call = function(binding) return binding.override_setting() end },
	{ module = RELAY, file = "core/network/data/proxy_auth_relay.json", limit = 8192, unavailable = "proxy-auth-relay-unavailable",
		invalid = "proxy-auth-relay-contract-invalid", call = function(binding) return binding.load() end },
	{ module = ORIGINS, file = "core/network/data/route_origins.json", limit = 16384, unavailable = "route-origins-unavailable",
		invalid = "route-origins-invalid", call = function(binding) return binding.client("uv") end },
}


-- ==========================================
-- ==========================================
-- ======= 2/ Reading Once ==================
-- ==========================================
-- ==========================================

--- Asserts one refusal, its memory and its number of opens and closes.
--- @param entry table Entry of BINDINGS.
--- @param world table World of bind.
--- @param reason string Expected refusal.
--- @param opened number Expected opens.
--- @param closed number Expected closes.
--- @param label string Case name.
local function refused(entry, world, reason, opened, closed, label)
	local binding, trace = bind(entry.module, world)
	for _ = 1, 2 do
		local value, refusal = entry.call(binding)
		eq(value, nil, label)
		eq(refusal, reason, label)
	end
	eq(#trace.opened, opened, label)
	eq(trace.closed, closed, label)
end

helpers.describe("network declarations are read once", function()
	for _, entry in ipairs(BINDINGS) do
		local name = entry.file:match("([^/]+)$")
		local bytes = shipped(entry.file)
		local function padded(size) return bytes .. (" "):rep(size - #bytes) end
		helpers.it(name .. " is admitted up to its byte bound and refused beyond", function()
			local binding, trace = bind(entry.module, { files = { [entry.file] = padded(entry.limit) } })
			for _ = 1, 2 do
				local value, refusal = entry.call(binding)
				eq(type(value), "table")
				eq(refusal, nil)
			end
			eq(trace.opened, { "/installed/" .. entry.file })
			eq(trace.sizes, { entry.limit + 1 })
			eq(trace.closed, 1)
			refused(entry, { files = { [entry.file] = padded(entry.limit + 1) } }, entry.unavailable, 1, 1, "oversized")
		end)
		helpers.it(name .. " that cannot be found, opened, read or closed is unavailable", function()
			local files = { [entry.file] = bytes }
			refused(entry, { files = files, shared = function() return nil end }, entry.unavailable, 0, 0, "path")
			refused(entry, { files = {} }, entry.unavailable, 1, 0, "open")
			refused(entry, { files = files, read = function() return nil, "EIO", 5 end }, entry.unavailable, 1, 1, "read")
			refused(entry, { files = files, close = function() return nil, "EIO", 5 end }, entry.unavailable, 1, 1, "close")
		end)
		helpers.it(name .. " with another content is invalid", function()
			refused(entry, { files = { [entry.file] = "{}" } }, entry.invalid, 1, 1, "empty object")
			refused(entry, { files = { [entry.file] = "[1]" } }, entry.invalid, 1, 1, "array")
			refused(entry, { files = { [entry.file] = "7" } }, entry.invalid, 1, 1, "number")
			-- Raising the decoded table itself proves that only the raise refuses it.
			refused(entry, { files = { [entry.file] = bytes }, decode = function(text) error(Json.decode(text)) end },
				entry.invalid, 1, 1, "decoder")
		end)
	end
	helpers.it("the proxy declarations refuse a native step that raises", function()
		for index = 1, 2 do
			local entry = BINDINGS[index]
			local files = { [entry.file] = shipped(entry.file) }
			local function raise() error("native") end
			refused(entry, { files = files, open = raise }, entry.unavailable, 1, 0, "open")
			refused(entry, { files = files, read = raise }, entry.unavailable, 1, 1, "read")
			refused(entry, { files = files, close = raise }, entry.unavailable, 1, 1, "close")
		end
	end)
end)


-- ==========================================
-- ==========================================
-- ======= 3/ Managed Redirect Pair =========
-- ==========================================
-- ==========================================

--- The shipped pair the managed redirect policy joins.
--- @return table files
local function redirect_files()
	return { [REDIRECT_FILE] = shipped(REDIRECT_FILE), [TRANSPORT_FILE] = shipped(TRANSPORT_FILE) }
end

local MANAGED_REFUSAL = "HTTP redirect policy unavailable"

--- Asserts the managed policy's remembered refusal and what it opened.
--- @param world table World of bind.
--- @param opened number Expected opens.
--- @param closed number Expected closes.
--- @param label string Case name.
local function managed_refused(world, opened, closed, label)
	refused({ module = MANAGED, call = function(binding) return binding.load() end }, world, MANAGED_REFUSAL, opened, closed, label)
end

helpers.describe("managed redirect policy", function()
	helpers.it("joins both shipped declarations once and follows only within them", function()
		local binding, trace = bind(MANAGED, { files = redirect_files() })
		local policy, refusal = binding.load()
		eq(refusal, nil)
		eq(policy.max_url_bytes, 8192)
		eq(policy.address("https://Example.test/a#b").key, "https://example.test:443/a")
		assert(rawequal(binding.load(), policy), "the second call must answer the admitted policy")
		eq(trace.opened, { "/installed/" .. REDIRECT_FILE, "/installed/" .. TRANSPORT_FILE })
		eq(trace.sizes, { 32769, 32769 })
		eq(trace.closed, 2)
	end)
	helpers.it("refuses either declaration beyond its bound and admits it at the bound", function()
		for _, file in ipairs({ REDIRECT_FILE, TRANSPORT_FILE }) do
			local files = redirect_files()
			local bytes = files[file]
			files[file] = bytes .. (" "):rep(32768 - #bytes)
			eq(type((bind(MANAGED, { files = files }).load())), "table", file)
			files[file] = files[file] .. " "
			local count = file == REDIRECT_FILE and 1 or 2
			managed_refused({ files = files }, count, count, file)
		end
	end)
	helpers.it("never opens a path the installation cannot name", function()
		for label, shared in pairs({ raised = function() error("layout") end, missing = function() return nil end,
			number = function() return 7 end, empty = function() return "" end, nul = function() return "/a\0b" end }) do
			managed_refused({ files = {}, shared = shared }, 0, 0, label)
		end
	end)
	helpers.it("refuses an open or a read that fails or raises, and always closes what it opened", function()
		managed_refused({ files = {} }, 1, 0, "missing")
		managed_refused({ files = {}, open = function() error("native") end }, 1, 0, "raised open")
		managed_refused({ files = redirect_files(), read = function() return nil, "EIO", 5 end }, 1, 1, "read")
		managed_refused({ files = redirect_files(), read = function() return 7 end }, 1, 1, "read type")
		managed_refused({ files = redirect_files(), read = function() error("native") end }, 1, 1, "raised read")
	end)
	helpers.it("admits only an unambiguous close and keeps the other handles from collection", function()
		for _, case in ipairs({
			{ label = "raised", close = function() error("native") end },
			{ label = "truthy", close = function() return 1 end },
			{ label = "nil", close = function() return nil end },
			{ label = "error", close = function() return true, "EIO" end },
			{ label = "status", close = function() return true, nil, 5 end },
		}) do
			managed_refused({ files = redirect_files(), close = case.close }, 1, 1, case.label)
			local binding, trace = bind(MANAGED, { files = redirect_files(), close = case.close })
			eq(binding.load(), nil)
			collectgarbage(); collectgarbage()
			assert(next(trace.handles), "an ambiguously closed handle must stay owned: " .. case.label)
		end
		local binding, trace = bind(MANAGED, { files = redirect_files() })
		eq(type((binding.load())), "table")
		collectgarbage(); collectgarbage()
		eq(next(trace.handles), nil, "a closed handle is released")
	end)
	helpers.it("refuses a declaration that is not one object, whatever the other holds", function()
		for _, bytes in ipairs({ "{", "7", '"text"', "{}" }) do
			for _, file in ipairs({ REDIRECT_FILE, TRANSPORT_FILE }) do
				local files = redirect_files()
				files[file] = bytes
				local reads = (file == TRANSPORT_FILE or bytes == "{}") and 2 or 1
				managed_refused({ files = files }, reads, reads, file .. " " .. bytes)
			end
		end
		managed_refused({ files = redirect_files(), decode = function() error("depth") end }, 1, 1, "decoder")
	end)
	helpers.it("hands the shared law both declarations or none", function()
		for _, file in ipairs({ REDIRECT_FILE, TRANSPORT_FILE }) do
			local files = redirect_files()
			files[file] = nil
			local count = file == REDIRECT_FILE and 1 or 2
			managed_refused({ files = files, modules = { ["core.network.engine.http_redirect"] = {
				new = function() return {} end } } }, count, count - 1, file)
		end
	end)
	helpers.it("remembers the shared law's own refusal, and a law that raises", function()
		local handed
		local binding = bind(MANAGED, { files = redirect_files(), modules = { ["core.network.engine.http_redirect"] = {
			new = function(redirect, transport) handed = { redirect, transport }; return nil, "law refusal" end } } })
		for _ = 1, 2 do
			local policy, refusal = binding.load()
			eq(policy, nil)
			eq(refusal, "law refusal")
		end
		eq(handed, { Json.decode(shipped(REDIRECT_FILE)), Json.decode(shipped(TRANSPORT_FILE)) })
		managed_refused({ files = redirect_files(), modules = { ["core.network.engine.http_redirect"] = {
			new = function() error("law") end } } }, 2, 2, "raised law")
	end)
end)


-- ==========================================
-- ==========================================
-- ======= 4/ Route Origins =================
-- ==========================================
-- ==========================================

--- Loads the origin inventory over one clients object.
--- @param clients string JSON of "clients".
--- @param version string|nil JSON of "schema_version", 1 by default.
--- @return table binding
local function origins(clients, version)
	return (bind(ORIGINS, { files = { ["core/network/data/route_origins.json"] =
		'{"schema_version":' .. (version or "1") .. ',"clients":' .. clients .. "}" } }))
end

helpers.describe("route origins", function()
	helpers.it("answers a private copy of one client's origins in order", function()
		local binding = origins('{"uv":["https://b.test","https://a-1.test"],"other":["https://c.test"]}')
		local list, reason = binding.client("uv")
		eq(list, { "https://b.test", "https://a-1.test" })
		eq(reason, nil)
		list[1] = "https://changed.test"
		eq(binding.client("uv"), { "https://b.test", "https://a-1.test" })
		eq(binding.client("other"), { "https://c.test" })
	end)
	helpers.it("refuses a client it does not name and any origin that is not a bare https host", function()
		for _, list in ipairs({ "[]", "{}", "7", '"https://a.test"', "[7]", '["http://a.test"]', '["https://"]',
			'["https://a.test/"]', '["https://a.test:443"]', '["https://user@a.test"]', '["xhttps://a.test"]',
			'["https://a.test","https://b.test/path"]' }) do
			local binding = origins('{"uv":' .. list .. ',"good":["https://a.test"]}')
			local value, reason = binding.client("uv")
			eq(value, nil, list)
			eq(reason, "route-origins-invalid", list)
			eq(binding.client("good"), { "https://a.test" }, "one refused client leaves the others")
			value, reason = binding.client("absent")
			eq(value, nil)
			eq(reason, "route-origins-invalid")
		end
	end)
	helpers.it("refuses an inventory of another schema", function()
		for _, case in ipairs({ { '{"uv":["https://a.test"]}', "2" }, { '{"uv":["https://a.test"]}', "0" },
			{ '{"uv":["https://a.test"]}', '"1"' }, { "7" }, { '"uv"' } }) do
			local value, reason = origins(case[1], case[2]).client("uv")
			eq(value, nil)
			eq(reason, "route-origins-invalid")
		end
	end)
end)


-- ==========================================
-- ==========================================
-- ======= 5/ Proxy Routing =================
-- ==========================================
-- ==========================================

--- Runs one case over the shipped proxy declarations and a scripted settings store.
--- @param stored any The stored override value.
--- @param body function fn(binding, store): store has value, reads and errors.
--- @param files table|nil Declarations, the shipped pair by default.
local function with_store(stored, body, files)
	local store = { value = stored, reads = {}, errors = {} }
	local binding = bind(PROXY, {
		files = files or { [BINDINGS[1].file] = shipped(BINDINGS[1].file), [BINDINGS[2].file] = shipped(BINDINGS[2].file) },
		modules = { ["core.logger.engine.shim"] = { error = function(tag, format, ...)
			store.tag = tag
			store.errors[#store.errors + 1] = string.format(format, ...)
		end } },
	})
	local restore = helpers.keep_loaded({ "core.fs.adapters.storage" })
	package.loaded["core.fs.adapters.storage"] = { get = function(key, default)
		store.reads[#store.reads + 1] = key
		if store.value == nil then return default end
		return store.value
	end }
	local ok, err = pcall(body, binding, store)
	restore()
	if not ok then error(err, 0) end
end

helpers.describe("proxy policy binding", function()
	helpers.it("routes each download by the override stored at that moment", function()
		with_store(nil, function(binding, store)
			local policy = assert(binding.load())
			local url, exported = "https://example.test/file", { HTTPS_PROXY = "http://exported.test:1" }
			eq(policy.route(url, exported), { mode = "environment" })
			eq(policy.route(url, {}).mode, "system")
			store.value = "direct"
			eq(policy.route(url, exported), { mode = "direct", source = "override" })
			store.value = "http://relay.test:3128"
			eq(policy.route(url, exported), { mode = "selected", proxy = "http://relay.test:3128", bypass = "environment",
				source = "override" })
			eq(store.reads, { "network.proxy_override", "network.proxy_override", "network.proxy_override", "network.proxy_override" })
			eq(store.errors, {})
			eq(policy.falls_back_direct("native_pac_download"), true, "the rest of the shared policy stays reachable")
		end)
	end)
	helpers.it("refuses every download under an invalid stored override and reports it once without its value", function()
		with_store("http://user:secret@/", function(binding, store)
			local policy = assert(binding.load())
			for _ = 1, 3 do
				local route, reason = policy.route("https://example.test/file", {})
				eq(route, nil)
				eq(reason, "proxy-override-invalid")
				route, reason = binding.override_choice()
				eq(route, nil)
				eq(reason, "proxy-override-invalid")
			end
			eq(#store.errors, 1)
			eq(store.tag, PROXY)
			assert(store.errors[1]:find("network.proxy_override", 1, true), "the report names the setting to correct")
			eq(store.errors[1]:find("secret", 1, true), nil, "a relay may carry credentials")
			store.value = ""
			eq(binding.override_choice(), { mode = "automatic" })
		end)
	end)
	helpers.it("refuses downloads without reading the store when the override declaration is absent", function()
		with_store("direct", function(binding, store)
			local route, reason = assert(binding.load()).route("https://example.test/file", {})
			eq(route, nil)
			eq(reason, "proxy-override-unavailable")
			eq(store.reads, {})
			eq(store.errors, {})
		end, { [BINDINGS[1].file] = shipped(BINDINGS[1].file) })
	end)
	helpers.it("snapshots only the declared environment variables", function()
		local original = os.getenv
		os.getenv = function(name) return name ~= "all_proxy" and "value of " .. name or nil end
		local ok, snapshot = pcall(function()
			return bind(PROXY, { files = { [BINDINGS[1].file] = shipped(BINDINGS[1].file) } }).environment()
		end)
		os.getenv = original
		assert(ok, snapshot)
		eq(snapshot, { http_proxy = "value of http_proxy", https_proxy = "value of https_proxy",
			HTTPS_PROXY = "value of HTTPS_PROXY", ALL_PROXY = "value of ALL_PROXY" })
	end)
	helpers.it("raises the refusal at the caller that asked for an environment it cannot declare", function()
		local binding = bind(PROXY, { files = {} })
		local function caller() local snapshot = binding.environment(); return snapshot end
		local ok, err = pcall(caller)
		eq(ok, false)
		assert(err:find("test_declaration_bindings.lua:%d+: proxy%-policy%-unavailable$"), err)
	end)
end)
