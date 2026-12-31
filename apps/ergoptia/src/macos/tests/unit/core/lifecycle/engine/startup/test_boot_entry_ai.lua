--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_ai.lua

--- ==============================================================================
--- MODULE: Boot AI Backend Tests
--- DESCRIPTION:
--- Whether the boot starts the AI backend, which one, and that the MLX port is
--- cleaned before the backend is asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CLEANUP = "ai.engine.bootstrap.boot_cleanup"
local MLX = "ai.engine.local_servers.mlx_deps_checker"
local OLLAMA = "ai.engine.ollama.deps_checker"
local OFFER = "ai.ui.menu.runtime_install_offer"
local DETECTOR = "ai.engine.api.backend_detector"
local CORE = "ai.engine"
local PREFERENCES = "settings.engine.preferences.preferences"
local OVERRIDES = "settings.engine.overrides"

local function detector(backend)
	return { BACKEND_MLX = "mlx", BACKEND_OLLAMA = "ollama",
		effective_backend = function() return backend end }
end

--- Boots with the AI switch as each source gives it.
local function boot(options)
	options = options or {}
	local modules = options.modules or {}
	modules[CLEANUP] = modules[CLEANUP] or { run_selective_cleanup = function(done)
		done(true)
		return true
	end }
	modules[OVERRIDES] = { read_native_value = function() return options.native end }
	modules[PREFERENCES] = { load = function()
		return { llm_enabled = options.saved, llm_backend = "chosen" }
	end, current_view = function() return {} end }
	modules[CORE] = modules[CORE] or { DEFAULT_STATE = { llm_enabled = options.default },
		start_background_network_bootstrap = function() return true end }
	return World.booted({ modules = modules, refuse = options.refuse })
end

helpers.describe("the AI switch at boot", function()
	for _, case in ipairs({
		{ name = "the native value wins", native = true, saved = false, default = false, on = true },
		{ name = "a native off wins", native = false, saved = true, default = true, on = false },
		{ name = "the configuration answers next", saved = true, default = false, on = true },
		{ name = "a configured off wins the default", saved = false, default = true, on = false },
		{ name = "the shipped default answers last", default = true, on = true },
		{ name = "the shipped default may be off", default = false, on = false },
		{ name = "only a literal true is on", default = "yes", on = false },
	}) do
		helpers.it(case.name, function()
			local world = boot(case)
			helpers.assert_eq(world:called(CLEANUP .. ".run_selective_cleanup"), case.on)
			helpers.assert_eq(world:logged("info", "LLM boot disabled at startup") ~= nil, not case.on)
		end)
	end

	for _, broken in ipairs({
		{ name = "cannot load", refuse = { [CORE] = true } },
		{ name = "is not a table", core = true },
		{ name = "declares no defaults", core = { } },
	}) do
		helpers.it("stays off when the AI engine " .. broken.name, function()
			local modules = broken.core and broken.core ~= true and { [CORE] = broken.core } or nil
			local preload = broken.core == true and { [CORE] = true } or nil
			local world = broken.core == true
				and World.booted({ preload_raw = preload })
				or boot({ modules = modules, refuse = broken.refuse })
			helpers.assert_eq(world:called(CLEANUP .. ".run_selective_cleanup"), false)
			helpers.assert_true(world:logged("info", "LLM boot disabled at startup") ~= nil)
		end)
	end

	helpers.it("reads the switch after config.toml's overrides are applied", function()
		local world = boot({ native = true })
		helpers.assert_true(world:position(OVERRIDES .. ".apply")
			< world:position(OVERRIDES .. ".read_native_value"))
		helpers.assert_eq(world:calls(OVERRIDES .. ".apply")[1][1], "/cfg/ConfigTomlPath/")
		helpers.assert_eq(world:calls(OVERRIDES .. ".read_native_value")[1][1], "llm_enabled")
	end)
end)

helpers.describe("MLX port cleanup", function()
	--- A boot whose cleanup is settled by the test.
	local function cleaning(accept, backend)
		local settle
		local world = boot({ native = true, modules = {
			[CLEANUP] = { run_selective_cleanup = function(done)
				settle = done
				return accept
			end },
			[DETECTOR] = detector(backend or "mlx"),
		} })
		return world, settle
	end

	helpers.it("holds the backend bootstrap until the port is settled", function()
		local world, settle = cleaning(true)
		helpers.assert_eq(world:called(MLX .. ".schedule_initial_check"), false)
		helpers.assert_true(world:logged("debug", "waiting for MLX boot cleanup") ~= nil)
		settle(true)
		helpers.assert_true(world:called(MLX .. ".schedule_initial_check"))
		helpers.assert_eq(world:logged("warn", "cleanup did not complete"), nil)
	end)

	helpers.it("warns about a port that stays unverified and ignores a second answer", function()
		local world, settle = cleaning(true)
		settle(false)
		helpers.assert_true(world:logged("warn", "port state remains unverified") ~= nil)
		settle(true)
		helpers.assert_true(world:logged("warn", "duplicate MLX boot cleanup") ~= nil)
		helpers.assert_eq(#world:calls(MLX .. ".schedule_initial_check"), 1)
	end)

	helpers.it("settles itself when the cleanup does not start", function()
		local world = cleaning(false)
		helpers.assert_true(world:logged("warn", "port state remains unverified") ~= nil)
		helpers.assert_true(world:called(MLX .. ".schedule_initial_check"))
		helpers.assert_eq(world:logged("warn", "duplicate"), nil)
	end)

	helpers.it("does not settle a cleanup that answered while it started", function()
		local world = boot({ native = true, modules = { [CLEANUP] = {
			run_selective_cleanup = function(done)
				done(true)
				return false
			end,
		} } })
		helpers.assert_eq(world:logged("warn", "duplicate"), nil)
		helpers.assert_eq(world:logged("warn", "unverified"), nil)
		helpers.assert_eq(#world:calls(MLX .. ".schedule_initial_check"), 1)
	end)
end)

helpers.describe("backend bootstrap", function()
	for _, case in ipairs({
		{ backend = "mlx", asked = MLX, silent = OLLAMA },
		{ backend = "ollama", asked = OLLAMA, silent = MLX },
	}) do
		helpers.it("checks only the runtime of " .. case.backend .. " and tells if it is missing", function()
			local world = boot({ native = true, modules = { [DETECTOR] = detector(case.backend) } })
			helpers.assert_eq(world:calls(DETECTOR .. ".effective_backend")[1][1], "chosen")
			helpers.assert_true(world:logged("info", "default LLM backend: " .. case.backend) ~= nil)
			helpers.assert_eq(world:calls(OFFER .. ".notify_if_missing")[1][1], case.backend)
			helpers.assert_true(world:called(case.asked .. ".schedule_initial_check"))
			helpers.assert_eq(world:called(case.silent .. ".schedule_initial_check"), false)
			helpers.assert_true(world:called(CORE .. ".start_background_network_bootstrap"))
			helpers.assert_eq(world:logged("warn", "was not scheduled"), nil)
		end)
	end

	helpers.it("checks no local runtime for a remote backend", function()
		local world = boot({ native = true, modules = { [DETECTOR] = detector("remote") } })
		helpers.assert_eq(world:called(OFFER .. ".notify_if_missing"), false)
		helpers.assert_eq(world:called(MLX .. ".schedule_initial_check"), false)
		helpers.assert_eq(world:called(OLLAMA .. ".schedule_initial_check"), false)
		helpers.assert_true(world:called(CORE .. ".start_background_network_bootstrap"))
	end)

	helpers.it("logs a notice that fails and a check that is not scheduled", function()
		local world = boot({ native = true, modules = {
			[OFFER] = { notify_if_missing = function() error("no notice") end },
			[MLX] = { schedule_initial_check = function() return false end },
		} })
		helpers.assert_true(world:logged("error", "Missing AI runtime notice failed") ~= nil)
		helpers.assert_true(world:logged("warn", "was not scheduled: false") ~= nil)
		local raising = boot({ native = true, modules = {
			[MLX] = { schedule_initial_check = function() error("no timer") end },
		} })
		helpers.assert_contains(raising:logged("warn", "was not scheduled"), "no timer")
	end)

	helpers.it("has no network bootstrap without an engine that offers one", function()
		local world = boot({ native = true, modules = { [CORE] = { DEFAULT_STATE = {},
			start_background_network_bootstrap = World.ABSENT } } })
		helpers.assert_true(world:called("menu.ui.start"))
		local unloadable = boot({ native = true, refuse = { [CORE] = true } })
		helpers.assert_true(unloadable:called(MLX .. ".schedule_initial_check"))
		helpers.assert_true(unloadable:called("menu.ui.start"))
	end)
end)
