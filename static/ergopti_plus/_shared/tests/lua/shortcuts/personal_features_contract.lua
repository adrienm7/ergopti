--- _shared/tests/lua/shortcuts/personal_features_contract.lua

--- ==============================================================================
--- MODULE: Personal Features Registry Contract
--- DESCRIPTION:
--- Holds the semantics of `shortcuts.engine.personal_features` that the
--- Windows registry (RegisterPersonalFeature, PersonalFeatureEnabled) already
--- has: lowercased names kept in registration order, the first description
--- winning, a part off by default, its switch saved and read back, the
--- Shortcuts switch gating every part, an invalid name refused. Registered by
--- both Lua drivers over in-memory ports.
--- ==============================================================================

local M = {}

--- Fresh registry over an in-memory store.
--- @param saved table|nil Initial saved switches (name -> boolean).
--- @return table Features, table world
local function fixture(saved)
	local Features = require("shortcuts.engine.personal_features")
	Features.shutdown()
	local world = { saved = saved or {}, category = true, writes = {}, changes = 0, refuse = false }
	Features.init({
		owner = "contract",
		saved = function() return world.saved end,
		persist = function(name, enabled)
			if world.refuse then return false end
			world.writes[#world.writes + 1] = name .. "=" .. tostring(enabled)
			world.saved[name] = enabled
			return true
		end,
		category_enabled = function() return world.category end,
		default_for = function(path)
			assert(path:sub(1, #Features.PATH_PREFIX + 1) == Features.PATH_PREFIX .. ".", "a personal path: " .. path)
			return false
		end,
		on_changed = function() world.changes = world.changes + 1 end,
	})
	return Features, world
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("personal features registry (shared contract)", function()
		helpers.it("lists parts in registration order, lowercased, the first description kept", function()
			local Features = fixture()
			helpers.assert_eq(Features.register("Lock_Screen", "Lock the screen"), "lock_screen")
			Features.register("music", "")
			Features.register("LOCK_SCREEN", "Another label")
			local rows = Features.rows()
			helpers.assert_eq(#rows, 2, "a second registration adds no row")
			helpers.assert_eq(rows[1].name .. "|" .. rows[1].label, "lock_screen|Lock the screen")
			helpers.assert_eq(rows[2].name .. "|" .. rows[2].label, "music|music", "no description shows the name")
			helpers.assert_eq(table.concat(Features.scope_paths(), ","), "shortcuts.personal.lock_screen,shortcuts.personal.music")
			Features.shutdown()
		end)

		helpers.it("is off until switched on, and saves the switch it reads back", function()
			local Features, world = fixture()
			Features.register("lock_screen", "Lock")
			helpers.assert_eq(Features.enabled("lock_screen"), false, "a new part starts off")
			helpers.assert_eq(Features.toggle("lock_screen"), true)
			helpers.assert_eq(table.concat(world.writes, ","), "lock_screen=true")
			helpers.assert_eq(Features.enabled("Lock_Screen"), true, "the saved switch is read back")
			helpers.assert_eq(Features.rows()[1].checked, true)
			world.refuse = true
			helpers.assert_eq(Features.toggle("lock_screen"), false, "a refused save changes nothing")
			helpers.assert_eq(Features.enabled("lock_screen"), true)
			Features.shutdown()
		end)

		helpers.it("reads a switch saved before the file ran, and follows the Shortcuts switch", function()
			local Features, world = fixture({ lock_screen = true })
			Features.register("lock_screen", "Lock")
			helpers.assert_eq(Features.enabled("lock_screen"), true)
			world.category = false
			helpers.assert_eq(Features.enabled("lock_screen"), false, "no part runs while Shortcuts is off")
			helpers.assert_eq(Features.rows()[1].checked, true, "the row keeps the part's own switch")
			helpers.assert_eq(Features.enabled("unregistered"), false, "an unregistered name never runs")
			helpers.assert_eq(Features.toggle("unregistered"), false)
			Features.shutdown()
		end)

		helpers.it("refuses a name config.toml cannot hold, and another owner", function()
			local Features = fixture()
			for _, bad in ipairs({ "", "with space", "dot.ted", string.rep("a", 65), 12 }) do
				helpers.assert_true(not pcall(Features.register, bad, "x"), "refused: " .. tostring(bad))
			end
			helpers.assert_true(not pcall(Features.register, "ok", 3), "a description is a string")
			helpers.assert_true(not pcall(Features.init, {}), "an init without its ports raises")
			helpers.assert_true(not pcall(Features.init, { owner = "another" }), "another owner is refused")
			Features.shutdown()
			helpers.assert_true(not pcall(Features.register, "ok", "x"), "nothing registers before init")
		end)
	end)
end

return M
