--- tests/support/settings/preferences/program_binding_ports.lua

--- ==============================================================================
--- MODULE: Program Binding Native Ports
--- DESCRIPTION:
--- The three native sides of the binding transaction fixture: the gesture
--- manager's parameter lease, one provider's assignment lease and the
--- conditional file store.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")

local M = {}

M.PATH, M.BACKUP = "/virtual/config.toml", "/virtual/config.toml.bak"

--- Installs the gesture manager's side.
--- @param world table Scenario.
--- @param step function See stepper.
--- @param options table See M.run.
--- @return table parameters The manager double.
--- @return function leased Whether its lease is held.
function M.install_parameters(world, step, options)
	local parameters, holder = { DEFAULT_GESTURES = { tap_3 = "none", tap_4 = "none" } }, nil
	world.parameters = parameters
	world.values, world.actions = { tap_3__run_program = "prior" }, { tap_3 = "run_program", tap_4 = "none" }
	function parameters.get_action_parameter_spec(action)
		return (action == "run_program" or action == "send_text") and "text" or nil
	end
	function parameters.validate_action_parameter(_, value) return type(value) == "string" and value ~= "" end
	function parameters.action_parameter_update(binding, action, value)
		return { section = "gesture_parameters", key = binding .. "__" .. action, value = value }
	end
	parameters.acquire_parameter_configuration = step("acquire parameters", function(owner)
		if holder ~= nil then return false end
		holder = owner
		return true
	end)
	parameters.release_parameter_configuration = step("release parameters", function(owner)
		if holder ~= owner then return false end
		holder = nil
		return true
	end)
	function parameters.parameter_configuration_snapshot(owner)
		if world.on.values then return world.on.values(owner) end
		return holder == owner and TableUtil.deep_copy(world.values) or nil
	end
	function parameters.parameter_configuration_actions_snapshot(owner)
		if world.on.actions then return world.on.actions(owner) end
		return holder == owner and TableUtil.deep_copy(world.actions) or nil
	end
	parameters.apply_parameter_configuration = step("apply parameters", function(owner, state)
		if holder ~= owner then return false end
		world.values = TableUtil.deep_copy(state)
		return true
	end)
	parameters.apply_parameter_configuration_actions = step("apply actions", function(owner, state)
		if holder ~= owner then return false end
		world.actions = TableUtil.deep_copy(state)
		return true
	end)
	parameters.stop_programs = step("stop programs", function() return true end)
	parameters.set_program_paused = step("set paused", function(paused) world.published_pause = paused; return true end)
	if not options.no_clicks then
		parameters.capture_click_configuration = step("capture click", function(_, slot) world.click = { slot = slot }; return world.click end)
		parameters.seal_click_configuration = step("seal click", function(_, receipt) return receipt == world.click end)
		parameters.commit_click_configuration = step("commit click", function(_, receipt) world.click_committed = receipt == world.click end)
	end
	--- Takes the parameter lease away, as a release that then refused did.
	function world.drop_parameters() holder = nil end
	return parameters, function() return holder ~= nil end
end

--- Installs the provider's side.
--- @param world table Scenario.
--- @param step function See stepper.
--- @param options table See M.run.
--- @return table provider The provider double.
--- @return function leased Whether its lease is held.
function M.install_provider(world, step, options)
	local provider, provider_holder = {}, nil
	world.provider = provider
	world.assignments = { slot_a = "run_program", slot_b = "none" }
	world.explicit = options.explicit and { slot_b = "none" } or nil
	function provider.configuration_domain(binding)
		return binding:match("missing$") == nil and "domain" or nil
	end
	provider.acquire_configuration = step("acquire assignments", function(owner)
		if provider_holder ~= nil then return false end
		provider_holder = owner
		return true
	end)
	provider.release_configuration = step("release assignments", function(owner)
		if provider_holder ~= owner then return false end
		provider_holder = nil
		return true
	end)
	function provider.configuration_snapshot(owner)
		if world.on.assignments then return world.on.assignments(owner) end
		if provider_holder ~= owner then return nil end
		return { assignments = TableUtil.deep_copy(world.assignments), explicit_assignments = TableUtil.deep_copy(world.explicit) }
	end
	provider.apply_configuration = step("apply assignments", function(owner, state)
		if provider_holder ~= owner then return false end
		world.assignments, world.explicit = TableUtil.deep_copy(state.assignments), TableUtil.deep_copy(state.explicit_assignments)
		return true
	end)
	return provider, function() return provider_holder ~= nil end
end

--- Installs the conditional file store.
--- @param world table Scenario.
--- @param step function See stepper.
--- @return table files The adapter double.
function M.install_files(world, step)
	local files = {}
	world.files = files
	function files.read_with_status(path)
		if world.on.read then
			local content, status, detail = world.on.read(path)
			if status then return content, status, detail end
		end
		if world.disk[path] == nil then return nil, "absent" end
		return world.disk[path], "ok"
	end
	function files.write() error("the transaction must publish conditionally") end
	files.write_if_unchanged = function(path, content, expected)
		return step(path == M.PATH and "publish" or "back up", function()
			local current = world.disk[path]
			if (current == nil) ~= (expected.status == "absent") or (current ~= nil and current ~= expected.content) then
				return false, "source changed"
			end
			world.disk[path] = content
			return true
		end)()
	end
	return files
end

return M
