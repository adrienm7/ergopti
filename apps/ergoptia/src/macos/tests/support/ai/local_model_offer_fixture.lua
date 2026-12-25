--- tests/support/ai/local_model_offer_fixture.lua

--- ==============================================================================
--- MODULE: Local Model Offer Fixture
--- DESCRIPTION:
--- Loads ai/engine/ollama/local_model_offer.lua over recording stand-ins of its
--- ports: the local API (endpoint and service fence), the modal dialog, the
--- notification, the tooltip, the translations and the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = {}

--- Runs a scenario over a fresh offer owner.
--- @param scenario function Receives (Offer, world).
function Fixture.run(scenario)
	helpers.with_fresh_modules({ "ai.engine.ollama.local_model_offer", "ai.engine.api.ollama",
		"core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.dialog_util",
		"core.ui.engine.notifications", "core.ui.ui.tooltip" }, function()
		local world = { origin = "http://127.0.0.1:11435", logs = {}, dialogs = {}, notices = {}, tooltips = {},
			installs = {}, forgotten = 0, service_calls = 0, origin_reads = 0, choice = "menu.llm.btn_download",
			service_answer = function() return true end }

		local api = { MODEL_MISSING = "model_missing" }
		function api.get_base_url()
			world.origin_reads = world.origin_reads + 1
			if world.on_origin_read then world.on_origin_read() end
			return world.origin
		end
		function api.capture_service_owner()
			if world.on_capture then world.on_capture() end
			return function()
				world.service_calls = world.service_calls + 1
				return world.service_answer(world.service_calls)
			end
		end
		function api.forget_local_models()
			world.forgotten = world.forgotten + 1
			if world.on_forget then world.on_forget() end
		end
		world.api = api
		package.loaded["ai.engine.api.ollama"] = api

		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
			logger[level] = function(tag, template, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, value) return key .. ":" .. value end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.dialogs[#world.dialogs + 1] = { ... }
			if world.on_dialog then world.on_dialog() end
			return world.choice
		end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(title, body, level, on_click)
			world.notices[#world.notices + 1] = { title = title, body = body, level = level, on_click = on_click }
			if world.on_notify then world.on_notify(on_click) end
			if world.notify_raises then error("notification centre refused") end
			return not world.notify_refuses
		end }
		package.loaded["core.ui.ui.tooltip"] = { show = function(...)
			world.tooltips[#world.tooltips + 1] = { ... }
			return true
		end }

		local Offer = require("ai.engine.ollama.local_model_offer")
		world.installer = function(model, on_done, is_current)
			world.installs[#world.installs + 1] = { model = model, on_done = on_done, is_current = is_current }
			if world.on_install then return world.on_install(on_done) end
			return true
		end
		Offer.set_installer(world.installer)

		--- @return boolean found A log line of this level holding the needle.
		function world.logged(level, needle)
			for _, line in ipairs(world.logs) do
				if line.level == level and line.text:find(needle, 1, true) then return true end
			end
			return false
		end

		scenario(Offer, world)
	end)
end

return Fixture
