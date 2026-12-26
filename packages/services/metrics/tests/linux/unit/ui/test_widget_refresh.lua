--- tests/unit/metrics/ui/test_widget_refresh.lua

--- ==============================================================================
--- MODULE: Floating Speed Widget On Screen (Linux)
--- DESCRIPTION:
--- When the widget is drawn or hidden, what it shows and where, and how a drag
--- or a resize moves it.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")
local I18n = require("core.i18n.engine.i18n")

local widget_of, typing = Readout.widget, Readout.typing

local function compact(spec)
	spec.settings = spec.settings or {}
	spec.settings.widget_visible, spec.settings.widget_graph = true, false
	spec.keep_stopped = true
	return spec
end

local function started(spec, body)
	widget_of(compact(spec), function(W, widget, lines)
		assert(widget.restore())
		body(W, widget, lines)
	end)
end

H.describe("speed widget visibility", function()
	H.it("is drawn while typing with the speed and unit, at most five times a second (widget-tick)", function()
		started({}, function(W, widget)
			local frame = widget.tick(typing(42.9, 100), 100)
			H.assert_eq({ frame.number, frame.unit, frame.mode }, { "42", I18n.get("menu.metrics.wpm_unit"), "compact" })
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 915, 727 })
			H.assert_nil(widget.tick(typing(43, 100.1), 100.1))
			H.assert_true(widget.tick(typing(43, 100.2), 100.2) ~= nil)
			H.assert_eq(#W.drawn, 2)
		end)
	end)

	H.it("is not drawn before it is started (widget-stopped)", function()
		widget_of({ keep_stopped = true }, function(W, widget)
			H.assert_nil(widget.tick(typing(40, 100), 100))
			H.assert_eq(#W.drawn, 0)
		end)
	end)

	H.it("hides after the idle delay or a later pointer use (widget-idle)", function()
		started({}, function(W, widget)
			widget.tick(typing(40, 100), 100)
			H.assert_nil(widget.tick(typing(40, 100), 1000))
			H.assert_eq(W.hides, 1)
			H.assert_nil(widget.tick(typing(40, 100), 1001))
			H.assert_eq(W.hides, 1, "already hidden")
		end)
		for _, event in ipairs({ { "press" }, { "absolute_motion" }, { "motion", 2 } }) do
			started({}, function(_, widget)
				widget.observe_pointer(event[1], event[2], 100.5)
				H.assert_nil(widget.tick(typing(40, 100), 101), event[1])
			end)
		end
		for _, event in ipairs({ { "motion", 0 }, { "release" }, { "wheel", 1 } }) do
			started({}, function(_, widget)
				widget.observe_pointer(event[1], event[2], 100.5)
				H.assert_true(widget.tick(typing(40, 100), 101) ~= nil, event[1])
			end)
		end
	end)

	H.it("a burst ended by a shortcut hides it (widget-break)", function()
		started({}, function(_, widget)
			local stats = typing(40, 100)
			stats.last_break_time = 100
			H.assert_nil(widget.tick(stats, 100.5))
		end)
	end)
end)

H.describe("speed widget visibility, continued", function()
	H.it("stays while a preview, a suggestion, a drag or an edit is on screen (widget-kept)", function()
		for _, field in ipairs({ "preview", "suggestion", "dragging" }) do
			started({}, function(W, widget)
				H.assert_nil(widget.tick(nil, 100))
				W[field] = true
				H.assert_true(widget.tick(nil, 101) ~= nil, field)
			end)
		end
		started({}, function(_, widget)
			widget.set_editing(true)
			H.assert_true(widget.tick(nil, 101) ~= nil)
		end)
		widget_of({ keep_stopped = true }, function(W, widget)
			H.assert_eq(widget.tooltip_visible(), false)
			W.preview = true
			H.assert_eq(widget.tooltip_visible(), true)
			W.preview, W.suggestion = false, true
			H.assert_eq(widget.tooltip_visible(), true)
		end)
		widget_of({ keep_stopped = true, doubles = { ["core.ui.ui.tooltip.preview"] = {},
			["core.ui.ui.tooltip.llm"] = {} } }, function(_, widget)
			H.assert_eq(widget.tooltip_visible(), false)
		end)
	end)

	H.it("a pause hides it at once and a resume draws it again (widget-pause)", function()
		started({}, function(W, widget)
			H.assert_nil(widget.tick(typing(40, 100), 100, true))
			H.assert_eq(W.hides, 0, "nothing to hide")
			widget.tick(typing(40, 100), 101)
			H.assert_nil(widget.tick(typing(40, 101), 101.01, true))
			H.assert_eq(W.hides, 1)
		end)
	end)

	H.it("draws nothing without a window, a screen or a design (widget-undrawable)", function()
		for _, spec in ipairs({ { doubles = {} }, { without = { "is_available" } } }) do
			started(spec, function(W, widget, lines)
				W.available = false
				if spec.without then return end
				H.assert_nil(widget.tick(typing(40, 100), 100))
				W.available, W.screen = true, nil
				H.assert_nil(widget.tick(typing(40, 101), 101))
				H.assert_eq(#W.drawn, 0)
				H.assert_contains(World.said(lines, "debug"), "No screen geometry")
			end)
		end
	end)

	H.it("a draw the window refuses is taken back (widget-draw-refused)", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end,
			function() error("gtk") end }) do
			started({}, function(W, widget)
				W.draw = refusal
				H.assert_nil(widget.tick(typing(40, 100), 100))
				H.assert_eq(W.hides, 1)
				H.assert_eq(widget.configuration_snapshot().shown, false)
			end)
		end
	end)
end)

H.describe("speed widget visibility, continued (2)", function()
	H.it("a window that will not hide is retried before anything else (widget-hide-retry)", function()
		for _, refusal in ipairs({ function() return false end, function() error("gtk") end,
			function() return nil end }) do
			started({}, function(W, widget)
				widget.tick(typing(40, 100), 100)
				W.hide = refusal
				H.assert_nil(widget.tick(typing(40, 100), 1000))
				H.assert_nil(widget.configuration_snapshot(), "not settled")
				H.assert_nil(widget.tick(typing(40, 1001), 1001))
				H.assert_eq(#W.drawn, 1)
				W.hide = nil
				H.assert_true(widget.tick(typing(40, 1002), 1002) ~= nil)
				H.assert_true(widget.configuration_snapshot() ~= nil)
			end)
		end
	end)

	H.it("a window that cannot hide at all is kept as shown (widget-no-hide)", function()
		started({ without = { "hide" } }, function(_, widget)
			H.assert_eq(widget.apply_configuration(widget.configuration_snapshot()), true,
				"nothing shown, nothing to hide")
			widget.tick(typing(40, 100), 100)
			H.assert_nil(widget.tick(typing(40, 100), 1000))
			H.assert_nil(widget.configuration_snapshot())
		end)
	end)

	H.it("the color follows the source, and the hotstring group's own color (widget-color)", function()
		local Constants = require("metrics.engine.wpm.constants")
		local canon = Constants.load()
		started({}, function(W, widget)
			H.assert_eq(widget.tick(typing(40, 100, "llm"), 100).background, canon.colors.bg_ai)
			W.group_style = { color = "#123456" }
			H.assert_eq(widget.tick(typing(40, 101, "emoji"), 101).background, "#123456")
			H.assert_eq(W.group, "emoji")
			widget.tick(typing(40, 103, Constants.ledger().completion_section), 103)
			H.assert_eq(W.group, Constants.ledger().category)
			widget.set_use_source_colors(false)
			H.assert_eq(widget.tick(typing(40, 105, "llm"), 105).background, canon.colors.bg_manual)
		end)
		started({ doubles = { ["hotstrings.engine.catalogue.config"] = {} } }, function(_, widget)
			H.assert_eq(widget.tick(typing(40, 100, "emoji"), 100).background, canon.colors.fallback_accent)
		end)
	end)

	H.it("the graph follows the typed speed (widget-graph)", function()
		started({}, function(_, widget)
			widget.set_graph(true)
			widget.tick(typing(60, 100), 100)
			local frame = widget.tick(typing("120", 101), 101)
			H.assert_eq(frame.mode, "graph")
			H.assert_eq(#frame.points, 2)
			H.assert_true(frame.points[2].y < frame.points[1].y)
			H.assert_contains(frame.label, "120")
			widget.set_graph(false)
			H.assert_eq(widget.tick(nil, 102), nil)
			H.assert_eq(widget.configuration_snapshot().history[3].wpm, 0)
		end)
	end)
end)

H.describe("speed widget placement", function()
	H.it("sits above the panel when the desktop reports one (widget-work-area)", function()
		started({}, function(W, widget)
			W.work = { x = 0, y = 0, w = 1000, h = 760 }
			widget.tick(typing(40, 100), 100)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 915, 687 })
		end)
	end)

	H.it("a saved size keeps the default bottom-right corner (widget-scaled-default)", function()
		started({ place = { ["wpm_widget.scale"] = 2 } }, function(W, widget)
			widget.tick(typing(40, 100), 100)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 995 - 160, 795 - 136 })
		end)
	end)

	H.it("a place on a monitor that is gone comes back on screen (widget-clamped)", function()
		started({ place = { ["wpm_widget.pos_x"] = 5000, ["wpm_widget.pos_y"] = 6000,
			["wpm_widget.scale"] = 2 } }, function(W, widget)
			widget.tick(typing(40, 100), 100)
			widget.tick(typing(40, 101), 101)
			H.assert_eq({ W.drawn[2].x, W.drawn[2].y }, { 840, 664 })
		end)
	end)

	H.it("a dragged place is saved, and drawn there (widget-moved)", function()
		started({}, function(W, widget, lines)
			W.moved(10, 20)
			H.assert_eq(W.stored, {}, "nothing drawn yet, nothing moved")
			widget.tick(typing(40, 100), 100)
			for _, bad in ipairs({ { 0 / 0, 1 }, { 1, math.huge }, { -math.huge, 1 }, { "1", 1 } }) do
				W.moved(bad[1], bad[2])
			end
			H.assert_eq(W.stored, {})
			W.moved(10, 20)
			H.assert_eq(W.stored, { ["wpm_widget.pos_x"] = 10, ["wpm_widget.pos_y"] = 20 })
			H.assert_contains(World.said(lines, "debug"), "moved to 10,20")
			widget.tick(typing(40, 101), 101)
			H.assert_eq({ W.drawn[2].x, W.drawn[2].y }, { 10, 20 })
			W.held = true
			W.moved(50, 60)
			H.assert_eq(W.stored["wpm_widget.pos_x"], 10)
		end)
	end)

	H.it("a place that cannot be saved is said (widget-moved-refused)", function()
		started({}, function(W, widget, lines)
			widget.tick(typing(40, 100), 100)
			W.refuse_store = function() return false end
			W.moved(10, 20)
			H.assert_contains(World.said(lines, "error"), "new place could not be saved")
			H.assert_eq(World.said(lines, "debug"):find("moved to", 1, true), nil)
		end)
	end)

	H.it("the graph dragged by its corner keeps the pill's corner (widget-moved-graph)", function()
		started({}, function(W, widget)
			widget.set_graph(true)
			widget.tick(typing(40, 100), 100)
			W.moved(100, 200)
			H.assert_eq(W.stored, { ["wpm_widget.pos_x"] = 100 + 216 - 80, ["wpm_widget.pos_y"] = 200 + 72 - 68 })
		end)
	end)
end)

H.describe("speed widget timing and defaults", function()
	H.it("is redrawn as soon as the refresh delay has passed (widget-rate)", function()
		local delay = require("core.timing.engine.timings").sec("ui", "wpm_widget_update_ms")
		started({}, function(W, widget)
			widget.tick(typing(40, 0), 0)
			H.assert_true(widget.tick(typing(41, 0), delay) ~= nil)
			H.assert_eq(#W.drawn, 2)
		end)
	end)

	H.it("before any pointer use, the first keys show it (widget-first-keys)", function()
		started({}, function(_, widget)
			H.assert_true(widget.tick(typing(40, 0.5), 0.5) ~= nil)
		end)
	end)

	H.it("a saved larger size keeps the default corner (widget-default-larger)", function()
		started({ place = { ["wpm_widget.scale"] = 1.5 } }, function(W, widget)
			widget.tick(typing(40, 100), 100)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 995 - 120, 795 - 102 })
		end)
	end)

	H.it("draws nothing when the design can no longer be read (widget-design-lost)", function()
		local Constants = require("metrics.engine.wpm.constants")
		local lost, good = false, Constants.load()
		started({ doubles = { ["metrics.engine.wpm.constants"] = { ledger = Constants.ledger,
			load = function() if not lost then return good end end } } }, function(W, widget)
			lost = true
			H.assert_nil(widget.tick(typing(40, 100), 100))
			H.assert_eq(#W.drawn, 0)
		end)
	end)

	H.it("without a dictionary ledger or color catalogue a group takes the fallback (widget-no-colours)", function()
		local Constants = require("metrics.engine.wpm.constants")
		local fallback = Constants.load().colors.fallback_accent
		for _, doubles in ipairs({
			{ ["metrics.engine.wpm.constants"] = { load = Constants.load, ledger = function() return nil end } },
			{ ["hotstrings.engine.catalogue.config"] = 5 },
		}) do
			started({ doubles = doubles }, function(W, widget)
				W.group_style = { color = "#123456" }
				H.assert_eq(widget.tick(typing(40, 100, "emoji"), 100).background, fallback)
			end)
		end
	end)

	H.it("a widget without translations says so (widget-no-i18n)", function()
		for _, double in ipairs({ {}, { get = "not a function" } }) do
			widget_of({ keep_stopped = true, doubles = { ["core.i18n.engine.i18n"] = double } }, function(_, widget)
				for _, call in ipairs({ function() return widget.frame_options(1, true) end,
					widget.edit_done_label }) do
					local ok, why = pcall(call)
					H.assert_eq(ok, false)
					H.assert_contains(tostring(why), "i18n is unavailable")
				end
			end)
		end
	end)

	H.it("a restart without a readable store takes the default place (widget-no-store)", function()
		started({ doubles = { ["core.fs.adapters.storage"] = 5 } }, function(W, widget)
			widget.tick(typing(40, 100), 100)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 915, 727 })
		end)
	end)
end)

H.describe("speed widget timing and defaults, continued", function()
	H.it("draws on the daemon's own window unless one is injected (widget-own-window)", function()
		local drawn = 0
		local own = { is_available = function() return true end, is_dragging = function() return false end,
			screen_frame = function() return { x = 0, y = 0, w = 100, h = 100 } end, work_area = function() end,
			draw = function() drawn = drawn + 1; return true end }
		World.with({ ["metrics.adapters.wpm_surface"] = own }, {}, function()
			started({}, function(W, widget)
				widget._set_surface(nil)
				H.assert_true(widget.tick(typing(40, 100), 100) ~= nil)
				H.assert_eq({ drawn, #W.drawn }, { 1, 0 })
			end)
		end)
		World.with({ ["metrics.adapters.wpm_surface"] = 5 }, {}, function()
			started({}, function(_, widget)
				widget._set_surface(nil)
				H.assert_nil(widget.tick(typing(40, 100), 100))
			end)
		end)
	end)

	H.it("a fresh start forgets a pending stop, a pending hide and the window (widget-fresh)", function()
		local made = 0
		World.with({ ["metrics.adapters.wpm_surface"] = { is_available = function() made = made + 1; return false end } },
			{}, function()
			started({}, function(W, widget)
				widget.tick(typing(40, 100), 100)
				W.hide = function() return false end
				W.draw = function() return false end
				widget.stop()
				widget.tick(typing(40, 101), 101)
				widget._reset()
				H.assert_true(widget.configuration_snapshot() ~= nil, "no debt left")
				widget.start()
				widget.tick(typing(40, 102), 102)
				H.assert_eq(made, 1, "the daemon's own window")
			end)
		end)
		started({}, function(W, widget)
			widget.tick(typing(40, 100), 100)
			W.hide = function() return false end
			widget.tick(typing(40, 100), 1000)
			widget._reset()
			H.assert_true(widget.configuration_snapshot() ~= nil, "no hide left")
		end)
	end)
end)
