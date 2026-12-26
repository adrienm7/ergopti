--- _shared/tests/lua/layouts/manager/manager_bridge_world.lua

--- ==============================================================================
--- MODULE: Layout Manager Bridge World
--- DESCRIPTION:
--- The host the manager_bridge contracts give the shared controller: a registry
--- and the window's collaborators that record what they were asked, in order, and
--- hold their completion until the test calls it, as a slow native task does.
---
--- FEATURES & RATIONALE:
--- 1. One ordered record of calls and pushes: a state pushed before the
---    operation started, or a reload asked twice, changes the record.
--- 2. A host may lack any collaborator: options.without names them, so each
---    refusal is tested with everything else present.
--- ==============================================================================

local M = {}

-- What a registry client offers (layouts/engine/registry and engine/composer).
local REGISTRY = { "refresh", "install", "uninstall", "select", "install_system", "add_source", "composer_open",
	"composer_save", "composer_emulate", "source_open", "source_save", "source_saved", "source_export", "source_export_step",
	"studio_list", "studio_save", "studio_remove", "studio_corpus", "studio_profile_load", "studio_profile_save",
	"studio_workspace_load", "studio_workspace_save", "studio_setup_stub" }

-- What a driver's window gives the controller beside the registry.
local HOST = { "layout_changed", "reload_extensions", "emulate", "pick_source", "apply_nav", "read_keystats",
	"read_hotstrings", "read_corpus_text", "run_script", "open_editor_window", "take_nav", "take_tab", "open_url",
	"close" }

--- A layout registry snapshot: ergol is installed and listed, addon ships an
--- extension, gone is installed but no longer listed.
--- @return table snapshot
function M.snapshot()
	return {
		platform = "linux",
		index = { layouts = {
			"stray",
			{ id = "ergol", homepage = "https://ergol.org/a" },
			{ id = "addon", extension = { version = "1" } },
			{ id = "plain_http", homepage = "http://example.org" },
		} },
		installed = {
			ergol = { id = "ergol" },
			gone = { id = "gone", homepage = "https://gone.example", extension = { version = "1" } },
		},
		capabilities = {
			install_system = { scope = "listed", ids = { "ergol", "gone" } },
			add_source = { scope = "all" },
		},
	}
end

--- A collaborator that records its call and keeps its completion.
--- @param record table
--- @param name string
--- @return function
local function recorder(record, name)
	return function(...)
		local arguments = { ... }
		local count = select("#", ...)
		if type(arguments[count]) == "function" then
			record.done[name] = arguments[count]
			arguments[count] = nil
		end
		record.events[#record.events + 1] = { name, arguments[1], arguments[2] }
		local answer = record.returns[name]
		if type(answer) == "function" then return answer(...) end
		return answer
	end
end

--- Builds a host and its controller.
--- @param options table|nil { editor_window, without = { name... }, snapshot }
--- @return table world { controller, deps, events, levels, done, returns, state,
---   send(message), take() }
function M.new(options)
	options = options or {}
	local world = { events = {}, levels = {}, done = {}, returns = {} }
	local missing = {}
	for _, name in ipairs(options.without or {}) do missing[name] = true end
	local registry, deps = {}, {}
	for _, name in ipairs(REGISTRY) do
		if not missing[name] then registry[name] = recorder(world, name) end
	end
	for _, name in ipairs(HOST) do
		if not missing[name] then deps[name] = recorder(world, name) end
	end
	world.snapshot = options.snapshot or M.snapshot()
	registry.snapshot = function() return world.snapshot end
	deps.registry = registry
	deps.editor_window = options.editor_window
	deps.strings = function() return { title = "Titre" } end
	deps.log = function(level) world.levels[#world.levels + 1] = level end
	-- A state is long and has its own tests: the record keeps its last result.
	deps.push = function(name, payload)
		if name == "updateState" then
			world.state = payload
			world.events[#world.events + 1] = { "updateState", payload.result }
		else
			world.events[#world.events + 1] = { name, payload }
		end
		return world.returns.push
	end
	world.deps = deps
	world.controller = require("layouts.engine.manager_bridge").new(deps)

	--- Sends one page message and returns whether the controller took it.
	function world.send(message) return world.controller.on_message(message) end

	--- The calls and pushes since the last take, in order.
	function world.take()
		local events = world.events
		world.events = {}
		return events
	end
	return world
end

--- Asserts a message is refused: nothing called, nothing pushed, one warning.
--- @param helpers table The driver's test helpers.
--- @param world table
--- @param message any
--- @param why string
function M.assert_refused(helpers, world, message, why)
	world.take()
	world.levels = {}
	helpers.assert_eq(world.send(message), false, why)
	helpers.assert_eq(world.take(), {}, why)
	helpers.assert_eq(world.levels, { "warn" }, why)
end

--- Asserts a message is taken, and what the host then did, in order.
--- @param helpers table The driver's test helpers.
--- @param world table
--- @param message table
--- @param events table
function M.assert_taken(helpers, world, message, events)
	world.take()
	helpers.assert_eq(world.send(message), true, tostring(message.action))
	helpers.assert_eq(world.take(), events, tostring(message.action))
end

--- Completes a held operation and asserts what the host then did, in order.
--- @param helpers table The driver's test helpers.
--- @param world table
--- @param name string The operation's name.
--- @param answer table The arguments of its completion, with n when one is nil.
--- @param events table
function M.assert_completed(helpers, world, name, answer, events)
	world.take()
	world.done[name]((table.unpack or unpack)(answer, 1, answer.n or #answer))
	helpers.assert_eq(world.take(), events, name)
end

return M
