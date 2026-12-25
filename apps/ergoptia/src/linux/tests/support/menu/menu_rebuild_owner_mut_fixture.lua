--- tests/support/menu/menu_rebuild_owner_mut_fixture.lua

--- ==============================================================================
--- MODULE: Tray Publication Refusals And Held Clicks (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu rebuild owner mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

local LOG = "menu.ui.builder.rebuild_owner"

--- Loads the owner factory over a recording logger and notifier.
--- @param body function (Factory, lines, notices)
local function with_factory(body)
	local logger, lines = doubles.logger()
	local notices = {}
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end },
		["platform.system.notifier"] = { send = function(text, opts)
			notices[#notices + 1] = { text, opts }
			return true
		end },
	}, function() body(helpers.fresh_module("menu.ui.builder.rebuild_owner"), lines, notices) end)
end

--- Options publishing one row tree; world holds what happened.
--- @return table world
local function fixture()
	local world = { builds = 0, errors = {}, ran = {}, lost = 0, accept = true, active = true }
	world.tree = function()
		return {
			{ title = "Check", checked = false, fn = function(...)
				world.ran[#world.ran + 1] = { "check", n = select("#", ...), ... }
				return "checked-result"
			end },
			{ title = "Group", menu = { { title = "Leaf", fn = function() world.ran[#world.ran + 1] = { "leaf" } end } } },
			{ title = "Plain", fn = function(...)
				world.ran[#world.ran + 1] = { "plain", n = select("#", ...), ... }
				return "plain-result"
			end },
		}
	end
	world.options = {
		current = function() return world.active end,
		build = function()
			world.builds = world.builds + 1
			return world.tree(), "state-" .. world.builds
		end,
		publish = function(items) world.visible = items; return world.accept end,
		on_error = function(reason) world.errors[#world.errors + 1] = reason end,
		notify_lost = function() world.lost = world.lost + 1 end,
	}
	return world
end

--- A published owner over a world.
local function published(Factory, world)
	local owner = Factory.new(world.options)
	owner.request()
	helpers.assert_eq(owner.pump(), true)
	return owner
end

--- The log lines of one level.
local function at_level(lines, level)
	local found = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. "|" then found[#found + 1] = line:sub(#level + #LOG + 3) end
	end
	return found
end

--- Asserts the two results of one pump.
local function assert_pump(owner, acknowledged, reason)
	local ok, why = owner.pump()
	helpers.assert_eq(ok, acknowledged)
	helpers.assert_eq(why, reason)
end

local M = {}
M.with_factory = with_factory
M.fixture = fixture
M.published = published
M.at_level = at_level
M.assert_pump = assert_pump

return M
