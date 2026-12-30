--- _shared/tests/lua/settings_scope/scope_transaction/unchanged.lua

--- ==============================================================================
--- MODULE: Scoped Transaction Unchanged Source And Epoch Vectors
--- DESCRIPTION:
--- The policy that skips an unchanged file, and the preparation epoch rechecked
--- after each step.
--- ==============================================================================

local Writer = require("core.text.engine.toml_codec.writer")

local MODULE = "settings.engine.scope.transaction"
local WRITER = "core.text.engine.toml_codec.writer"
local World = require("tests.lua.settings_scope.scope_transaction.world")

local SOURCE, CANDIDATE, build, trace = World.SOURCE, World.CANDIDATE, World.build, World.trace

--- Runs body with a transaction bound to a writer whose preparation lookup is scripted.
	local function with_lookup(answer, body)
		local loaded, writer = package.loaded[MODULE], package.loaded[WRITER]
		local bound = setmetatable({}, { __index = Writer })
		local seen = {}
		bound.preparation_admission = function(...) seen[#seen + 1] = { ... }; return answer end
		package.loaded[MODULE], package.loaded[WRITER] = nil, bound
		local called, failure = pcall(function()
			local world = build()
			world.module = require(MODULE)
			world.open()
			body(world, bound, seen)
		end)
		package.loaded[MODULE], package.loaded[WRITER] = loaded, writer
		if not called then error(failure, 0) end
	end
	local PREPARE = { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true" }

--- The unchanged-source policy and concurrent writers.
local function unchanged_source(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("skips an unchanged configuration only under its policy", function()
		for _, content in ipairs({ SOURCE, false }) do
			local world = build()
			world.disk.config, world.candidate = content or nil, content or ""
			world.options.preserve_unchanged = true
			eq({ world.open().apply("whole", "clear") }, { true, nil, content or "" })
			eq(world.take(), trace("apply"))
			eq(world.owner.revert(), true)
			eq(world.take(), { "restore original" })
			world = build()
			world.disk.config, world.candidate = content or nil, content or ""
			eq(world.open().apply("whole", "clear"), true)
			eq(#world.take(), content and 7 or 6, "without the policy the same bytes are published")
		end
		local world = build()
		world.options.preserve_unchanged = true
		world.open().apply("whole", "clear")
		eq(world.disk.config, CANDIDATE, "a changed candidate is published under the policy")
		world = build()
		world.disk, world.options.preserve_unchanged = {}, true
		world.open().apply("whole", "clear")
		eq(world.disk.config, CANDIDATE, "a file the scope creates is published under the policy")
	end)

	helpers.it("lets the conditional publication name an edit made during the runtime", function()
		local world = build()
		world.at = { apply = function() world.disk.config = "[a]\nkey = 9\n" end }
		world.open()
		refused(world, "source changed before publication: ok", trace("write config.bak absent", "apply", "restore original"))
		eq(world.disk.config, "[a]\nkey = 9\n")
	end)

	helpers.it("still notices another writer while it publishes nothing", function()
		for _, content in ipairs({ SOURCE, false }) do
			for _, change in ipairs({ "[a]\nkey = 9\n", false }) do
				if content or change then
					local world = build()
					world.disk.config, world.candidate = content or nil, content or ""
					world.options.preserve_unchanged = true
					world.at = { apply = function() world.disk.config = change or nil end }
					world.open()
					refused(world, "scope preparation changed during runtime", trace("apply", "restore original"))
				end
			end
		end
	end)
end

--- The epoch of the exact preparation.
local function epoch_admission(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("asks for the epoch of its exact preparation and refuses a withdrawn one", function()
		with_lookup(function() return true end, function(world, _, seen)
			eq({ world.owner.apply("whole", "clear") }, { true, nil, CANDIDATE })
			eq(seen, { { "config", { status = "ok", content = SOURCE }, CANDIDATE } })
		end)
		for label, check in pairs({ refused = false, text = "current", stale = function() return false end, truthy = function() return 1 end,
			faulty = function() error("lost") end }) do
			with_lookup(check, function(world) refused(world, "scope preparation epoch refused", PREPARE, label) end)
		end
	end)

	helpers.it("refuses once the writer's lookup is another one", function()
		with_lookup(function() return true end, function(world, bound)
			world.at = { prepare = function() bound.preparation_admission = function() return function() return true end end end }
			refused(world, "scope preparation epoch refused", PREPARE)
		end)
	end)
end

--- Rechecks after each step.
local function epoch_rechecks(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("rechecks the epoch and the source after each step", function()
		local cases = {
			{ "scope preparation changed during capture", "capture", { "capture" } },
			{ "scope preparation changed before runtime", "write", { "capture", "write config.bak absent" } },
			{ "scope preparation changed during runtime", "apply", { "capture", "write config.bak absent", "apply", "restore original" } },
		}
		for _, case in ipairs(cases) do
			local calls = {}
			for _, list in ipairs({ PREPARE, case[3] }) do for _, call in ipairs(list) do calls[#calls + 1] = call end end
			local current = true
			with_lookup(function() return current end, function(world)
				world.at = { [case[2]] = function() current = false end }
				refused(world, case[1], calls, case[1])
			end)
			with_lookup(function() return true end, function(world)
				world.at = { [case[2]] = function() world.disk.config = "[a]\nkey = 9\n" end }
				refused(world, case[1], calls, case[1])
				eq(world.disk.config, "[a]\nkey = 9\n")
			end)
			with_lookup(function() return true end, function(world)
				world.at = { [case[2]] = function() world.disk.config = nil end }
				refused(world, case[1], calls, case[1])
			end)
		end
		with_lookup(function() return true end, function(world)
			world.at = { prepare = function() world.prepared = { true, nil, CANDIDATE, { status = "ok", content = "[a]\nkey = 0\n" } } end }
			refused(world, "scope preparation changed before capture", PREPARE)
		end)
		with_lookup(function() return true end, function(world)
			world.disk = {}
			eq(world.owner.apply("whole", "clear"), true, "an absent source is a current one")
		end)
	end)
end

--- The epoch handed to the publication.
local function epoch_publication(helpers)
	local eq = helpers.assert_eq
	helpers.it("hands the epoch to the final publication", function()
		local answers = 0
		local admission
		with_lookup(function() answers = answers + 1; return true end, function(world)
			world.files.write_if_unchanged_admitted = function(path, bytes, _, _, admitted)
				admission = admitted ~= nil and admitted()
				world.disk[path] = bytes
				return true
			end
			eq(world.owner.apply("whole", "clear"), true)
			eq({ admission, world.disk.config }, { true, CANDIDATE })
		end)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope transaction unchanged source (boundaries)", function()
		unchanged_source(helpers)
	end)

	helpers.describe("scope transaction preparation epoch (boundaries)", function()
		epoch_admission(helpers)
		epoch_rechecks(helpers)
		epoch_publication(helpers)
	end)
end
