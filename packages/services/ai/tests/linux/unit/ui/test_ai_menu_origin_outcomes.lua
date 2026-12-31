--- tests/unit/ai/ui/test_ai_menu_origin_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu, The File A Choice Was Drawn From
--- DESCRIPTION:
--- A choice is written only to the configuration its menu was drawn from: a file
--- that could not be named for one read, or that moved since, refuses the click.
--- Also a refused exclusion without a notifier, and an editor whose pause goes
--- unreadable for one check.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local tr = World.tr
local head = World.head
local must = World.must
local choice = World.choice
local with_menu = World.with_menu

local function paths() return require("settings.engine.paths") end

--- The temperature preset, and the values its writer receives.
local function preset(w)
	local row = choice(must(w.build(), tr("menu.llm.generation.temperature")), "0.5")
	local written = {}
	w.settings("settings").set_with_reason = function(_, value) written[#written + 1] = value; return true end
	return row, written
end

--- Lets `fault` answer the nth naming of the configuration, and counts them.
local function naming_fault(nth, fault)
	local config, calls = paths().config, 0
	local function answer(file)
		if file ~= "config.toml" then return config(file) end
		calls = calls + 1
		if calls == nth then return fault(config, answer) end
		return config(file)
	end
	paths().config = answer
	return function(at) calls, nth = 0, at end, function() return calls end
end

local FAULTS = {
	-- The error names the very file, as a careless resolver would raise it.
	["raises"] = function(config) error(config("config.toml"), 0) end,
	["is another function"] = function(config, answer)
		paths().config = function(file) paths().config = answer; return answer(file) end
		return config("config.toml")
	end,
}

--- Arms a naming fault once the first group is drawn: the generation rows, drawn
--- next, begin by naming the file their choices belong to.
local function drawn_with(w, fault)
	local Renderer = require("menu.engine.manifest_menu")
	local convert, arm, count = Renderer.native_child_rows, naming_fault(0, fault)
	local armed = false
	Renderer.native_child_rows = function(...)
		if not armed then armed = true; arm(1) end
		return convert(...)
	end
	local ok, row, written = pcall(preset, w)
	Renderer.native_child_rows = convert
	helpers.assert_true(ok, tostring(row))
	helpers.assert_true(armed and count() > 0, "the file was named again")
	return row, written
end

helpers.describe("AI submenu (linux): a choice drawn while its file had no name", function()
	helpers.it("is written when that name was read", function()
		with_menu({}, function(w)
			local row, written = drawn_with(w, function(config) return config("config.toml") end)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(written, { 0.5 })
		end)
	end)

	for name, fault in pairs(FAULTS) do
		helpers.it("is refused when the resolver " .. name .. " for that one read", function()
			with_menu({}, function(w)
				local row, written = drawn_with(w, fault)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(written, {})
			end)
		end)
	end
end)

helpers.describe("AI submenu (linux): a choice clicked while its file has no name", function()
	helpers.it("is refused when the resolver raises, and when the file moved", function()
		with_menu({}, function(w)
			local arm = naming_fault(0, FAULTS["raises"])
			local row, written = preset(w)
			arm(1)
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(written, {})
			arm(0)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(written, { 0.5 })
		end)
		with_menu({}, function(w)
			local row, written = preset(w)
			w.root = w.path .. ".elsewhere"
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(written, {})
		end)
	end)
end)

helpers.describe("AI submenu (linux): a pause unreadable for the editor's first check", function()
	for _, key in ipairs({ "menu.profiles.clone_builtin", "menu.profiles.create_profile" }) do
		helpers.it("opens no editor, though it is readable again later: " .. key, function()
			local Request = require("menu.ui.transactions.profile_editor_request")
			local capture, readable, clicked = Request.capture, true, false
			Request.capture = function(owner)
				local save, current, select_edit, delete_edit = capture(owner)
				return save, function() if clicked then readable = false end; return current() end, select_edit, delete_edit
			end
			local ok, failure = pcall(with_menu, { is_paused = function() if readable then return false end end },
				function(w)
					local settings = w.settings("profile_settings")
					local row = choice(must(w.build(), head("menu.profiles.profile_label_prefix")), tr(key))
					local name = settings.next_user_profile_id
					settings.next_user_profile_id = function() readable = true; return name() end
					clicked = true
					helpers.assert_eq(row.fn(), false)
					helpers.assert_eq(readable, false, "the first check already refused")
					helpers.assert_eq(#w.editor, 0)
				end)
			Request.capture = capture
			if not ok then error(failure, 0) end
		end)
	end
end)

helpers.describe("AI submenu (linux): an exclusion refused without a way to say so", function()
	local NOTIFIER = "platform.system.notifier"
	for name, stand_in in pairs({
		["is missing"] = function() package.loaded[NOTIFIER] = nil end,
		["has no send"] = function() package.loaded[NOTIFIER] = {} end,
		["has a send that is no function"] = function(w)
			package.loaded[NOTIFIER] = { send = setmetatable({}, { __call = function() w.called = true end }) }
		end,
		["raises"] = function() package.loaded[NOTIFIER] = { send = function() error("no bus") end } end,
	}) do
		helpers.it("answers the click when the notifier " .. name, function()
			with_menu({ llm = { get_agent_last_app = function() return "gimp" end } }, function(w)
				local row = must(w.build(), string.format(tr("app_picker.agent_exclude_current_caption"), "gimp"))
				local preload = package.preload[NOTIFIER]
				-- What a failed load raises is never taken for the notifier.
				package.preload[NOTIFIER] = function() error({ send = function() w.called = true end }) end
				stand_in(w)
				local ok, failure = pcall(w.refuse_writes, function() return row.fn() end)
				package.preload[NOTIFIER] = preload
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_nil(w.called)
				helpers.assert_eq(w.changed, 0)
				helpers.assert_eq(w.settings("trigger_settings").disabled_apps(), {})
			end)
		end)
	end
end)
