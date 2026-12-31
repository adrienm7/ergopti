--- tests/unit/ai/engine/settings/choices/test_profile_selection_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profile Selection Outcomes (Linux)
--- DESCRIPTION:
--- Scalar profile values, notified preset writes and the model-driven choice of
--- the active profile, over a recording preference port.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY

local ACTIVE = Keys.LLM_PROFILES_ACTIVE
local COUNT = Keys.LLM_PROFILES_NUM_PREDICTIONS
local AUTO = Keys.LLM_PROFILES_AUTO_PROFILE_FOR_MODEL
local admitted = Port.admitted
local refused = Port.refused

local it = World.cases(Port.NAME, Port.preferences)

helpers.describe("profile settings: scalar values", function()
	it("serves stored values from the cache and reports refused ones", {
		stored = { [ACTIVE] = "advanced", [COUNT] = 11, [AUTO] = false },
	}, function(profiles, port, world)
		helpers.assert_eq(profiles.get("active"), "advanced")
		helpers.assert_eq(profiles.get("auto_profile_for_model"), false)
		helpers.assert_eq(profiles.get("num_predictions"), 3)
		helpers.assert_eq(world.reports, { { COUNT, "refused" } })
		port.stored[ACTIVE] = "raw"
		local reads = port.reads
		helpers.assert_eq(profiles.get("active"), "advanced")
		helpers.assert_eq(profiles.get("num_predictions"), 3)
		helpers.assert_eq(port.reads, reads)
	end)

	it("answers shipped values for absent entries without reporting", {}, function(profiles, _, world)
		helpers.assert_eq(profiles.get("active"), "basic")
		helpers.assert_eq(profiles.get("num_predictions"), 3)
		helpers.assert_eq(profiles.get("auto_profile_for_model"), true)
		helpers.assert_eq(#world.reports, 0)
		helpers.assert_nil(profiles.get("nope"))
		helpers.assert_eq(world.errors[1][1], "nope")
	end)

	it("accepts whole prediction counts from one to ten", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("num_predictions", 1), true)
		helpers.assert_eq(profiles.set("num_predictions", 10), true)
		for _, value in ipairs({ 0, 11, 1.5, "3" }) do helpers.assert_eq(profiles.set("num_predictions", value), false) end
		helpers.assert_eq(port.writes, { { COUNT, 1 }, { COUNT, 10 } })
		helpers.assert_eq(profiles.get("num_predictions"), 10)
	end)

	it("accepts only an existing profile as active", { stored = { [AUTO] = false } }, function(profiles, port)
		for _, value in ipairs({ "nope", "", 4 }) do helpers.assert_eq(profiles.set("active", value), false) end
		helpers.assert_eq(profiles.set("nope", 1), false)
		helpers.assert_eq(#port.writes + #port.batches, 0)
		helpers.assert_eq(profiles.set("active", "raw"), true)
		helpers.assert_eq(port.writes, { { ACTIVE, "raw" } })
	end)

	it("serves shipped values without storage and refuses writes", { no_storage = true }, function(profiles)
		helpers.assert_eq(profiles.get("num_predictions"), 3)
		helpers.assert_eq(profiles.set("num_predictions", 4), false)
	end)

	it("offers nothing when the manifest default is missing or mistyped", { manifest = {
		default_for = function(key) if key == COUNT then return "three" end error("no default") end,
	} }, function(profiles, port)
		helpers.assert_nil(profiles.get("num_predictions"))
		helpers.assert_nil(profiles.get("auto_profile_for_model"))
		helpers.assert_eq(profiles.set("num_predictions", 4), false)
		helpers.assert_eq(#port.writes, 0)
	end)

	it("asks the manifest for a default only once", { manifest = (function()
		local manifest = { calls = 0 }
		manifest.default_for = function() manifest.calls = manifest.calls + 1; return 3 end
		return manifest
	end)() }, function(profiles)
		local manifest = require("menu.engine.manifest_reader")
		manifest.calls = 0
		profiles.set("num_predictions", 4)
		profiles.set("num_predictions", 5)
		helpers.assert_eq(manifest.calls, 1)
	end)

	it("keeps the live value when a write is refused", {}, function(profiles, port)
		port.accept = "yes"
		helpers.assert_eq(profiles.set("num_predictions", 4), false)
		helpers.assert_eq(profiles.get("num_predictions"), 3)
	end)
end)

helpers.describe("profile settings: scalar values (2)", function()
	it("checks the retained menu admission before and inside the write", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("num_predictions", 4, nil, refused), false)
		helpers.assert_eq(profiles.set("num_predictions", 4, nil, true), false)
		helpers.assert_eq(#port.batches + #port.writes, 0)
		helpers.assert_eq(profiles.set("num_predictions", 4, nil, admitted), true)
		helpers.assert_eq(port.batches[1].values, { [COUNT] = 4 })
		helpers.assert_true(port.batches[1].admission == admitted)
		helpers.assert_nil(port.batches[1].source)
		port.set_many = nil
		helpers.assert_eq(profiles.set("num_predictions", 5, nil, admitted), false)
	end)

	it("leaves a cache replaced or changed during the write alone", {}, function(profiles, port)
		local values = { num_predictions = 2 }
		port.during_write = function() profiles.restore_configuration({ values = values }) end
		helpers.assert_eq(profiles.set("num_predictions", 4), true)
		helpers.assert_eq(values, { num_predictions = 2 })
		port.during_write = function() values.num_predictions = 7 end
		helpers.assert_eq(profiles.set("num_predictions", 4), true)
		helpers.assert_eq(profiles.get("num_predictions"), 7)
	end)
end)

helpers.describe("profile settings: notified preset writes", function()
	it("stores only the prediction count with a notice", {}, function(profiles, port)
		helpers.assert_eq({ profiles.set_with_notice("active", "raw") }, { false, false })
		helpers.assert_eq(#port.batches, 0)
		helpers.assert_eq({ profiles.set_with_notice("num_predictions", 4) }, { true, false })
		helpers.assert_eq(port.batches[1].values, { [COUNT] = 4 })
		port.notify = true
		helpers.assert_eq({ profiles.set_with_notice("num_predictions", 5) }, { true, true })
	end)

	it("carries source, admission and receipt for an admitted preset", {}, function(profiles, port)
		local expected = port.source()
		local committed, reason, noticed = profiles.set_with_reason_notice("num_predictions", 4, expected, admitted)
		helpers.assert_eq(committed, true)
		helpers.assert_nil(reason)
		helpers.assert_eq(noticed, false)
		helpers.assert_true(port.batches[1].source == expected)
		helpers.assert_true(port.batches[1].admission == admitted)
		helpers.assert_true(port.notice.admit == admitted)
		port.notify = true
		local _, _, again = profiles.set_with_reason_notice("num_predictions", 5, port.source(), admitted)
		helpers.assert_eq(again, true)
	end)

	it("names invalid and unconfirmed refusals", {}, function(profiles, port)
		helpers.assert_eq({ profiles.set_with_reason_notice("active", "raw") }, { false, "invalid", false })
		helpers.assert_eq({ profiles.set_with_reason_notice("num_predictions", 11) }, { false, "invalid", false })
		port.accept = false
		helpers.assert_eq({ profiles.set_with_reason_notice("num_predictions", 4) }, { false, "unconfirmed", false })
		port.notify = true
		helpers.assert_eq({ profiles.set_with_reason_notice("num_predictions", 4) }, { false, "unconfirmed", true })
	end)

	it("drops the cache instead of publishing when the guard says no", { stored = { [COUNT] = 2 } },
		function(profiles, port)
			profiles.get("num_predictions")
			helpers.assert_eq(profiles.set_with_reason_notice("num_predictions", 4, nil, nil, refused), true)
			port.stored[COUNT] = 7
			helpers.assert_eq(profiles.get("num_predictions"), 7)
		end)
end)

local BIG, SMALL = "x:70b", "x:0.5b"

helpers.describe("profile settings: model-driven selection", function()
	it("follows the model only while automatic selection is on", { stored = { [ACTIVE] = "raw" } },
		function(profiles, port)
			helpers.assert_eq(profiles.effective_profile(BIG), "batch_advanced")
			helpers.assert_eq(profiles.resolve(BIG).id, "batch_advanced")
			port.stored[AUTO] = false
			profiles._reset()
			helpers.assert_eq(profiles.effective_profile(BIG), "raw")
			helpers.assert_eq(profiles.resolve(BIG).id, "raw")
		end)

	it("keeps the chosen profile when the recommended one does not exist", { stored = { [ACTIVE] = "raw" } },
		function(profiles)
			local model = require("ai.engine.local_servers.model_profile")
			local original = model.recommend
			model.recommend = function() return "gone" end
			local ok, effective = pcall(profiles.effective_profile, "x")
			model.recommend = original
			helpers.assert_true(ok, tostring(effective))
			helpers.assert_eq(effective, "raw")
		end)

	it("turns automatic selection off with a diverging manual choice", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("active", "raw", SMALL, admitted), true)
		helpers.assert_eq(port.batches[1].values, { [ACTIVE] = "raw", [AUTO] = false })
		helpers.assert_true(port.batches[1].admission == admitted)
		helpers.assert_eq(profiles.get("active"), "raw")
		helpers.assert_eq(profiles.get("auto_profile_for_model"), false)
	end)

	it("keeps automatic selection when the choice is the recommended one", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("active", "basic", SMALL), true)
		helpers.assert_eq(#port.batches, 0)
		helpers.assert_eq(port.writes, { { ACTIVE, "basic" } })
		helpers.assert_eq(profiles.get("auto_profile_for_model"), true)
	end)

	it("changes nothing when the atomic choice is refused", {}, function(profiles, port)
		port.accept = false
		helpers.assert_eq(profiles.set("active", "raw", SMALL), false)
		helpers.assert_eq(profiles.get("active"), "basic")
		helpers.assert_eq(profiles.get("auto_profile_for_model"), true)
		port.set_many = nil
		helpers.assert_eq(profiles.set("active", "raw", SMALL), false)
	end)

	it("refuses the atomic choice once storage is gone", {}, function(profiles, port)
		profiles.list_user()
		helpers.assert_eq(profiles.get("auto_profile_for_model"), true)
		package.loaded["ai.engine.preferences"] = nil
		package.preload["ai.engine.preferences"] = function() error("no storage") end
		helpers.assert_eq(profiles.set("active", "raw", SMALL), false)
		helpers.assert_eq(#port.batches, 0)
	end)
end)
