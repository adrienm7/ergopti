--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_shutdown.lua

--- ==============================================================================
--- MODULE: Native Shutdown Callback Tests
--- DESCRIPTION:
--- hs.shutdownCallback cannot wait: it retires the native source, asks for the
--- exact lease fence and leaves the input owners alive. After a controlled exit
--- already drained, it must do nothing at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local SOURCE = "layouts.adapters.installed_physical_source"
local CONTROLLER = "keyboard.adapters.karabiner.lease_controller"
local READY = "updater.engine.boot_ready"
local GUARD = "core.lifecycle.engine.reload.guard"

local function booted(options)
	options = options or {}
	local modules = options.modules or {}
	modules[CONTROLLER] = modules[CONTROLLER] or {
		is_initialized = function() return true end,
		status = function() return "active" end,
	}
	modules["keyboard.engine"] = modules["keyboard.engine"] or {
		revoke = function(_, finish) finish(true, "fenced"); return true end,
	}
	local world = World.booted({ modules = modules, preload = options.preload })
	world.journal, world.logs = {}, {}
	return world
end

--- Runs the callback Hammerspoon calls on shutdown.
local function shutdown(world)
	world.env.hs.shutdownCallback()
	return world
end

helpers.describe("native shutdown", function()
	helpers.it("fences the lease as a quit and tells the release swap", function()
		local world = shutdown(booted())
		helpers.assert_eq(world:calls("keyboard.engine.revoke")[1][1], "hammerspoon_quit")
		helpers.assert_eq(world:calls(READY .. ".report_quit")[1][1], "hammerspoon_quit")
		helpers.assert_true(world:logged("info", "exact Ergopti lease fence completed: fenced") ~= nil)
		helpers.assert_eq(world:called("hotstrings.engine.expander.stop"), false, "input owners stay")
		helpers.assert_eq(world:logged("error", ""), nil)
	end)

	helpers.it("fences the lease as a reload without a quit report", function()
		local world = shutdown(booted({ modules = { [GUARD] = {
			take_started = function() return nil end,
			is_reloading = function() return true end,
		} } }))
		helpers.assert_eq(world:calls("keyboard.engine.revoke")[1][1], "hammerspoon_reload")
		helpers.assert_eq(world:called(READY .. ".report_quit"), false)
	end)

	helpers.it("treats an unreadable reload sentinel as a quit", function()
		local world = shutdown(booted({ modules = { [GUARD] = {
			take_started = function() return nil end,
			is_reloading = function() error("unreadable") end,
		} } }))
		helpers.assert_eq(world:calls("keyboard.engine.revoke")[1][1], "hammerspoon_quit")
	end)

	helpers.it("logs a release swap it could not tell, and still fences", function()
		local world = shutdown(booted({ modules = { [READY] = {
			report_quit = function() error("no swap file") end,
		} } }))
		helpers.assert_true(world:logged("error", "release swap could not be told") ~= nil)
		helpers.assert_true(world:called("keyboard.engine.revoke"))
	end)

	helpers.it("logs a fence that fails", function()
		local world = shutdown(booted({ modules = { ["keyboard.engine"] = {
			revoke = function(_, finish) finish(false, "nack"); return false end,
		} } }))
		helpers.assert_true(world:logged("error", "lease fence failed: nack") ~= nil)
		helpers.assert_true(world:logged("error", "could not request the exact Ergopti lease fence") ~= nil)
	end)

	helpers.it("retires the installed physical source first, whatever it answers", function()
		local world = shutdown(booted({ preload = { [SOURCE] = {
			shutdown_all = function() error("already gone") end,
		} } }))
		helpers.assert_true(world:position(SOURCE .. ".shutdown_all")
			< world:position("keyboard.engine.revoke"))
	end)

	helpers.it("does nothing once a controlled exit closed the log", function()
		local world = booted({ preload = { [SOURCE] = { shutdown_all = function() end } } })
		helpers.assert_eq(world.coordinator.finalize_teardown(), true)
		world.journal, world.logs = {}, {}
		shutdown(world)
		helpers.assert_true(world:called(SOURCE .. ".shutdown_all"), "the native owner outlives this state")
		helpers.assert_eq(world:called("keyboard.engine.revoke"), false)
		helpers.assert_eq(#world.logs, 0, "a log line would reopen the closed sink")
	end)
end)
