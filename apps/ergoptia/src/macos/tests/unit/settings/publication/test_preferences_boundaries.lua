--- tests/unit/settings/publication/test_preferences_boundaries.lua

--- ==============================================================================
--- MODULE: Preferences At Their Boundaries
--- DESCRIPTION:
--- A document read only where the build declares a setting, a file read that failed with bytes in hand, and the
--- row preparation over a file that does not exist yet.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

--- A decoded table that records every undeclared key read by name.
local function strict(fields, asked)
	return setmetatable(fields, { __index = function(_, key)
		asked[#asked + 1] = key
		return nil
	end })
end

helpers.describe("preferences: what a stored document may hold", function()
	helpers.it("asks a section only for the settings and folders the build declares", function()
		Fixture.with(nil, function(preferences)
			local asked = {}
			preferences.flatten_document({ layout = strict({}, asked), updater = strict({}, asked) })
			local declared = {}
			for _, key in ipairs(asked) do
				declared[key] = preferences.flat_key_for("layout." .. key) or preferences.flat_key_for("updater." .. key)
				helpers.assert_true(declared[key] ~= nil, "an undeclared key was read: " .. key)
			end
		end)
	end)
end)

helpers.describe("preferences: a read that failed", function()
	helpers.it("refuses a view although the failed read returned bytes", function()
		Fixture.with("[layout]\n", function(preferences, run)
			run.file_system.read_with_status = function() return "[layout]\n", "error", "short read" end
			local values, source, reason = preferences.current_view(run.path)
			helpers.assert_eq(values, nil)
			helpers.assert_eq(source, nil)
			helpers.assert_eq(reason, "unreadable")
		end)
	end)
end)

helpers.describe("preferences: preparing rows", function()
	local function row(section, key, value) return { section = section, key = key, value = value } end

	helpers.it("prepares gesture and AI settings for a file that does not exist yet", function()
		Fixture.with(nil, function(preferences)
			local absent = { status = "absent" }
			local gesture = preferences.prepare_gesture_updates(absent, { row("gestures", "enabled", true) })
			helpers.assert_eq(gesture, { row("gestures", "enabled", true) })
			local llm = preferences.prepare_llm_updates(absent, { row("llm", "enabled", true) })
			helpers.assert_eq(#llm, 1)
			helpers.assert_eq({ llm[1].section, llm[1].key, llm[1].value }, { "llm", "enabled", true })
		end)
	end)

	helpers.it("removes a gesture mode although the removal still carries the old value", function()
		Fixture.with(nil, function(preferences)
			local source = { status = "ok", content = "[gestures]\nmodes = { tap_2 = \"x\", tap_3 = \"y\" }\n" }
			local rows = preferences.prepare_gesture_updates(source,
				{ { section = "gestures.modes", key = "tap_2", value = "x", delete = true } })
			helpers.assert_eq(rows, { row("gestures", "modes", { tap_3 = "y" }) })
		end)
	end)

	helpers.it("leaves an unchanged script parameter as it is written", function()
		Fixture.with(nil, function(preferences)
			local source = { status = "ok",
				content = "[gestures.action_parameters]\nscript__tap_2__open_url = \"https://a.example\"\n" }
			local unchanged = { section = "gestures.action_parameters", key = "script__tap_2__open_url",
				value = "https://a.example", delete = false }
			helpers.assert_eq(preferences.prepare_gesture_updates(source, { unchanged }), {})
		end)
	end)
end)
