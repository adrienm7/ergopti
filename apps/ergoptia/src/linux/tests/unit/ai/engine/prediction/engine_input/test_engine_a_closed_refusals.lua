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





-- ==============================
-- ==============================
-- ======= 2/ The Backend =======
-- ==============================
-- ==============================

--- An admission recording the phases it is asked, always granting them.
local function granting(asked)
	return function(phase) asked[#asked + 1] = phase; return true end
end

for name, refuse in pairs(REFUSING) do
	World.it("asks no admission to switch backend once it " .. name, {}, function(w)
		local asked = {}
		refuse(w)
		helpers.assert_eq(w.engine.set_backend("api", granting(asked)), false)
		helpers.assert_eq(asked, {})
	end)

	World.it("asks no second admission when it " .. name .. " while the offer is withdrawn", {}, function(w)
		local asked = {}
		w.engine.predict(w.buffer)
		w.last().done("encore une fois")
		w.on.hide = function()
			w.on.hide = nil
			refuse(w)
		end
		helpers.assert_eq(w.engine.set_backend("api", granting(asked)), false)
		helpers.assert_eq(asked, { "before" })
	end)

	World.it("names nothing to warm up once it " .. name, {}, function(w)
		helpers.assert_eq(type(w.engine.warmup_target()), "table")
		refuse(w)
		helpers.assert_nil(w.engine.warmup_target())
	end)
end

World.it("takes no callable table for an admission", {}, function(w)
	local callable = setmetatable({}, { __call = function() return true end })
	helpers.assert_eq(w.engine.set_backend("api", callable), false)
	helpers.assert_eq(w.engine.get_backend(), "ollama")
end)
