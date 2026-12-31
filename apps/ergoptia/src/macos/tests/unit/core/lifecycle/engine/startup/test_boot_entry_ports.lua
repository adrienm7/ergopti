--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_ports.lua

--- ==============================================================================
--- MODULE: Boot Port Wiring Tests
--- DESCRIPTION:
--- The ports the entry point hands to its owners and what each answers when it is
--- called later: the live locale, the Accessibility wait and its memory, the
--- reload sentinel, the shutdown lines and the arguments the tray starts with.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CONTROLLER = "keyboard.adapters.karabiner.lease_controller"
local ENGINE = "keyboard.engine"
local EXPANDER = "hotstrings.engine.expander"
local GUARD = "core.lifecycle.engine.reload.guard"
local I18N = "core.i18n.engine.i18n"
local PATHS = "settings.engine.paths"
local STORAGE = "core.fs.adapters.storage"

helpers.describe("what the entry point wires", function()
	helpers.it("keeps the texts in the language chosen while it runs", function()
		local injected
		local world = World.booted({ modules = { [I18N] = { set_locale_injector = function(fn) injected = fn end } } })
		helpers.assert_true(world:called(I18N .. ".init"))
		injected("pt")
		helpers.assert_eq(world:calls("core.i18n.engine.locale.set_locale")[1][1], "pt")
	end)

	helpers.it("gives the templates the palette, and the console the live expander", function()
		local world = World.booted()
		local palette = world:calls("hotstrings.engine.template.runtime.set_palette")[1][1]
		helpers.assert_true(palette() == world.loaded["hotstrings.ui.hotstring_palette"])
		helpers.assert_true(palette() ~= nil)
		helpers.assert_true(world.env.keymap == world.loaded[EXPANDER])
	end)

	helpers.it("captures runtime errors, and finds the extension packs before the hotstrings read them", function()
		local world = World.booted()
		helpers.assert_true(world:called("core.logger.engine.logger.install_runtime_error_capture"))
		helpers.assert_true(world:position("hotstrings.engine.catalogue.extension_packs.discover")
			< world:position("hotstrings.engine.catalogue.config.init"))
	end)

	helpers.it("reads the saved preferences and the typography rules from config.toml", function()
		local PREFERENCES = "settings.engine.preferences.preferences"
		local saved = { marker = true }
		local world = World.booted({ modules = {
			[PREFERENCES] = { load = function() return saved end },
			["hotstrings.engine.dynamic.typography.typography_settings"] = {
				of_state = function(state) return { of = state } end },
		} })
		helpers.assert_eq(world:calls(PREFERENCES .. ".load")[1][1], "/cfg/ConfigTomlPath/")
		helpers.assert_true(world:calls(EXPANDER .. ".set_typography_settings")[1][1].of == saved)
	end)

	helpers.it("marks a reload in the sentinel the next boot reads", function()
		local reloading = false
		local world = World.booted({ modules = { [GUARD] = {
			mark_reload = function() reloading = true end,
			is_reloading = function() return reloading end,
		} } })
		helpers.assert_eq(world.coordinator.mark_reload(), true)
	end)

	helpers.it("starts the tray with no personal folder when none is resolved", function()
		local world = World.booted({ modules = { [PATHS] = {
			get = function(key) return key ~= "PersonalHotstringsDir" and "/cfg/" .. key .. "/" or nil end } } })
		helpers.assert_eq(world:calls("menu.ui.start")[1][11], "")
	end)
end)

helpers.describe("the Accessibility wait's ports", function()
	local function ports(modules)
		local given
		modules = modules or {}
		modules["onboarding.adapters.accessibility_permission"] = { is_trusted = function() return false end }
		modules["onboarding.engine.accessibility_wait"] = { start = function(options)
			given = options
			return true
		end }
		local world = World.booted({ modules = modules })
		world.journal = {}
		return given, world
	end

	helpers.it("remember the one reset of this install under one key", function()
		local wait, world = ports({ [STORAGE] = { get = function() return "1.2.3:7:99" end } })
		helpers.assert_eq(wait.reset_memory.get(), "1.2.3:7:99")
		helpers.assert_eq(world:calls(STORAGE .. ".get")[1][1], "accessibility_reset_install_v1")
		helpers.assert_eq(wait.reset_memory.set("9:9:9"), true)
		local stored = world:calls(STORAGE .. ".set")[1]
		helpers.assert_eq({ stored[1], stored[2] }, { "accessibility_reset_install_v1", "9:9:9" })
	end)

	helpers.it("start the input owners on the next turn, and answer whether that was armed", function()
		local wait, world = ports({ ["core.timing.engine.deferred_work"] = {
			after = function() return "armed" end } })
		local function granted() end
		helpers.assert_eq(wait.defer(granted), "armed")
		local call = world:calls("core.timing.engine.deferred_work.after")[1]
		helpers.assert_eq({ call[1], call[3] }, { 0, "accessibility_wait.granted" })
		helpers.assert_true(call[2] == granted)
	end)

	helpers.it("give no install identity when the launcher exports an empty part", function()
		local world = World.booted({ env = { ERGOPTI_LAUNCHER_DEVICE = "" } })
		helpers.assert_nil(world:calls("onboarding.ui.permission_dialog.assistant.offer_once")[1][1].install_identity)
	end)
end)

helpers.describe("the lease at the end of a session", function()
	local function leased(engine, controller, refuse)
		local fields = { is_initialized = function() return true end, status = function() return "active" end,
			stop = function(_, finish) finish(true, "controller-stopped") return true end }
		for key, value in pairs(controller or {}) do fields[key] = value end
		local world = World.booted({ modules = { [CONTROLLER] = fields, [ENGINE] = engine }, refuse = refuse })
		world.journal, world.logs = {}, {}
		return world
	end

	helpers.it("is handed off between two lines", function()
		local world = leased({ revoke = function(_, finish) finish(true, "fenced") return true end })
		world.env.hs.shutdownCallback()
		helpers.assert_eq(world.logs[1].text, "Hammerspoon is shutting down — requesting exact lease revocation first.")
		helpers.assert_eq(world.logs[#world.logs].text,
			"Native shutdown handoff complete; local consumers stay live until process exit.")
	end)

	for _, case in ipairs({
		{ name = "a remap engine that cannot revoke", engine = { revoke = World.ABSENT } },
		{ name = "a remap engine that did not load", refuse = { [ENGINE] = true } },
	}) do
		helpers.it("goes straight to the controller with " .. case.name, function()
			local world = leased(case.engine, nil, case.refuse)
			local answered
			helpers.assert_eq(world.coordinator.request_lease("probe", function(ok, detail) answered = { ok, detail } end),
				true)
			helpers.assert_eq(answered, { true, "controller-stopped" })
			helpers.assert_eq(world:calls(CONTROLLER .. ".stop")[1][1], "probe_fallback")
			helpers.assert_nil(world:logged("error", ""))
		end)
	end

	for _, case in ipairs({
		{ port = "is_initialized", said = "Exact Karabiner lease initialization query failed: " },
		{ port = "status", said = "Exact Karabiner lease status query failed: " },
		{ port = "stop", said = "Controller fallback lease revocation raised: " },
	}) do
		helpers.it("says why the controller's " .. case.port .. " raised", function()
			local world = leased({ revoke = World.ABSENT }, { [case.port] = function() error("pipe gone") end })
			helpers.assert_eq(world.coordinator.request_lease("probe"), false)
			helpers.assert_contains(world:logged("error", case.said), "pipe gone")
		end)
	end
end)
