--- tests/support/settings/preferences/program_binding_fixture.lua

--- ==============================================================================
--- MODULE: Program Binding Transaction Fixture
--- DESCRIPTION:
--- In-memory native ports for the binding transaction: the gesture manager's
--- parameter lease, one provider's assignment lease and a conditional file
--- store. The transaction, its writer and its TOML codec are the real ones.
---
--- FEATURES & RATIONALE:
--- 1. Leases Behave: as the real modules do, a snapshot or an application under
---    a foreign token answers nil or false, and state crosses the port as copies.
--- 2. One Interception Point: `on[name]` receives the real step and its
---    arguments, so a scenario refuses, raises or interferes at one exact call.
--- 3. One Journal: every native step in order, so an operation that is skipped,
---    repeated or moved is visible.
--- ==============================================================================

local M = {}
local Doubles = require("tests.support.settings.module_doubles")
local Ports = require("tests.support.settings.preferences.program_binding_ports")

M.PATH, M.BACKUP = Ports.PATH, Ports.BACKUP
M.MODULE = "settings.engine.preferences.program_binding_transaction"
local PROVIDERS = {
	keyboard__ = "shortcuts.engine.keyboard_shortcuts",
	tap_key__ = "shortcuts.engine.tap_keys",
	script__ = "shortcuts.engine.script_chords",
}

--- Publishes named native steps into the scenario's journal.
--- @param world table Scenario.
--- @return function step (name, action) -> instrumented action.
local function stepper(world)
	return function(name, action)
		return function(...)
			world.journal[#world.journal + 1] = name
			if world.on[name] then return world.on[name](action, ...) end
			return action(...)
		end
	end
end

--- Installs the owner factory and the scenario's readers.
--- @param world table Scenario.
--- @param parameters table The manager double.
--- @param files table The adapter double.
local function install_readers(world, parameters, files)
	--- Builds one owner; `overrides` replace its options.
	function world.create(binding, overrides)
		local built = { path = M.PATH, backup_path = M.BACKUP, binding = binding, scalar = "next", parameters = parameters,
			files = files, is_paused = function() return world.paused end }
		for key, value in pairs(overrides or {}) do built[key] = value end
		return world.module.new(built)
	end
	--- The decoded file.
	function world.document() return require("core.text.engine.toml_codec").decode(world.disk[M.PATH]) end
	--- Clears the journal and returns what it held.
	function world.take()
		local taken = world.journal
		world.journal = {}
		return taken
	end
end

--- Runs body over fresh ports.
--- @param options table prefix of the provider under test, explicit (its
---   snapshots carry explicit assignments), no_clicks, source (config bytes).
--- @param body function Receives the scenario table.
function M.run(options, body)
	local world = { journal = {}, on = {}, disk = { [M.PATH] = options.source }, paused = false, logger = Doubles.logger() }
	local step = stepper(world)
	local parameters, parameters_leased = Ports.install_parameters(world, step, options)
	local provider, provider_leased = Ports.install_provider(world, step, options)
	--- Whether either side still holds a lease.
	function world.leased() return parameters_leased() or provider_leased() end
	local files = Ports.install_files(world, step)
	install_readers(world, parameters, files)

	local doubles = { ["core.logger.engine.shim"] = world.logger, [M.MODULE] = false,
		["gestures.engine.manager"] = parameters, ["core.fs.adapters.file_system"] = files,
		["settings.engine.paths"] = { config = function(name) return "/virtual/" .. name end } }
	for prefix, module in pairs(PROVIDERS) do
		-- Only the family under test has a provider; asking another one is an error.
		doubles[module] = prefix == options.prefix and provider or Doubles.unavailable()
	end
	Doubles.with(doubles, function()
		world.module = require(M.MODULE)
		body(world)
	end)
end

return M
