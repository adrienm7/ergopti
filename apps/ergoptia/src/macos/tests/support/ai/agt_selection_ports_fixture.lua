--- tests/support/ai/agt_selection_ports_fixture.lua

--- ==============================================================================
--- MODULE: Selection Action Ports Fixture
--- DESCRIPTION:
--- The ports the selection and screen actions share: a recording logger, the
--- notice tooltip, the focused window and native destination, and the clipboard
--- text actions. Each is installed in package.loaded inside the caller's fresh
--- module scope.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local M = {}

--- Installs the recording logger and the notice tooltip.
--- @param world table Receives logs, notices and tooltip.
function M.notices(world)
	local logger
	logger, world.logs = LogFixture.new()
	package.loaded["core.logger.engine.logger"] = logger
	world.notices = {}
	world.tooltip = {
		show = function(content, ...)
			world.notices[#world.notices + 1] = { content = content, flags = { ... } }
			return world.tooltip_result ~= false
		end,
	}
	package.loaded["core.ui.ui.tooltip"] = world.tooltip
end

--- Records one call of a text action and answers whether it started.
local function recorded(list, entry, started)
	list[#list + 1] = entry
	return started
end

--- Installs the focused window, a classified destination and the text actions.
--- @param world table Reads focus, destination, read_started and replace_started.
function M.selection(world)
	world.focus, world.destination, world.reads, world.replaces = "7:101", true, {}, {}
	world.read_started, world.replace_started = true, true
	world.text = {
		read_copied_selection = function(parent, on_selection, on_empty, check)
			return recorded(world.reads,
				{ parent = parent, on_selection = on_selection, on_empty = on_empty, check = check }, world.read_started)
		end,
		replace_copied_selection = function(expected, text, parent, on_checked, check)
			return recorded(world.replaces,
				{ expected = expected, text = text, parent = parent, on_checked = on_checked, check = check },
				world.replace_started)
		end,
	}
	package.loaded["shortcuts.engine.actions.text"] = world.text
	package.loaded["platform.focus.window_info"] = { focused_identity = function() return world.focus end }
	package.loaded["hotstrings.engine.expander.utils"] = {
		capture_text_destination = function()
			if not world.destination then return nil end
			return { generation = 1, pid = 7, window_id = 101, element = "field" }
		end,
		owns_text_destination = function() return true end,
	}
end

--- Asserts a logged line and returns it.
--- @return table line
function M.logged(world, level, text)
	local line = LogFixture.find(world.logs, level, text)
	helpers.assert_true(line ~= nil, level .. " line missing: " .. text)
	return line
end

--- Returns the localized text of a key.
--- @return string
function M.text_of(key)
	return require("core.i18n.engine.i18n").get(key)
end

return M
