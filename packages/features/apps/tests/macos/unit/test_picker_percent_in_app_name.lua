--- tests/unit/apps/test_picker_percent_in_app_name.lua

--- ==============================================================================
--- MODULE: app_picker "%" in app name regression test
--- DESCRIPTION:
--- Guards the gsub replacement-string hazard in apps/engine/picker.lua's build_menu().
---
--- ROOT CAUSE ENCODED:
--- The "Exclude {app}" entry was rendered with
---     i18n.get("app_picker.exclude_current"):gsub("{app}", appName)
--- where appName is the REPLACEMENT argument. Lua gives "%" a special meaning
--- there: "%1".."%9" are capture references, "%%" is a literal percent, and "%"
--- followed by anything else RAISES "invalid use of '%' in replacement string".
--- Application names are third-party-controlled, so an app legitimately named
--- "100% Orange Juice" made build_menu() throw while it was frontmost. The
--- manifest renderer catches, logs and skips the failing item, so the whole
--- "Exclude apps" submenu silently disappeared with no on-screen hint — and only
--- while that one app had focus, which makes it maddening to reproduce.
---
--- The fix routes every third-party string through escape_replacement() before
--- interpolation, so the "%" survives as a literal.
--- ==============================================================================

local helpers = require("tests.helpers")
local APP_NAME = require("core.text._generated.identifiers").app.name




-- ==================================================================
-- ==================================================================
-- ======= 1/ A "%" in the frontmost app name must not throw ========
-- ==================================================================
-- ==================================================================

helpers.describe("app_picker — a '%' in the frontmost app name", function()

	--- Loads lib.app_picker with a frontmost-application stub carrying the given
	--- name, plus the i18n template that interpolates it.
	--- @param app_name string The name the frontmost application reports.
	--- @param pid integer|nil Its process id; this process is 4242.
	--- @return table The freshly loaded AppPicker module.
	local function load_picker_with_front_app(app_name, pid)
		package.loaded["platform.focus.window_manager"] = nil
		local AppPicker = helpers.load_with_stubs("apps.engine.picker", {
			processInfo = { processID = 4242 },
			application = {
				frontmostApplication = function()
					return {
						name     = function() return app_name end,
						pid      = function() return pid or 5151 end,
						bundleID = function() return "com.test.percent" end,
						path     = function() return "/Applications/" .. app_name .. ".app" end,
					}
				end,
				infoForBundlePath = function() return nil end,
			},
		})

		-- load_with_stubs installs an identity i18n stub; override it so the
		-- exclude entry actually exercises the "{app}" interpolation.
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key)
				if key == "app_picker.exclude_current" then return "Exclude {app}" end
				return key
			end,
			get_locale       = function() return "fr" end,
			set_locale       = function() end,
			decorate_section = function(text) return "— " .. text .. " —" end,
			section          = function(key) return "— " .. key .. " —" end,
		}

		-- app_picker captures lib.i18n at require-time, so reload it now that the
		-- richer stub is in place.
		package.loaded["apps.engine.picker"] = nil
		return require("apps.engine.picker")
	end

	--- Finds a menu entry whose plain-string title matches exactly.
	--- @param menu table The built menu structure.
	--- @param title string The exact title to look for.
	--- @return boolean True when an entry with that title exists.
	-- `label`, the PROVIDER field: build_menu returns row data since 2026-08-08
	-- and the shared renderer materializes it. `title` is still accepted so the
	-- check reads the row whichever field carries it — what is asserted here is
	-- the escaping of the app NAME, not which of the two shapes holds it.
	local function has_title(menu, title)
		for _, entry in ipairs(menu) do
			if type(entry) == "table" and (entry.label == title or entry.title == title) then return true end
		end
		return false
	end

	helpers.it("shows and removes a stored string exclusion without removing other entries", function()
		local picker = load_picker_with_front_app("Current")
		local other = { name = "Other", appPath = "/Applications/Other.app", bundleID = "com.example.other" }
		local changed
		local menu = picker.build_menu({ "private-app", other }, function(value) changed = value end, "search")
		local string_row
		for _, row in ipairs(menu) do
			if tostring(row.label):find("private-app", 1, true) then string_row = row end
		end
		helpers.assert_true(string_row ~= nil, "the stored exclusion must be visible and removable")
		string_row.action()
		helpers.assert_eq(changed, { other })
	end)

	helpers.it("removes a name-only legacy entry by its exact identity", function()
		local picker = load_picker_with_front_app("Current")
		local first, second = { name = "Same" }, { name = "Same" }
		local changed
		local menu = picker.build_menu({ first, second }, function(value) changed = value end, "search")
		menu[1].action()
		helpers.assert_eq(#changed, 1)
		helpers.assert_true(rawequal(changed[1], first) or rawequal(changed[1], second))
	end)

	helpers.it("removes only the selected installation when bundle IDs coincide", function()
		local AppPicker = load_picker_with_front_app("Current")
		local first = { name = "App A", appPath = "/Applications/A.app", bundleID = "org.example.app" }
		local second = { name = "App B", appPath = "/Applications/B.app", bundleID = "org.example.app" }
		local changed
		local menu = AppPicker.build_menu({ first, second }, function(value) changed = value end, "search")
		menu[1].action()
		helpers.assert_eq(changed, { second }, "removing one path must retain the other installation")
		local legacy = { name = "Legacy", bundleID = "org.example.legacy" }
		menu = AppPicker.build_menu({ legacy, second }, function(value) changed = value end, "search")
		menu[2].action()
		helpers.assert_eq(changed, { second }, "a pathless legacy entry remains removable by bundle ID")
	end)

	-- The engine's process is named after its bundle, so its name never tells it apart.
	helpers.it("never offers to exclude the engine itself, whatever name macOS gives it", function()
		for _, name in ipairs({ APP_NAME, APP_NAME .. "Engine", "Hammerspoon" }) do
			local menu = load_picker_with_front_app(name, 4242).build_menu({}, function() end, "search")
			helpers.assert_true(not has_title(menu, "Exclude " .. name), name .. " is this process")
		end
		local menu = load_picker_with_front_app("Notes").build_menu({}, function() end, "search")
		helpers.assert_true(has_title(menu, "Exclude Notes"), "another application stays offered")
	end)

	helpers.it("build_menu does not throw when the frontmost app name contains '%'", function()
		local AppPicker = load_picker_with_front_app("100% Orange Juice")

		local menu
		local ok, err = pcall(function()
			menu = AppPicker.build_menu({}, function() end, "search")
		end)

		helpers.assert_true(ok, "build_menu must not raise on '%': " .. tostring(err))
		helpers.assert_nil(err, "and must report no error")
		helpers.assert_true(type(menu) == "table", "build_menu must return a menu table")
	end)

	helpers.it("the exclude entry keeps the literal '%' in the app name", function()
		local AppPicker = load_picker_with_front_app("100% Orange Juice")
		local menu = AppPicker.build_menu({}, function() end, "search")

		helpers.assert_true(has_title(menu, "Exclude 100% Orange Juice"),
			"the exclude entry must render the app name verbatim, '%' included")
	end)

	-- A name containing "%1" is the nastier variant: Lua reads it as a reference
	-- to capture 1, which does not exist in the "{app}" pattern, so it raises
	-- "invalid capture index" rather than "invalid use of '%'".
	helpers.it("an app name containing a capture-like '%1' is also safe", function()
		local AppPicker = load_picker_with_front_app("Save %1 Now")

		local menu
		local ok, err = pcall(function()
			menu = AppPicker.build_menu({}, function() end, "search")
		end)

		helpers.assert_nil(err, "build_menu must report no error: " .. tostring(err))
		helpers.assert_true(ok, "build_menu must not raise on an app name containing '%1'")
		helpers.assert_true(has_title(menu, "Exclude Save %1 Now"),
			"a capture-like sequence in the app name must survive as literal text")
	end)

	helpers.it("an ordinary app name is unaffected by the escaping", function()
		local AppPicker = load_picker_with_front_app("Safari")
		local menu = AppPicker.build_menu({}, function() end, "search")

		helpers.assert_true(has_title(menu, "Exclude Safari"),
			"escaping must be a no-op for a name with no '%'")
	end)

end)
