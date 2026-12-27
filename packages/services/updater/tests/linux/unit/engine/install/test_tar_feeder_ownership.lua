--- tests/unit/updater/engine/install/test_tar_feeder_ownership.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder Native Ownership
--- DESCRIPTION:
--- A native resource the feeder cannot prove closed keeps the operation open: it
--- never reports an end it did not see. A refused one ends the operation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

local function throws() error("port failed") end

--- Settles whatever was acquired; true when the operation then ended.
local function settle_all(h)
	if h.pending.read then World.answer(h, "read", nil, "abc") end
	if h.pending.close then World.answer(h, "close") end
	if h.process and h.process.done then h.process.done({ ok = false, stdout = "" }) end
	if h.timer and h.timer.settle then h.timer.settle() end
	if h.supervisor and h.supervisor.settle then h.supervisor.settle() end
	return h.operation:is_settled()
end

local function ends(setup, label)
	local h = World.feed(World.new(setup))
	helpers.assert_not_nil(h.operation, label)
	helpers.assert_eq({ settle_all(h), #h.results, h.results[1] and h.results[1].ok }, { true, 1, false }, label)
	return h
end

local function stays_open(setup, label)
	local h = World.feed(World.new(setup))
	helpers.assert_not_nil(h.operation, label)
	helpers.assert_eq({ settle_all(h), #h.results }, { false, 0 }, label)
	return h
end

local function without(name)
	return function(actor) actor[name] = nil; return actor end
end

helpers.describe("archive tar feeder reader allocation", function()
	helpers.it("(feeder-reader) ends without starting reads when no reader was given", function()
		for index, allocate in ipairs({
			function(_, output) output[0] = -1; return 0 end,
			function(_, output) output[0] = 7; return 1 end,
			function() return -1 end,
		}) do
			local h = ends({ allocate = allocate }, "allocation " .. index)
			helpers.assert_eq({ h.counts.read, h.counts.close }, {}, "allocation " .. index)
		end
		local first = ends({ allocate = function(_, output) output[0] = 0; return 0 end, submit = {
			read = function() return nil end } }, "descriptor zero is a reader")
		helpers.assert_eq(first.counts.close, 1)
	end)

	helpers.it("(feeder-reader) never claims a thrown allocation as closed", function()
		local h = stays_open({ allocate = throws }, "allocation threw")
		helpers.assert_nil(h.counts.read)
	end)
end)

helpers.describe("archive tar feeder timer and pipe", function()
	helpers.it("(feeder-timer) stays open without a timer it can follow", function()
		for index, shape in ipairs({ function() return nil end, throws, without("is_settled"), without("cancel"),
			without("on_settled") }) do
			local h = stays_open({ shape = { timer = shape } }, "timer " .. index)
			helpers.assert_nil(h.counts.read, "timer " .. index)
		end
	end)

	helpers.it("(feeder-timer) stops tar when its timer did not arm", function()
		for index, shape in ipairs({
			function(actor) actor.started = false; return actor end,
			function(actor)
				local keep = actor.on_settled
				actor.on_settled = function(self, listener) keep(self, listener); return false end
				return actor
			end,
			function(actor) actor.on_settled = throws; return actor end,
		}) do
			local h = ends({ shape = { timer = shape } }, "timer " .. index)
			helpers.assert_nil(h.counts.read, "timer " .. index)
		end
	end)

	helpers.it("(feeder-pipe) starts no process without a pipe", function()
		local refused = World.feed(World.new({ pipe_port = function() return nil end }))
		helpers.assert_nil(refused.process)
		World.answer(refused, "close")
		refused.timer.settle()
		helpers.assert_eq({ refused.operation:is_settled(), #refused.results }, { true, 1 })
		for index, port in ipairs({ throws, function() return "half a pipe" end }) do
			local h = stays_open({ pipe_port = port }, "pipe " .. index)
			helpers.assert_nil(h.process, "pipe " .. index)
		end
	end)
end)

helpers.describe("archive tar feeder process and requests", function()
	helpers.it("(feeder-process) stays open for a process it cannot follow", function()
		for index, shape in ipairs({ function() return nil end, throws, without("is_settled"), without("on_settled"),
			without("cancel") }) do
			local h = stays_open({ shape = { supervisor = shape } }, "process " .. index)
			helpers.assert_nil(h.counts.read, "process " .. index)
		end
	end)

	helpers.it("(feeder-process) cancels a process that did not start or cannot be watched", function()
		for index, shape in ipairs({
			function(actor) actor.started = false; return actor end,
			function(actor)
				local keep = actor.on_settled
				actor.on_settled = function(self, listener) keep(self, listener); return "yes" end
				return actor
			end,
		}) do
			local h = ends({ shape = { supervisor = shape } }, "process " .. index)
			helpers.assert_eq({ h.supervisor.cancels, h.counts.read }, { 1 }, "process " .. index)
		end
	end)

	helpers.it("(feeder-request) stops when a read cannot be submitted", function()
		local refused = ends({ submit = { read = function() return nil end } }, "no request")
		helpers.assert_eq(refused.supervisor.cancels, 1)
		local lost = World.feed(World.new({ submit = { read = throws } }))
		helpers.assert_eq(lost.supervisor.cancels, 1)
		helpers.assert_eq({ settle_all(lost), lost.pending.close }, { false }, "the lost read may still use the reader")
	end)

	helpers.it("(feeder-request) keeps an answer given while the request was submitted", function()
		local h = World.feed(World.new({ submit = { read = function(world, fields)
			if world.answered then world.pending.read = fields; return {} end
			world.answered = true
			fields.done(nil, "abc")
			return nil
		end } }))
		helpers.assert_eq(h.pending.write.chunk, "abc")
		helpers.assert_eq(h.supervisor.cancels, 0)
	end)

	helpers.it("(feeder-close) never claims a reader it could not close", function()
		for index, close in ipairs({ function() return nil end, function() return false end, throws }) do
			local h = World.feed(World.new({ submit = { close = close } }))
			World.stream(h)
			h.process.done({ ok = true, stdout = "" })
			h.timer.settle()
			h.supervisor.settle()
			helpers.assert_eq({ h.operation:is_settled(), #h.results, h.supervisor.cancels }, { false, 0, 1 }, index)
		end
		local failing = World.feed(World.new())
		World.stream(failing)
		failing.process.done({ ok = true, stdout = "" })
		World.answer(failing, "close", "EBADF: bad descriptor")
		failing.timer.settle()
		failing.supervisor.settle()
		helpers.assert_eq({ failing.operation:is_settled(), #failing.results }, { false, 0 })
	end)

	helpers.it("(feeder-close) takes a close confirmed while it was submitted", function()
		local h = World.feed(World.new({ submit = { close = function(_, fields) fields.done(); return {} end } }))
		World.stream(h)
		World.finish(h)
		helpers.assert_eq({ h.operation:is_settled(), h.results[1].ok }, { true, true })
	end)

	helpers.it("(feeder-settlement) does not end on an owner whose answer fails", function()
		for _, name in ipairs({ "timer", "supervisor" }) do
			local h = World.feed(World.new())
			World.stream(h)
			h.probes[name] = throws
			World.finish(h)
			helpers.assert_eq({ h.operation:is_settled(), #h.results }, { false, 0 }, name)
		end
	end)
end)
