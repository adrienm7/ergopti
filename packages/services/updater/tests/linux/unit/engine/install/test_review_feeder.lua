--- tests/unit/updater/engine/install/test_review_feeder.lua

--- ==============================================================================
--- MODULE: Tar Feeder Review Guards
--- DESCRIPTION:
--- A refused reader close stops tar, the first answer of a close stands, a read
--- that threw still names its stage once its callback retires it, a process
--- over at once is still answered, and the feeder retains an unfinished feed,
--- then releases a finished one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

local function collect()
	collectgarbage("collect")
	collectgarbage("collect")
end

--- A function only its holder can keep alive.
local function weak_listener(register)
	local held = setmetatable({}, { __mode = "v" })
	local mark = {}
	local listener = function() return mark end
	held[1] = listener
	assert(register(listener))
	return held
end

--- The modeled owners and requests forget every callback they were given.
local function forget(h)
	h.operation, h.timer, h.supervisor, h.expire, h.pipe, h.process = nil, nil, nil, nil, nil, nil
	h.pending = {}
end

--- The pipe owner handed to tar, held weakly once the modeled process forgets it.
local function weak_input(h)
	local held = setmetatable({ h.process.options.stdin_owner }, { __mode = "v" })
	h.process = { done = h.process.done }
	return held
end

helpers.describe("tar feeder reader close", function()
	helpers.it("(review-close-refused) stops tar when the reader cannot be closed", function()
		local h = World.feed(World.new({ submit = { close = function() return nil end } }))
		local input = h.process.options.stdin_owner
		World.stream(h)
		helpers.assert_eq({ h.supervisor.cancels, input:result().ok }, { 1, false })
	end)

	helpers.it("(review-close-twice) keeps the first answer of a close that answers twice", function()
		local h = World.feed(World.new({ submit = { close = function(_, fields)
			fields.done("EIO: close")
			fields.done(nil)
			return {}
		end } }))
		World.stream(h)
		World.finish(h)
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 0, false })
	end)

	helpers.it("(review-read-threw) names the read stage once the late callback retires it", function()
		local held
		local h = World.feed(World.new({ submit = { read = function(_, fields)
			held = fields
			error("submit failed")
		end } }))
		held.done(nil, "abc")
		World.finish(h)
		helpers.assert_eq({ #h.results, h.results[1].ok, h.results[1].receipt.stage }, { 1, false, "file_read" })
	end)
end)

helpers.describe("tar feeder over a process that is over at once", function()
	helpers.it("(review-over-at-once) still answers when tar ended before the start returned", function()
		local h
		--- A supervisor or timer that is already settled and tells its listener at once.
		local function over(actor)
			actor.physical = true
			actor.on_settled = function(_, listener) listener(); return true end
			return actor
		end
		h = World.new({ shape = { timer = over, supervisor = function(actor)
			h.process.options.stdin_owner:cancel()
			h.process.done({ ok = false, stdout = "" })
			return over(actor)
		end }, submit = { close = function(_, fields) fields.done(nil); return {} end } })
		World.feed(h)
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 1, true })
		helpers.assert_eq(h.results[1].ok, false)
	end)
end)

helpers.describe("tar feeder retention", function()
	helpers.it("(review-feed-retained) keeps an uncertain feed and its pipe after the caller leaves", function()
		local h = World.feed(World.new({ shape = { supervisor = function() return nil end } }))
		local feeder = h.feeder
		local listener = weak_listener(function(fn) return h.operation:on_settled(fn) end)
		local input = weak_input(h)
		forget(h)
		collect()
		helpers.assert_true(type(feeder) == "function")
		helpers.assert_true(listener[1] ~= nil, "the unfinished feed")
		helpers.assert_true(input[1] ~= nil, "its pipe")
	end)

	helpers.it("(review-feed-released) frees a delivered feed", function()
		local h = World.feed(World.new())
		local feeder = h.feeder
		local input = weak_input(h)
		World.stream(h)
		World.finish(h)
		helpers.assert_eq(h.operation:is_settled(), true)
		forget(h)
		collect()
		helpers.assert_true(type(feeder) == "function")
		helpers.assert_eq(input[1], nil)
	end)

	helpers.it("(review-feed-listeners) drops the listeners it has told", function()
		local h = World.feed(World.new())
		local input = h.process.options.stdin_owner
		local reader = weak_listener(function(fn) return input:on_settled(fn) end)
		local whole = weak_listener(function(fn) return h.operation:on_settled(fn) end)
		World.stream(h)
		World.finish(h)
		collect()
		helpers.assert_eq({ h.operation:is_settled(), input:is_settled() }, { true, true })
		helpers.assert_eq({ reader[1], whole[1] }, {})
	end)
end)
