--- tests/unit/ai/ui/test_ai_menu_broken_ports_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu With A Broken Port
--- DESCRIPTION:
--- A healthy build logs nothing, and a settings owner, renderer call or manifest
--- declaration that is missing costs only the rows that need it, never a raised
--- handler or a half drawn row.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local with_menu = World.with_menu

--- Runs `body` with every logger warning and error recorded.
local function with_log(body)
	local Logger = require("core.logger.engine.shim")
	local original = { warn = Logger.warn, error = Logger.error }
	local lines = {}
	for level in pairs(original) do
		Logger[level] = function(_, format, ...)
			lines[#lines + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	local function logged(fragment)
		for _, line in ipairs(lines) do
			if line:find(fragment, 1, true) then return true end
		end
		return false
	end
	local ok, err = pcall(body, lines, logged)
	Logger.warn, Logger.error = original.warn, original.error
	if not ok then error(err, 0) end
end

--- Builds the menu while `name` cannot be required.
local function without_module(name, body)
	local preload = package.preload[name]
	local ok, err = pcall(with_log, function(lines, logged)
		with_menu({ before = function()
			package.loaded[name] = nil
			package.preload[name] = function() error("absent in this case") end
		end }, function(world)
			local rows = world.build()
			helpers.assert_not_nil(rows)
			body(world, rows, logged, lines)
		end)
	end)
	package.preload[name] = preload
	if not ok then error(err, 0) end
end

--- Replaces one renderer call for the duration of `body`.
local function with_renderer_call(name, replace, body)
	with_log(function(lines, logged)
		with_menu({}, function(world)
			local Renderer = require("menu.engine.manifest_menu")
			local real = rawget(Renderer, name)
			Renderer[name] = replace(real)
			local ok, err = pcall(body, world, logged, lines)
			Renderer[name] = real
			if not ok then error(err, 0) end
		end)
	end)
end

--- A template call that refuses one declaration.
local function refusing_template(key)
	return function(real)
		return function(manifest_key, ...)
			if manifest_key == key then return nil end
			return real(manifest_key, ...)
		end
	end
end

local GROUPS = {
	"menu.llm.trigger_menu_title",
	"menu.llm.display_menu_title",
	"menu.llm.nav_menu_title",
	"menu.llm.ollama_runtime.title",
}

helpers.describe("AI submenu (linux): a healthy build", function()
	helpers.it("logs no warning and no error", function()
		with_log(function(lines)
			with_menu({}, function(world)
				helpers.assert_not_nil(world.build())
				helpers.assert_eq(lines, {})
			end)
		end)
	end)

	helpers.it("raises no handler for the display rows of an engine that cannot say it is on", function()
		with_log(function(_, logged)
			with_menu({ without = { "is_enabled" } }, function(world)
				world.build()
				helpers.assert_eq(logged(".llm_display' raised"), false)
			end)
		end)
	end)
end)

helpers.describe("AI submenu (linux): a settings owner that cannot load", function()
	for name, group in pairs({
		["ai.engine.settings.profile_settings"] = "llm_profile",
		["ai.engine.settings.display_settings"] = "llm_display",
		["ai.engine.settings.navigation_settings"] = "llm_navigation",
		["ai.engine.settings.trigger_settings"] = "llm_trigger",
	}) do
		helpers.it("raises no handler for " .. group .. " without " .. name, function()
			without_module(name, function(_, _, logged)
				helpers.assert_eq(logged("." .. group .. "' raised"), false, "the builder stepped aside")
				helpers.assert_eq(logged("List '" .. group .. "' got no row array"), false, "it answered rows")
			end)
		end)
	end

	helpers.it("says why a numeric setting only takes a preset without its prompt", function()
		with_log(function(_, logged)
			with_menu({}, function(world)
				local row = must(world.build(), tr("menu.llm.generation.temperature"))
				local custom = row.menu[#row.menu]
				package.loaded["core.ui.ui.numeric_prompt"] = nil
				local preload = package.preload["core.ui.ui.numeric_prompt"]
				package.preload["core.ui.ui.numeric_prompt"] = function() error("absent in this case") end
				local ok, err = pcall(custom.fn)
				package.preload["core.ui.ui.numeric_prompt"] = preload
				if not ok then error(err, 0) end
				helpers.assert_true(logged("error: No numeric prompt — 'temperature' can only take a preset."))
				helpers.assert_eq(#world.numeric, 0)
			end)
		end)
	end)
end)

helpers.describe("AI submenu (linux): a renderer that refuses", function()
	helpers.it("leaves out every group whose child tree it cannot hand back", function()
		with_renderer_call("native_child_rows", function() return function() return nil end end,
			function(world, logged)
				local rows = world.build()
				for _, key in ipairs(GROUPS) do
					helpers.assert_nil(find(rows, tr(key)), key)
				end
				helpers.assert_true(logged("error: LLM generation rows could not be handed back as row data"))
				helpers.assert_eq(logged("raised"), false)
				helpers.assert_eq(logged("no row array"), false)
			end)
	end)

	for _, key in ipairs({
		"llm_trigger_provider_boundary",
		"llm_profile_lua_frame",
		"llm_profile_lua_app_overrides",
	}) do
		helpers.it("raises no handler when the declaration " .. key .. " is refused", function()
			with_renderer_call("template_rows", refusing_template(key), function(world, logged)
				helpers.assert_not_nil(world.build())
				helpers.assert_eq(logged("raised"), false)
				helpers.assert_eq(logged("no row array"), false)
			end)
		end)
	end

	helpers.it("draws no model button the renderer cannot declare", function()
		with_renderer_call("command_row", function() return function() return nil end end,
			function(world, logged)
				helpers.assert_nil(find(world.build(), "model-of:"))
				helpers.assert_eq(logged("raised"), false)
				helpers.assert_eq(logged("no row array"), false)
			end)
	end)

	for name, definitions in pairs({
		["declares none"] = {},
		["declares empty captions"] = {
			{ type = "list", id = "llm_nav_modifiers", i18n = "" },
			{ type = "list", id = "llm_val_modifiers", i18n = "" },
		},
	}) do
		helpers.it("draws no modifier row when the navigation section " .. name, function()
			with_renderer_call("get_array", function(real)
				return function(key)
					if key == "llm_navigation_rows" then return definitions end
					return real(key)
				end
			end, function(world, logged)
				local rows = world.build()
				helpers.assert_nil(find(rows, tr("menu.llm.nav_label")))
				helpers.assert_nil(find(rows, head("menu.llm.val_label")))
				helpers.assert_eq(logged("raised"), false)
				helpers.assert_eq(logged("no row array"), false)
			end)
		end)
	end
end)
