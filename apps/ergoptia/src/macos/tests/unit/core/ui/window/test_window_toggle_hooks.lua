--- tests/unit/core/ui/window/test_window_toggle_hooks.lua

--- ==============================================================================
--- MODULE: Window Toggle Hooks, Openers and Refusals
--- DESCRIPTION:
--- Beyond the three states: which hook of each page runs, what every answer of a
--- hook means to the shortcut that asked, and that a page which raises or lacks a
--- hook is reported once and never closed or opened by mistake. One table names
--- every page's hooks, because a shortcut that reaches the wrong one is silent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local TOGGLE = "core.ui.ui.window_toggle"
local THIS_FILE = "test_window_toggle_hooks.lua"

--- Every page: its module, the hook that opens it (nil when its owner registers
--- the opener), its window hook and its close hook.
local PAGES = {
	metrics_typing = { "metrics.ui.metrics_typing", "show", "window", "close" },
	metrics_apps = { "metrics.ui.metrics_apps", "show", "window", "close" },
	hotstring_editor = { "hotstrings.ui.hotstring_editor", "open", "window", "close" },
	paths_editor = { "settings.ui.menu.paths", "open_editor", "editor_window", "close_editor" },
	hotstrings_config_window = { "hotstrings.ui.hotstrings_config_window", "open", "window", "close" },
	layout_manager = { "layouts.ui.layout_manager", "open", "window", "close" },
	typing_trainer = { "layouts.ui.ergotype", "open", "window", "close" },
	keyboard_map = { "keyboard.ui.keyboard_map", "open", "window", "close" },
	studio_nav = { "layouts.ui.layout_manager", nil, "editor_window", "close_editor" },
	model_browser = { "ai.ui.model_browser", nil, "window", "close" },
	changelog = { "updater.ui.changelog", nil, "window", "close" },
	healthcheck = { "diagnostics.ui.healthcheck", nil, "window", "close_window" },
}





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Runs a callback on the real toggle over one recorded page module.
--- @param page string
--- @param callback function Receives the toggle and the record: hooks to edit,
---        the calls made, the presentation answers and the levels logged.
local function with_page(page, callback)
	local spec = PAGES[page]
	return helpers.with_fresh_modules({ TOGGLE, spec[1], "core.ui.ui.builder", "core.logger.engine.logger" }, function()
		local record = { calls = {}, logs = {}, focused = false, presented = true }
		local function called(name) record.calls[#record.calls + 1] = name end
		local logger = Ports.logger({ "debug", "warn", "error" }, function(level, owner, text)
			helpers.assert_eq(owner, "window_toggle")
			record.logs[#record.logs + 1] = level .. ": " .. text
		end)
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.ui.builder"] = {
			is_window_focused = function(view) record.asked = view; return record.focused end,
			force_focus = function(view, is_new, lifecycle)
				called("present")
				record.presentation = { view = view, is_new = is_new, lifecycle = lifecycle }
				return record.presented
			end,
		}
		record.page = {}
		for index = 2, 4 do
			local name = spec[index]
			if name then
				record.page[name] = function()
					called(name)
					if index == 3 then return record.view end
				end
			end
		end
		package.loaded[spec[1]] = record.page
		return callback(require(TOGGLE), record)
	end)
end

--- The error lines logged.
local function errors(record)
	local found = {}
	for _, line in ipairs(record.logs) do
		if line:sub(1, 7) == "error: " then found[#found + 1] = line:sub(8) end
	end
	return found
end

--- The bare message of a call that must raise at this file's own line.
local function refusal(call) return Ports.refusal(THIS_FILE, call) end





-- =============================
-- =============================
-- ======= 2/ Every Page =======
-- =============================
-- =============================

helpers.describe("window_toggle pages", function()
	helpers.it("lists exactly the known pages", function()
		with_page("changelog", function(Toggle)
			local listed, expected = {}, {}
			for page in pairs(Toggle.PAGES) do listed[page] = true end
			for page in pairs(PAGES) do expected[page] = true end
			helpers.assert_eq(listed, expected)
		end)
	end)

	for page, spec in pairs(PAGES) do
		helpers.it(page .. " opens, comes to the front and closes through its own hooks", function()
			with_page(page, function(Toggle, record)
				if spec[2] == nil then
					helpers.assert_eq(Toggle.toggle(page), false)
					helpers.assert_eq(errors(record),
						{ "Page '" .. page .. "' has no registered opener yet; nothing was opened." })
					Toggle.set_opener(page, function() record.calls[#record.calls + 1] = "opener" end)
					record.calls = {}
				end
				helpers.assert_eq(Toggle.toggle(page), true)
				helpers.assert_eq(record.calls, { spec[3], spec[2] or "opener" })
				record.view, record.calls = { "view" }, {}
				helpers.assert_eq(Toggle.toggle(page), true)
				helpers.assert_eq(record.calls, { spec[3], "present" })
				helpers.assert_true(rawequal(record.asked, record.view), "its own window is looked at")
				helpers.assert_true(rawequal(record.presentation.view, record.view))
				helpers.assert_eq(record.presentation.is_new, false, "an open window is never presented as new")
				record.calls = {}
				helpers.assert_eq(record.presentation.lifecycle.is_current(), true)
				helpers.assert_eq(record.calls, { spec[3] }, "a retry asks the page for its window again")
				record.focused, record.calls = true, {}
				helpers.assert_eq(Toggle.toggle(page), true)
				helpers.assert_eq(record.calls, { spec[3], spec[4] })
				local count = #record.logs
				helpers.assert_eq({ record.logs[count - 2], record.logs[count - 1], record.logs[count] }, {
					"debug: Toggle '" .. page .. "': closed, opening.",
					"debug: Toggle '" .. page .. "': open but not focused, bringing to front.",
					"debug: Toggle '" .. page .. "': focused, closing." })
			end)
		end)
	end
end)





-- ==========================
-- ==========================
-- ======= 3/ Answers =======
-- ==========================
-- ==========================

helpers.describe("window_toggle answers", function()
	helpers.it("reports as refused only an explicit false of each step", function()
		for _, case in ipairs({ { false, false }, { nil, true }, { true, true }, { 0, true } }) do
			local answer, accepted = case[1], case[2]
			with_page("hotstring_editor", function(Toggle, record)
				record.page.open = function() return answer end
				helpers.assert_eq(Toggle.toggle("hotstring_editor"), accepted)
				helpers.assert_eq(Toggle.show("hotstring_editor"), accepted)
				Toggle.set_opener("hotstring_editor", function() return answer end)
				helpers.assert_eq(Toggle.show("hotstring_editor"), accepted)
				record.view, record.presented = {}, answer
				helpers.assert_eq(Toggle.toggle("hotstring_editor"), accepted)
				record.focused, record.page.close = true, function() return answer end
				helpers.assert_eq(Toggle.toggle("hotstring_editor"), accepted)
				Toggle.set_shortcut("hotstring_editor", function() return answer end)
				helpers.assert_eq(Toggle.press("hotstring_editor"), accepted)
				helpers.assert_eq(errors(record), {})
			end)
		end
	end)

	helpers.it("reports a missing or raising hook once and answers false", function()
		for _, hook in ipairs({ "window", "open", "close" }) do
			for _, broken in ipairs({ "missing", "raising" }) do
				with_page("hotstring_editor", function(Toggle, record)
					if hook == "close" then record.view, record.focused = {}, true end
					record.page[hook] = broken == "raising" and function() error("boom", 0) end or nil
					helpers.assert_eq(Toggle.toggle("hotstring_editor"), false)
					local expected = broken == "missing"
						and "Page 'hotstring_editor' exposes no " .. hook .. "() hook; the toggle cannot run."
						or "Page 'hotstring_editor' " .. hook .. "() raised: boom"
					helpers.assert_eq({ #errors(record), errors(record)[1]:match("^[^\n]+") }, { 1, expected })
					helpers.assert_eq(record.calls, hook == "window" and {} or { "window" }, "no other hook runs")
				end)
			end
		end
	end)

	helpers.it("ends a pending presentation whose page can no longer say its window", function()
		with_page("hotstring_editor", function(Toggle, record)
			record.view = {}
			Toggle.toggle("hotstring_editor")
			record.view = {}
			helpers.assert_eq(record.presentation.lifecycle.is_current(), false, "another window took its place")
			record.page.window = nil
			helpers.assert_eq(record.presentation.lifecycle.is_current(), false)
		end)
	end)
end)

helpers.describe("window_toggle openers and modules", function()
	helpers.it("prefers the registered opener and contains one that raises", function()
		with_page("hotstring_editor", function(Toggle, record)
			local opened = 0
			Toggle.set_opener("hotstring_editor", function() opened = opened + 1 end)
			helpers.assert_eq(Toggle.show("hotstring_editor"), true)
			helpers.assert_eq({ opened, record.calls }, { 1, {} })
			helpers.assert_eq(record.logs, { "debug: Opener registered for page 'hotstring_editor'." })
			Toggle.set_opener("hotstring_editor", function() error("boom", 0) end)
			helpers.assert_eq(Toggle.show("hotstring_editor"), false)
			helpers.assert_eq({ #errors(record), errors(record)[1]:match("^[^\n]+") },
				{ 1, "Page 'hotstring_editor' opener raised: boom" })
			Toggle._reset_openers()
			helpers.assert_eq(Toggle.show("hotstring_editor"), true)
			helpers.assert_eq(record.calls, { "open" }, "a menu row opens without asking for the window")
		end)
	end)

	helpers.it("refuses a page whose module cannot be loaded or is no table", function()
		with_page("changelog", function(Toggle, record)
			package.loaded["updater.ui.changelog"] = "not a module"
			helpers.assert_eq(Toggle.toggle("changelog"), false)
			helpers.assert_eq(errors(record),
				{ "Page 'changelog' module 'updater.ui.changelog' could not be required: not a module." })
			package.loaded["updater.ui.changelog"] = nil
			local preload = package.preload["updater.ui.changelog"]
			package.preload["updater.ui.changelog"] = function() error("broken module", 0) end
			local answer = Toggle.toggle("changelog")
			package.preload["updater.ui.changelog"] = preload
			helpers.assert_eq({ answer, #errors(record) }, { false, 2 })
			helpers.assert_eq(record.calls, {})
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Registrations =======
-- ================================
-- ================================

helpers.describe("window_toggle registrations and shortcuts", function()
	helpers.it("refuses an unknown page and a non-function at the caller", function()
		with_page("changelog", function(Toggle, record)
			local function work() end
			for _, case in ipairs({
				{ "window_toggle.set_opener: unknown page 'nowhere'",
					function() local answer = Toggle.set_opener("nowhere", work); return answer end },
				{ "window_toggle.set_opener: opener must be a function",
					function() local answer = Toggle.set_opener("changelog", "open"); return answer end },
				{ "window_toggle.set_shortcut: unknown page 'nil'",
					function() local answer = Toggle.set_shortcut(nil, work); return answer end },
				{ "window_toggle.set_shortcut: shortcut must be a function",
					function() local answer = Toggle.set_shortcut("changelog", nil); return answer end },
				{ "window_toggle.show: unknown page 'nowhere'",
					function() local answer = Toggle.show("nowhere"); return answer end },
			}) do
				helpers.assert_eq(refusal(case[2]), case[1])
			end
			helpers.assert_eq(record.logs, {})
			helpers.assert_eq(Toggle.toggle("nowhere"), false)
			helpers.assert_eq(errors(record), { "Toggle refused: unknown page 'nowhere'." })
		end)
	end)

	helpers.it("hands the shortcut the page's own toggle and returns the shortcut's answer", function()
		with_page("hotstring_editor", function(Toggle, record)
			local toggled
			Toggle.set_shortcut("hotstring_editor", function(toggle) toggled = toggle(); return false end)
			helpers.assert_eq(Toggle.press("hotstring_editor"), false)
			helpers.assert_eq({ toggled, record.calls }, { true, { "window", "open" } })
			helpers.assert_eq(record.logs[1], "debug: Shortcut registered for page 'hotstring_editor'.")
			Toggle._reset_openers()
			record.page.open = function() return false end
			helpers.assert_eq(Toggle.press("hotstring_editor"), false, "without a shortcut the toggle answers")
			Toggle.set_shortcut("hotstring_editor", function() error("boom", 0) end)
			helpers.assert_eq(Toggle.press("hotstring_editor"), false, "a raising shortcut answers as the toggle does")
			helpers.assert_eq({ #errors(record), errors(record)[1]:match("^[^\n]+") },
				{ 1, "Page 'hotstring_editor' shortcut raised: boom" })
		end)
	end)

	helpers.it("replaces the presentation port and restores the real one", function()
		with_page("hotstring_editor", function(Toggle, record)
			record.view = {}
			Toggle._set_ui_builder(function() return { is_window_focused = function() return true end } end)
			Toggle.toggle("hotstring_editor")
			helpers.assert_eq(record.calls, { "window", "close" })
			record.calls = {}
			Toggle._set_ui_builder(nil)
			Toggle.toggle("hotstring_editor")
			helpers.assert_eq(record.calls, { "window", "present" })
		end)
	end)
end)

return true
