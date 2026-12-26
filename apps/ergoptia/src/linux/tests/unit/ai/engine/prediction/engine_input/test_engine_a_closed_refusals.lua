--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_closed_refusals.lua

--- ==============================================================================
--- MODULE: What A Closed Or Held Engine Refuses
--- DESCRIPTION:
--- Once the daemon shut the engine down, or while a settings transaction holds
--- it, nothing is rebuilt, listed or switched on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local REFUSING = {
	["was shut down"] = function(w) w.close() end,
	["is held by a settings transaction"] = function(w) w.take_scope() end,
}





-- ===============================
-- ===============================
-- ======= 1/ Entry Points =======
-- ===============================
-- ===============================

for name, refuse in pairs(REFUSING) do
	World.it("is not rebuilt once it " .. name, {}, function(w)
		refuse(w)
		w.profiles_init = nil
		helpers.assert_eq(w.engine.init(w.ports), false)
		helpers.assert_nil(w.profiles_init)
	end)

	World.it("lists no model once it " .. name, {}, function(w)
		local asked = 0
		package.loaded["ai.engine.settings.profiles"].refresh_models = function() asked = asked + 1; return true end
		refuse(w)
		helpers.assert_eq(w.engine.refresh_models(), false)
		helpers.assert_eq(asked, 0)
	end)

	World.it("turns no live mode on once it " .. name, {}, function(w)
		refuse(w)
		helpers.assert_eq(w.engine.set_live("basic"), false)
		helpers.assert_eq(w.engine.toggle_live("basic"), false)
		helpers.assert_eq(w.live_changes, {})
		helpers.assert_eq(w.notices, {})
	end)

	World.it("reads nothing more of the profiles when their start-up " .. name, { no_init = true }, function(w)
		local read = 0
		w.on.profiles_init = function() refuse(w) end
		w.on.is_enabled = function() read = read + 1 end
		helpers.assert_eq(w.engine.init(w.ports), false)
		helpers.assert_eq(read, 0)
	end)

	World.it("is not rebuilt when it " .. name .. " while the app's runtime stops", {}, function(w)
		w.on.warmup_stop = function()
			w.on.warmup_stop = nil
			refuse(w)
		end
		w.profiles_init = nil
		helpers.assert_eq(w.engine.init(w.ports), false)
		helpers.assert_nil(w.profiles_init)
	end)
end
