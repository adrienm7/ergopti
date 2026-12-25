--- tests/unit/core/i18n/test_locale_wiring.lua

--- ==============================================================================
--- MODULE: macOS Locale Wiring
--- DESCRIPTION:
--- The platform layer under the shared locale core: which file a code resolves
--- to, how the core's logs reach the driver logger and that every public call
--- is forwarded with its arguments and result.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE = "core.i18n.engine.core"
local MODULES = { "core.i18n.engine.locale", CORE, "core.fs.adapters.json_codec",
	"core.logger.engine.logger", "core.fs.engine.paths" }

local function with_locale(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { calls = {}, logs = {}, inits = 0 }
		local logger = {}
		for _, level in ipairs({ "debug", "warn", "error" }) do
			logger[level] = function(...) f.logs[#f.logs + 1] = { level, ... } end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local decode = function() end
		package.loaded["core.fs.adapters.json_codec"] = { decode = decode }
		package.loaded["core.fs.engine.paths"] = { shared = function(relative)
			f.relative = relative
			return f.shared
		end }
		-- A stale cached core must not be reused.
		package.loaded[CORE] = { init = function() error("stale core") end }
		local stub = { init = function(deps) f.deps, f.inits = deps, f.inits + 1 end }
		for _, name in ipairs({ "get", "has", "set_display_provider", "set_locale", "missing",
			"current_locale", "all", "catalogue" }) do
			stub[name] = function(...)
				f.calls[#f.calls + 1] = { name, ... }
				return name .. ":result"
			end
		end
		local previous = package.preload[CORE]
		package.preload[CORE] = function() return stub end
		local ok, err = xpcall(function()
			f.locale = require("core.i18n.engine.locale")
			f.decode = decode
			body(f)
		end, debug.traceback)
		package.preload[CORE] = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("locale wiring", function()
	helpers.it("initialises a fresh core once with the driver's decoder", function()
		with_locale(function(f)
			helpers.assert_eq(f.inits, 1)
			helpers.assert_true(rawequal(f.deps.json_decode, f.decode))
		end)
	end)

	helpers.it("resolves a code to its shared file only when it exists", function()
		with_locale(function(f)
			local path = os.tmpname()
			f.shared = path
			local found = f.deps.resolve_locale_path("de")
			os.remove(path)
			helpers.assert_eq(found, path)
			helpers.assert_eq(f.relative, "core/i18n/data/locales/de.json")
			helpers.assert_eq(f.logs, {})
			for _, missing in ipairs({ path, "", false }) do
				f.logs, f.shared = {}, missing or nil
				helpers.assert_eq(f.deps.resolve_locale_path("de"), "")
				helpers.assert_eq(f.logs[1][1], "error")
				helpers.assert_eq(f.logs[1][4], "de")
			end
		end)
	end)

	helpers.it("forwards the core's log lines at their level", function()
		with_locale(function(f)
			f.deps.log_debug("s", "f %s", "a")
			f.deps.log_warn("s", "w", "b")
			f.deps.log_error("s", "e", "c")
			helpers.assert_eq(f.logs, { { "debug", "s", "f %s", "a" }, { "warn", "s", "w", "b" },
				{ "error", "s", "e", "c" } })
		end)
	end)

	helpers.it("forwards every read with its key and result", function()
		with_locale(function(f)
			for _, name in ipairs({ "get", "has", "missing" }) do
				helpers.assert_eq(f.locale[name]("k"), name .. ":result")
				helpers.assert_eq(f.calls[#f.calls], { name, "k" })
			end
			for _, name in ipairs({ "current_locale", "all", "catalogue" }) do
				helpers.assert_eq(f.locale[name](), name .. ":result")
				helpers.assert_eq(f.calls[#f.calls], { name })
			end
			f.locale.set_locale("es")
			helpers.assert_eq(f.calls[#f.calls], { "set_locale", "es" })
			local provider = function() end
			f.locale.set_display_provider(provider)
			helpers.assert_eq(f.calls[#f.calls][1], "set_display_provider")
			helpers.assert_true(rawequal(f.calls[#f.calls][2], provider))
		end)
	end)
end)

helpers.describe("locale wiring: existing files", function()
	helpers.it("returns an existing file whatever the resolver named it", function()
		with_locale(function(f)
			local saved_open = io.open
			io.open = function() return { close = function() end } end
			f.shared = "mutated"
			local ok, found = pcall(f.deps.resolve_locale_path, "de")
			io.open = saved_open
			helpers.assert_eq(ok, true)
			helpers.assert_eq(found, "mutated")
			helpers.assert_eq(f.logs, {})
		end)
	end)
end)

return true
