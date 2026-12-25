--- tests/unit/core/ui/adapters/test_tooltip_renderer_port.lua

--- ==============================================================================
--- MODULE: TooltipRenderer Port Translation
--- DESCRIPTION:
--- Proves what the port adapter asks of the tooltip subsystem for each payload,
--- which draw call it shows, and what it answers or cleans up when the
--- subsystem refuses or raises.
---
--- WHY:
--- The contract vectors run the adapter over the whole real tooltip, where a
--- wrong argument still draws something. Recording ports show the exact calls.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.adapters.tooltip_renderer"
local TOOLTIP = "core.ui.ui.tooltip"
local RENDERER = "core.ui.ui.tooltip.renderer"
local LOGGER = "core.logger.engine.logger"
local TAG = "core.ui.adapters.tooltip_renderer"

--- Drops the "file:line: " prefix Lua gives a raised message.
local function reason(message)
	return (tostring(message):gsub("^.-:%d+: ", ""))
end

--- Runs a scenario over a recording subsystem.
--- @param overrides table Members replacing the recording tooltip's own; false removes one.
--- @param callback function Receives the adapter and the world.
local function with_adapter(overrides, callback)
	helpers.with_stub_scope({ MODULE, TOOLTIP, RENDERER, LOGGER }, function()
		local world = { calls = {}, errors = {} }
		local function note(...) world.calls[#world.calls + 1] = table.pack(...) end
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, _, detail) world.errors[#world.errors + 1] = { tag, reason(detail) } end
		package.loaded[LOGGER] = logger
		_G.hs = { styledtext = { new = function(text, attributes)
			assert(type(text) == "string" and type(attributes) == "table", "styledtext needs its text and attributes")
			return { styled = text, attributes = attributes }
		end } }
		local tooltip = {
			capture_cleanup = function()
				note("capture")
				return function() note("cleanup") end
			end,
			set_timeout = function(seconds) note("timeout", seconds) end,
			show = function(...) note("show", ...); return true end,
			hide = function(...) note("hide", ...) end,
			hide_forced = function(...) note("hide_forced", ...) end,
			is_visible = function() return true end,
		}
		for name, value in pairs(overrides) do tooltip[name] = value or nil end
		world.note = note
		package.loaded[TOOLTIP] = tooltip
		package.loaded[RENDERER] = {
			ELEM_PREDS = 31, ELEM_INFO = 62,
			set_element_text = function(...) note("element", ...); return true end,
		}
		callback(require(MODULE), world)
	end)
end

--- One recorded call, in the shape table.pack gives it.
local function call(...) return table.pack(...) end

local STYLED = { styled = true }

local shown = {
	{ name = "a text draw call", payload = { draw_calls = { { type = "text", text = "one" } } }, content = "one" },
	{ name = "the styled form wins over the plain one",
		payload = { draw_calls = { { type = "text", text = "one", styled = STYLED } } }, content = STYLED },
	{ name = "the first text call wins",
		payload = { draw_calls = { { type = "text", text = "one" }, { type = "text", text = "two" } } }, content = "one" },
	{ name = "other draw calls and malformed ones are skipped",
		payload = { draw_calls = { "text", { type = "rect", text = "no" }, { type = "text", text = "two" } } },
		content = "two" },
	{ name = "a text call with no content is skipped",
		payload = { draw_calls = { { type = "text" }, { type = "text", text = "two" } } }, content = "two" },
	{ name = "a duration is set before the render",
		payload = { duration_sec = 0, draw_calls = { { type = "text", text = "one" } } }, content = "one", timeout = 0 },
}

local EMPTY = "payload contains no renderable text draw call"
local PAYLOAD = { draw_calls = { { type = "text", text = "one" } } }

helpers.describe("TooltipRenderer port: show", function()
	for _, case in ipairs(shown) do
		helpers.it(case.name, function()
			with_adapter({}, function(adapter, world)
				helpers.assert_eq(select("#", adapter.show(case.payload)), 0)
				local expected = { call("capture") }
				if case.timeout then expected[#expected + 1] = call("timeout", case.timeout) end
				expected[#expected + 1] = call("show", case.content, false, true)
				helpers.assert_eq(world.calls, expected)
				helpers.assert_eq(world.errors, {})
			end)
		end)
	end

	helpers.it("a subsystem without timeouts still shows a timed payload", function()
		with_adapter({ set_timeout = false }, function(adapter, world)
			adapter.show({ duration_sec = 2, draw_calls = { { type = "text", text = "one" } } })
			helpers.assert_eq(world.calls, { call("capture"), call("show", "one", false, true) })
			helpers.assert_eq(world.errors, {})
		end)
	end)

	for name, payload in pairs({
		["no payload"] = false, ["a payload that is no table"] = "text", ["no draw call"] = {},
		["no text among the draw calls"] = { draw_calls = { { type = "rect", text = "x" } } },
	}) do
		helpers.it(name .. " cleans up and reports it", function()
			with_adapter({}, function(adapter, world)
				adapter.show(payload or nil)
				helpers.assert_eq(world.calls, { call("capture"), call("cleanup") })
				helpers.assert_eq(world.errors, { { TAG, EMPTY } })
			end)
		end)
	end

	helpers.it("only an exact true is a committed render", function()
		for _, answer in ipairs({ false, 1, "true" }) do
			local world_calls
			with_adapter({ show = function() return answer end }, function(adapter, world)
				adapter.show(PAYLOAD)
				world_calls = world.calls
				helpers.assert_eq(world.errors, { { TAG, "tooltip subsystem refused the render" } })
			end)
			helpers.assert_eq(world_calls, { call("capture"), call("cleanup") })
		end
	end)

	helpers.it("a cleanup that raises does not hide the render's own failure", function()
		with_adapter({
			show = function() error("native show failed") end,
			capture_cleanup = function() return function() error("cleanup failed") end end,
		}, function(adapter, world)
			adapter.show(PAYLOAD)
			helpers.assert_eq(world.errors, { { TAG, "native show failed" } })
		end)
	end)

	helpers.it("a subsystem that hands over no cleanup function renders nothing", function()
		local called = 0
		-- Callable, yet no function: the capability is checked by its type.
		local callable = setmetatable({}, { __call = function() called = called + 1 end })
		for _, capability in ipairs({ callable, "cleanup" }) do
			with_adapter({ capture_cleanup = function() return capability end }, function(adapter, world)
				adapter.show(PAYLOAD)
				helpers.assert_eq(world.calls, {})
				helpers.assert_eq(world.errors, { { TAG, "tooltip cleanup capability is unavailable" } })
			end)
		end
		helpers.assert_eq(called, 0)
	end)
end)

helpers.describe("TooltipRenderer port: hide and visibility", function()
	local cases = {
		{ name = "no option", options = nil, expected = "hide" },
		{ name = "forced", options = { forced = true }, expected = "hide_forced" },
		{ name = "forced refused", options = { forced = false }, expected = "hide" },
		{ name = "a truthy forced that is no boolean", options = { forced = 1 }, expected = "hide" },
		{ name = "an option that is no table", options = "forced", expected = "hide" },
		{ name = "forced without an authoritative hide", options = { forced = true }, missing = true, expected = "hide" },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name .. " asks for " .. case.expected, function()
			with_adapter(case.missing and { hide_forced = false } or {}, function(adapter, world)
				helpers.assert_eq(select("#", adapter.hide(case.options)), 0)
				helpers.assert_eq(world.calls, { call(case.expected) })
			end)
		end)
	end

	helpers.it("a hide that raises stays inside the port", function()
		local attempts = 0
		with_adapter({ hide = function() attempts = attempts + 1; error("native") end }, function(adapter)
			helpers.assert_eq(select("#", adapter.hide()), 0)
			helpers.assert_eq(attempts, 1)
		end)
	end)

	helpers.it("isVisible is true only for an exact true answer", function()
		for _, case in ipairs({ { true, true }, { false, false }, { 1, false } }) do
			with_adapter({ is_visible = function() return case[1] end }, function(adapter)
				helpers.assert_eq(adapter.isVisible(), case[2])
			end)
		end
		with_adapter({ is_visible = function() error("native") end }, function(adapter)
			helpers.assert_eq(adapter.isVisible(), false)
		end)
	end)

	helpers.it("the subsystem loaded first serves every later operation", function()
		with_adapter({}, function(adapter, world)
			helpers.assert_eq(adapter.isVisible(), true)
			local replaced = function() error("a second load reached the port") end
			package.loaded[TOOLTIP] = { hide = replaced, is_visible = replaced }
			helpers.assert_eq(adapter.isVisible(), true)
			adapter.hide()
			helpers.assert_eq(world.calls, { call("hide") })
		end)
	end)

	helpers.it("a subsystem that cannot load is reported and answers not visible", function()
		for _, broken in ipairs({ TOOLTIP, RENDERER }) do
			with_adapter({}, function(adapter, world)
				local saved = package.preload[broken]
				package.loaded[broken] = nil
				package.preload[broken] = function() error("load refused", 0) end
				local ok, err = pcall(function()
					helpers.assert_eq(adapter.isVisible(), false)
					adapter.show({ draw_calls = { { type = "text", text = "one" } } })
					helpers.assert_eq(select("#", adapter.updateElement({ id = "info", text = "x" })), 0)
				end)
				package.preload[broken] = saved
				if not ok then error(err, 0) end
				helpers.assert_eq(world.calls, {})
				helpers.assert_eq(#world.errors, 3)
				for _, entry in ipairs(world.errors) do
					helpers.assert_eq(entry, { TAG, "load refused" })
				end
			end)
		end
	end)
end)

helpers.describe("TooltipRenderer port: updateElement", function()
	local RICH = { already = "styled" }

	local cases = {
		{ name = "the predictions", draw = { id = "preds", text = "new" }, element = 31, styled = "new" },
		{ name = "the info bar", draw = { id = "info", text = "new" }, element = 62, styled = "new" },
		{ name = "a styled text is passed as it is", draw = { id = "info", text = RICH }, element = 62, rich = RICH },
		{ name = "an unknown id", draw = { id = "hint", text = "new" } },
		{ name = "no id", draw = { text = "new" } },
		{ name = "no text", draw = { id = "preds" } },
		{ name = "no table", draw = "preds" },
		{ name = "nothing at all", draw = nil },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_adapter({}, function(adapter, world)
				helpers.assert_eq(select("#", adapter.updateElement(case.draw)), 0)
				local expected = {}
				if case.element then
					expected[1] = call("element", case.element,
						case.rich or { styled = case.styled, attributes = {} })
				end
				helpers.assert_eq(world.calls, expected)
			end)
		end)
	end
end)

return true
