--- _shared/tests/lua/settings_scope/scope_owner/fixture.lua

--- ==============================================================================
--- MODULE: Scope Owner Boundary Fixture
--- DESCRIPTION:
--- One installed owner over a recording world whose every step can be hooked.
--- ==============================================================================

local ScopeOwner = require("settings.engine.scope.owner")

local SUBJECT = "tests.virtual.scope_owner_boundary"
local METHODS = { "scope_acquire", "scope_release", "scope_capture", "scope_apply", "scope_restore", "scope_forget" }

--- Builds the helpers of one driver suite.
--- @param helpers table Driver test API.
--- @return table fixture
return function(helpers)
	local eq = helpers.assert_eq
	--- The refusal text without the source position the runtime puts before it.
	local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	local function token(debt) return { pending = function() return debt end } end

	--- Runs body with one owner loaded. world.steps counts state() and live()
	--- calls, and world.hook(kind, count) runs inside each of them.
	local function with_owner(body)
		local previous = package.loaded[SUBJECT]
		local subject = {}
		local world = { value = "a", second = 1, stable = 1, identity = {}, ready = true, live = true, steps = {}, published = {} }
		local function step(kind)
			world.steps[kind] = (world.steps[kind] or 0) + 1
			if world.hook then world.hook(kind, world.steps[kind]) end
		end
		--- Runs change at the count-th call of kind from now on, once.
		function world.at(kind, count, change)
			world.steps = {}
			world.hook = function(seen, index)
				if seen == kind and index == count then world.hook = nil; change() end
			end
		end
		world.scope = ScopeOwner.new({ name = SUBJECT, module = subject })
		world.scope.install({
			state = function()
				step("state")
				return { value = world.value, second = world.second, stable = world.stable, identity = world.identity }
			end,
			identity = { "identity" }, stable = { "stable" }, published = { "value", "second" },
			ready = function(owner) step("ready"); world.asked = owner; return world.ready end,
			live = function() step("live"); return world.live end,
			accept = function(value)
				if value == "extra" then return { value = "b", stable = 2 } end
				if value == "raise" then error("unknown value", 0) end
				if value == "text" then return "b" end
				if value == "z" then return nil end
				return { value = value, second = world.next_second or 2 }
			end,
			publish = function(target)
				world.published[#world.published + 1] = { target.value, target.second }
				step("publish")
				if world.refuse then error("native refusal", 0) end
				world.value, world.second = world.landed or target.value, target.second
				if world.interrupt then error("interrupted", 0) end
			end,
		})
		package.loaded[SUBJECT] = subject
		local called, failure = xpcall(body, debug.traceback, subject, world)
		package.loaded[SUBJECT] = previous
		if not called then error(failure, 0) end
	end

	--- The ways a publication is disturbed, with the value an unexpected landing reports.
	local function disruptions(landed)
		return {
			refused = function(world) world.refuse = true end, interrupted = function(world) world.interrupt = true end,
			other_value = function(world) world.landed = landed end,
					replaced = function(world) world.at("publish", 1, function() package.loaded[SUBJECT] = {} end) end,
					dead = function(world) world.at("publish", 1, function() world.live = false end) end,
					moved = function(world) world.at("publish", 1, function() world.stable = 9 end) end,
		}
	end

	return { SUBJECT = SUBJECT, METHODS = METHODS, eq = eq, refuses = refuses, token = token,
		with_owner = with_owner, disruptions = disruptions }
end
