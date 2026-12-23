--- tests/unit/settings/preferences/test_metrics_preferences.lua

--- ==============================================================================
--- MODULE: Canonical Metrics Preference Contract
--- DESCRIPTION:
--- Exercises real TOML publication and fresh collector/readout consumers with
--- an isolated file, including conflicting legacy values and malformed input.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Codec = require("core.text.engine.toml_codec")

local function with_config(source, body)
	Sandbox.with_config(source, function(path)
		local names = { "settings.engine.paths", "metrics.engine.preferences", "metrics.engine.keystats",
			"core.fs.adapters.storage", "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local ok, err = pcall(function()
			package.loaded["settings.engine.paths"] = { config = function(name)
				helpers.assert_eq(name, "config.toml")
				return path
			end }
			package.loaded["metrics.engine.preferences"] = nil
			body(require("metrics.engine.preferences"), path)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)
end

helpers.it("strict metrics encryption: real-file reload distinguishes malformed source from absent defaults", function()
	with_config("", function(preferences, path)
		for _, case in ipairs({
			{ source = "", expected = false, known = true },
			{ source = "[metrics]\nencrypt = true\n", expected = true, known = true },
			{ source = '[metrics]\nencrypt = "true"\n', expected = false, known = false },
			{ source = "[metrics]\nencrypt = false\n", expected = false, known = true },
			{ source = "metrics = false\n", expected = false, known = false },
			{ source = "metrics = []\n", expected = false, known = false },
			{ source = "[[metrics]]\nencrypt = false\n", expected = false, known = false },
			{ source = "metrics = {}\n", expected = false, known = true },
			{ source = "[metrics]\nencrypt = 0\n", expected = false, known = false },
			{ source = "[metrics]\nencrypt = []\n", expected = false, known = false },
			{ source = "[metrics]\nencrypt = true\n", expected = true, known = true },
			{ source = "[metrics]\n", expected = false, known = true },
		}) do
			local file = assert(io.open(path, "wb"))
			assert(file:write(case.source)); assert(file:close())
			helpers.assert_eq(preferences.get("metrics.encrypt"), case.expected, "ordinary neutral-default behavior is unchanged")
			local strict = preferences.get("metrics.encrypt", true)
			if case.known then helpers.assert_eq(strict, case.expected) else helpers.assert_nil(strict) end
			local fresh = helpers.load_module("metrics.engine.preferences")
			helpers.assert_eq(fresh.get("metrics.encrypt", true), strict, "fresh and retained owners classify the same source")
		end
	end)
end)

helpers.describe("canonical metrics preferences", function()
	helpers.it("cleanup retains canonical metric choices and offers only unknown neighbors", function()
		with_config('[metrics]\nenabled = true\nwpm_widget_colors = false\nfuture = 42\n', function(_, path)
			local scan = require("settings.ui.menu.unused_keys_cleanup").find(path)
			helpers.assert_eq(scan.status, "ok")
			helpers.assert_eq(#scan.keys, 1)
			helpers.assert_eq(scan.keys[1].key, "future")
		end)
	end)

	helpers.it("both WPM surfaces read canonical choices and persist their own leaves", function()
		with_config('[metrics]\nwpm_widget_colors = false\nwpm_menubar_colors = false\n', function(_, path)
			package.loaded["core.fs.adapters.storage"] = require("tests.fakes").storage({ initial = {
				["wpm_widget.source_colors"] = true, ["wpm_menubar.colors"] = true,
				["wpm_widget.pos_x"] = 300, ["wpm_widget.pos_y"] = 400,
			} })
			for _, name in ipairs({ "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout" }) do
				package.loaded[name] = nil
				local readout = require(name)
				helpers.assert_eq(readout.restore(), false)
				helpers.assert_eq(readout.uses_source_colors(), false)
				helpers.assert_true(readout.set_use_source_colors(true))
				package.loaded[name] = nil
				local restarted = require(name)
				restarted.restore()
				helpers.assert_eq(restarted.uses_source_colors(), true)
			end
			local metrics = Codec.decode(Sandbox.read_bytes(path)).metrics
			-- Both surfaces ship coloured (the widget since the decision of
			-- 2026-11-03), so choosing colours again drops each leaf.
			helpers.assert_eq(metrics.wpm_widget_colors, nil)
			helpers.assert_eq(metrics.wpm_menubar_colors, nil)
			helpers.assert_eq(package.loaded["core.fs.adapters.storage"].get("wpm_widget.pos_x"), 300)
			helpers.assert_eq(package.loaded["core.fs.adapters.storage"].get("wpm_widget.pos_y"), 400)
		end)
	end)

	helpers.it("collector reads canonical consent and never imports the legacy store", function()
		with_config('[metrics]\nenabled = true\nprivate_filter_enabled = false\n', function(_, path)
			package.loaded["core.fs.adapters.storage"] = require("tests.fakes").storage({ initial = {
				["metrics.enabled"] = false, ["metrics.private_filter_enabled"] = true,
			} })
			package.loaded["metrics.engine.keystats"] = nil
			local collector = require("metrics.engine.keystats")
			collector.init({ sqlite_path = path .. ".sqlite", log_dir = path .. ".logs", metrics_dir = path .. ".metrics" })
			helpers.assert_eq(collector.is_enabled(), true)
			helpers.assert_eq(collector.get_privacy_state().private_filter_enabled, false)
			helpers.assert_true(collector.set_enabled(false))
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).metrics.enabled, nil)
		end)
	end)

	helpers.it("reads exact canonical choices and manifest defaults without rewriting", function()
		local source = '[metrics]\nenabled = true\nprivate_filter_enabled = false\nunknown = "keep"\n'
		with_config(source, function(preferences, path)
			helpers.assert_eq(preferences.get("metrics.enabled"), true)
			helpers.assert_eq(preferences.get("metrics.private_filter_enabled"), false)
			helpers.assert_eq(preferences.get("metrics.wpm_widget_visible"),
				require("menu.engine.manifest_reader").default_for("metrics.wpm_widget_visible"))
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	helpers.it("writes sparse choices through the real TOML owner and preserves neighbors", function()
		with_config('[metrics]\nunknown = "keep"\n[other]\nvalue = 9\n', function(preferences, path)
			helpers.assert_true(preferences.set("metrics.enabled", true))
			local config = Codec.decode(Sandbox.read_bytes(path))
			helpers.assert_eq(config.metrics.enabled, true)
			helpers.assert_eq(config.metrics.unknown, "keep")
			helpers.assert_eq(config.other.value, 9)
			package.loaded["metrics.engine.preferences"] = nil
			local restarted = require("metrics.engine.preferences")
			helpers.assert_eq(restarted.get("metrics.enabled"), true)
			helpers.assert_true(restarted.set("metrics.enabled", false))
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).metrics.enabled, nil)
		end)
	end)

	helpers.it("refuses a malformed source without overwriting it", function()
		local source = '[metrics\n'
		with_config(source, function(preferences, path)
			local accepted = pcall(preferences.get, "metrics.enabled")
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(preferences.set("metrics.enabled", true), false)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	helpers.it("reads an old-shape boolean as neutral and offers it for cleanup (config-outdated-metrics)", function()
		-- One wrong-typed leaf used to refuse every read, write and scope of the
		-- domain, and made the cleanup report the whole file as unreadable.
		local source = '[metrics]\nenabled = "true"\nwpm_widget_colors = false\n'
		with_config(source, function(preferences, path)
			helpers.assert_eq(preferences.get("metrics.enabled"), false, "never read as consent")
			local scan = require("settings.ui.menu.unused_keys_cleanup").find(path)
			helpers.assert_eq(scan.status, "ok")
			helpers.assert_eq(#scan.keys, 1)
			helpers.assert_eq({ scan.keys[1].section, scan.keys[1].key }, { "metrics", "enabled" })
			helpers.assert_true(preferences.set("metrics.enabled", true), "a new choice replaces the old shape")
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).metrics.enabled, true)
		end)
	end)

	helpers.it("refuses unknown ownership and nonboolean values", function()
		with_config('', function(preferences, path)
			helpers.assert_eq(preferences.set("metrics.future", true), false)
			helpers.assert_eq(preferences.set("gestures.enabled", true), false)
			helpers.assert_eq(preferences.set("metrics.enabled", "true"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), '')
		end)
	end)

	helpers.it("the excluded applications are a sparse list that survives a restart", function()
		with_config('[metrics]\nunknown = "keep"\n', function(preferences, path)
			helpers.assert_eq(preferences.get_list("metrics.disabled_apps"), {})
			helpers.assert_true(preferences.set("metrics.disabled_apps", { "firefox", "org.gnome.Terminal" }))
			local config = Codec.decode(Sandbox.read_bytes(path))
			helpers.assert_eq(config.metrics.disabled_apps, { "firefox", "org.gnome.Terminal" })
			helpers.assert_eq(config.metrics.unknown, "keep")
			package.loaded["metrics.engine.preferences"] = nil
			local restarted = require("metrics.engine.preferences")
			helpers.assert_eq(restarted.get_list("metrics.disabled_apps"), { "firefox", "org.gnome.Terminal" })
			helpers.assert_true(restarted.set("metrics.disabled_apps", {}))
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).metrics.disabled_apps, nil)
		end)
	end)

	helpers.it("a list of the wrong shape is neutral and refused as a write", function()
		with_config('[metrics]\ndisabled_apps = "firefox"\n', function(preferences)
			helpers.assert_eq(preferences.get_list("metrics.disabled_apps"), {})
			helpers.assert_eq(preferences.set("metrics.disabled_apps", { 3 }), false)
			helpers.assert_eq(preferences.set("metrics.enabled", { "x" }), false)
		end)
	end)

	helpers.it("an excluded application is kept out of the metrics and nothing else", function()
		with_config('[metrics]\nenabled = true\ndisabled_apps = ["Firefox"]\n', function(_, path)
			package.loaded["core.fs.adapters.storage"] = require("tests.fakes").storage({ initial = {} })
			package.loaded["metrics.engine.keystats"] = nil
			local collector = require("metrics.engine.keystats")
			collector.init({ sqlite_path = path .. ".sqlite", log_dir = path .. ".logs", metrics_dir = path .. ".metrics" })
			helpers.assert_eq(collector.get_disabled_apps(), { "Firefox" })
			helpers.assert_true(collector.is_app_excluded("firefox"), "matched without regard to case")
			helpers.assert_true(collector.is_unrecorded_app("FIREFOX"))
			helpers.assert_eq(collector.is_app_excluded("kate"), false)
			helpers.assert_eq(collector.is_password_app("firefox"), false,
				"the exclusion must not block hotstrings or predictions like a password application")
			helpers.assert_true(collector.set_disabled_apps({ "kate" }))
			helpers.assert_eq(collector.is_app_excluded("firefox"), false)
			helpers.assert_true(collector.is_app_excluded("Kate"))
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).metrics.disabled_apps, { "kate" })
			helpers.assert_eq(collector.set_disabled_apps({ 4 }), false)
			helpers.assert_eq(collector.get_disabled_apps(), { "kate" })
		end)
	end)
end)
