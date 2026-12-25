--- tests/unit/ai/engine/runtime/serving/test_serversc_source_observations.lua

--- ==============================================================================
--- MODULE: Runtime Source Decisive Observations
--- DESCRIPTION:
--- Falsifies one single preference, profile or engine answer at a time during
--- each operation of the runtime source: a contradiction seen once refuses the
--- operation, and only the facts an operation declares irrelevant are tolerated.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.source_observation_world")

local function none() end
local function capture(world) world.capture() end
local function saved(world) world.capture(); assert(world.publish()) end
--- A saved and natively acknowledged enable whose application was declined.
local function declined(world) world.capture(); world.publish(function() return false end) end
--- A saved enable the engine refused to publish.
local function unpublished(world)
	world.capture()
	world.publish_answer = false
	world.publish()
end
local function compensated(world) declined(world); assert(world.source.compensate(world.handle)) end

local function sweeps(name, prepare, act, ignored)
	helpers.it(name, function()
		local mismatches, tried = World.sweep(prepare, act, ignored or {})
		helpers.assert_eq(table.concat(mismatches, ", "), "")
		helpers.assert_true(tried > 0, "the operation observed something")
	end)
end

helpers.describe("runtime source: one contradicting answer", function()
	-- A file saved just before the first read is simply the one captured.
	sweeps("refuses a capture", none, function(world) return world.source.capture() ~= nil end,
		{ ["first read revision"] = true })
	sweeps("ends a captured ticket", capture, function(world) return world.source.current(world.handle) end)
	-- The application proof is taken last, on the exact saved bytes and revision:
	-- those already carry the backend and the model.
	sweeps("refuses a publication", capture, function(world) return world.publish() end,
		{ ["last read backend"] = true, ["last read model"] = true })
	-- The bytes a refusal leaves behind are the writer's own: the revision alone
	-- says nobody else wrote since.
	local rewritten = { ["last read image_status"] = true, ["last read image_content"] = true }
	local function undo(world) return world.source.compensate(world.handle) end
	sweeps("refuses to undo an acknowledged enable", declined, undo, rewritten)
	sweeps("refuses to undo an unpublished enable", unpublished, undo, rewritten)
end)

helpers.describe("runtime source: an answer that is not its business", function()
	-- A notice only needs its own bytes and the same engine lifetime.
	local notice = { enabled = true, native_enabled = true, profile = true, generation = true }
	local function diagnostic(world) return world.source.diagnostic_current(world.handle) end
	sweeps("keeps the notice of a captured source", capture, diagnostic, notice)
	sweeps("keeps the notice of a saved source", saved, diagnostic, notice)
	sweeps("keeps the notice of a compensated source", compensated, diagnostic, notice)
	-- The app owns the service after handoff: consent, model and later file
	-- edits do not end its lease.
	sweeps("keeps the lease of a running application", saved, function(world)
		return world.source.app_current(world.app, world.runtime, world.handle.origin)
	end, { enabled = true, model = true, image_status = true, image_content = true, revision = true,
		native_enabled = true, native_model = true })
end)
