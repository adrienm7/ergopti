--- tests/unit/ai/engine/runtime/serving/test_serversc_source_outcomes.lua

--- ==============================================================================
--- MODULE: Runtime Source Publication Outcomes
--- DESCRIPTION:
--- What the runtime source asks its writer and engine to do, and what a refusal,
--- a raise, a retirement or a replay at each step leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.source_observation_world")

local eq = helpers.assert_eq
local LARGEST_REVISION = 9007199254740991

local function captured()
	local world = World.new()
	world.capture()
	return world
end
local function decline() return false end
local function declined()
	local world = captured()
	eq(world.publish(decline), false)
	return world
end

helpers.describe("runtime source: dependencies", function()
	local function refused(change, reason)
		local deps = World.deps(World.new())
		change(deps)
		local ok, detail = pcall(require("ai.engine.local_servers.runtime_source").new, deps)
		eq(ok, false)
		helpers.assert_contains(tostring(detail), reason)
	end
	helpers.it("requires a declared backend key", function()
		refused(function(deps) deps.backend_key = "llm.models.unknown" end, "engine-owned backend declaration")
		refused(function(deps)
			deps.backend_key = 7
			deps.manifest.find_entry_by_path = function() return {} end
		end, "engine-owned backend declaration")
	end)
	helpers.it("requires a preference path", function()
		for _, path in ipairs({ "", 7, false }) do
			refused(function(deps) deps.path = path end, "runtime preference path unavailable")
		end
	end)
	helpers.it("requires every owner to be callable", function()
		local owners = { preferences = { "get_many", "generation", "admit", "is_current_revision" },
			profiles = { "enable", "disable", "is_enabled" }, writer = { "prepare_batch" }, manifest = { "sparse_operation" },
			engine = { "state", "publish_enabled", "restore_disabled", "admit_write" } }
		for owner, names in pairs(owners) do
			for _, name in ipairs(names) do
				refused(function(deps) deps[owner][name] = "not callable" end, "runtime source owner unavailable")
			end
		end
	end)
end)

helpers.describe("runtime source: capture", function()
	helpers.it("accepts every whole revision a number can hold exactly", function()
		for _, revision in ipairs({ 0, 1, LARGEST_REVISION }) do
			local world = World.new()
			world.revision = revision
			helpers.assert_not_nil(world.source.capture(), "revision " .. revision)
		end
		for _, revision in ipairs({ -1, 1.5, LARGEST_REVISION + 1, "10" }) do
			local world = World.new()
			world.revision = revision
			helpers.assert_nil(world.source.capture(), "revision " .. tostring(revision))
		end
	end)
	helpers.it("reads a moved source once more, then gives up", function()
		for _, moved in ipairs({ { reads = 1, captured = true }, { reads = 2, captured = false } }) do
			local world = World.new()
			world.on_call = function()
				world.revision = world.revision + 1
				-- Each read is followed by its own revision fence.
				if moved.reads == 2 then world.at = world.total + 2; moved.reads = 1 end
			end
			world.at = 1
			eq(world.source.capture() ~= nil, moved.captured)
			if not moved.captured then eq(world.calls.read, 2) end
		end
	end)
	helpers.it("needs an engine origin and exposes only that", function()
		local world = World.new()
		eq(world.capture(), { origin = "http://127.0.0.1:11434" })
		world.native.origin = 11434
		helpers.assert_nil(world.source.capture())
	end)
	helpers.it("refuses a ticket whose origin was rewritten", function()
		local world = captured()
		world.handle.origin = "http://127.0.0.1:1"
		eq(world.source.current(world.handle), false)
		eq(world.source.diagnostic_current(world.handle), false)
	end)
	helpers.it("knows nothing of a foreign ticket", function()
		local world = captured()
		local foreign = { origin = world.handle.origin }
		eq(world.source.current(foreign), false)
		eq(world.source.diagnostic_current(foreign), false)
		eq(world.source.compensate(foreign), false)
		eq(world.source.publish(foreign, decline), false)
		eq(world.source.retire(foreign), true)
	end)
end)

helpers.describe("runtime source: the write it asks for", function()
	helpers.it("prepares and enables the captured image under the engine's own admission", function()
		local world = captured()
		eq(world.publish(), true)
		eq(world.prepared, { path = "/fixture/config.toml", preimage = { status = "ok", content = "original" },
			rows = { { path = World.ENABLED, value = true } } })
		helpers.assert_nil(world.prepared.adapter, "the writer keeps its own file adapter")
		eq(world.enable_image, { status = "ok", content = "original" })
		eq(world.admissions, { { revision = 5, app_epoch = 2, enabled = false } })
		eq(world.published, { revision = 5, app_epoch = 2 })
		eq(world.writes, { true })
	end)
	helpers.it("publishes over an absent file", function()
		local world = World.new()
		world.image, world.preimage = { status = "absent" }, { status = "absent", content = "" }
		world.capture()
		eq(world.publish(), true)
	end)
	helpers.it("writes nothing without a usable preparation", function()
		local broken = {
			function(world) world.prepare_answer = false end,
			function(world) world.prepare_answer = "yes" end,
			function(world) world.candidate = 7 end,
			function(world) world.preimage = { status = "ok", content = "foreign" } end,
			function(world) world.preimage = { status = "absent" } end,
			function(world) world.preimage = "original" end,
			function(world) world.on_prepare = function() world.revision = world.revision + 1 end end,
		}
		for index, breaks in ipairs(broken) do
			local world = captured()
			breaks(world)
			eq(world.publish(), false, "case " .. index)
			helpers.assert_nil(world.enable_image, "case " .. index)
		end
	end)
	helpers.it("needs an acknowledgement to call", function()
		local world = captured()
		eq(world.source.publish(world.handle, "proof"), false)
		eq(world.writes, {})
	end)
	helpers.it("does not count a refused, raising or unclear writer as a write", function()
		for name, change in pairs({ refused = { enable_refused = true }, raised = { enable_raises = true },
			unclear = { enable_answer = "yes" }, unadmitted = { admit_answer = "yes" } }) do
			local world = captured()
			for key, value in pairs(change) do world[key] = value end
			eq(world.publish(), false, name)
			helpers.assert_nil(world.published, name)
			eq(world.source.compensate(world.handle), false, name .. " leaves an unknown write")
			eq(world.disable_image, nil, name)
			-- Nothing was written: the ticket is free for another attempt.
			if name ~= "unclear" then eq(world.source.current(world.handle), true, name) end
		end
	end)
end)

helpers.describe("runtime source: the application proof", function()
	helpers.it("reserves the ticket while the acknowledgement runs", function()
		local world = captured()
		local seen
		world.publish(function()
			seen = { current = world.source.current(world.handle), again = world.publish() }
			return true
		end)
		eq(seen, { current = false, again = false })
		eq(world.writes, { true })
	end)
	helpers.it("accepts only an explicit acknowledgement", function()
		for name, acknowledge in pairs({ truthy = function() return "yes" end, raising = function() error("fixture") end,
			silent = function() end }) do
			eq(captured().publish(acknowledge), false, name)
		end
	end)
	helpers.it("gives the proof to its own ticket and origin, once, before the acknowledgement ends", function()
		local world = captured()
		local origin = world.handle.origin
		-- A raise inside the acknowledgement is caught: answers are judged after it.
		local take, kept, seen = world.source.app_capture, nil, {}
		eq(world.publish(function(proof)
			kept = proof
			seen.ticket = take(proof, { origin = origin }, world.runtime, origin) ~= nil
			seen.origin = take(proof, world.handle, world.runtime, "http://127.0.0.1:1") ~= nil
			seen.proof = take({}, world.handle, world.runtime, origin) ~= nil
			return true
		end), true)
		eq(seen, { ticket = false, origin = false, proof = false })
		helpers.assert_nil(take(kept, world.handle, world.runtime, origin), "after the acknowledgement")
		world, seen = captured(), {}
		eq(world.publish(function(proof)
			for _ = 1, 2 do
				seen[#seen + 1] = world.source.app_capture(proof, world.handle, world.runtime, origin) ~= nil
			end
			return true
		end), true)
		eq(seen, { true, false })
	end)
	helpers.it("keeps the lease to its own runtime and origin", function()
		local world = captured()
		world.publish()
		local origin = world.handle.origin
		eq(world.source.app_current(world.app, world.runtime, origin), true)
		eq(world.source.app_current(world.app, {}, origin), false)
		eq(world.source.app_current(world.app, world.runtime, "http://127.0.0.1:1"), false)
		eq(world.source.app_current({}, world.runtime, origin), false)
	end)
	helpers.it("hands nothing over without a true publication", function()
		for _, answer in ipairs({ false, "yes" }) do
			local world, called = captured(), 0
			world.publish_answer = answer
			world.native.enabled = false
			eq(world.publish(function() called = called + 1; return true end), false)
			eq(called, 0)
		end
	end)
end)

helpers.describe("runtime source: retirement", function()
	helpers.it("refuses a publication retired at any of its observations", function()
		local reference = captured()
		reference.reset()
		eq(reference.publish(), true)
		for at = 1, reference.total do
			local world = captured()
			world.reset()
			world.at, world.on_call = at, function() world.source.retire(world.handle) end
			eq(world.publish(), false, "retired at observation " .. at)
			helpers.assert_nil(world.app, "no lease when retired at observation " .. at)
		end
	end)
	helpers.it("never publishes natively a ticket retired by its own write", function()
		local world = captured()
		world.after_enable = function() world.source.retire(world.handle) end
		eq(world.publish(), false)
		helpers.assert_nil(world.published)
		eq(world.source.compensate(world.handle), false)
	end)
	helpers.it("never publishes natively a source saved again after its write", function()
		local world = captured()
		world.after_enable = function() world.revision = world.revision + 1 end
		eq(world.publish(), false)
		helpers.assert_nil(world.published)
		eq(world.source.compensate(world.handle), false)
		eq(world.writes, { true }, "the newer enable is not undone")
	end)
	helpers.it("never acknowledges a ticket retired by its native publication", function()
		local world, called = captured(), 0
		world.after_publish = function() world.source.retire(world.handle) end
		eq(world.publish(function() called = called + 1; return true end), false)
		eq(called, 0)
	end)
	helpers.it("refuses a proof retired inside its acknowledgement", function()
		local world = captured()
		local taken = "not asked"
		eq(world.publish(function(proof)
			world.source.retire(world.handle)
			taken = world.source.app_capture(proof, world.handle, world.runtime, world.handle.origin)
			return true
		end), false)
		helpers.assert_nil(taken)
	end)
	helpers.it("ends the ticket and its notice", function()
		local world = captured()
		eq(world.source.retire(world.handle), true)
		eq(world.source.current(world.handle), false)
		eq(world.source.diagnostic_current(world.handle), false)
	end)
	helpers.it("ends a check retired at any of its observations", function()
		for _, check in ipairs({ "current", "diagnostic_current" }) do
			local reference = captured()
			reference.reset()
			eq(reference.source[check](reference.handle), true)
			for at = 1, reference.total do
				local world = captured()
				world.reset()
				world.at, world.on_call = at, function() world.source.retire(world.handle) end
				eq(world.source[check](world.handle), false, check .. " retired at observation " .. at)
			end
		end
	end)
end)

helpers.describe("runtime source: undoing its own enable", function()
	helpers.it("has nothing to undo before a write", function()
		local world = captured()
		eq(world.source.compensate(world.handle), true)
		eq(world.writes, {})
	end)
	helpers.it("disables the acknowledged enable once, preference then engine", function()
		local world = declined()
		eq(world.source.compensate(world.handle), true)
		eq(world.disable_image, { status = "ok", content = "enabled bytes" })
		eq(world.admissions[2], { revision = 5, app_epoch = 2, enabled = true })
		eq(world.restored, { revision = 5, app_epoch = 2 })
		eq(world.native.enabled, false)
		world.reset()
		eq(world.source.compensate(world.handle), true)
		eq(world.total, 0, "an undone enable is not observed again")
		eq(world.writes, { true, false })
	end)
	helpers.it("leaves alone an engine that never published", function()
		local world = captured()
		world.publish_answer = false
		eq(world.publish(), false)
		eq(world.source.compensate(world.handle), true)
		eq(world.admissions[2], { revision = 5, app_epoch = 2, enabled = false })
		helpers.assert_nil(world.restored)
	end)
	helpers.it("reports a writer or an engine that did not clearly undo it", function()
		for name, change in pairs({ raised = { disable_raises = true }, unclear = { disable_answer = "yes" },
			unadmitted = { admit_answer = "yes" }, refused = { restore_answer = false },
			hesitant = { restore_answer = "yes" }, unapplied = { restore_applies = false } }) do
			local world = declined()
			for key, value in pairs(change) do world[key] = value end
			eq(world.source.compensate(world.handle), false, name)
		end
	end)
	helpers.it("never overwrites bytes it did not save, even under its own revision", function()
		for _, image in ipairs({ { status = "ok", content = "foreign" }, { status = "absent" } }) do
			local world = declined()
			world.image = image
			eq(world.source.compensate(world.handle), false)
			helpers.assert_nil(world.disable_image)
		end
	end)
	helpers.it("refuses a retired ticket", function()
		local world = declined()
		world.source.retire(world.handle)
		eq(world.source.compensate(world.handle), false)
		eq(world.writes, { true })
	end)
end)
