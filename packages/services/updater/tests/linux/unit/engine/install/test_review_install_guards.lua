--- tests/unit/updater/engine/install/test_review_install_guards.lua

--- ==============================================================================
--- MODULE: Owned Install Review Guards
--- DESCRIPTION:
--- A smoke child whose admission was refused, or that no timer could watch,
--- never counts as a success even when it exits cleanly while being killed. A
--- pending owned install is retained when its caller drops it, a finished one
--- releases what it held, and only functions are accepted as listeners.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")
local Owned = require("tests.support.updater.owned_child_world")

local ROLLED_BACK = { { false, "updated wrapper smoke failed; previous installation restored" } }

--- The child running now exits cleanly in the very call that kills it.
local function exits_when_killed(h)
	local child = Owned.child(h)
	child.terminated = setmetatable({}, { __newindex = function(list, key, value)
		rawset(list, key, value)
		child.exit(0)
	end })
end

local function collect()
	collectgarbage("collect")
	collectgarbage("collect")
end

--- A child that never answers and drops whatever it is given.
local function silent_child()
	return {
		is_settled = function() return false end,
		request_cancel = function() return true end,
		on_settled = function() return true end,
	}
end

--- A child that has already answered and settled.
local function answered_child(done, result)
	done(result)
	return {
		is_settled = function() return true end,
		request_cancel = function() return true end,
		on_settled = function(_, listener) listener(); return true end,
	}
end

local function install_with(factory)
	local installer = helpers.load_module("updater.engine.installer")
	return installer.install_owned({ context = World.context(), expected_version = "4.0.0", reservation = "r",
		factory = factory }, function() end)
end

--- Registers a listener only the operation's own state can keep alive.
local function weak_listener(operation)
	local held = setmetatable({}, { __mode = "v" })
	local mark = {}
	local listener = function() return mark end
	held[1] = listener
	assert(operation:on_settled(listener))
	return held
end

local function silent_factory(admitted)
	return {
		install_current = function() return admitted end,
		install_feed = silent_child,
		finish_install = silent_child,
	}
end

helpers.describe("owned smoke child verdict", function()
	helpers.it("(review-smoke-refused) rolls back a smoke refused once that exits cleanly", function()
		local refusals = 0
		local h = Owned.start({ current = function()
			if refusals == 0 then return true end
			refusals = refusals - 1
			return false
		end })
		Owned.exit(h, 0)
		exits_when_killed(h)
		refusals = 1
		h.timers[#h.timers].tick()
		helpers.assert_eq(h.answers, ROLLED_BACK)
		helpers.assert_true(h.world.old_is_live())
	end)

	helpers.it("(review-smoke-unwatched) rolls back a smoke no timer could watch", function()
		local armed, h = 0, nil
		h = Owned.start({ timer_start = function()
			armed = armed + 1
			if armed < 2 then return end
			exits_when_killed(h)
			error("timer refused")
		end })
		-- The first child's exit launches the smoke, whose timer refuses to arm.
		Owned.child(h).exit(0)
		h.timers[1].tick()
		helpers.assert_eq(h.answers, ROLLED_BACK)
		helpers.assert_true(h.world.old_is_live())
	end)
end)

helpers.describe("owned install listeners", function()
	helpers.it("(review-listener-type) accepts only a function, running or refused", function()
		for _, admitted in ipairs({ true, false }) do
			local factory = silent_factory(admitted)
			if not admitted then
				factory.finish_install = function(_, _, done) return answered_child(done, { ok = true }) end
			end
			local operation = install_with(factory)
			helpers.assert_eq(operation:is_settled(), not admitted)
			helpers.assert_eq(operation:on_settled(7), false)
		end
	end)

	helpers.it("(review-retained) keeps a pending install its caller dropped", function()
		for _, admitted in ipairs({ true, false }) do
			local held = weak_listener(install_with(silent_factory(admitted)))
			collect()
			helpers.assert_true(held[1] ~= nil, "admitted " .. tostring(admitted))
		end
	end)

	helpers.it("(review-released) frees the reader of a finished refusal", function()
		local held = setmetatable({}, { __mode = "v" })
		local factory = silent_factory(false)
		factory.finish_install = function(_, _, done)
			local child = answered_child(done, { ok = true })
			held[1] = child
			return child
		end
		install_with(factory)
		collect()
		helpers.assert_eq(held[1], nil)
	end)

	helpers.it("(review-listeners-freed) drops the listeners once it has told them", function()
		for _, admitted in ipairs({ true, false }) do
			local reader, answer, settled, listen = nil, nil, false, nil
			local function later(done)
				answer = done
				return {
					is_settled = function() return settled end,
					request_cancel = function() return true end,
					on_settled = function(_, listener) listen = listener; return true end,
				}
			end
			local factory = { install_current = function() return admitted end,
				install_feed = function(_, _, _, done) return later(done) end,
				finish_install = function(_, _, done)
					if admitted then return answered_child(done, { ok = true }) end
					return later(done)
				end }
			local operation = install_with(factory)
			reader = weak_listener(operation)
			answer({ ok = not admitted })
			settled = true
			listen()
			collect()
			helpers.assert_eq({ operation:is_settled(), reader[1] }, { true })
		end
	end)
end)
