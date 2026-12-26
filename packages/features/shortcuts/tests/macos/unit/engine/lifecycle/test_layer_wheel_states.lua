--- tests/unit/shortcuts/engine/lifecycle/test_layer_wheel_states.lua

--- ==============================================================================
--- MODULE: Navigation Layer Wheel States
--- DESCRIPTION:
--- What the wheel owner answers in every state of its life: behind a script
--- pause, after its stop, over a refused scroll tap, over an unreadable layer
--- and over a tap macOS will not give back.
--- ==============================================================================

local helpers = require("tests.helpers")

local VOLUME_UP = { code = "WheelUp", strokes = { { system = "SOUND_UP" } } }
local PAGE_LEFT = { code = "WheelLeft", strokes = { { key = "pageup" } } }

--- Runs a scenario over a fresh wheel owner, a scroll tap double and a layer file double.
--- @param scenario function Receives (wheel, ctx).
local function with_wheel(scenario)
	local ctx = {
		layer = { wheel = { vertical = { [1] = VOLUME_UP }, horizontal = {} } },
		taps = {}, release = true, refuse_bind = false, errors = {},
	}
	helpers.with_stub_scope({
		"shortcuts.engine.layer_wheel",
		"shortcuts.engine.actions.system",
		"keyboard.engine.layers.nav_layer",
		"core.logger.engine.logger",
	}, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message, ...)
			ctx.errors[#ctx.errors + 1] = tag .. ": " .. string.format(message, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["keyboard.engine.layers.nav_layer"] = {
			load = function()
				if ctx.layer_raises then error("LAYER_REGISTRY_BROKEN") end
				return ctx.layer
			end,
		}
		package.loaded["shortcuts.engine.actions.system"] = {
			bind_layer_wheel = function(admission, slot)
				if ctx.refuse_bind then error("SCROLL_TAP_REFUSED") end
				local tap = { admission = admission, slot = slot, deleted = false }
				tap.delete = function()
					if not ctx.release then return false end
					tap.deleted = true
					return true
				end
				ctx.taps[#ctx.taps + 1] = tap
				if ctx.as_handle then return ctx.as_handle(tap) end
				return tap
			end,
		}
		package.loaded["shortcuts.engine.layer_wheel"] = nil
		scenario(require("shortcuts.engine.layer_wheel"), ctx)
	end)
end

--- Whether one logged ERROR line holds the text.
--- @param ctx table
--- @param text string
--- @return boolean
local function logged(ctx, text)
	for _, line in ipairs(ctx.errors) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

helpers.describe("navigation layer wheel: start and stop", function()
	helpers.it("takes the scroll tap once, however often it is started", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(#ctx.taps, 1)
			helpers.assert_eq(wheel.is_bound(), true)
			helpers.assert_eq(ctx.taps[1].admission(), true)
		end)
	end)

	helpers.it("a second start does not take a tap the first one was refused", function()
		with_wheel(function(wheel, ctx)
			ctx.refuse_bind = true
			helpers.assert_eq(wheel.start(), true)
			ctx.refuse_bind = false
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(wheel.is_bound(), false, "only a save or a resume retries")
		end)
	end)

	helpers.it("releases the tap at stop and stays off until started again", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(wheel.stop(), true)
			helpers.assert_eq(ctx.taps[1].deleted, true)
			helpers.assert_eq(ctx.taps[1].admission(), false)
			helpers.assert_eq(wheel.is_bound(), false)
			helpers.assert_eq(wheel.reconcile(), true)
			helpers.assert_eq(wheel.resume(), true)
			helpers.assert_eq(#ctx.taps, 1, "neither a save nor a resume revives a stopped wheel")
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(#ctx.taps, 2)
		end)
	end)

	helpers.it("reports a tap macOS keeps at stop, inert, and releases it on retry", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			ctx.release = false
			helpers.assert_eq(wheel.stop(), false)
			helpers.assert_eq(wheel.is_bound(), true)
			helpers.assert_eq(ctx.taps[1].admission(), false)
			helpers.assert_true(logged(ctx, "shortcuts.layer_wheel: "))
			helpers.assert_true(logged(ctx, "could not release the scroll wheel"))
			ctx.release = true
			helpers.assert_eq(wheel.stop(), true)
			helpers.assert_eq(wheel.is_bound(), false)
		end)
	end)

end)

helpers.describe("navigation layer wheel: a kept tap and a script pause", function()
	helpers.it("refuses to start over a kept tap the layer no longer wants", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			ctx.release = false
			helpers.assert_eq(wheel.stop(), false)
			ctx.layer = { wheel = { vertical = {}, horizontal = {} } }
			helpers.assert_eq(wheel.start(), false)
			ctx.release = true
			helpers.assert_eq(wheel.resume(), true)
			helpers.assert_eq(wheel.is_bound(), false)
		end)
	end)

	helpers.it("keeps a kept tap the layer still wants at the next start", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			ctx.release = false
			helpers.assert_eq(wheel.stop(), false)
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(#ctx.taps, 1)
			helpers.assert_eq(ctx.taps[1].admission(), true)
		end)
	end)

	helpers.it("starts behind a script pause without taking the tap", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.pause(), true)
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(#ctx.taps, 0)
			helpers.assert_eq(wheel.resume(), true)
			helpers.assert_eq(#ctx.taps, 1)
		end)
	end)
end)

helpers.describe("navigation layer wheel: refused and lost taps", function()
	helpers.it("a refused tap lets the start commit, and a save reports the refusal", function()
		with_wheel(function(wheel, ctx)
			ctx.refuse_bind = true
			helpers.assert_eq(wheel.start(), true, "the other shortcuts go on")
			helpers.assert_eq(wheel.is_bound(), false)
			helpers.assert_true(logged(ctx, "SCROLL_TAP_REFUSED"))
			helpers.assert_eq(wheel.reconcile(), false)
			helpers.assert_eq(wheel.pause(), true)
			helpers.assert_eq(wheel.resume(), true, "a resume does not fail on a refused tap")
			ctx.refuse_bind = false
			helpers.assert_eq(wheel.reconcile(), true)
			helpers.assert_eq(wheel.is_bound(), true)
		end)
	end)

	helpers.it("a resume fails over a kept tap the layer no longer wants", function()
		with_wheel(function(wheel, ctx)
			helpers.assert_eq(wheel.start(), true)
			ctx.release = false
			helpers.assert_eq(wheel.pause(), false)
			ctx.layer = { wheel = { vertical = {}, horizontal = {} } }
			helpers.assert_eq(wheel.resume(), false)
			helpers.assert_eq(wheel.is_bound(), true)
		end)
	end)

	for label, answer in pairs({ nothing = false, text = "a name" }) do
		helpers.it("does not count " .. label .. " as a scroll tap", function()
			with_wheel(function(wheel, ctx)
				ctx.as_handle = function() return answer or nil end
				helpers.assert_eq(wheel.start(), true)
				helpers.assert_eq(wheel.is_bound(), false)
			end)
		end)
	end

	helpers.it("owns a native (userdata) scroll tap", function()
		with_wheel(function(wheel, ctx)
			local native = assert(io.tmpfile())
			debug.setmetatable(native, { __index = { delete = function() return true end } })
			ctx.as_handle = function() return native end
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(wheel.is_bound(), true)
			helpers.assert_eq(wheel.stop(), true)
			helpers.assert_eq(wheel.is_bound(), false)
		end)
	end)
end)

helpers.describe("navigation layer wheel: the layer file", function()
	helpers.it("answers the eventtap with the binding of each bound direction", function()
		with_wheel(function(wheel, ctx)
			ctx.layer = { wheel = { vertical = {}, horizontal = { [-1] = PAGE_LEFT } } }
			helpers.assert_eq(wheel.start(), true)
			helpers.assert_eq(wheel.is_bound(), true, "a horizontal binding alone takes the tap")
			local slot = ctx.taps[1].slot
			helpers.assert_eq(slot("horizontal", -1), PAGE_LEFT)
			helpers.assert_nil(slot("horizontal", 1))
			helpers.assert_nil(slot("vertical", -1))
			helpers.assert_nil(slot("diagonal", 1))
		end)
	end)

	local BROKEN = {
		["raises"] = function(ctx) ctx.layer_raises = true end,
		["answers no table"] = function(ctx) ctx.layer = "unreadable" end,
		["answers nothing"] = function(ctx) ctx.layer = nil end,
		["holds no wheel table"] = function(ctx) ctx.layer = { wheel = "none" } end,
	}
	for label, breaking in pairs(BROKEN) do
		helpers.it("releases the tap and says so when the layer " .. label, function()
			with_wheel(function(wheel, ctx)
				helpers.assert_eq(wheel.start(), true)
				local slot = ctx.taps[1].slot
				breaking(ctx)
				helpers.assert_eq(wheel.reconcile(), true)
				helpers.assert_eq(wheel.is_bound(), false)
				helpers.assert_nil(slot("vertical", 1), "no stale binding runs")
				helpers.assert_true(logged(ctx, "wheel bindings could not be read"))
			end)
		end)
	end
end)

return true
