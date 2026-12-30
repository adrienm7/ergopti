--- tests/support/ai/agt_screen_fixture.lua

--- ==============================================================================
--- MODULE: Screen Answer Port Fixture
--- DESCRIPTION:
--- Loads ai/engine/prediction/screen_answer.lua with the real shared vision
--- logic over faked ports: the prediction engine and its answer revision, the
--- screen capture, the local and remote vision backends, the missing-model
--- offer, the pointer's screen, the tooltip and, when a test overrides it,
--- vision.json.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.agt_selection_ports_fixture")

local M = {}

local MODULES = {
	"ai.engine.prediction.screen_answer", "ai.engine.prediction.engine", "shortcuts.adapters.mouse_control",
	"shortcuts.engine.actions.screenshot_save", "ai.engine.api.ollama", "ai.engine.api.remote",
	"ai.engine.api.thinking_families", "ai.engine.ollama.local_model_offer", "ai.engine.settings.profiles",
	"shortcuts.engine.script_control", "core.ui.ui.tooltip", "core.logger.engine.logger",
	"core.fs.adapters.file_system", "core.fs.engine.paths",
}

M.CONFIG_PATH = "ai/data/vision.json"

--- @return string text The shipped vision.json.
function M.real_config()
	local handle = assert(io.open(helpers.shared(M.CONFIG_PATH), "r"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Installs the prediction engine: every surface opened or closed moves its revision.
local function engine_port(world)
	world.engine = {
		admit_answer_request = function(label)
			world.labels[#world.labels + 1] = label
			if world.on_admit then world.on_admit(#world.labels) end
			return world.admitted
		end,
		current_request_revision = function() return world.revision end,
		get_llm_enabled = function() return world.enabled end,
		open_answer_surface = function(label)
			world.opened, world.open_label = world.opened + 1, label
			if not world.can_open then return nil end
			world.revision = world.revision + 1
			local session = world.revision
			if world.on_open then world.on_open() end
			return session
		end,
		close_answer_surface = function(session)
			world.closed[#world.closed + 1] = session
			if world.close_refused then return nil end
			world.revision = world.revision + 1
			local revision = world.revision
			if world.on_close then world.on_close() end
			return revision
		end,
		show_answers = function(session, answers, expected)
			local copy = {}
			for index, answer in ipairs(answers) do copy[index] = answer end
			world.shows[#world.shows + 1] = { session = session, answers = copy, expected = expected }
			return world.show_result
		end,
		request_chat_answer = function(label, system, user, max_tokens, on_raw, on_fail, check)
			world.chats[#world.chats + 1] = {
				label = label, system = system, user = user, max_tokens = max_tokens,
				on_raw = on_raw, on_fail = on_fail, check = check,
			}
			return world.chat_sent
		end,
	}
	package.loaded["ai.engine.prediction.engine"] = world.engine
end

--- Installs the capture, the vision backends and the missing-model offer.
local function vision_ports(world)
	world.capture = {
		capture_image = function(flags, parent, max_edge, done)
			world.captures[#world.captures + 1] = { flags = flags, parent = parent, max_edge = max_edge, done = done }
			return world.capture_accepted
		end,
	}
	world.ollama = {
		MODEL_MISSING = "model_missing",
		request_vision = function(body, on_text, on_fail, check)
			world.vision[#world.vision + 1] = {
				kind = "local", body = body, on_text = on_text, on_fail = on_fail, check = check,
			}
		end,
	}
	world.remote = {
		vision_provider_status = function(provider)
			world.asked_provider = provider
			return world.provider_ready, "no_key"
		end,
		provider_format = function() return "openai" end,
		request_vision = function(provider, model, body, on_text, on_fail, check)
			world.vision[#world.vision + 1] = {
				kind = "remote", provider = provider, model = model, body = body,
				on_text = on_text, on_fail = on_fail, check = check,
			}
		end,
	}
	world.thinking = { ollama_think = function(model) return "think:" .. model end }
	package.loaded["shortcuts.engine.actions.screenshot_save"] = world.capture
	package.loaded["ai.engine.api.ollama"] = world.ollama
	package.loaded["ai.engine.api.remote"] = world.remote
	package.loaded["ai.engine.api.thinking_families"] = world.thinking
	package.loaded["ai.engine.ollama.local_model_offer"] = {
		is_missing = function(reason) return reason == "model_missing" end,
		offer = function(model, context) world.offers[#world.offers + 1] = { model = model, context = context } end,
	}
end

--- Installs the interface language, the pointer's screen and vision.json.
local function desktop_ports(world)
	package.loaded["ai.engine.settings.profiles"] = {
		prompt_language = function()
			if world.on_language then world.on_language() end
			return world.language
		end,
	}
	package.loaded["shortcuts.adapters.mouse_control"] = {
		screen_frame_under_cursor = function() return world.frame end,
	}
	-- The i18n catalogue resolves its own files through the real resolver
	package.loaded["core.fs.engine.paths"] = setmetatable({
		shared_llm_path = function(name) return "ai/data/" .. name end,
	}, { __index = require("core.fs.engine.paths") })
	package.loaded["core.fs.adapters.file_system"] = {
		read = function()
			world.file_reads = world.file_reads + 1
			if world.config_text == false then return nil end
			return world.config_text or M.real_config()
		end,
	}
end

--- Loads the module over fakes.
--- @param scenario function Receives (Screen, world).
function M.with(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = {
			revision = 10, enabled = true, admitted = true, language = "Français",
			captures = {}, vision = {}, chats = {}, shows = {}, opened = 0, closed = {},
			labels = {}, offers = {}, file_reads = 0, config_text = nil, capture_accepted = true,
			chat_sent = true, show_result = true, can_open = true, provider_ready = true,
			frame = { x = 1.9, y = 2.5, w = 1440.7, h = 900 },
		}
		Ports.notices(world)
		engine_port(world)
		vision_ports(world)
		desktop_ports(world)
		world.screen = require("ai.engine.prediction.screen_answer")
		scenario(world.screen, world)
	end)
end

--- Triggers a screen reading.
--- @param world table
--- @param value string|nil Binding parameter.
--- @param answers string|nil Answer set.
--- @return boolean started
function M.run(world, value, answers)
	local Screen = world.screen
	return Screen.run(value or "local", Screen.MODE_REGION, "tap_5", answers or Screen.ANSWERS_SCREEN)
end

--- Triggers a reading and delivers the screenshot.
function M.captured(world, value, answers)
	helpers.assert_eq(M.run(world, value, answers), true)
	world.captures[#world.captures].done("image", "PNGBASE64")
end

--- Drives a reading up to the first answer request.
function M.transcribed(world, value, answers)
	M.captured(world, value, answers)
	world.vision[#world.vision].on_text("SCREEN: private words")
end

M.logged, M.text_of = Ports.logged, Ports.text_of

return M
