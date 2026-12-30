--- tests/unit/core/network/adapters/probes/test_native_proxy_runtime.lua

--- ==============================================================================
--- MODULE: Shared Native GIO Runtime Over Scripted Libraries
--- DESCRIPTION:
--- core/network/adapters/native_proxy_runtime.lua runs here over doubles of
--- GIO, GObject and GLib, so every refusal is reached without a desktop:
--- 1. which libraries are loaded and what a missing one answers;
--- 2. which resolver is admitted, and the schema checked before it exists;
--- 3. the PAC address of the settings, with every native value released;
--- 4. the closed receipt the installer reads.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local real_ffi = require("ffi")
local Runtime = helpers.fresh_module("core.network.adapters.native_proxy_runtime")

local SCHEMA = "org.gnome.system.proxy"
local LIBRARIES = { "libgio-2.0.so.0", "libgobject-2.0.so.0", "libglib-2.0.so.0" }

--- Builds a native ABI double; each config field overrides one native answer.
--- @param config table|nil
--- @return table native, table calls
local function scripted(config)
	config = config or {}
	local NULL = { "NULL" }
	local calls = { order = {}, strings = {}, freed = {} }
	--- The configured answer, NULL for false, or the default.
	local function answer(key, default)
		if config[key] == false then return NULL end
		return config[key] == nil and default or config[key]
	end
	local function note(name) calls.order[#calls.order + 1] = name end
	local gio = {
		g_settings_schema_source_get_default = function() note("source"); return answer("source", "source pointer") end,
		g_settings_schema_source_lookup = function(source, id, recursive)
			calls.lookup = { source, id, recursive }
			return answer("schema", "schema pointer")
		end,
		g_settings_schema_unref = function(schema) note("unref " .. schema) end,
		g_proxy_resolver_get_default = function() note("resolver"); return answer("resolver", "resolver pointer") end,
		g_proxy_resolver_is_supported = function(resolver)
			helpers.assert_eq(resolver, "resolver pointer")
			return config.supported or 1
		end,
		g_settings_new = function(id) calls.settings = id; return answer("settings", "settings pointer") end,
		g_settings_get_string = function(settings, key)
			helpers.assert_eq(settings, "settings pointer")
			return answer(key, ({ mode = "auto", ["autoconfig-url"] = "http://pac.example/p.pac" })[key])
		end,
	}
	local gobject = {
		g_type_name_from_instance = function(resolver)
			helpers.assert_eq(resolver, "resolver pointer")
			return answer("type_name", "GProxyResolverGnome")
		end,
		g_object_unref = function(object) note("object_unref " .. object) end,
	}
	local glib = { g_free = function(value) calls.freed[#calls.freed + 1] = value end }
	local ffi = { string = function(value) helpers.assert_true(value ~= NULL); return value end }
	return { ffi = ffi, gio = gio, gobject = gobject, glib = glib, null_pointer = NULL }, calls
end

--- Runs `body` with the given modules loaded; false makes a require fail.
--- @param modules table name -> value
--- @param body function
--- @return any result
local function with_modules(modules, body)
	local restore, preloads = {}, {}
	for name, value in pairs(modules) do
		restore[name], preloads[name] = { package.loaded[name] }, { package.preload[name] }
		package.loaded[name] = value or nil
		if value == false then package.preload[name] = function() error("absent in this fixture") end end
	end
	local ok, result = pcall(body)
	for name in pairs(modules) do package.loaded[name], package.preload[name] = restore[name][1], preloads[name][1] end
	if not ok then error(result, 0) end
	return result
end

--- An ffi double whose three libraries are the scripted ones.
--- @param native table
--- @param overrides table|nil
--- @return table ffi, table loads
local function library_ffi(native, overrides)
	local loads, by_name = {}, { [LIBRARIES[1]] = native.gio, [LIBRARIES[2]] = native.gobject, [LIBRARIES[3]] = native.glib }
	local ffi = {
		-- Another case may own these process-wide declarations already.
		cdef = function(text) pcall(real_ffi.cdef, text) end,
		load = function(name) loads[#loads + 1] = name; return by_name[name] or error("no library " .. tostring(name)) end,
		cast = function() return native.null_pointer end, string = native.ffi.string,
	}
	for key, value in pairs(overrides or {}) do ffi[key] = value end
	return ffi, loads
end

local function raise() error("fixture refusal") end

helpers.describe("native proxy runtime: loading", function()
	helpers.it("(native-proxy-runtime) loads the three catalogued libraries and a real NULL", function()
		local native = scripted()
		local ffi, loads = library_ffi(native, { cast = real_ffi.cast })
		local loaded = with_modules({ ffi = ffi }, Runtime.load)
		helpers.assert_eq(loads, LIBRARIES)
		helpers.assert_true(loaded.gio == native.gio and loaded.gobject == native.gobject and loaded.glib == native.glib)
		helpers.assert_true(loaded.ffi == ffi)
		helpers.assert_true(loaded.null_pointer == real_ffi.cast("void *", 0))
		helpers.assert_eq(real_ffi.sizeof("ErgoptiProxyError"), 16, "the GError layout is declared")
		helpers.assert_true(Runtime.is_null(loaded, real_ffi.cast("char *", 0)))
		helpers.assert_eq(Runtime.is_null(loaded, real_ffi.cast("char *", 16)), false)
		helpers.assert_true(Runtime.is_null(loaded, nil))
	end)

	helpers.it("(native-proxy-runtime) answers nil when any part of the ABI is missing", function()
		local native = scripted()
		helpers.assert_nil(with_modules({ ffi = false }, Runtime.load))
		helpers.assert_nil(with_modules({ ffi = (library_ffi(native, { cdef = raise })) }, Runtime.load))
		helpers.assert_nil(with_modules({ ffi = (library_ffi(native, { load = raise })) }, Runtime.load))
	end)
end)

helpers.describe("native proxy runtime: the resolver", function()
	helpers.it("(native-proxy-runtime) admits a supported desktop resolver and names its type", function()
		local native, calls = scripted()
		local resolver, backend, refusal = Runtime.default_resolver(native)
		helpers.assert_eq({ resolver, backend, refusal }, { "resolver pointer", "GProxyResolverGnome" })
		helpers.assert_eq(calls.order, { "source", "unref schema pointer", "resolver" }, "the schema is admitted first")
		helpers.assert_eq(calls.lookup, { "source pointer", SCHEMA, 1 })
		helpers.assert_eq({ Runtime.default_resolver((scripted({ type_name = false }))) }, { "resolver pointer", "unknown" })
	end)

	helpers.it("(native-proxy-runtime) refuses a resolver that is absent, unsupported or a dummy", function()
		for index, config in ipairs({ { resolver = false }, { supported = 0 }, { supported = 2 }, { source = false }, { schema = false } }) do
			local native, calls = scripted(config)
			local resolver, backend, refusal = Runtime.default_resolver(native)
			helpers.assert_nil(resolver, "case " .. index)
			helpers.assert_nil(backend, "case " .. index)
			helpers.assert_eq(refusal, "proxy-backend-unavailable", "case " .. index)
			helpers.assert_eq(calls.order[#calls.order] == "resolver", index <= 3, "no resolver without its schema, case " .. index)
		end
		local resolver, backend, refusal = Runtime.default_resolver((scripted({ type_name = "GDummyProxyResolver" })))
		helpers.assert_nil(resolver)
		helpers.assert_eq({ backend, refusal }, { "GDummyProxyResolver", "proxy-backend-unavailable" })
	end)

	helpers.it("(native-proxy-runtime) releases the one schema reference it took", function()
		local native, calls = scripted()
		helpers.assert_eq(Runtime.proxy_schema_available(native), true)
		helpers.assert_eq(calls.order, { "source", "unref schema pointer" })
		native, calls = scripted({ schema = false })
		helpers.assert_eq(Runtime.proxy_schema_available(native), false)
		helpers.assert_eq(calls.order, { "source" })
		native, calls = scripted({ source = false })
		helpers.assert_eq(Runtime.proxy_schema_available(native), false)
		helpers.assert_nil(calls.lookup)
	end)
end)

helpers.describe("native proxy runtime: the PAC address", function()
	helpers.it("(native-proxy-runtime) reads the address of the automatic mode and releases what it read", function()
		local native, calls = scripted()
		helpers.assert_eq(Runtime.configured_pac_url(native), "http://pac.example/p.pac")
		helpers.assert_eq(calls.settings, SCHEMA)
		helpers.assert_eq(calls.freed, { "auto", "http://pac.example/p.pac" })
		helpers.assert_eq(calls.order[#calls.order], "object_unref settings pointer")
	end)

	helpers.it("(native-proxy-runtime) answers no address outside a usable automatic configuration", function()
		local cases = {
			{ { mode = "manual" }, 2 }, { { mode = "none" }, 2 }, { { mode = false }, 1 }, { { ["autoconfig-url"] = "" }, 2 },
			{ { ["autoconfig-url"] = false }, 1 }, { { ["autoconfig-url"] = "http://a\r" }, 2 },
			{ { ["autoconfig-url"] = "http://a\nb" }, 2 }, { { ["autoconfig-url"] = "http://a\0b" }, 2 },
		}
		for index, case in ipairs(cases) do
			local native, calls = scripted(case[1])
			helpers.assert_nil(Runtime.configured_pac_url(native), "case " .. index)
			helpers.assert_eq(#calls.freed, case[2], "case " .. index)
			helpers.assert_eq(calls.order[#calls.order], "object_unref settings pointer", "case " .. index)
		end
		local native, calls = scripted({ schema = false })
		helpers.assert_nil(Runtime.configured_pac_url(native))
		helpers.assert_nil(calls.settings, "GSettings aborts the process on a schema that is not installed")
		native, calls = scripted({ settings = false })
		helpers.assert_nil(Runtime.configured_pac_url(native))
		helpers.assert_eq(calls.freed, {})
	end)
end)

helpers.describe("native proxy runtime: the installer receipt", function()
	local PORTS = { "spawn", "new_pipe", "new_timer", "exepath", "close", "is_closing", "run", "kill", "read_start",
		"read_stop", "write", "shutdown", "timer_stop", "fs_stat", "fs_open", "fs_fstat", "fs_read", "fs_close", "fs_readlink" }

	--- A libuv double holding every required port but one.
	local function luv(missing)
		local ports = {}
		for _, name in ipairs(PORTS) do if name ~= missing then ports[name] = function() end end end
		return ports
	end

	--- Inspects the runtime over the given libuv and native answers.
	local function inspect(uv, config, overrides)
		local ffi = library_ffi(scripted(config), overrides)
		return with_modules({ luv = uv, ffi = ffi }, Runtime.inspect)
	end

	helpers.it("(native-proxy-runtime) acknowledges a complete runtime with its exact scope", function()
		helpers.assert_eq(inspect(luv()), { ok = true, acknowledgement = "native-runtime", schema_available = true,
			schema_required = true, selection_scope = "native-selection" })
	end)

	helpers.it("(native-proxy-runtime) names the missing part", function()
		local async = { ok = false, error = "proxy-async-unavailable" }
		helpers.assert_eq(inspect(false), async)
		helpers.assert_eq(inspect(true), async)
		for _, name in ipairs(PORTS) do helpers.assert_eq(inspect(luv(name)), async, name) end
		helpers.assert_eq(inspect(luv(), nil, { load = raise }), { ok = false, error = "proxy-native-unavailable" })
		helpers.assert_eq(inspect(luv(), { supported = 0 }), { ok = false, error = "proxy-backend-unavailable" })
	end)
end)

return helpers
