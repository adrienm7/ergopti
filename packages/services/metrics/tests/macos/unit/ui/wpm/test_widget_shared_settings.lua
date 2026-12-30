--- tests/unit/metrics/ui/wpm/test_widget_shared_settings.lua

--- ==============================================================================
--- MODULE: WPM Widget, The Settings It Shares With The Other Systems
--- DESCRIPTION:
--- The colors, sizes and delays of the widget come from two shared files. When
--- one is missing the widget cannot be drawn: the application still starts, and
--- the log names the file or the delay that is missing, once.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local lines_of = Probe.lines_of

local CANON = "metrics/data/wpm_widget/constants.toml"

helpers.describe("WPM widget: its shared settings", function()
	helpers.it("are the ones of the shared files", function()
		with_widget(function(widget)
			local errors, found = lines_of("error"), lines_of("debug")
			local config = widget._load_shared_const()
			config.canon = nil
			helpers.assert_eq(config, {
				compact_width = 80, compact_height_number = 44, compact_height_gap = 4, compact_height_unit = 20,
				compact_unit_darken = 0.40, color_bg_manual = "#0055cc", color_bg_idle = "#1a1a2e",
				color_txt_active_alpha = 220 / 255, idle_hide_s = 3, source_color_duration = 1, update_s = 0.2,
				dock_recheck_s = 5, dock_ax_timeout_s = 0.25,
			})
			helpers.assert_eq(errors, {})
			helpers.assert_eq(found, { "resolve_shared_constants_path('" .. CANON .. "'): resolved via Paths.shared." })
		end)
	end)

	helpers.it("leave no file open behind them", function()
		with_widget(function(widget)
			local open, handles = io.open, {}
			io.open = function(...)
				local handle, err, code = open(...)
				if handle then handles[#handles + 1] = handle end
				return handle, err, code
			end
			local ok, config = pcall(widget._load_shared_const)
			io.open = open
			helpers.assert_true(ok, tostring(config))
			helpers.assert_true(#handles > 0)
			for _, handle in ipairs(handles) do helpers.assert_eq(io.type(handle), "closed file") end
		end)
	end)

	for label, path in pairs({ ["is nowhere"] = false, ["has an empty path"] = "", ["is gone"] = "/nonexistent/constants.toml" }) do
		helpers.it("are missed by name when the file of the widget " .. label, function()
			with_widget(function(widget)
				local errors = lines_of("error")
				package.loaded["core.fs.engine.paths"].shared = function() return path or nil end
				local config = widget._load_shared_const()
				helpers.assert_nil(config.canon)
				helpers.assert_nil(config.color_txt_active_alpha)
				helpers.assert_eq(errors, {
					"resolve_shared_constants_path('" .. CANON .. "'): file not found after all attempts.",
					"_load_shared_const: the WPM canon is unusable (not found) — widget non-functional.",
				})
			end)
		end)
	end

	for key, field in pairs({ wpm_widget_idle_hide_ms = "idle_hide_s", wpm_color_hold_ms = "source_color_duration",
		wpm_widget_update_ms = "update_s" }) do
		helpers.it("are missed by name when the delay " .. key .. " is not there", function()
			with_widget(function(widget)
				local errors = lines_of("error")
				local timings = require("core.timing.engine.timings")
				local sec = timings.sec
				timings.sec = function(section, name)
					if name == key then error("no such delay") end
					return sec(section, name)
				end
				local ok, config = pcall(widget._load_shared_const)
				timings.sec = sec
				helpers.assert_eq(ok, true)
				helpers.assert_nil(config[field])
				helpers.assert_eq(errors, { "_load_shared_const: missing timing [ui]." .. key .. " — leaving nil." })
				helpers.assert_eq(config.compact_width, 80, "the rest of the settings is kept")
			end)
		end)
	end
end)

helpers.describe("WPM widget: its log lines", function()
	helpers.it("carry the name of the widget, so they can be told from the others", function()
		with_widget(function(widget)
			local tags = {}
			package.loaded["core.logger.engine.logger"].info = function(tag) tags[tag] = true end
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.stop())
			helpers.assert_eq(tags, { wpm_widget = true })
		end)
	end)
end)
