--- tests/unit/core/ui/adapters/test_first_paint_pace.lua

--- ==============================================================================
--- MODULE: First Paint Pace
--- DESCRIPTION:
--- The exact poll delay, the turn at which a slow page is shown anyway, and
--- every refusal path: none may keep the window transparent.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.first_paint", "core.timing.engine.deferred_work",
	"core.logger.engine.logger", "core.timing.engine.timings", "hs" }

local function with_paint(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { queue = {}, delays = {}, alphas = {}, warns = 0, loading = true, style = "Dark", refuse_from = nil }
		local logger = helpers.make_logger_stub()
		logger.warn = function() f.warns = f.warns + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			assert(section == "ui", "unexpected section")
			return assert(({ first_paint_poll_ms = 1, first_paint_limit_ms = 3 })[key], "unexpected key")
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn)
			f.delays[#f.delays + 1] = delay
			if f.refuse_from and #f.delays >= f.refuse_from then return false end
			f.queue[#f.queue + 1] = fn
			return true
		end }
		local previous = rawget(_G, "hs")
		_G.hs = { host = { interfaceStyle = function() return f.style end } }
		f.view = {
			alpha = function(_, value) f.alphas[#f.alphas + 1] = value end,
			loading = function() return f.loading end,
		}
		f.turns = function()
			local turns = 0
			while #f.queue > 0 and turns < 20 do
				table.remove(f.queue, 1)()
				turns = turns + 1
			end
			return turns
		end
		local ok, err = xpcall(function()
			f.paint = require("core.ui.adapters.first_paint")
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("first_paint pace", function()
	helpers.it("shows a page still loading once the limit is reached", function()
		with_paint(function(f)
			helpers.assert_eq(f.paint.hold(f.view), true)
			helpers.assert_eq(f.alphas, { 0 })
			-- Asks at 1, 2 and 3 seconds, then one drawing turn.
			helpers.assert_eq(f.turns(), 4)
			helpers.assert_eq(f.delays, { 1, 1, 1, 1 })
			helpers.assert_eq(f.alphas, { 0, 1 })
			helpers.assert_eq(f.warns, 0)
		end)
	end)

	helpers.it("leaves a loaded page one turn to be drawn", function()
		with_paint(function(f)
			f.loading = false
			f.paint.hold(f.view)
			table.remove(f.queue, 1)()
			helpers.assert_eq(f.alphas, { 0 })
			helpers.assert_eq(f.turns(), 1)
			helpers.assert_eq(f.alphas, { 0, 1 })
		end)
	end)

	helpers.it("shows the window and warns when the first wait is refused", function()
		with_paint(function(f)
			f.refuse_from = 1
			helpers.assert_eq(f.paint.hold(f.view), false)
			helpers.assert_eq(f.alphas, { 0, 1 })
			helpers.assert_eq(f.warns, 1)
		end)
	end)

	helpers.it("shows the window when a later wait is refused", function()
		with_paint(function(f)
			f.refuse_from = 2
			f.paint.hold(f.view)
			f.turns()
			helpers.assert_eq(f.alphas, { 0, 1 })
		end)
	end)

	helpers.it("touches nothing in the light appearance", function()
		for _, style in ipairs({ "Light", false }) do
			with_paint(function(f)
				f.style = style or nil
				helpers.assert_eq(f.paint.hold(f.view), false)
				helpers.assert_eq(f.alphas, {})
				helpers.assert_eq(f.delays, {})
			end)
		end
	end)
end)

return true
