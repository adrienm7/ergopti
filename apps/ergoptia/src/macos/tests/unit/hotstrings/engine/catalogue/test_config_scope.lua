--- tests/unit/hotstrings/engine/catalogue/test_config_scope.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Held File and Termination
--- DESCRIPTION:
--- A scope transaction holding the override file, the bytes it publishes through
--- the configuration, and the admission a quit takes.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.config"
local ORIGINAL = "[rolls]\npriority = 4\n"

local function with_config(world, callback)
	world.path = os.tmpname()
	local handle = assert(io.open(world.path, "w"))
	handle:write(ORIGINAL)
	handle:close()
	world.errors, world.projections = {}, {}
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = function(_, message, ...)
			world.errors[#world.errors + 1] = string.format(message, ...)
		end }, { __index = function() return function() end end })
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		local Config = require(NAME)
		world.options = { override_path = world.path, toml_resolver = function() return nil end,
			current_override_path = function()
				if world.path_throws then error("gone") end
				return world.current_path or world.path
			end }
		if world.project then
			world.options.delay_transaction = function(resolve, publish)
				world.projections[#world.projections + 1] = resolve
				if world.refuse_projection then return false end
				return publish()
			end
		end
		world.init = function() return Config.init(world.options) end
		callback(Config, world)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

local SOURCE = { status = "ok", content = "[sfb]\npriority = 8\n" }
local function accept() return true end

helpers.describe("hotstrings config: a scope holds the override file", function()
	helpers.it("admits one holder and refuses ordinary changes until it releases", function()
		with_config({}, function(Config, world)
			world.init()
			local owner = {}
			helpers.assert_eq(Config.acquire(nil), false)
			helpers.assert_eq(Config.acquire("x"), false)
			helpers.assert_eq(Config.acquire(owner), true)
			helpers.assert_eq(Config.acquire({}), false)
			helpers.assert_eq(Config.publication_pending(), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", 5), false)
			helpers.assert_eq(Config.clear_override("rolls"), false)
			helpers.assert_eq(Config.reload(), false)
			helpers.assert_eq(#world.errors, 3)
			helpers.assert_contains(world.errors[1], "a hotstrings scope holds")
			helpers.assert_eq(Config.release({}), false)
			helpers.assert_eq(Config.release(nil), false)
			helpers.assert_eq(Config.release(owner), true)
			helpers.assert_eq(Config.release(owner), false)
			helpers.assert_eq(Config.publication_pending(), false)
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", 5), true)
		end)
	end)

	helpers.it("proves the holder is still the same one over the same file", function()
		with_config({}, function(Config, world)
			world.init()
			local owner = {}
			helpers.assert_nil(Config.capture_scope_owner(owner))
			Config.acquire(owner)
			helpers.assert_nil(Config.capture_scope_owner({}))
			helpers.assert_nil(Config.capture_scope_owner(nil))
			local current = Config.capture_scope_owner(owner)
			helpers.assert_eq(current(), true)
			world.current_path = "/elsewhere"
			helpers.assert_eq(current(), false)
			helpers.assert_nil(Config.capture_scope_owner(owner))
			world.current_path, world.path_throws = nil, true
			helpers.assert_eq(current(), false)
			helpers.assert_nil(Config.capture_scope_owner(owner))
			world.path_throws = false
			helpers.assert_eq(current(), true)
			Config.release(owner)
			helpers.assert_eq(current(), false)
			Config.acquire(owner)
			helpers.assert_eq(current(), false, "a later hold is another one")
		end)
	end)

	helpers.it("ends a capture once the scope published other bytes", function()
		with_config({}, function(Config, world)
			world.init()
			local owner = {}
			Config.acquire(owner)
			local current = Config.capture_scope_owner(owner)
			helpers.assert_eq(Config.adopt_scope_source(owner, SOURCE, accept), true)
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("hands out a detached copy of what it may restore", function()
		with_config({}, function(Config, world)
			world.init()
			local snapshot = Config.scope_snapshot()
			helpers.assert_eq(snapshot.source, { status = "ok", content = ORIGINAL })
			helpers.assert_eq(snapshot.overrides.rolls.priority, 4)
			snapshot.overrides.rolls.priority, snapshot.source.content = 1, ""
			helpers.assert_eq(Config.scope_snapshot().overrides.rolls.priority, 4)
			helpers.assert_eq(Config.scope_snapshot().source.content, ORIGINAL)
		end)
	end)
end)

helpers.describe("hotstrings config: a scope holds the override file, part 2", function()
	helpers.it("takes the published bytes into memory and the registry", function()
		with_config({ project = true }, function(Config, world)
			world.init()
			local owner = {}
			Config.acquire(owner)
			local memo, ran = Config.resolve("rolls"), false
			helpers.assert_eq(Config.adopt_scope_source(owner, SOURCE, function()
				ran = true
				helpers.assert_eq(Config.get_user_override("rolls").priority, 4, "not before the publication")
				helpers.assert_eq(Config.adopt_scope_source(owner, SOURCE, accept), false)
				return true
			end), true)
			helpers.assert_eq(ran, true)
			helpers.assert_eq(#world.projections, 2)
			helpers.assert_eq(Config.get_user_override("sfb"), { priority = 8 })
			helpers.assert_nil(Config.get_user_override("rolls"))
			helpers.assert_true(Config.resolve("rolls") ~= memo)
			helpers.assert_eq(Config.scope_snapshot().source, SOURCE)
			helpers.assert_eq(Config.adopt_scope_source(owner, { status = "absent" }, accept), true)
			helpers.assert_eq(Config.scope_snapshot(), { source = { status = "absent" }, overrides = {} })
		end)
	end)

	helpers.it("keeps its memory when the bytes are not published", function()
		for _, case in ipairs({ "false", "truthy", "throw", "projection", "invalid" }) do
			with_config({ project = true }, function(Config, world)
				world.init()
				local owner = {}
				Config.acquire(owner)
				local published = false
				local publish = function()
					published = true
					if case == "throw" then error("disk") end
					if case == "truthy" then return "yes" end
					return case ~= "false"
				end
				world.refuse_projection = case == "projection"
				local source = case == "invalid" and { status = "ok", content = "[x\n" } or SOURCE
				helpers.assert_eq(Config.adopt_scope_source(owner, source, publish), false, case)
				helpers.assert_eq(published, case == "false" or case == "truthy" or case == "throw", case)
				helpers.assert_eq(Config.get_user_override("rolls"), { priority = 4 }, case)
				helpers.assert_eq(#world.errors, 1, case)
				world.refuse_projection = false
				helpers.assert_eq(Config.adopt_scope_source(owner, SOURCE, accept), true, "the slot is free again")
			end)
		end
	end)

	helpers.it("refuses a stranger and asserts an unusable request", function()
		with_config({}, function(Config, world)
			world.init()
			local owner = {}
			Config.acquire(owner)
			helpers.assert_eq(Config.adopt_scope_source({}, SOURCE, accept), false)
			helpers.assert_eq(Config.adopt_scope_source(nil, SOURCE, accept), false)
			for _, bad in ipairs({ "x", {}, { status = "ok" }, { status = "error", content = "" } }) do
				helpers.assert_eq(pcall(Config.adopt_scope_source, owner, bad, accept), false)
			end
			helpers.assert_eq(pcall(Config.adopt_scope_source, owner, SOURCE, nil), false)
		end)
	end)
end)

helpers.describe("hotstrings config: the admission a quit takes", function()
	helpers.it("blocks every change until it is given back, once", function()
		with_config({}, function(Config, world)
			world.init()
			local owner = {}
			local token = Config.capture_terminal_admission()
			helpers.assert_eq(token.current(), true)
			helpers.assert_eq(Config.terminal_admission_blocked(), true)
			helpers.assert_eq(Config.publication_pending(), false)
			helpers.assert_nil(Config.capture_terminal_admission())
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", 5), false)
			helpers.assert_contains(world.errors[1], "controlled termination")
			helpers.assert_eq(Config.clear_override("rolls"), false)
			helpers.assert_eq(Config.reload(), false)
			helpers.assert_eq(Config.acquire(owner), false)
			helpers.assert_eq(Config.init(world.options), false)
			helpers.assert_eq(token.abort(), true)
			helpers.assert_eq(token.current(), false)
			helpers.assert_eq(token.abort(), false)
			helpers.assert_eq(Config.terminal_admission_blocked(), false)
			helpers.assert_eq(Config.acquire(owner), true)
			helpers.assert_nil(Config.capture_terminal_admission(), "a held file is not a quiet one")
		end)
	end)

	helpers.it("can be taken before the start, which it then forbids", function()
		with_config({}, function(Config, world)
			local token = Config.capture_terminal_admission()
			helpers.assert_eq(token.current(), true)
			helpers.assert_eq(world.init(), false)
			helpers.assert_nil(Config.get_override_path())
			helpers.assert_eq(Config.adopt_scope_source({}, SOURCE, accept), false)
			helpers.assert_eq(token.abort(), true)
			helpers.assert_eq(world.init(), true)
			helpers.assert_eq(token.current(), false)
		end)
	end)
end)
