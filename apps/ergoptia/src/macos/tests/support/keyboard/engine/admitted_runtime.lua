--- tests/support/keyboard/engine/admitted_runtime.lua

--- ==============================================================================
--- MODULE: Admitted Karabiner Runtime Fake
--- DESCRIPTION:
--- Stands for the owner of Ergopti's own Karabiner runtime (ADR 011) and its
--- activation rule, already admitted, so a test of the remap bridge's lease,
--- settings or lifecycle never depends on an installed runtime, a download or a
--- physical capture. The bridge builds nothing before its runtime is admitted.
---
--- FEATURES & RATIONALE:
--- 1. Bound Like The Real One: the fake takes the place of the bridge's own
---    `_owned.bind`, so every call the bridge makes to the owner and to the
---    activation rule goes through the product's code, a boot after a teardown
---    included.
--- 2. No Regeneration Of Its Own: the real rule regenerates once it admits the
---    runtime. This one is admitted from the start and asks for nothing, so a
---    test counts only the regenerations it requested.
--- ==============================================================================

local M = {}

--- Binds an admitted fake runtime to a freshly loaded remap bridge, before its
--- init().
--- @param remap table The keyboard.engine module.
--- @param options table|nil { admitted = boolean, peers_refusal = string }: the
---   runtime is admitted unless told otherwise; a peers_refusal is the owner's
---   reason for not starting the runtime's user-side process.
--- @return table world { admitted, peers_refusal, peers, stops, releases, wanted, restores }.
function M.bind(remap, options)
	options = options or {}
	local world = {
		admitted = options.admitted ~= false,
		peers_refusal = options.peers_refusal,
		peers = 0, stops = 0, releases = 0, restores = 0, wanted = {},
	}
	local owner = {
		admitted = function() return world.admitted end,
		status = function()
			if world.admitted then return { state = "ready" } end
			return { state = "unavailable", reason = "runtime_not_installed" }
		end,
		ensure_peers = function(on_ready)
			world.peers = world.peers + 1
			on_ready(world.peers_refusal == nil, world.peers_refusal)
			return true
		end,
		stop = function() world.stops = world.stops + 1; return true end,
		release = function() world.releases = world.releases + 1; return true end,
	}
	local activation = {
		reconcile = function(wanted)
			world.wanted[#world.wanted + 1] = wanted
			return wanted and "started" or "stopped"
		end,
		restore_if_closed = function() world.restores = world.restores + 1; return true end,
	}
	remap._owned.bind = function()
		remap._owned.owner, remap._owned.activation = owner, activation
		return activation
	end
	return world
end

return M
