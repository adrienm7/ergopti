--- tests/unit/ai/ui/test_ai_menu_refusal_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Refusal Outcomes
--- DESCRIPTION:
--- What the AI submenu leaves out or writes to the log when a part of it is
--- missing or a click is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

local TAG = "ai.ui.menu.llm"

--- Runs `body` with every warning and error of the submenu recorded.
local function logged(body)
	local Logger = require("core.logger.engine.shim")
	local saved, lines = { warn = Logger.warn, error = Logger.error }, {}
	for level in pairs(saved) do
		Logger[level] = function(tag, text, ...)
			if tag == TAG then lines[#lines + 1] = level .. ": " .. string.format(text, ...) end
		end
	end
	local ok, failure = xpcall(body, debug.traceback, lines)
	for level, fn in pairs(saved) do Logger[level] = fn end
	if not ok then error(failure, 0) end
end

--- Runs `body` with one function of the shared manifest renderer replaced.
local function renderer_with(name, replace, body)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local real = ManifestMenu[name]
	ManifestMenu[name] = replace(real)
	local ok, failure = xpcall(body, debug.traceback)
	ManifestMenu[name] = real
	if not ok then error(failure, 0) end
end

local function without_template(id)
	return function(real)
		return function(asked, ...)
			if asked == id then return nil end
			return real(asked, ...)
		end
	end
end

--- Runs `body` while a module cannot be loaded.
local function unloadable(name, body)
	package.preload[name] = function() error("missing " .. name) end
	local ok, failure = xpcall(body, debug.traceback)
	package.preload[name] = nil
	if not ok then error(failure, 0) end
end

local function trigger_group(w) return find(w.build(), tr("menu.llm.trigger_menu_title")) end

local function profile_group(w) return must(w.build(), head("menu.profiles.profile_label_prefix")) end

local function profiles(w) return w.settings("profile_settings") end

local function label_of(w, id, count)
	return profiles(w).menu_label(profiles(w).resolve_id(id), count or 3)
end

local LIVE = { get_live = function() return nil end, set_live = function() return true end }

helpers.describe("AI submenu (linux): a part that is missing", function()
	helpers.it("shows no submenu without the shared renderer", function()
		local name = "menu.engine.manifest_menu"
		local saved = package.loaded[name]
		package.loaded[name] = true
		local ok, failure = xpcall(function()
			with_menu({}, function(w) helpers.assert_nil(w.menu.build(w.ctx)) end)
		end, debug.traceback)
		package.loaded[name] = saved
		if not ok then error(failure, 0) end
	end)

	helpers.it("shows no row for an absent engine whose status rows are refused", function()
		renderer_with("template_rows", without_template("linux_llm_absent_rows"), function()
			with_menu({ ctx_without = { "llm" } }, function(w)
				helpers.assert_eq(w.menu.build(w.ctx), {})
			end)
		end)
	end)

	helpers.it("names the absent-engine list when one of its rows cannot be drawn", function()
		local Logger = require("core.logger.engine.shim")
		local warn, named = Logger.warn, {}
		Logger.warn = function(_, text, ...) named[#named + 1] = string.format(text, ...) end
		local ok, failure = xpcall(function()
			renderer_with("template_rows", function(real)
				return function(asked, ...)
					if asked == "linux_llm_absent_rows" then return { {} } end
					return real(asked, ...)
				end
			end, function()
				with_menu({ ctx_without = { "llm" } }, function(w) w.menu.build(w.ctx) end)
			end)
		end, debug.traceback)
		Logger.warn = warn
		if not ok then error(failure, 0) end
		helpers.assert_contains(table.concat(named, "\n"), "'linux_llm_absent_rows'")
	end)

	helpers.it("leaves the trigger group out when its settings cannot load", function()
		logged(function(lines)
			unloadable("ai.engine.settings.trigger_settings", function()
				with_menu({}, function(w)
					helpers.assert_nil(trigger_group(w))
					helpers.assert_eq(lines, { "error: LLM trigger settings unavailable; trigger menu omitted." })
				end)
			end)
		end)
	end)

	helpers.it("leaves the profile group out when its settings cannot load", function()
		unloadable("ai.engine.settings.profile_settings", function()
			with_menu({}, function(w)
				local rows = w.build()
				helpers.assert_true(rows ~= nil)
				helpers.assert_nil(find(rows, head("menu.profiles.profile_label_prefix")))
			end)
		end)
	end)

	helpers.it("leaves the trigger group out when its boundary rows are refused", function()
		renderer_with("template_rows", without_template("llm_trigger_provider_boundary"), function()
			with_menu({}, function(w) helpers.assert_nil(trigger_group(w)) end)
		end)
	end)

	helpers.it("leaves the trigger group out when its rows cannot become native", function()
		renderer_with("native_child_rows", function() return function() return nil end end, function()
			with_menu({}, function(w) helpers.assert_nil(trigger_group(w)) end)
		end)
	end)
end)

--- The free entry of the pause before a request, inside the trigger group.
local function delay_custom(w)
	local row = must(w.build(), head("menu.llm.debounce_label"))
	return row.menu[#row.menu]
end

helpers.describe("AI submenu (linux): refused typed values", function()
	helpers.it("says which setting has no numeric prompt", function()
		logged(function(lines)
			with_menu({}, function(w)
				local row = delay_custom(w)
				package.loaded["core.ui.ui.numeric_prompt"] = nil
				unloadable("core.ui.ui.numeric_prompt", function() row.fn() end)
				helpers.assert_eq(lines, { "error: No numeric prompt; debounce_ms can only take a preset." })
			end)
		end)
	end)

	helpers.it("opens no prompt for a group without a caption", function()
		logged(function(lines)
			with_menu({}, function(w)
				local row = delay_custom(w)
				renderer_with("get_array", function() return function() return {} end end, function() row.fn() end)
				helpers.assert_eq(#w.numeric, 0)
				helpers.assert_eq(lines,
					{ "error: The AI trigger group declares no caption; debounce_ms prompt refused." })
			end)
		end)
	end)

	helpers.it("logs a writer that raises and a value whose opening moved on", function()
		logged(function(lines)
			with_menu({}, function(w)
				local row = delay_custom(w)
				w.settings("trigger_settings").set_with_reason = function() error("boom") end
				row = delay_custom(w)
				row.fn()
				local save = w.numeric[1].spec.on_save
				helpers.assert_eq(save(250), false)
				helpers.assert_eq(lines, { "error: Numeric setting callback raised (error type: string)." })
				w.root = w.path .. ".elsewhere"
				helpers.assert_eq(save(250), false)
				helpers.assert_eq(lines[2],
					"error: Numeric setting 'debounce_ms' refused: its opening configuration is no longer current.")
			end)
		end)
	end)
end)

--- Draws the privacy rows over a failing engine port and returns the warnings.
local function privacy_warnings(prepare)
	local found
	logged(function(lines)
		with_menu({ before = prepare }, function(w)
			must(w.build(), tr("menu.llm.disable_url_bars"))
			found = lines[1]
		end)
	end)
	return found
end

helpers.describe("AI submenu (linux): an unreadable privacy source", function()
	helpers.it("says the engine states no admission revision", function()
		helpers.assert_contains(privacy_warnings(function(w) w.llm.streaming_revision = nil end),
			"warn: Privacy row source is unavailable")
		helpers.assert_contains(privacy_warnings(function(w) w.llm.streaming_revision = nil end),
			"Native admission revision is unavailable")
	end)

	for name, value in pairs({ text = "3", absent = false }) do
		helpers.it("names a preference revision that is " .. name, function()
			helpers.assert_contains(privacy_warnings(function()
				require("ai.engine.preferences").generation = function() return value or nil end
			end), "Invalid preference revision")
		end)
	end
end)

--- Clicks the raw profile and returns what was logged.
local function selecting(options, prepare)
	local found
	logged(function(lines)
		with_menu(options, function(w)
			local row = choice(profile_group(w), label_of(w, "raw"))
			if prepare then prepare(w) end
			row.fn()
			found = { lines = lines, text = w.text(), changed = w.changed }
		end)
	end)
	return found
end

local NOT_RETIRED = "error: Manual profile selection refused: its temporary override did not retire."

helpers.describe("AI submenu (linux): a refused profile selection", function()
	helpers.it("logs nothing when the selection is committed", function()
		local outcome = selecting({ llm = LIVE })
		helpers.assert_eq(outcome.lines, {})
		helpers.assert_eq(outcome.changed, 1)
	end)

	helpers.it("logs a selection the file refused", function()
		logged(function(lines)
			with_menu({ llm = LIVE }, function(w)
				local row = choice(profile_group(w), label_of(w, "raw"))
				w.refuse_writes(function() row.fn() end)
				helpers.assert_contains(table.concat(lines, "\n"), "error: Profile selection was not committed.")
			end)
		end)
	end)

	helpers.it("logs a selection drawn from another configuration", function()
		local outcome = selecting({ llm = LIVE }, function(w)
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
		end)
		helpers.assert_eq(outcome.lines,
			{ "error: Profile selection refused: its originating configuration is no longer current." })
	end)

	helpers.it("logs an engine that cannot override", function()
		local outcome = selecting({})
		helpers.assert_eq(outcome.lines,
			{ "error: Manual profile selection refused: its live override owner is unavailable." })
	end)

	helpers.it("refuses a retirement the engine did not accept", function()
		local live = "tone"
		local outcome = selecting({ llm = { get_live = function() return live end,
			set_live = function() live = nil; return false end } })
		helpers.assert_eq(outcome.lines, { NOT_RETIRED })
		helpers.assert_eq(outcome.text, DEFAULT_CONFIG)
	end)

	helpers.it("refuses a retirement it cannot read back", function()
		local reads = 0
		local outcome = selecting({ llm = { set_live = function() return true end, get_live = function()
			reads = reads + 1
			if reads > 1 then error("gone", 0) end
			return "tone"
		end } })
		helpers.assert_eq(outcome.text, DEFAULT_CONFIG)
		helpers.assert_eq(outcome.changed, 0)
	end)
end)

helpers.describe("AI submenu (linux): the profile rows' guards", function()
	helpers.it("counts one suggestion when none is stated", function()
		with_menu({}, function(w)
			local settings = profiles(w)
			local get = settings.get
			settings.get = function(name, ...)
				if name == "num_predictions" then return nil end
				return get(name, ...)
			end
			must(profile_group(w).menu, label_of(w, "raw", 1))
		end)
	end)

	helpers.it("refuses a pause reader that is no function", function()
		local reader = setmetatable({}, { __call = function() return false end })
		with_menu({ is_paused = reader }, function(w)
			helpers.assert_eq(choice(profile_group(w), tr("menu.profiles.auto_detect")).fn(), false)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
		end)
	end)

	helpers.it("creates nothing, and says nothing, under a pause nobody can state", function()
		logged(function(lines)
			with_menu({ is_paused = function() return nil end }, function(w)
				local row = choice(profile_group(w), tr("menu.profiles.create_profile"))
				package.loaded["ai.ui.prompt_editor.bridge"] = {}
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(lines, {})
			end)
		end)
	end)

	helpers.it("logs an editor that cannot open", function()
		logged(function(lines)
			with_menu({}, function(w)
				local row = choice(profile_group(w), tr("menu.profiles.create_profile"))
				package.loaded["ai.ui.prompt_editor.bridge"] = {}
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(lines, { "error: Prompt editor is unavailable." })
			end)
		end)
	end)

	helpers.it("logs an editor opened from another configuration", function()
		logged(function(lines)
			with_menu({}, function(w)
				local row = choice(profile_group(w), tr("menu.profiles.create_profile"))
				helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(lines,
					{ "error: Profile editor refused: its originating configuration is no longer current." })
			end)
		end)
	end)
end)
