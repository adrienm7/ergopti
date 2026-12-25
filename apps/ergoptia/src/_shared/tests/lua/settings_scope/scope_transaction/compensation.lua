--- _shared/tests/lua/settings_scope/scope_transaction/compensation.lua

--- ==============================================================================
--- MODULE: Scoped Transaction Compensation Vectors
--- DESCRIPTION:
--- The inverse of a commit, the step a refused inverse resumes at, and the native
--- leases settled around it.
--- ==============================================================================

local World = require("tests.lua.settings_scope.scope_transaction.world")

local SOURCE, CANDIDATE, PENDING, build, trace = World.SOURCE, World.CANDIDATE, World.PENDING, World.build, World.trace

--- Revert, release and resume.
local function compensation_inverse(helpers)
	local eq = helpers.assert_eq
	helpers.it("reverts a commit once, or releases it", function()
		local world = build()
		world.with_hooks()
		world.open().apply("whole", "clear")
		world.take()
		eq({ world.owner.revert() }, { true })
		eq({ world.take(), world.disk.config, world.runtime },
			{ { "before_restore original", "restore original", "write config ok", "after_restore original" }, SOURCE, "original" })
		eq({ world.owner.committed(), world.owner.retry_restore() }, { false, true })
		eq({ world.owner.revert() }, { false, "no committed publication to revert" })
		world.disk["config.bak"] = nil
		world.owner.apply("whole", "clear")
		world.owner.release()
		eq({ world.owner.committed(), { world.owner.revert() } }, { false, { false, "no committed publication to revert" } })
		eq(world.disk.config, CANDIDATE)
	end)

	helpers.it("resumes a refused inverse at the step that refused it", function()
		local steps = { "before_restore original", "restore original", "write config ok", "after_restore original" }
		-- What each port's first refusal leaves to the next retry: an admitted
		-- start, a settled runtime and a restored file are never repeated.
		local cases = {
			before_restore = { { steps[1] }, steps }, restore = { { steps[1], steps[2] }, { steps[2], steps[3], steps[4] } },
			after_restore = { steps, { steps[4] } }, write = { { steps[1], steps[2], steps[3] }, { steps[3], steps[4] } },
		}
		for port, case in pairs(cases) do
			for _, refusal in ipairs({ false, 1, "raise" }) do
				local world = build()
				world.with_hooks()
				world.open().apply("whole", "clear")
				world.take()
				if port == "write" then world.script.config = { false, false, "disk full" } else world.answers[port] = refusal end
				local label = port .. " " .. tostring(refusal)
				eq({ world.owner.revert() }, { false, "the reverted configuration remains pending" }, label)
				eq({ world.take(), world.owner.pending(), world.owner.committed() }, { case[1], true, false }, label)
				eq({ world.owner.apply("whole", "clear") }, { false, PENDING }, label)
				eq({ world.owner.revert() }, { false, PENDING }, label)
				world.answers = {}
				eq(world.owner.retry_restore(), true, label)
				eq({ world.take(), world.owner.pending(), world.disk.config }, { case[2], false, SOURCE }, label)
				eq({ world.owner.retry_restore(), world.take() }, { true, {} }, label)
			end
		end
	end)
end

--- Refused rollbacks and held leases.
local function compensation_leases(helpers)
	local eq = helpers.assert_eq
	helpers.it("reports a refused rollback instead of the first refusal", function()
		local world = build()
		world.answers.apply, world.answers.restore = false, false
		eq({ world.open().apply("whole", "clear") }, { false, "runtime rollback remains pending" })
		eq({ world.owner.pending(), world.owner.retry_restore() }, { true, false })
		world.answers.restore = nil
		eq({ world.owner.retry_restore(), world.owner.pending() }, { true, false })
	end)

	helpers.it("settles a backup's native lease before the runtime inverse", function()
		local world = build()
		world.script["config.bak"] = { false, true, "lease held", world.receipt("backup", true) }
		eq({ world.open().apply("whole", "clear") }, { false, "runtime rollback remains pending" })
		eq({ world.take(), world.owner.pending() }, { trace("write config.bak absent", "settle backup"), true })
		world.released = true
		eq(world.owner.retry_restore(), true)
		eq({ world.take(), world.disk.config }, { { "settle backup" }, SOURCE }, "the runtime was never touched")
	end)

	helpers.it("settles a publication's native lease, then restores only what it wrote", function()
		for _, published in ipairs({ true, false }) do
			local world = build()
			world.script.config = { false, published, "lease held", world.receipt("publication", published) }
			eq({ world.open().apply("whole", "clear") }, { false, "runtime rollback remains pending" })
			eq(world.take(), trace("write config.bak absent", "apply", "write config ok", "settle publication"))
			world.released = true
			eq({ world.owner.retry_restore(), world.disk.config, world.runtime }, { true, SOURCE, "original" })
			eq(world.take(), published and { "settle publication", "restore original", "write config ok" }
				or { "settle publication", "restore original" })
		end
		local world = build()
		world.released = true
		world.script.config = { false, true, "lease held", world.receipt("publication", true) }
		eq({ world.open().apply("whole", "clear") }, { false, "lease held" }, "a settled rollback names the first refusal")
		eq(world.disk.config, SOURCE)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope transaction compensation (boundaries)", function()
		compensation_inverse(helpers)
		compensation_leases(helpers)
	end)
end
