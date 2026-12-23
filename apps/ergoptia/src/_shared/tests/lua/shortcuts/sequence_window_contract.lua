--- _shared/tests/lua/shortcuts/sequence_window_contract.lua

--- What the window of the shortcut sequence editor does over a real config.toml
--- and a driver's real writer, on macOS and Linux: each driver hands in the
--- window of its own host, opened over the fakes this file shares.
local Json = require("core.text.engine.json")
local World = require("tests.lua.shortcuts.sequences_world")

local M = {}

--- The world of one case: the configuration file, the running shortcuts and
--- what the page was sent.
--- @param body string The bytes of config.toml.
--- @return table host { scripts, reloads, suspended, state(), file() }.
--- @return function replace (name, value).
--- @return function finish () every module is back and the file is gone.
function M.host(body)
	local path = World.config_file(body)
	local host = { scripts = {}, reloads = 0, suspended = {} }
	local replace, restore = World.replacements()
	replace("settings.engine.paths", { config = function() return path end, get = function() return path end })
	replace("shortcuts.engine.sequences", nil)
	local real = require("shortcuts.engine.sequences")
	package.loaded["shortcuts.engine.sequences"] = {
		read_config = real.read_config, modifiers = real.modifiers,
		reload = function() host.reloads = host.reloads + 1 end,
		suspend = function(on) host.suspended[#host.suspended + 1] = on end,
	}
	replace("shortcuts.engine.keyboard_shortcuts", { get_assignments = function() return { primary_g = "x" } end })
	replace("shortcuts.ui.sequences_editor", nil)
	--- The state last pushed to the page.
	function host.state()
		return Json.decode(host.scripts[#host.scripts]:match("receiveShortcutSequences%((.*)%)$"))
	end
	--- The bytes of config.toml.
	function host.file()
		local handle = assert(io.open(path, "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end
	return host, replace, function()
		restore()
		os.remove(path)
	end
end

--- The actions' names and which one needs a value.
M.ACTIONS = {
	get_action_label = function(action) return "<" .. action .. ">" end,
	get_action_parameter_spec = function(action) return action == "send_text" and "text" or nil end,
}

--- The rows of the shared action picker.
function M.picker_items()
	return { { type = "action", id = "select_line" }, { type = "action", id = "send_text" } }
end

--- Registers the cases.
--- @param helpers table Actual driver assertion helpers.
--- @param driver string "macos" or "linux".
--- @param with_window function (body, run) Runs one case with a host that also
---   answers send(message) and closed_by_user(), then puts everything back.
function M.register(helpers, driver, with_window)
	helpers.describe("shortcut sequence editor window (" .. driver .. ")", function()
		helpers.it("(sequence-editor-window) a pick is written to config.toml, reloaded and shown", function()
			with_window('[script]\nlog_level = "INFO"\n', function(host)
				host.send("ready")
				local state = host.state()
				helpers.assert_eq(state.platform, driver)
				helpers.assert_eq(state.bindings[1].trigger, "release-left_ctrl-left_shift")
				helpers.assert_eq(state.claimed, { { role = "shift", key = "left_shift", label = "tap copy" } })
				helpers.assert_eq(state.slots, { "primary_g" })
				helpers.assert_eq(#state.layout_switch.pairs, driver == "linux" and 1 or 0, "the system's layout switch keys")
				helpers.assert_true(state.layout_switch.stopped == false)
				host.send({ action = "assign", session = state.session, trigger = "tap3-primary_c" })
				helpers.assert_nil(host.picker.items[1].disabled)
				helpers.assert_true(host.picker.items[2].disabled == true, "an action that needs a value is greyed")
				helpers.assert_true(host.picker.confirm("send_text") == false, "and refused if it comes anyway")
				helpers.assert_true(host.picker.confirm("select_line") == true)
				helpers.assert_eq(host.reloads, 1)
				helpers.assert_true(host.file():find('tap3-primary_c = "select_line"', 1, true) ~= nil, host.file())
				helpers.assert_true(host.file():find('log_level = "INFO"', 1, true) ~= nil, "the rest of the file stays")
				helpers.assert_eq(host.state().notice, "saved")
				helpers.assert_eq(host.state().bindings[1].label, "<select_line>")
				host.send({ action = "options", session = state.session, trigger = "tap3-primary_c", swallow = true,
					scope = "only", apps = { "code" } })
				helpers.assert_eq(host.state().bindings[1].apps, { "code" }, "the options are read back from the file")
				host.send({ action = "remove", session = state.session, trigger = "release-left_ctrl-left_shift" })
				helpers.assert_true(host.file():find('release-left_ctrl-left_shift = "none"', 1, true) ~= nil, host.file())
			end)
		end)

		helpers.it("(sequence-editor-window) closing the window while it records gives the keys back", function()
			with_window("", function(host)
				host.send("ready")
				host.send({ action = "recording", session = host.state().session, on = true })
				host.closed_by_user()
				helpers.assert_eq(host.suspended, { true, false })
			end)
		end)
	end)
end

return M
