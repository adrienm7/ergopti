--- tests/support/ai/ui/menu/switch_cases.lua

--- ==============================================================================
--- MODULE: AI Switch Cases
--- DESCRIPTION:
--- The starting menu and the outcomes shared by the suites of the AI switch: a
--- switched-off menu built once, and what the driver shows when the switch was
--- refused, offered its fixes, published or taken back.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Builds a port answer that raises a plain message, without a source position.
--- @param message string
--- @return function
function M.raising(message)
	return function() error(message, 0) end
end

--- Runs a case over a switched-off menu, built once.
--- @param backend string
--- @param callback function Receives the world.
--- @param options table|nil Further with_root options, without a state.
function M.with_backend(backend, callback, options)
	options = options or {}
	options.state = { llm_backend = backend }
	with_root(options, function(world)
		world.build()
		world.forget()
		callback(world)
	end)
end

--- Asserts that nothing of the enable was published.
--- @param world table
function M.assert_off(world)
	helpers.assert_eq(world.state.llm_enabled, false)
	helpers.assert_eq(world.order({ "locks.apply_preference", "save_prefs", "models.check_requirements", "notify" }), {})
end

--- Asserts the one unconfirmed offer that a refused admission makes.
--- @param world table
--- @param reason string The logged reason.
function M.assert_offered(world, reason)
	M.assert_off(world)
	helpers.assert_eq(world.logged("warn"), { "AI remains disabled: " .. reason .. "." })
	helpers.assert_eq(world.count("unreachable.offer"), 1)
	local request = world.last("unreachable.offer")[1]
	helpers.assert_eq({ request.backend, request.automatic, request.unconfirmed }, { "ollama", false, true })
	helpers.assert_eq(world.idle(), true)
end

--- Asserts that the AI is on and that the user was told once.
--- @param world table
function M.assert_published(world)
	helpers.assert_eq(world.state.llm_enabled, true)
	helpers.assert_eq(world.calls("notify"), { { "notify.llm_enabled", "notify.llm_suggestions", n = 2 } })
	helpers.assert_eq(world.logged("error"), {})
end

return M
