--- tests/unit/core/ui/webview/test_contextual_page_title.lua

--- ==============================================================================
--- MODULE: Contextual Page Titles Belong To Their Request
--- DESCRIPTION:
--- The action picker shows « Tap: Caps Lock » in its page. The title travels as
--- an opaque receipt minted for one plain request by the genuine translation
--- and window-title modules; when any of them, or the request, changes, the
--- receipt stops being valid and the picker opens without a window rather than
--- under a title nobody asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local CONTEXT = "tap_hold_action"
local SUFFIX = "Verr. Maj."
local MANAGER = "core.ui.ui.webview_manager"

--- The picker request a title is prepared for.
--- @param extra table|nil Extra fields.
--- @return table
local function request(extra)
	local options = { presentation_id = CONTEXT, presentation_suffix = SUFFIX }
	for key, value in pairs(extra or {}) do options[key] = value end
	return options
end

--- Everything a receipt depends on, by name: the table and the replaced field.
--- @param manager table
--- @return table[] owners { label, table, field }
local function owner_functions(manager)
	local titles = require("core.ui._generated.window_titles")
	local presentation = require("core.ui.engine.webview.presentation")
	local i18n, locale = require("core.i18n.engine.i18n"), require("core.i18n.engine.locale")
	local core = require("core.i18n.engine.core")
	return {
		{ "window_titles.presentation_for_app", titles, "presentation_for_app" },
		{ "window_titles.compose", titles, "compose" },
		{ "window_titles.key_for_app", titles, "key_for_app" },
		{ "presentation.prepare_contextual_title", presentation, "prepare_contextual_title" },
		{ "i18n.get", i18n, "get" },
		{ "locale.get", locale, "get" },
		{ "locale.current_locale", locale, "current_locale" },
		{ "core.get", core, "get" },
		{ "core.current_locale", core, "current_locale" },
		{ "manager.window_title", manager, "window_title" },
		{ "manager.prepare_app_contextual_title", manager, "prepare_app_contextual_title" },
		{ "manager.contextual_title_fields", manager, "contextual_title_fields" },
		{ "manager.contextual_title_current", manager, "contextual_title_current" },
		{ "manager.show", manager, "show" },
		{ "manager._create_gtk_window", manager, "_create_gtk_window" },
	}
end

--- Replaces a field, runs a check, puts the field back.
--- @param owner table
--- @param field string
--- @param value any
--- @param check function
local function while_replaced(owner, field, value, check)
	local original = rawget(owner, field)
	rawset(owner, field, value)
	local ok, failure = pcall(check)
	rawset(owner, field, original)
	if not ok then error(failure, 0) end
end

--- Gives a table a metatable while a check runs.
--- @param owner table
--- @param check function
local function while_disguised(owner, check)
	setmetatable(owner, {})
	local ok, failure = pcall(check)
	setmetatable(owner, nil)
	if not ok then error(failure, 0) end
end

local MODULES = {
	MANAGER, "core.ui._generated.window_titles", "core.ui.engine.webview.presentation",
	"core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core",
}

helpers.describe("contextual page titles (Linux)", function()

	helpers.it("gives the translated prefix followed by the request's own words", function()
		Double.with(nil, function(manager)
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request())
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_nil(next(receipt), "the receipt shows nothing of what it stands for")
			local prefix = require("core.i18n.engine.i18n").get("tap_hold.picker.title_prefix")
			helpers.assert_true(prefix ~= "tap_hold.picker.title_prefix", "the prefix is translated")
			helpers.assert_eq(manager.contextual_title_fields(receipt), prefix .. SUFFIX)
			helpers.assert_eq(manager.contextual_title_current(receipt), true)
		end)
	end)

	helpers.it("refuses a request that is not the plain one the title is for", function()
		Double.with(nil, function(manager)
			local disguised = setmetatable(request(), {})
			local cases = {
				{ "no request", nil },
				{ "a request in words", "tap_hold_action" },
				{ "a number", 1 },
				{ "a disguised request", disguised },
				{ "another context", request({ presentation_id = "tap_hold_hold_action" }) },
				{ "another suffix", request({ presentation_suffix = "Entrée" }) },
				{ "a request with its own title", request({ title = "Mine" }) },
				{ "a request with its own label", request({ label = "Mine" }) },
			}
			for _, case in ipairs(cases) do
				helpers.assert_nil(manager.prepare_app_contextual_title(CONTEXT, SUFFIX, case[2]), case[1])
			end
			for _, undeclared in ipairs({ "keyboard_slot_action", "unknown" }) do
				helpers.assert_nil(manager.prepare_app_contextual_title(undeclared, SUFFIX,
					request({ presentation_id = undeclared })), undeclared .. " is not a Linux context")
			end
		end)
	end)

end)

helpers.describe("a contextual title follows what it was prepared with (Linux)", function()

	helpers.it("a receipt stops when any function it was prepared with is replaced", function()
		Double.with(nil, function(manager)
			local source = request()
			local prepare = manager.prepare_app_contextual_title
			local current, fields = manager.contextual_title_current, manager.contextual_title_fields
			local receipt = prepare(CONTEXT, SUFFIX, source)
			for _, owner in ipairs(owner_functions(manager)) do
				local original = rawget(owner[2], owner[3])
				local function impostor(...) return original(...) end
				while_replaced(owner[2], owner[3], impostor, function()
					helpers.assert_eq(current(receipt), false, owner[1] .. " replaced")
					helpers.assert_nil(fields(receipt), owner[1] .. " replaced: no title")
				end)
				helpers.assert_eq(current(receipt), true, owner[1] .. " put back")
			end
			for _, owner in ipairs(owner_functions(manager)) do
				-- The translators are captured when a title is prepared, the rest when the manager loads
				if not owner[1]:match("^i18n") and not owner[1]:match("^locale") and not owner[1]:match("^core") then
					local original = rawget(owner[2], owner[3])
					while_replaced(owner[2], owner[3], function(...) return original(...) end, function()
						helpers.assert_nil(prepare(CONTEXT, SUFFIX, source), owner[1] .. " replaced before the request")
					end)
				end
			end
		end)
	end)

	helpers.it("a receipt stops when a module it was prepared with is swapped or disguised", function()
		Double.with(nil, function(manager)
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request())
			for _, name in ipairs(MODULES) do
				local module = package.loaded[name]
				local copy = {}
				for key, value in pairs(module) do copy[key] = value end
				while_replaced(package.loaded, name, copy, function()
					helpers.assert_eq(manager.contextual_title_current(receipt), false, name .. " swapped")
				end)
				while_disguised(module, function()
					helpers.assert_eq(manager.contextual_title_current(receipt), false, name .. " disguised")
					helpers.assert_nil(manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request()),
						name .. " disguised before the request")
				end)
				helpers.assert_eq(manager.contextual_title_current(receipt), true, name .. " put back")
			end
			for _, name in ipairs({ "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core" }) do
				while_replaced(package.loaded, name, true, function()
					helpers.assert_nil(manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request()),
						name .. " is not a module")
				end)
			end
		end)
	end)

end)

helpers.describe("a contextual title that cannot be prepared (Linux)", function()

	helpers.it("hands out no receipt when the shared preparation answers anything but a live title", function()
		local source = request()
		local function live() return true end
		local answers = {
			{ "an error", function() error("no title") end },
			{ "nothing", function() return nil end },
			{ "words", function() return "Tap" end },
			{ "a disguised table", function() return setmetatable({ title = "T", current = live }, {}) end },
			{ "no liveness check", function() return { title = "T" } end },
			{ "a stale title", function() return { title = "T", current = function() return false end } end },
			{ "a title of a request that just changed", function()
				source.title = "Mine"
				return { title = "T", current = live }
			end },
		}
		local restore = helpers.keep_loaded({ "core.ui.engine.webview.presentation" })
		local function prepared_by(answer, check)
			package.loaded["core.ui.engine.webview.presentation"] = { prepare_contextual_title = answer }
			local ok, failure = pcall(Double.with, nil, check)
			restore()
			source.title = nil
			if not ok then error(failure, 0) end
		end
		prepared_by(function() return { title = "T", current = live } end, function(manager)
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source)
			helpers.assert_eq(manager.contextual_title_fields(receipt), "T", "a live title is accepted")
		end)
		for _, answer in ipairs(answers) do
			prepared_by(answer[2], function(manager)
				helpers.assert_nil(manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source), answer[1])
			end)
		end
	end)

end)

-- Enough calls for LuaJIT to compile the liveness check.
local CALLS_THAT_COMPILE = 300

-- Compiled code keeps the closures it was specialized on, and what ran before
-- decides whether a case gets compiled: this one always is, then lets go of it.
local function collect_unreachable()
	jit.flush()
	collectgarbage()
	collectgarbage()
end

helpers.describe("a contextual title belongs to one request (Linux)", function()

	helpers.it("is forgotten with its receipt", function()
		local restore = helpers.keep_loaded({ "core.ui.engine.webview.presentation" })
		local held = setmetatable({}, { __mode = "v" })
		package.loaded["core.ui.engine.webview.presentation"] = { prepare_contextual_title = function()
			local prepared = { title = "T" }
			held.current = function() return prepared ~= nil end
			prepared.current = held.current
			return prepared
		end }
		local ok, failure = pcall(Double.with, nil, function(manager)
			-- The receipt lives in a frame of its own, gone before the last collection.
			local function hold_one_receipt()
				local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request())
				for _ = 1, CALLS_THAT_COMPILE do manager.contextual_title_current(receipt) end
				collect_unreachable()
				helpers.assert_eq(manager.contextual_title_current(receipt), true, "kept while the receipt is")
			end
			hold_one_receipt()
			collect_unreachable()
			helpers.assert_nil(held.current, "a picker opened all day keeps no old title")
		end)
		restore()
		if not ok then error(failure, 0) end
	end)

	helpers.it("a receipt stops when its request changes", function()
		Double.with(nil, function(manager)
			local source = request()
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source)
			local changes = {
				{ "presentation_id", "tap_hold_hold_action" }, { "presentation_suffix", "Entrée" },
				{ "title", "Mine" }, { "label", "Mine" },
			}
			for _, change in ipairs(changes) do
				while_replaced(source, change[1], change[2], function()
					helpers.assert_eq(manager.contextual_title_current(receipt), false, change[1] .. " changed")
				end)
			end
			while_disguised(source, function()
				helpers.assert_eq(manager.contextual_title_current(receipt), false, "the request is disguised")
			end)
			helpers.assert_eq(manager.contextual_title_current(receipt), true, "the request is itself again")
		end)
	end)

	helpers.it("only the exact receipt it handed out is recognised", function()
		Double.with(nil, function(manager)
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, request())
			for label, forged in pairs({ ["a word"] = "receipt", ["another table"] = {}, ["a number"] = 1 }) do
				helpers.assert_eq(manager.contextual_title_current(forged), false, label)
				helpers.assert_nil(manager.contextual_title_fields(forged), label)
			end
			helpers.assert_eq(manager.contextual_title_current(nil), false)
			receipt.title = "Mine"
			helpers.assert_eq(manager.contextual_title_current(receipt), false, "a receipt someone wrote into")
			receipt.title = nil
			while_disguised(receipt, function()
				helpers.assert_eq(manager.contextual_title_current(receipt), false, "a disguised receipt")
			end)
			helpers.assert_eq(manager.contextual_title_current(receipt), true)
		end)
	end)

end)

helpers.describe("a window under a contextual title (Linux)", function()

	helpers.it("opens only the action picker, and only while the receipt holds", function()
		Double.with(nil, function(manager, native)
			local source = request()
			Double.bridge(native, "action_picker")
			Double.bridge(native, "ergotype")
			local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source)
			helpers.assert_eq(manager.show("ergotype", "fr", receipt), false, "another page has no such title")
			local created, detail = manager._create_gtk_window("ergotype", "<html/>", nil, receipt)
			helpers.assert_eq({ created, detail }, { false, "page title admission refused" })
			helpers.assert_eq(#native.appearance, 0, "nothing was prepared for it")
			source.title = "Mine"
			local I18n, asked = require("core.i18n.engine.i18n"), 0
			local get_locale = I18n.get_locale
			I18n.get_locale = function() asked = asked + 1; return get_locale() end
			local ok, opened = pcall(manager.show, "action_picker", nil, receipt)
			I18n.get_locale = get_locale
			helpers.assert_eq({ ok, opened, asked }, { true, false, 0 }, "a stale receipt is refused first")
			helpers.assert_eq(#native.pages, 0, "no page is built for a refused title")
			helpers.assert_eq(#native.windows, 0)
			source.title = nil
			helpers.assert_eq(manager.show("action_picker", "fr", receipt), true)
			helpers.assert_eq(native.windows[1].properties.title, manager.app_caption("action_picker"),
				"the window keeps the page's ordinary name")
		end)
	end)

	helpers.it("names the title as the reason when it lapses while the window is prepared", function()
		for _, step in ipairs({ "place", "caption" }) do
			Double.with(nil, function(manager, native)
				local source, captions = request(), 0
				local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source)
				local caption = manager.app_caption
				manager.app_caption = function(app)
					captions = captions + 1
					if step == "caption" then source.title = "Mine" end
					return caption(app)
				end
				manager.set_placement("action_picker", function() if step == "place" then source.title = "Mine" end end)
				local created, detail = manager._create_gtk_window("action_picker", "<html/>", nil, receipt)
				helpers.assert_eq({ created, detail }, { false, "page title admission refused" }, step)
				helpers.assert_eq({ #native.windows, captions }, { 0, step == "caption" and 1 or 0 }, step)
			end)
		end
	end)
end)

helpers.describe("a window whose contextual request changes (Linux)", function()

	helpers.it("gives up the window at whichever step the request changes", function()
		-- What changes the request, and how far the window had come
		local steps = {
			{ "reading the locale", windows = 0, install = function(_, _, stale)
				local I18n = require("core.i18n.engine.i18n")
				local original = I18n.get_locale
				I18n.get_locale = function() stale(); return original() end
				return function() I18n.get_locale = original end
			end, locale = false, pages = 0 },
			{ "building the page", windows = 0, install = function(_, native, stale)
				native.on_page = stale
			end, locale = "fr", pages = 1, creations = 0 },
			{ "the bridge's preparation", windows = 0, install = function(_, native, stale)
				Double.bridge(native, "action_picker", { on_window_acquiring = function() stale(); return true end })
			end, locale = "fr", pages = 1 },
			{ "choosing the place", windows = 0, install = function(manager, _, stale)
				manager.set_placement("action_picker", function() stale(); return { x = 1, y = 2 } end)
			end, locale = "fr", pages = 1 },
			{ "creating the window", windows = 1, install = function(_, native, stale)
				native.on["Gtk.Window"] = function() stale() end
			end, locale = "fr", pages = 1 },
		}
		for _, step in ipairs(steps) do
			local on_page
			Double.with({ html = function() if on_page then on_page() end return "<html/>" end }, function(manager, native)
				local source = request()
				local acquired = 0
				Double.bridge(native, "action_picker", { on_window_acquiring = function() acquired = acquired + 1; return true end })
				local receipt = manager.prepare_app_contextual_title(CONTEXT, SUFFIX, source)
				local undo = step.install(manager, native, function() source.title = "Mine" end)
				on_page = native.on_page
				local ok, opened = pcall(manager.show, "action_picker", step.locale or nil, receipt)
				if undo then undo() end
				helpers.assert_eq({ ok, opened }, { true, false }, step[1])
				helpers.assert_eq(#native.pages, step.pages, step[1] .. ": pages built")
				if step.creations then helpers.assert_eq(acquired, step.creations, step[1] .. ": the bridge prepared nothing") end
				helpers.assert_eq(#native.windows, step.windows, step[1] .. ": windows created")
				helpers.assert_eq(#native.ucms, 0, step[1] .. ": no page channel was opened")
				helpers.assert_nil(manager.current_epoch("action_picker"), step[1] .. ": nothing is left open")
				helpers.assert_eq(#native.notices, 0, step[1] .. ": a withdrawn request is no failure to announce")
			end)
		end
	end)

end)
