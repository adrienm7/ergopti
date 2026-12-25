--- tests/support/core/ui/llm_overlay_fixture.lua

--- ==============================================================================
--- MODULE: AI Overlay Fixture
--- DESCRIPTION:
--- A fresh AI suggestion overlay whose window is shared with a hotstring preview
--- stand-in, every renderer call recorded, and the candidates its tests show.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local OVERLAY = "core.ui.ui.tooltip.llm"

--- Candidates typing the given texts.
--- @param ... string
--- @return table
function M.offer(...)
	local candidates = {}
	for index, text in ipairs({ ... }) do candidates[index] = { to_type = text } end
	return candidates
end

--- Runs a body over an initialised overlay sharing its window with a companion.
--- @param companion table|nil The hotstring preview's stand-in.
--- @param body function Receives (overlay, scene): scene.draws holds the rows of each
---   draw, scene.on_show(count) and scene.on_hide(count) answer for the renderer when set,
---   scene.on_anchor(count) runs while the overlay asks where to draw.
function M.with_shared(companion, body)
	local restore = helpers.keep_loaded({ OVERLAY, "core.logger.engine.shim" })
	local scene = { draws = {}, hides = 0, anchors = 0, warnings = {} }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, text, ...) scene.warnings[#scene.warnings + 1] = string.format(text, ...) end
	scene.renderer = {
		show = function(rows)
			scene.draws[#scene.draws + 1] = rows
			if scene.on_show then return scene.on_show(#scene.draws) end
			return true
		end,
		hide = function()
			scene.hides = scene.hides + 1
			if scene.on_hide then return scene.on_hide(scene.hides) end
			return true
		end,
		destroy = function() scene.destroyed = true; return true end,
	}
	scene.options = { style = {}, renderer = scene.renderer, companion = companion, anchor_provider = function()
		scene.anchors = scene.anchors + 1
		if scene.on_anchor then scene.on_anchor(scene.anchors) end
		return nil
	end }
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[OVERLAY] = nil
		scene.overlay = require(OVERLAY)
		assert(scene.overlay.init(scene.options) == true, "the fixture's overlay starts")
		body(scene.overlay, scene)
	end)
	restore()
	if not ok then error(err, 0) end
end

return M
