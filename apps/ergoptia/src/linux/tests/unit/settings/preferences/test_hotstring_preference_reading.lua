--- tests/unit/settings/preferences/test_hotstring_preference_reading.lua

--- ==============================================================================
--- MODULE: Hotstring Preference Reading Guards
--- DESCRIPTION:
--- What the owner of the hotstring leaves does with a configuration it cannot
--- use: an unreadable or malformed file, an unusable parent or value, a path it
--- does not own. Each refusal is named in the log, once, and the typing path
--- stays on neutral defaults without returning to the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.preference_world")
local Keys = require("settings._generated.keys")
local Manifest = require("menu.engine.manifest_reader")

local STAR = Keys.KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED
local FAMILY = "hotstrings.dynamic.date.enabled"
local MODULE = "hotstrings.engine.matcher.preferences"

--- Asserts that the log holds a text.
local function assert_said(world, text)
	helpers.assert_true(world.said():find(text, 1, true) ~= nil, text .. " absent from: " .. world.said())
end

--- Asserts that a call raises an error naming a text.
local function assert_refused(call, text)
	local ok, problem = pcall(call)
	helpers.assert_eq(ok, false, "expected a refusal naming " .. text)
	helpers.assert_true(tostring(problem):find(text, 1, true) ~= nil, tostring(problem))
end

helpers.describe("hotstring preferences: a file that cannot be used", function()
	helpers.it("names an unreadable file and keeps the choices it already holds", function()
		World.run("[hotstrings]\npreview_star_enabled = " .. tostring(not Manifest.default_for(STAR)) .. "\n",
			function(world)
				helpers.assert_eq(world.owner.get(STAR), not Manifest.default_for(STAR))
				-- A folder where the file is expected: present, and not readable as one.
				assert(world.owner._set_file_for_test(world.directory))
				helpers.assert_eq(world.owner.refresh(), false)
				assert_said(world, "error " .. MODULE .. " Hotstring preferences were not refreshed: ")
				assert_said(world, "hotstring preferences are unreadable: ")
			end)
	end)

	helpers.it("says once that every leaf stays neutral, without returning to the disk", function()
		World.run("[hotstrings\n", function(world)
			for _ = 1, 3 do helpers.assert_eq(world.owner.get(STAR), Manifest.default_for(STAR)) end
			assert_said(world, "hotstring preferences contain malformed TOML")
			assert_said(world, "error " .. MODULE
				.. " Hotstring preferences are unreadable; every owned leaf stays neutral.")
			helpers.assert_eq(World.count(world.said(), "were not refreshed"), 1, world.said())
		end)
	end)

	helpers.it("refuses a document that is not a table", function()
		World.run(nil, function(world)
			assert_refused(function() world.owner.mark_config_reads("text", function() end) end,
				"hotstring preferences are malformed")
		end)
	end)
end)

helpers.describe("hotstring preferences: unusable entries", function()
	helpers.it("names the scalar a leaf's path crosses", function()
		World.run("[hotstrings]\ndynamic = true\n", function(world)
			helpers.assert_eq(world.owner.get(FAMILY), false)
			assert_said(world, "'hotstrings.dynamic' ignored (a table of settings is expected here)")
		end)
	end)

	helpers.it("names the type a leaf was expected to have", function()
		World.run('[hotstrings]\npreview_star_enabled = "on"\n', function(world)
			world.owner.get(STAR)
			assert_said(world, "'hotstrings.preview_star_enabled' ignored (the value is not a boolean)")
		end)
	end)

	helpers.it("reads a negative activation interval as absent and says why", function()
		local path = Keys.KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS
		local leaf = path:match("[^.]+$")
		World.run("[" .. path:sub(1, -#leaf - 2) .. "]\n" .. leaf .. " = -1\n", function(world)
			helpers.assert_eq(world.owner.is_explicit(path), false)
			helpers.assert_eq(world.owner.get(path), Manifest.default_for(path))
			assert_said(world, "'" .. path .. "' ignored (the activation interval is not a finite non-negative number)")
		end)
	end)

	helpers.it("answers only for the leaves it owns", function()
		World.run(nil, function(world)
			for _, call in ipairs({ world.owner.get, world.owner.is_explicit }) do
				assert_refused(function() call("hotstrings.groups.rolls") end,
					"not an owned hotstring preference: hotstrings.groups.rolls")
			end
		end)
	end)

	helpers.it("refuses a manifest whose neutral default is not a scalar", function()
		local real, previous = Manifest.default_for, package.loaded[MODULE]
		local stub = setmetatable({ default_for = function(path)
			if path == STAR then return {} end
			return real(path)
		end }, { __index = Manifest })
		package.loaded["menu.engine.manifest_reader"] = stub
		local ok, problem = pcall(helpers.load_module, MODULE)
		package.loaded["menu.engine.manifest_reader"] = Manifest
		package.loaded[MODULE] = previous
		helpers.assert_eq(ok, false, "a table default cannot be compared leaf by leaf")
		helpers.assert_true(tostring(problem):find("hotstring preference default is not a scalar: " .. STAR, 1, true)
			~= nil, tostring(problem))
	end)
end)

helpers.describe("hotstring preferences: document generations", function()
	helpers.it("counts one generation for every change of the held document", function()
		World.run(nil, function(world)
			local previous = package.loaded[MODULE]
			local untouched = helpers.load_module(MODULE)
			package.loaded[MODULE] = previous
			helpers.assert_eq(untouched.generation(), 0, "no document has been held yet")

			local owner, scope = world.owner, {}
			local last = owner.generation()
			local function changed(what)
				helpers.assert_eq(owner.generation(), last + 1, what)
				last = owner.generation()
			end
			owner.get(STAR)
			changed("first read")
			assert(owner.set(STAR, not Manifest.default_for(STAR)))
			changed("write")
			assert(owner.refresh())
			changed("reread")
			local snapshot = owner.snapshot()
			assert(owner.acquire(scope) and owner.adopt(scope, {}))
			changed("adoption")
			assert(owner.restore(scope, snapshot))
			changed("restoration")
		end)
	end)
end)
