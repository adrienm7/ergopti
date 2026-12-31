--- tests/unit/onboarding/test_import_request.lua

--- The wizard's « import from another application » answer across the restart.
local helpers = require("tests.helpers")

helpers.describe("onboarding.engine.import_request", function()
	require("tests.lua.onboarding.import_request_contract")(helpers)

	--- Finishes the wizard with an import answer over a recorded store.
	local function finish(import_now, options)
		local with_finish = require("tests.support.onboarding.finish_fixture").with_finish
		local stored, opts = {}, options or {}
		opts.answers = { locale = "en", import_now = import_now, widgets_now = opts.widgets_now == true, config_dir = "",
			operations = { { path = "gestures.enabled", value = false } } }
		local saved = package.loaded["core.fs.adapters.storage"]
		package.loaded["core.fs.adapters.storage"] = {
			set = function(key, value) stored[key] = value; return true end,
			has = function(key) return stored[key] ~= nil end,
			delete = function(key) stored[key] = nil; return true end,
		}
		local deferred, alerts
		local ok, detail = pcall(with_finish, opts, function(state) deferred, alerts = state.deferred, #state.alerts end)
		package.loaded["core.fs.adapters.storage"] = saved
		if not ok then error(detail, 0) end
		return stored[require("onboarding.engine.import_request").STORAGE_KEY], deferred, alerts,
			stored[require("onboarding.engine.widgets_request").STORAGE_KEY]
	end

	helpers.it("(onboarding-import) a saved setup leaves the request for the reloaded driver", function()
		local requested, deferred = finish(true)
		helpers.assert_eq(requested, true)
		helpers.assert_eq(deferred, 1, "the reload that applies the answers is scheduled")
		helpers.assert_eq((finish(false)), nil)
	end)

	helpers.it("(onboarding-widgets) a saved setup leaves the gallery for the reloaded driver", function()
		local import, _, _, gallery = finish(false, { widgets_now = true })
		helpers.assert_eq({ import == nil, gallery }, { true, true })
		helpers.assert_nil((select(4, finish(true))))
		helpers.assert_nil((select(4, finish(false, { widgets_now = true, write = "false" }))), "a refused setup asks for nothing")
	end)

	helpers.it("(onboarding-import) a refused setup asks for nothing", function()
		local requested, deferred, alerts = finish(true, { write = "false" })
		helpers.assert_eq({ requested == nil, deferred, alerts }, { true, 0, 1 })
		local unclear
		unclear, deferred, alerts = finish("true")
		helpers.assert_eq({ unclear == nil, deferred, alerts }, { true, 0, 1 }, "an unclear answer refuses the payload")
	end)
end)
