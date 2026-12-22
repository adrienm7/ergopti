--- tests/unit/core/ui/tooltip/test_draw_throttle_corpus.lua

--- ==============================================================================
--- MODULE: Preview Draw Throttle Corpus (Linux)
--- DESCRIPTION:
--- Replays the shared draw timelines through the real preview: its requests, its
--- scheduler deadlines and what reaches the renderer. macOS and Windows replay
--- the same timelines.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")

local MODULES = { "core.ui.adapters.graphics_renderer", "core.events.timer_scheduler", "core.ui.ui.tooltip.preview" }

--- Opens a fresh preview whose clock and timers the timeline advances.
--- @return table preview See the contract's `open`.
local function open()
	local Monotonic = require("core.logger.engine.monotonic")
	local saved, real_now = {}, Monotonic.now_ms
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name] end
	local draws, now = {}, 0
	package.loaded["core.ui.adapters.graphics_renderer"] = {
		is_available = function() return true end,
		show = function(rows) draws[#draws + 1] = rows[1].text:match("^(%a+)!"); return true end,
		hide = function() return true end, is_visible = function() return true end, destroy = function() return true end,
	}
	local scheduler = Fakes.timer_scheduler()
	package.loaded["core.events.timer_scheduler"] = scheduler
	package.loaded["core.ui.ui.tooltip.preview"] = nil
	Monotonic.now_ms = function() return now end
	local preview = require("core.ui.ui.tooltip.preview")
	preview.init({ style = { positioning = { window_bottom_inset = 0 } },
		config = { resolve = function() return { show_tooltip = true, delay = 0, color = "#1e88e5" } end } })
	preview.resolve_anchor = function() return nil end
	preview.screen_frame = function() return { x = 0, y = 0, w = 1920, h = 1080 } end
	return {
		draws = draws,
		request = function(rows)
			preview.request({ { trigger = rows, replacement = rows .. "!", group = "autocorrection", fires = true } }, "autocorrect")
		end,
		hide = preview.hide,
		advance = function(ms)
			now = now + ms
			-- A sliver per millisecond, so a deadline summed in seconds is never a
			-- rounding error away from the moment it names.
			scheduler.now = now / 1000 + now * 1e-12
			scheduler.test.advance(0)
		end,
		close = function()
			Monotonic.now_ms = real_now
			for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
		end,
	}
end

require("tests.lua.core_ui.tooltip_draw_throttle_contract").register(helpers, require("core.fs.engine.paths").shared, open)
