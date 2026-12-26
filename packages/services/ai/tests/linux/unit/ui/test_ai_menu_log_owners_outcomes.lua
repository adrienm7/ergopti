--- tests/unit/ai/ui/test_ai_menu_log_owners_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Refusals Name Their Module
--- DESCRIPTION:
--- The line a refusing AI surface writes is filed under its own module, the tag
--- a log is filtered by.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.shim"

--- Loads `module` afresh over `fakes` with a logger recording tags, then restores.
local function with_module(module, fakes, body)
	local tags, saved, preload = {}, {}, {}
	local names = { module, LOGGER }
	for name in pairs(fakes) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name], preload[name] = package.loaded[name], package.preload[name] end
	local record = function(tag) tags[#tags + 1] = tag end
	package.loaded[LOGGER] = { warn = record, error = record, info = function() end, debug = function() end }
	for name, fake in pairs(fakes) do
		package.loaded[name] = nil
		if type(fake) == "function" then package.preload[name] = fake else package.loaded[name] = fake end
	end
	package.loaded[module] = nil
	local ok, err = pcall(function() body(require(module), tags) end)
	for _, name in ipairs(names) do package.loaded[name], package.preload[name] = saved[name], preload[name] end
	assert(ok, err)
end

helpers.describe("AI refusals (linux): the module a log line is filed under", function()
	helpers.it("files an unconfirmed retry under the enable refusal", function()
		with_module("ai.ui.enable_refusal", { ["core.ui.ui.modal"] = { run = function() return false end } },
			function(refusal, tags)
				helpers.assert_eq(refusal.show("http://127.0.0.1:11434"), false)
				helpers.assert_eq(tags, { "ai.ui.enable_refusal" })
			end)
	end)

	helpers.it("files a refused settings click under the configuration guard", function()
		local shared = {
			reason_key = function() return "menu.reason" end,
			protect = function(_, _, dialect) dialect.refused("newer") end,
		}
		with_module("ai.ui.menu.config_guard", { ["ai.engine.policy.config_guard"] = shared },
			function(guard, tags)
				guard.protect({})
				helpers.assert_eq(tags, { "ai.ui.menu.config_guard" })
			end)
	end)

	helpers.it("files a missing renderer under the agent submenu", function()
		with_module("ai.ui.menu.agent", { ["menu.engine.manifest_menu"] = function() error("absent in this case") end },
			function(menu, tags)
				helpers.assert_nil(menu.build({}))
				helpers.assert_eq(tags, { "ai.ui.menu.agent" })
			end)
	end)
end)
