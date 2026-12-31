--- tests/unit/menu/engine/test_driver_bindings_mut.lua

--- ==============================================================================
--- MODULE: Menu Engine Driver Bindings Behaviour
--- DESCRIPTION:
--- Loads the three macOS bindings of shared menu owners over recording owners
--- and checks every port they supply: platform tag, paths, translation owners
--- and the lazy resolution of the hardware-derived model backend.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads one binding with the given owners in place, restoring the cache after.
--- @param name string Binding module name.
--- @param owners table Module name to double.
--- @param scenario function Receives the loaded binding.
local function with_binding(name, owners, scenario)
	local names = { name }
	for owner in pairs(owners) do names[#names + 1] = owner end
	helpers.with_fresh_modules(names, function()
		for owner, double in pairs(owners) do package.loaded[owner] = double end
		scenario(require(name))
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ Menu Renderer ============
-- =====================================
-- =====================================

helpers.describe("macOS manifest_menu binding", function()
	--- Binds over a renderer that answers `instance, detail`.
	local function bind(instance, detail, scenario)
		local errors, asked, deps = {}, {}, nil
		local owners = {
			["core.fs.adapters.json_codec"] = { decode = function() end },
			["core.logger.engine.logger"] = {
				error = function(module_name, format, ...)
					errors[#errors + 1] = module_name .. ": " .. string.format(format, ...)
				end,
			},
			["core.fs.engine.paths"] = {
				shared = function(relative)
					asked[#asked + 1] = relative
					return "/bundle/" .. #asked
				end,
			},
			["core.i18n.engine.i18n"] = {},
			["menu.engine.renderer"] = {
				new = function(received)
					deps = received
					return instance, detail
				end,
			},
		}
		with_binding("menu.engine.manifest_menu", owners, function(binding)
			scenario(binding, deps, owners, errors, asked)
		end)
	end

	helpers.it("supplies this driver's owners and returns the renderer itself", function()
		local instance = {}
		bind(instance, nil, function(binding, deps, owners, errors)
			helpers.assert_true(binding == instance)
			helpers.assert_eq(deps.platform, "hs")
			helpers.assert_true(deps.json_decode == owners["core.fs.adapters.json_codec"].decode)
			helpers.assert_true(deps.i18n == owners["core.i18n.engine.i18n"])
			helpers.assert_true(deps.logger == owners["core.logger.engine.logger"])
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("resolves the manifest path again on every read", function()
		bind({}, nil, function(_, deps, _, _, asked)
			helpers.assert_eq(asked, {}, "binding must not resolve the path")
			helpers.assert_eq(deps.manifest_path(), "/bundle/1")
			helpers.assert_eq(deps.manifest_path(), "/bundle/2")
			helpers.assert_eq(asked, { "menu/_generated/menu_manifest.json", "menu/_generated/menu_manifest.json" })
		end)
	end)

	helpers.it("logs why the renderer refused, naming the lost menu", function()
		for _, case in ipairs({ { "deps.i18n missing", "deps.i18n missing" }, { nil, "nil" } }) do
			bind(nil, case[1], function(_, _, _, errors)
				helpers.assert_eq(errors, {
					"manifest_menu: Could not bind the shared menu renderer (" .. case[2]
						.. ") — the menu will not build.",
				})
			end)
		end
	end)
end)





-- ==============================================
-- ==============================================
-- ======= 2/ Native Presentation ===============
-- ==============================================
-- ==============================================

helpers.describe("macOS native_presentation binding", function()
	helpers.it("names its platform, its own cache key and the three translation owners", function()
		local i18n, locale, core, receiver, received = {}, {}, {}, {}, nil
		with_binding("menu.engine.native_presentation", {
			["core.i18n.engine.i18n"] = i18n,
			["core.i18n.engine.locale"] = locale,
			["core.i18n.engine.core"] = core,
			["menu.engine.native_presentation_core"] = {
				receiver = function(options) received = options; return receiver end,
			},
		}, function(binding)
			helpers.assert_true(binding == receiver)
			helpers.assert_eq(received, {
				platform = "hs",
				name = "menu.engine.native_presentation",
				i18n = { name = "core.i18n.engine.i18n", module = {} },
				locale = { name = "core.i18n.engine.locale", module = {} },
				core = { name = "core.i18n.engine.core", module = {} },
			})
			helpers.assert_true(received.i18n.module == i18n)
			helpers.assert_true(received.locale.module == locale)
			helpers.assert_true(received.core.module == core)
		end)
	end)
end)





-- ==============================================
-- ==============================================
-- ======= 3/ Features Manifest Reader ==========
-- ==============================================
-- ==============================================

local BACKEND = "llm.models.selected"

--- Binds over a recording core; `load_binding` replaces the plain require.
local function bind(scenario, load_binding)
	local reader, ports = {}, nil
	local logger = {}
	local world = { entry = {}, probes = 0, looked_up = {}, scopes = {} }
	local names = { "menu.engine.manifest_reader", "menu.engine.manifest_reader_core",
		"core.logger.engine.logger", "ai.engine.api.backend_detector" }
	helpers.with_fresh_modules(names, function()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["menu.engine.manifest_reader_core"] = {
			new = function(received) ports = received; return reader end,
		}
		package.loaded["ai.engine.api.backend_detector"] = {
			auto_default = function()
				world.probes = world.probes + 1
				if world.probe_error then error(world.probe_error, 0) end
				return "mlx"
			end,
		}
		-- The core hands its reader to the hooks.
		world.reader = {
			find_declared_entry_by_path = function(path)
				world.looked_up[#world.looked_up + 1] = path
				return world.entry
			end,
			scope_declaration = function(scope)
				world.looked_up[#world.looked_up + 1] = "scope " .. scope
				return world.scopes[scope]
			end,
		}
		local binding = load_binding and load_binding() or require("menu.engine.manifest_reader")
		helpers.assert_true(binding == reader)
		helpers.assert_true(ports.logger == logger)
		scenario(ports, world)
	end)
end

--- Loads the binding under another chunk name, as a relocated file.
local function load_as(chunk_name)
	return function()
		local source = assert(helpers.read_module_source("menu.engine.manifest_reader"))
		return assert((loadstring or load)(source, chunk_name))()
	end
end

helpers.describe("macOS manifest_reader binding", function()
	helpers.it("names its log and the generated manifest beside its own driver tree", function()
		bind(function(ports)
			helpers.assert_eq(ports.log, "manifest_reader")
			helpers.assert_eq(ports.manifest_path,
				helpers.driver_root() .. "_generated/features_manifest.lua")
		end)
	end)

	for _, case in ipairs({
		{ "@/opt/driver/menu/engine/manifest_reader.lua", "/opt/driver/_generated/features_manifest.lua" },
		{ "@driver/menu/engine/manifest_reader.lua", "driver/_generated/features_manifest.lua" },
		{ "@/a@b/menu/engine/manifest_reader.lua", "/a@b/_generated/features_manifest.lua" },
		-- A relative load has fewer parents: the last one found is kept.
		{ "@menu/engine/manifest_reader.lua", "menu/_generated/features_manifest.lua" },
		{ "@engine/manifest_reader.lua", "engine/_generated/features_manifest.lua" },
		{ "@manifest_reader.lua", "manifest_reader.lua/_generated/features_manifest.lua" },
	}) do
		helpers.it("resolves the manifest for a binding loaded as " .. case[1], function()
			bind(function(ports) helpers.assert_eq(ports.manifest_path, case[2]) end, load_as(case[1]))
		end)
	end

	for _, case in ipairs({
		{ name = "every value", path = nil },
		{ name = "the backend itself", path = BACKEND },
		{ name = "its direct parent", path = "llm.models" },
		{ name = "its root section", path = "llm" },
	}) do
		helpers.it("resolves the backend once before a read of " .. case.name, function()
			bind(function(ports, world)
				ports.resolve_path(world.reader, case.path)
				helpers.assert_eq(world.entry, { default = "mlx", recommended = "mlx" })
				helpers.assert_eq(world.looked_up, { BACKEND })
				ports.resolve_path(world.reader, case.path)
				helpers.assert_eq(world.probes, 1)
				helpers.assert_eq(world.looked_up, { BACKEND })
			end)
		end)
	end

	for _, path in ipairs({ "metrics.enabled", "llm.models.selected_other", "llm.models.selected.size",
		"llm.mod", "ll", "lm.models", "" }) do
		helpers.it("probes no hardware for a read of '" .. path .. "'", function()
			bind(function(ports, world)
				ports.resolve_path(world.reader, path)
				helpers.assert_eq(world.probes, 0)
				helpers.assert_eq(world.entry, {})
			end)
		end)
	end

	helpers.it("probes again after a failed resolution", function()
		bind(function(ports, world)
			world.probe_error = "sysctl refused"
			local ok, err = pcall(ports.resolve_path, world.reader, BACKEND)
			helpers.assert_eq({ ok, err }, { false, "sysctl refused" })
			world.probe_error, world.entry = nil, nil
			ok, err = pcall(ports.resolve_path, world.reader, BACKEND)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "platform backend declaration missing")
			world.entry = {}
			ports.resolve_path(world.reader, BACKEND)
			helpers.assert_eq(world.probes, 3)
			helpers.assert_eq(world.entry, { default = "mlx", recommended = "mlx" })
		end)
	end)

	helpers.it("resolves a scope through any of its own prefixes", function()
		bind(function(ports, world)
			world.scopes = { ai = { prefixes = { "metrics", "llm" } } }
			ports.resolve_scope(world.reader, "ai")
			helpers.assert_eq(world.looked_up, { "scope ai", BACKEND })
			helpers.assert_eq(world.entry.default, "mlx")
		end)
	end)
end)

helpers.describe("macOS manifest_reader binding", function()
	helpers.it("resolves a scope through the scopes it includes, at any depth", function()
		bind(function(ports, world)
			world.scopes = {
				global = { includes = { "metrics", "assistants" } },
				metrics = { prefixes = { "metrics" } },
				assistants = { includes = { "ai" } },
				ai = { prefixes = { "llm" } },
			}
			ports.resolve_scope(world.reader, "global")
			helpers.assert_eq(world.looked_up,
				{ "scope global", "scope metrics", "scope assistants", "scope ai", BACKEND })
			helpers.assert_eq(world.probes, 1)
		end)
	end)

	helpers.it("leaves the included scopes alone on a direct read", function()
		bind(function(ports, world)
			world.scopes = { global = { prefixes = { "metrics" }, includes = { "ai" } }, ai = { prefixes = { "llm" } } }
			ports.resolve_scope(world.reader, "global", true)
			helpers.assert_eq(world.looked_up, { "scope global" })
			helpers.assert_eq(world.probes, 0)
			world.scopes.global.prefixes = { "llm" }
			ports.resolve_scope(world.reader, "global", true)
			helpers.assert_eq(world.probes, 1)
		end)
	end)
end)
