--- tests/unit/ai/engine/settings/choices/test_trigger_exclusions_kept.lua

--- ==============================================================================
--- MODULE: LLM Trigger Exclusions The Reader Refuses (Linux)
--- DESCRIPTION:
--- A list of excluded applications this build cannot read shows as the shipped
--- one in the menu. Adding an application there used to write that list plus one
--- over every application the user had named; the file must stay as it is.
--- ==============================================================================

local helpers = require("tests.helpers")

local TRIGGER, PREFERENCES = "ai.engine.settings.trigger_settings", "ai.engine.preferences"
local ROUTES = "settings.engine.paths"
local World = require("tests.support.ai.settings_outcome_world")
local APPS = "llm.trigger.disabled_apps"

--- Every shape of the list the reader refuses.
local REFUSED = {
	["names in mixed case"] = '[llm.trigger]\ndisabled_apps = ["Firefox", "signal"]\n',
	["a name listed twice"] = '[llm.trigger]\ndisabled_apps = ["signal", "signal"]\n',
	["one name instead of a list"] = '[llm.trigger]\ndisabled_apps = "signal"\n',
}

--- Replaces the bytes of a file.
local function write(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

--- Reads the bytes of a file.
local function read(path)
	local file = assert(io.open(path, "rb"))
	local content = file:read("*a")
	file:close()
	return content
end

--- Runs a body over a real configuration file and freshly loaded owners.
local function with_file(content, body)
	local restore = helpers.keep_loaded({ TRIGGER, PREFERENCES, ROUTES })
	local path, routes = os.tmpname(), require(ROUTES)
	write(path, content)
	package.loaded[ROUTES] = setmetatable({ config = function(name)
		return name == "config.toml" and path or routes.config(name)
	end }, { __index = routes })
	package.loaded[PREFERENCES], package.loaded[TRIGGER] = nil, nil
	local ok, err = xpcall(function() body(require(TRIGGER), path) end, debug.traceback)
	os.remove(path)
	restore()
	if not ok then error(err, 0) end
end

--- Clicks « exclude the current application » of the menu.
--- @return boolean changed Whether the menu was told of a new list.
local function exclude_from_menu(trigger, app)
	local changed = false
	local rows = require("apps.ui.menu.exclusion_rows").rows({
		get = trigger.disabled_apps, set = trigger.set_disabled_apps,
		current = function() return app end, prompt = function() return false end,
		title = "Exclusions", changed = function() changed = true end,
	})
	-- The last row asks for another application; the one before names this one.
	rows[#rows - 1].action()
	return changed
end

helpers.describe("trigger exclusions the reader refuses", function()
	for name, content in pairs(REFUSED) do
		helpers.it("stay in the file when an application is added: " .. name, function()
			with_file(content, function(trigger, path)
				helpers.assert_eq(exclude_from_menu(trigger, "gimp"), false)
				helpers.assert_eq(exclude_from_menu(trigger, "gimp"), false, "a second click is refused as well")
				helpers.assert_eq(read(path), content)
				helpers.assert_eq(trigger.is_app_disabled("editor", true), true, "typing still asks for nothing")
			end)
		end)
	end

	helpers.it("are read again once the user corrected the file", function()
		with_file(REFUSED["names in mixed case"], function(trigger, path)
			helpers.assert_eq(exclude_from_menu(trigger, "gimp"), false)
			write(path, '[llm.trigger]\ndisabled_apps = ["firefox", "signal"]\n')
			helpers.assert_eq(exclude_from_menu(trigger, "gimp"), true)
			helpers.assert_eq(trigger.disabled_apps(), { "firefox", "signal", "gimp" })
			helpers.assert_eq(trigger.is_app_disabled("editor", true), false)
		end)
	end)

	helpers.it("leave a readable list open to additions", function()
		with_file('[llm.trigger]\ndisabled_apps = ["signal"]\n', function(trigger, path)
			helpers.assert_eq(exclude_from_menu(trigger, "gimp"), true)
			helpers.assert_contains(read(path), 'disabled_apps = ["signal", "gimp"]')
		end)
	end)
end)

helpers.describe("trigger exclusions the reader refuses: what a caller learns", function()
	World.cases(TRIGGER, World.preferences)("names the way out and confirms nothing",
		{ stored = { [APPS] = { "Firefox" } } }, function(trigger, port, world)
			trigger.disabled_apps()
			local committed, reason, noticed = trigger.set_with_reason_notice("disabled_apps", { "gimp" })
			helpers.assert_eq({ committed, reason, noticed }, { false, "unconfirmed", false })
			helpers.assert_eq(#port.writes(), 0)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_contains(world.errors[1].message, "Trigger exclusions refused: the stored list is unreadable "
				.. "and would be erased; correct it in config.toml or remove it with the config cleanup first.")
		end)
end)
