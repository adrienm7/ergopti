--- tests/unit/ai/ui/menu/panels/test_local_server_vanished.lua

--- ==============================================================================
--- MODULE: Local Server Fix For A Vanished Server
--- DESCRIPTION:
--- A failed request of a server with no target left still posts its notice,
--- under the panel's own component, and its click only expires.
--- ==============================================================================

local helpers = require("tests.helpers")
local lib = require("tests.support.ai.ui.local_server_world")

helpers.describe("Local server fix for a vanished server", function()
	helpers.it("offers a click that expires, reported by the panel", function()
		lib.run(function(w)
			w.rows()
			local tags = {}
			local logger = package.loaded["core.logger.engine.logger"]
			logger.warn = function(tag) tags[#tags + 1] = tag end
			w.targets.lm = nil
			w.handler("lm", "needs_key", {})
			local notice = w.notices[#w.notices]
			helpers.assert_true(notice ~= nil and notice.on_click ~= nil)
			tags = {}
			helpers.assert_eq(notice.on_click(), false)
			helpers.assert_eq(tags, { "menu_llm.local_servers" })
		end)
	end)
end)
