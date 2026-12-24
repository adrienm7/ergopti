--- tests/support/platform/input_adapters_injector.lua

--- ==============================================================================
--- MODULE: Modifier Injector World
--- DESCRIPTION:
--- The modifier injector over a fake eventtap, with the four verdicts a key event
--- can receive before it is modified, and a post-callback queue run by hand.
--- ==============================================================================

local World = require("tests.support.platform.input_adapters_world")
local EventTap = require("tests.support.platform.input_adapters_eventtap")

local M = {}

--- Runs a case against a fresh injector.
--- @param callback function Receives the world: injector, eventtap, logger,
---   verdict { provenance, status, fence, late, sentinel }, deferred, key(), fire().
function M.with_injector(callback)
	local world = { eventtap = EventTap.make(), verdict = { status = "foreign" }, deferred = {}, schedules = true }
	World.with_adapter("platform.input.modifier_injector", {
		hs = { eventtap = world.eventtap },
		modules = {
			["diagnostics.adapters.event_provenance"] = {
				STATUS_UNREADABLE = "unreadable",
				classify_with_fence = function(_, consumer)
					assert(type(consumer) == "string" and consumer ~= "", "a fence names its consumer")
					return world.verdict.provenance, world.verdict.status, world.verdict.fence
				end,
			},
			["platform.input.synthetic_input"] = { defer_after_callback = function(label, deferred)
				assert(type(label) == "string" and label ~= "", "a deferred callback is labelled")
				if not world.schedules then return false end
				world.deferred[#world.deferred + 1] = deferred
				return true
			end },
			["core.logger.engine.key_event_health"] = {
				passes_late_event = function() return world.verdict.late == true end,
			},
			["hotstrings.engine.expander.control_sentinels"] = {
				is_sentinel = function(keycode) return keycode == world.verdict.sentinel end,
			},
		},
	}, function(injector, logger)
		world.injector, world.logger = injector, logger
		callback(world)
	end)
end

--- Builds a key event of the user, already carrying flags.
--- @param flags table|nil
--- @return table event `flags` is what the application receives.
function M.key(flags)
	local event = { flags = flags or {}, writes = 0 }
	function event:getKeyCode() return 7 end
	function event:getFlags()
		local copy = {}
		for name, held in pairs(self.flags) do copy[name] = held end
		return copy
	end
	function event:setFlags(value) self.flags, self.writes = value, self.writes + 1 end
	return event
end

--- Runs the queued post-callback work.
--- @param world table
function M.run_deferred(world)
	local queued = world.deferred
	world.deferred = {}
	for _, callback in ipairs(queued) do callback() end
end

return M
