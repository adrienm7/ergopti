--- tests/support/ai/agt_translation_fixture.lua

--- ==============================================================================
--- MODULE: Selection Translation Port Fixture
--- DESCRIPTION:
--- Loads ai/engine/prediction/selection_translation.lua with the real shared
--- translation logic and publication receipt over faked ports: the prediction
--- engine, the text actions, the focused window and native destination, the
--- tooltip, the interface language, the AI switch and, when a test overrides
--- them, the shared JSON files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.agt_selection_ports_fixture")

local M = {}

local MODULES = {
	"ai.engine.prediction.selection_translation", "ai.engine.prediction.selection_publication",
	"ai.engine.prediction.engine", "shortcuts.engine.actions.text", "shortcuts.engine.ai_actions",
	"platform.focus.window_info", "hotstrings.engine.expander.utils", "core.ui.ui.tooltip",
	"core.logger.engine.logger", "core.fs.adapters.file_system", "core.fs.engine.paths",
	"ai.engine.settings.profiles",
}

M.FILES = {
	config = "ai/data/translate.json",
	names = "core/i18n/data/locale_names.json",
	order = "core/i18n/data/locale_order.json",
}

--- Reads a shared file of the tree.
--- @param relative string
--- @return string text
function M.real(relative)
	local handle = assert(io.open(helpers.shared(relative), "r"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Installs the prediction engine's answer surface and admission.
local function engine_port(world)
	world.engine = {
		admit_answer_request = function(label)
			world.labels[#world.labels + 1] = label
			return world.admitted
		end,
		selection_action_excluded = function() return world.excluded end,
		current_request_revision = function() return world.revision end,
		get_llm_enabled = function() return world.enabled end,
		open_answer_surface = function()
			if world.on_open then world.on_open() end
			return world.session
		end,
		close_answer_surface = function(session) world.closed[#world.closed + 1] = session end,
		request_chat_answer = function(label, system, user, max_tokens, on_raw, on_fail, check)
			world.requests[#world.requests + 1] = {
				label = label, system = system, user = user, max_tokens = max_tokens,
				on_raw = on_raw, on_fail = on_fail, check = check,
			}
			return world.sent
		end,
		show_answers = function(session, answers, expected, on_accept)
			world.shown[#world.shown + 1] = {
				session = session, answers = answers, expected = expected, accept = on_accept,
			}
			return world.answers_shown
		end,
	}
	package.loaded["ai.engine.prediction.engine"] = world.engine
end

--- Installs the AI switch, the interface language and the shared files.
local function settings_ports(world)
	package.loaded["shortcuts.engine.ai_actions"] = {
		subscribe = function(name, listener) world.listeners[name] = listener end,
		off = function() return world.off end,
	}
	package.loaded["ai.engine.settings.profiles"] = { prompt_language = function() return world.ui end }
	package.loaded["core.fs.engine.paths"] = {
		shared_llm_path = function(name) return "ai/data/" .. name end,
		shared = function(relative) return relative end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		read = function(path)
			world.file_reads[#world.file_reads + 1] = path
			if world.files[path] ~= nil then return world.files[path] or nil end
			return M.real(path)
		end,
	}
end

--- Loads the module over fakes.
--- @param scenario function Receives (Translation, world).
function M.with(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = {
			revision = 4, enabled = true, admitted = true, excluded = false, ui = "fr", files = {},
			file_reads = {}, requests = {}, shown = {}, closed = {}, listeners = {}, labels = {},
			session = { id = "surface" }, answers_shown = true, sent = true, off = false,
		}
		Ports.notices(world)
		Ports.selection(world)
		engine_port(world)
		settings_ports(world)
		world.translation = require("ai.engine.prediction.selection_translation")
		scenario(world.translation, world)
	end)
end

--- Starts a translation and delivers the copied selection.
--- @param world table
--- @param selection string|nil
--- @param target string|nil
function M.selected(world, selection, target)
	helpers.assert_eq(world.translation.run(target or "en", "tap_4"), true)
	world.reads[#world.reads].on_selection(selection or "bonjour secret")
end

M.logged, M.text_of = Ports.logged, Ports.text_of

return M
