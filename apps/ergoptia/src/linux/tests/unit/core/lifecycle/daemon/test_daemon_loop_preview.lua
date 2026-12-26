--- tests/unit/core/lifecycle/daemon/test_daemon_loop_preview.lua

--- ==============================================================================
--- MODULE: The Tooltips And Services The Running Daemon Wires
--- DESCRIPTION:
--- What the preview and the prediction window are told and answer, the preview
--- switches, a magic-key change, and the focus read once at the start.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local PREVIEW = "core.ui.ui.tooltip.preview"
local OVERLAY = "core.ui.ui.tooltip.llm"

local function i18n() return require("core.i18n.engine.i18n") end

local function with(names, prepare, body, facts)
	facts = facts or {}
	facts.prepare = Optional.with(names, prepare)
	World.ready(facts, body)
end

local function preview_options(world) return world.called("preview.init")[1][1] end

--- Records what the prediction window is asked to withdraw or draw again.
local function overlay_calls(world)
	local overlay = package.loaded[OVERLAY]
	overlay.revoke_presentation = function() world.revoked = (world.revoked or 0) + 1 end
	overlay.redraw_if_preview_hidden = function() world.redrawn = (world.redrawn or 0) + 1 end
end

helpers.describe("a preview that cannot draw", function()
	helpers.it("revokes the prediction shown with it, only while both still own the screen", function()
		for _, replaced in ipairs({ "none", PREVIEW, OVERLAY }) do
			with({ "preview", "overlay" }, overlay_calls, function(world)
				if replaced ~= "none" then package.loaded[replaced] = {} end
				preview_options(world).on_render_failed()
				helpers.assert_eq(world.revoked, replaced == "none" and 1 or nil, replaced)
			end)
		end
	end)

	helpers.it("has nothing to revoke without a prediction window, or one that cannot", function()
		with({ "preview" }, nil, function(world) preview_options(world).on_render_failed() end)
		with({ "preview", "overlay" }, nil, function(world) preview_options(world).on_render_failed() end)
	end)
end)

helpers.describe("a preview that expires or hides", function()
	helpers.it("tells the AI, when the AI listens", function()
		with({ "preview", "prediction" }, function()
			package.loaded["ai.engine.prediction.engine"].on_hotstring_expired = nil
		end, function(world) preview_options(world).on_expire() end)
		with({ "preview" }, nil, function(world) preview_options(world).on_expire() end)
		with({ "preview", "prediction" }, function(world)
			package.loaded["ai.engine.prediction.engine"].on_hotstring_expired = function(text, context)
				world.expired = { text, context }
			end
		end, function(world)
			preview_options(world).on_expire()
			helpers.assert_eq(world.expired, { "", {} })
		end)
	end)

	helpers.it("draws the suggestion alone on the next turn", function()
		for _, replaced in ipairs({ false, true }) do
			with({ "preview", "overlay" }, overlay_calls, function(world)
				preview_options(world).on_hidden()
				if replaced then package.loaded[PREVIEW] = {} end
				world.timers.test.advance(1)
				helpers.assert_eq(world.redrawn, not replaced and 1 or nil)
			end)
		end
	end)

	helpers.it("has nothing to draw again without such a window", function()
		for _, names in ipairs({ { "preview" }, { "preview", "overlay" } }) do
			with(names, nil, function(world)
				preview_options(world).on_hidden()
				world.timers.test.advance(1)
				helpers.assert_eq(world.logged("error", "attempt to"), false)
			end)
		end
	end)
end)

helpers.describe("the prediction window", function()
	helpers.it("lets an ignored offer run out, when there is an AI to dismiss", function()
		with({ "preview", "overlay" }, nil, function(world) world.overlay_options.on_expire() end)
		with({ "preview", "overlay", "prediction" }, function()
			package.loaded["ai.engine.prediction.engine"].dismiss = function() end
		end, function(world)
			local dismissed = 0
			package.loaded["ai.engine.prediction.engine"].dismiss = function() dismissed = dismissed + 1 end
			world.overlay_options.on_expire()
			helpers.assert_eq(dismissed, 1)
		end)
	end)

	helpers.it("is forgotten when it cannot start", function()
		local booted
		with({ "preview", "overlay" }, function(world) world.overlay_refuses = true end, function(world)
			booted = world
			world.forget()
		end)
		helpers.assert_eq(booted.count("overlay.hide"), 0, "the exit hides no window it never had")
		with({ "preview", "overlay" }, nil, function(world)
			booted = world
			world.forget()
		end)
		helpers.assert_eq(booted.count("overlay.hide"), 1, "a started window is hidden on the way out")
	end)

	helpers.it("is forgotten with the preview when the shared style cannot be read", function()
		local booted
		with({ "preview", "overlay" }, function()
			package.loaded["core.ui.ui.tooltip.config"] = { load = function() error("no style") end }
		end, function(world)
			booted = world
			helpers.assert_true(world.logged("error", "Tooltip style unreadable — no preview."))
			world.forget()
		end)
		helpers.assert_eq({ booted.count("overlay.hide"), booted.count("preview.hide") }, { 0, 0 })
	end)

	helpers.it("says whether the preview can draw", function()
		with({ "preview" }, nil, function(world)
			helpers.assert_true(world.logged("info", "Preview tooltip initialised (renderer available: false)."))
		end)
	end)
end)

helpers.describe("the preview switches", function()
	helpers.it("reach the preview when one changes later", function()
		with({ "preview" }, nil, function(world)
			package.loaded["hotstrings.engine.matcher.preferences"].set = function() return true end
			world.forget()
			helpers.assert_eq(require("hotstrings.engine.preview_settings").set("star", false), true)
			helpers.assert_eq(world.called("preview.set_enabled"), { { "star", false } })
		end)
	end)
end)

--- Records what a magic-key change does: the scope's answer is the case's.
local function magic_scope(world)
	package.loaded["hotstrings.engine.catalogue.scope"] = { apply_magic = function(char, ports)
		world.applied = char
		if world.restores_first then world.restored = ports.after_restore() end
		return world.commits
	end }
end

helpers.describe("a new magic key", function()
	helpers.it("redraws the tray once committed, or when the old one is restored", function()
		local args = { "--device", "/d", "--config", "/c", "--tray" }
		with({ "tray_icon", "menu_builder" }, magic_scope, function(world)
			world.idle()
			local function redrawn(commits, restores)
				world.commits, world.restores_first, world.restored = commits, restores, nil
				local before = world.count("menu.build")
				local answer = world.apply_magic("ù")
				world.idle()
				return answer, world.count("menu.build") - before
			end
			helpers.assert_eq({ redrawn(true) }, { true, 1 })
			helpers.assert_eq({ redrawn(false) }, { false, 0 })
			helpers.assert_eq({ redrawn(false, true) }, { false, 1 })
			helpers.assert_eq(world.restored, true)
		end, { args = args })
	end)

	helpers.it("is answered without a tray", function()
		with({}, magic_scope, function(world)
			world.commits, world.restores_first = true, true
			helpers.assert_eq(world.apply_magic("ù"), true)
			helpers.assert_eq(world.restored, true)
		end)
	end)
end)

helpers.describe("an update found without a tray", function()
	helpers.it("is announced, with no menu to redraw", function()
		with({ "updater", "notifier" }, nil, function(world)
			helpers.assert_eq(world.updater_options.on_available({ tag = "v2" }), true)
			helpers.assert_eq(world.called("notifier.send")[1][2],
				{ title = i18n().get("updater.tray_new_version_label"), level = "info" })
		end)
	end)
end)

helpers.describe("the watched files", function()
	helpers.it("say that a change reloads the hotstrings, and restart on a saved source", function()
		with({ "watchers" }, function(world)
			package.loaded["core.lifecycle.engine.dev_source"] = { root = function() return nil end, source_dirs = function() return { "src" } end,
				is_active = function() return true end }
			package.loaded["core.lifecycle.engine.reload.daemon_restart"] = {
				restart = function(request) world.restart_request = request; return "systemd" end,
				cancel = function() return true end }
			package.loaded["platform.system.notifier"] = { send = function() return true end }
		end, function(world)
			world.watch_options.on_reload()
			helpers.assert_true(world.logged("info", "Config change detected"))
			world.watch_options.on_source_change()
			helpers.assert_true(world.logged("info", "Reload requested by a saved source file"))
		end)
	end)
end)

local function foreground(world)
	world.foreground = { appId = "shell", windowTitle = "a Private terminal" }
end

helpers.describe("the window in front at the start", function()
	helpers.it("is judged by its title while its field has no verdict", function()
		with({ "lifecycle" }, foreground, function(world)
			helpers.assert_eq({ world.guard_options.window_policy() }, { false, "protected_context" })
		end)
	end)

	helpers.it("is published once its field is admitted, and only then", function()
		with({ "lifecycle" }, foreground, function(world)
			helpers.assert_eq(world.count("keys.on_app_focus"), 0, "nothing is published for an unread field")
		end)
		with({ "lifecycle" }, foreground, function(world)
			helpers.assert_eq(world.count("keys.on_app_focus"), 2, "once by the watcher, once by the first focus")
		end, { primes = true })
	end)
end)
