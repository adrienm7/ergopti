--- tests/unit/dictionary/test_dictionary_layer_watcher_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — One Application Watcher
--- DESCRIPTION:
--- A watcher that refuses to stop stays the layer's only one: switching the
--- layer on again must not subscribe a second one beside it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")

helpers.describe("dictionary layer application watcher (macOS)", function()
	helpers.it("never subscribes beside a watcher that refused to stop", function()
		local layer, world = Fixture.started({ autocorrect = true })
		local subscriptions, watch = 0, world.deps.front.watch
		world.deps.front.watch = function(callback)
			subscriptions = subscriptions + 1
			return watch(callback)
		end
		world.watcher.stop = function() error("stop refused", 0) end
		helpers.assert_eq(layer.publish({ autocorrect = false }), false, "the refused stop is reported")
		helpers.assert_eq(layer.is_started(), false)
		helpers.assert_eq(layer.publish({ autocorrect = true }), true)
		world.timers[#world.timers].fire()
		helpers.assert_eq(layer.is_started(), true)
		helpers.assert_eq(subscriptions, 0, "the watcher that is still running is kept")
		world.activate("com.apple.Terminal", "Terminal")
		local answer, reason = layer.correction_for("tres", true, " ")
		helpers.assert_eq(answer, nil)
		helpers.assert_eq(reason, "excluded_application", "it still follows the application in front")
	end)
end)
