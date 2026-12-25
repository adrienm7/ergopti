--- _shared/tests/lua/settings_scope/scope_owner/scope_owner_admission_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Owner Admission Contract
--- DESCRIPTION:
--- Which change, acquisition and release a scope owner admits.
--- ==============================================================================

local ScopeOwner = require("settings.engine.scope.owner")

local function register_admission_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local eq = t.eq
	local token = t.token
	local with_owner = t.with_owner
	helpers.it("counts each ordinary change and refuses one while a step or a holder is there", function()
		with_owner(function(subject, world)
			eq({ world.scope.idle(), world.scope.generation() }, { true, 0 })
			eq({ world.scope.admit_change(), world.scope.admit_change(), world.scope.generation() }, { true, true, 2 })
			local seen
			world.at("ready", 1, function()
				seen = { world.scope.idle(), world.scope.admit_change(), world.scope.generation(), subject.scope_acquire(token(false)) }
			end)
			local owner = token(false)
			eq(subject.scope_acquire(owner), true)
			eq(seen, { false, false, 2, false })
			eq(rawequal(world.asked, owner), true)
			eq({ world.scope.idle(), world.scope.admit_change(), world.scope.generation() }, { false, false, 2 })
			eq(subject.scope_release(owner), true)
			eq({ world.scope.idle(), world.scope.admit_change() }, { true, true })
		end)
	end)

	helpers.it("keeps the admission of each owner apart", function()
		with_owner(function(subject, world)
			eq(subject.scope_acquire(token(false)), true)
			local other = ScopeOwner.new({ name = SUBJECT .. ".other", module = {} })
			eq({ other.idle(), other.admit_change(), other.generation(), world.scope.generation() }, { true, true, 1, 0 })
			eq(world.scope.idle(), false)
		end)
	end)
end

local function register_refusal_cases(helpers, t)
	local eq = t.eq
	local token = t.token
	local with_owner = t.with_owner
	local SUBJECT = t.SUBJECT
	helpers.it("refuses an acquisition for each missing condition", function()
		with_owner(function(subject, world)
			for label, owner in pairs({ scalar = "owner", bare = {}, valued = { pending = true } }) do
				eq(subject.scope_acquire(owner), false, label)
			end
			local owner = token(false)
			world.ready = false
			eq(subject.scope_acquire(owner), false)
			world.ready, world.live = true, nil
			eq(subject.scope_acquire(owner), false)
			world.live = true
			package.loaded[SUBJECT] = {}
			world.steps = {}
			eq(subject.scope_acquire(owner), false)
			eq(world.steps, {}, "a replaced module is not asked anything")
			package.loaded[SUBJECT] = subject
			world.at("live", 1, function() package.loaded[SUBJECT] = {} end)
			eq(subject.scope_acquire(owner), false, "replaced while it was asked")
			package.loaded[SUBJECT] = subject
			world.at("ready", 1, function() error("native fault", 0) end)
			eq(subject.scope_acquire(owner), false, "a throwing owner refuses")
			eq(world.scope.idle(), true)
			eq(subject.scope_acquire(owner), true)
			world.steps = {}
			eq(subject.scope_acquire(token(false)), false)
			eq(world.steps, {}, "a held field is not asked again")
		end)
	end)

	helpers.it("releases only for its holder, outside a step and without debt", function()
		with_owner(function(subject, world)
			local owner = token(false)
			eq(subject.scope_release(owner), false, "nothing is held")
			subject.scope_acquire(owner)
			eq(subject.scope_release(token(false)), false)
			for _, debt in ipairs({ true, 1 }) do
				owner.pending = function() return debt end
				eq(subject.scope_release(owner), false)
			end
			owner.pending = function() return false end
			local seen
			world.at("live", 1, function() seen = subject.scope_release(owner) end)
			eq({ type(subject.scope_capture(owner)), seen }, { "table", false })
			eq(world.scope.idle(), false)
			eq(subject.scope_release(owner), true)
			eq(world.scope.idle(), true)
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local t = require("tests.lua.settings_scope.scope_owner.fixture")(helpers)
	helpers.describe("scope owner admission (boundaries)", function()
		register_admission_cases(helpers, t)
		register_refusal_cases(helpers, t)
	end)
end
