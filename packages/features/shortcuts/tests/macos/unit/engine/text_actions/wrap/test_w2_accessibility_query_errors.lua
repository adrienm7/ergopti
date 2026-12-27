--- tests/unit/shortcuts/engine/text_actions/wrap/test_w2_accessibility_query_errors.lua

--- ==============================================================================
--- MODULE: Accessibility Selection Query Errors
--- DESCRIPTION:
--- When loading Accessibility or finding the focused element raises, no selection
--- is read, whatever the raised value looks like.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local function element()
	return { attributeValue = function() return "stale selection" end }
end

local function accessibility()
	local focused = { attributeValue = element }
	return { systemWideElement = function() return focused end }
end

--- Reads the selection with `loader` standing for the Accessibility module.
local function read_with(loader)
	local result
	World.run(nil, function(world)
		local loaded, preload = package.loaded["hs.axuielement"], package.preload["hs.axuielement"]
		package.loaded["hs.axuielement"] = nil
		package.preload["hs.axuielement"] = loader
		local ok, value = pcall(world.text.read_ax_selection)
		package.loaded["hs.axuielement"], package.preload["hs.axuielement"] = loaded, preload
		helpers.assert_true(ok, tostring(value))
		result = value
	end)
	return result
end

helpers.describe("accessibility selection: a raised query answers nothing", function()
	helpers.it("reads no selection from an error raised while loading the module", function()
		helpers.assert_eq(read_with(function() error(accessibility(), 0) end), nil)
	end)

	helpers.it("reads no selection from an error raised while finding the focus", function()
		helpers.assert_eq(read_with(function()
			return { systemWideElement = function()
				return { attributeValue = function() error(element(), 0) end }
			end }
		end), nil)
	end)

	helpers.it("reads the focused selection when both queries answer", function()
		helpers.assert_eq(read_with(accessibility), "stale selection")
	end)
end)
