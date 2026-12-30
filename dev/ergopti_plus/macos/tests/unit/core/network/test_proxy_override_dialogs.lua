--- tests/unit/core/network/test_proxy_override_dialogs.lua

--- ==============================================================================
--- MODULE: Proxy Override Row Dialogs (macOS)
--- DESCRIPTION:
--- Runs the Debug menu row over the real shared edit flow and the real proxy
--- declaration, with this driver's dialogs and settings store doubled at their
--- boundary. The shared contract proves the flow; this proves that macOS hands
--- it the right store, buttons and alerts, and that Cancel saves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Override = require("core.network.engine.proxy_override")

local MODULE = "core.network.proxy_override"
local OK, CANCEL = "[common.ok]", "[common.cancel]"
local TITLE = "[proxy_override.title]"

--- The interpreter of the declaration the driver ships.
local function real_setting()
	local file = assert(io.open(helpers.shared("core/network/data/proxy_override.json"), "rb"))
	local text = file:read("*a")
	file:close()
	return assert(Override.new(Json.decode(text)))
end

--- Runs the row once.
--- @param world table { stored, button, typed, set_answer, setting, setting_error }.
--- @return table world With result, prompts, alerts, writes, reads and logs filled in.
local function run(world)
	world.prompts, world.alerts, world.writes, world.reads, world.logs = {}, {}, {}, {}, {}
	helpers.with_fresh_modules({ MODULE, "core.ui.engine.dialog_util", "core.i18n.engine.i18n",
		"core.logger.engine.logger", "core.fs.adapters.storage", "ai.engine.api.network_env" }, function()
		package.loaded["core.ui.engine.dialog_util"] = {
			text_prompt = function(...)
				world.prompts[#world.prompts + 1] = table.pack(...)
				return world.button, world.typed
			end,
			block_alert = function(...) world.alerts[#world.alerts + 1] = table.pack(...) end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "[" .. key .. "]" end }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.storage"] = {
			get = function(...) world.reads[#world.reads + 1] = table.pack(...); return world.stored end,
			set = function(...) world.writes[#world.writes + 1] = table.pack(...); return world.set_answer end,
		}
		package.loaded["ai.engine.api.network_env"] = {
			proxy_override_setting = function() return world.setting, world.setting_error end,
		}
		world.result = table.pack(require(MODULE).run())
	end)
	return world
end

helpers.describe("proxy_override row: the prompt", function()
	for _, case in ipairs({
		{ "nothing stored", nil, "" },
		{ "a stored relay", "http://proxy.test:8080", "http://proxy.test:8080" },
	}) do
		helpers.it("opens on " .. case[1], function()
			local setting = real_setting()
			local world = run({ setting = setting, stored = case[2], button = CANCEL, typed = "direct", set_answer = true })
			helpers.assert_eq(world.reads, { { setting.storage_key, nil, n = 2 } })
			helpers.assert_eq(world.prompts, { { TITLE, "[proxy_override.prompt]", case[3], OK, CANCEL, n = 5 } })
			-- Cancel wins over the text left in the field
			helpers.assert_eq(world.result, { false, n = 1 })
			helpers.assert_eq({ world.writes, world.alerts, world.logs }, { {}, {}, {} })
		end)
	end
end)

helpers.describe("proxy_override row: the answer", function()
	for _, case in ipairs({
		{ typed = "", stored = "", said = "saved_automatic", mode = "automatic" },
		{ typed = " Direct ", stored = "direct", said = "saved_direct", mode = "direct" },
		{ typed = "http://proxy.test:8080", stored = "http://proxy.test:8080", said = "saved_relay", mode = "relay" },
	}) do
		helpers.it("saves the " .. case.mode .. " mode and says so", function()
			local setting = real_setting()
			local world = run({ setting = setting, button = OK, typed = case.typed, set_answer = true })
			helpers.assert_eq(world.result, { true, n = 1 })
			helpers.assert_eq(world.writes, { { setting.storage_key, case.stored, n = 2 } })
			helpers.assert_eq(world.alerts, { { TITLE, "[proxy_override." .. case.said .. "]", OK, n = 3 } })
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq({ world.logs[1].level, world.logs[1].tag }, { "info", MODULE })
			helpers.assert_contains(world.logs[1].text, case.mode)
			helpers.assert_eq(world.logs[1].text:find("proxy.test", 1, true), nil, "a relay is never logged")
		end)
	end

	helpers.it("refuses a value that names no relay with a critical alert", function()
		local world = run({ setting = real_setting(), button = OK, typed = "not a relay", set_answer = true })
		helpers.assert_eq(world.result, { false, n = 1 })
		helpers.assert_eq(world.writes, {})
		helpers.assert_eq(world.alerts, { { TITLE, "[proxy_override.invalid]", OK, nil, "critical", n = 5 } })
		helpers.assert_eq({ #world.logs, world.logs[1].level }, { 1, "warn" })
	end)

	helpers.it("says that a refused write saved nothing", function()
		local world = run({ setting = real_setting(), button = OK, typed = "direct", set_answer = false })
		helpers.assert_eq(world.result, { false, n = 1 })
		helpers.assert_eq(world.alerts, { { TITLE, "[proxy_override.not_saved]", OK, nil, "critical", n = 5 } })
		helpers.assert_eq({ #world.logs, world.logs[1].level }, { 1, "error" })
	end)

	helpers.it("opens nothing without a usable declaration", function()
		local world = run({ setting = nil, setting_error = "declaration is broken", button = OK, typed = "", set_answer = true })
		helpers.assert_eq(world.result, { false, n = 1 })
		helpers.assert_eq({ world.prompts, world.reads, world.writes, world.alerts }, { {}, {}, {}, {} })
		helpers.assert_eq({ #world.logs, world.logs[1].level, world.logs[1].tag }, { 1, "error", MODULE })
		helpers.assert_contains(world.logs[1].text, "declaration is broken")
	end)
end)

return true
