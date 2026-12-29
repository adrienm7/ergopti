--- tests/unit/updater/engine/install/test_tar_feeder_reentrancy.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder Reentrancy
--- DESCRIPTION:
--- Consent, clock and settlement questions may call back into the feeder, and
--- native callbacks may come twice: nothing is read, written or reported from
--- inside a question, after a stop, or a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

local function reader_input(h) return h.process.options.stdin_owner end

--- A started feed whose supervisor runs action while it is being started.
local function during_start(action, setup)
	local h
	setup = setup or {}
	setup.shape = setup.shape or {}
	setup.shape.supervisor = function(actor)
		action(h)
		return actor
	end
	h = World.new(setup)
	return World.feed(h)
end

helpers.describe("archive tar feeder capability", function()
	helpers.it("(feeder-capability) needs the process, the deadline and the reader allocator", function()
		for _, strip in ipairs({
			function(h) h.stubs["core.process.adapters.owned_process"].start = nil end,
			function(h) h.stubs["core.network.engine.managed_http_deadline"].start = nil end,
			function(h) h.backend.symbols.allocate_reader = nil end,
		}) do
			local h = World.new()
			strip(h)
			local ok = pcall(World.swapped, h, function()
				return require("updater.engine.archive_tar_feeder").new(h.backend, World.CAP)
			end)
			helpers.assert_eq(ok, false)
		end
	end)

	helpers.it("(feeder-clock) admits a machine that has been up for weeks, from its first instant", function()
		for _, now in ipairs({ 0, 0.5, 5e9 }) do
			local h = World.new()
			h.now_ms = now
			helpers.assert_not_nil(World.feed(h, { deadline = 6e9 }).operation, tostring(now))
		end
	end)

	helpers.it("(feeder-pipe) opens a plain pipe", function()
		local given
		local h = World.new()
		h.stubs.luv.new_pipe = function(ipc) given = ipc; return newproxy() end
		h.feeder = World.swapped(h, function()
			return require("updater.engine.archive_tar_feeder").new(h.backend, World.CAP)
		end)
		World.feed(h)
		helpers.assert_eq(given, false)
	end)

	helpers.it("(feeder-reader) takes no descriptor the allocator did not write", function()
		local h = World.feed(World.new({ allocate = function() return 0 end }))
		helpers.assert_eq({ h.counts.read, h.counts.close }, {})
	end)
end)

helpers.describe("archive tar feeder consent questions", function()
	helpers.it("(feeder-probe) refuses a consent asked from inside the consent question", function()
		local h = World.feed(World.new())
		local authorized, inside = h.process.options.authorized, nil
		h.current_hook = function(world)
			world.current_hook = nil
			inside = authorized()
			return true
		end
		helpers.assert_eq({ authorized(), inside }, { true, false })
	end)

	helpers.it("(feeder-probe) writes nothing when the writer is stopped during the question", function()
		local h = World.feed(World.new())
		h.current_hook = function(world)
			world.current_hook = nil
			reader_input(world):cancel()
			return true
		end
		World.answer(h, "read", nil, "abc")
		helpers.assert_nil(h.pending.write)
		helpers.assert_not_nil(h.pending.close)
	end)

	helpers.it("(feeder-consent) reads no further when consent goes between a write and a read", function()
		local h = World.feed(World.new())
		World.answer(h, "read", nil, "abc")
		local asked = 0
		h.current_hook = function()
			asked = asked + 1
			return asked < 2
		end
		World.answer(h, "write")
		helpers.assert_eq({ h.pending.read, h.supervisor.cancels }, { nil, 1 })
		World.answer(h, "close")
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq(h.results[1].receipt.stage, "file_read")
	end)

	helpers.it("(feeder-stopped) is never authorized again once it failed", function()
		local h = World.feed(World.new())
		h.operation:cancel()
		helpers.assert_eq({ h.process.options.authorized(), reader_input(h):result().ok }, { false, false })
	end)

	helpers.it("(feeder-start-cancel) starts no read for a writer stopped while the process started", function()
		local h = during_start(function(world) reader_input(world):cancel() end)
		helpers.assert_eq({ h.counts.read, h.supervisor.cancels }, { nil, 0 })
	end)

	helpers.it("(feeder-start-refused) refuses the process any consent without a reader", function()
		local consent
		during_start(function(world) consent = world.process.options.authorized() end,
			{ allocate = function() return 1 end })
		helpers.assert_eq(consent, false)
	end)

	helpers.it("(feeder-input-cancel) leaves a late read to the writer's stop alone", function()
		local h = World.feed(World.new())
		reader_input(h):cancel()
		World.answer(h, "read", nil, "abc")
		helpers.assert_eq({ h.supervisor.cancels, h.pending.write }, { 0 })
	end)

	helpers.it("(feeder-writer-listener) tells the supervisor only once the reader is closed", function()
		local told = 0
		local h = during_start(function(world)
			reader_input(world):on_settled(function() told = told + 1 end)
		end)
		helpers.assert_eq(told, 0)
		World.stream(h)
		helpers.assert_eq(told, 0)
		World.answer(h, "close")
		helpers.assert_eq(told, 1)
	end)
end)

helpers.describe("archive tar feeder repeated callbacks", function()
	helpers.it("(feeder-repeat) takes a read answered twice only once", function()
		local h = World.feed(World.new())
		local read = World.answer(h, "read", nil, "abc")
		read.done(nil, "def")
		helpers.assert_eq({ h.counts.write, h.pending.write.chunk }, { 1, "abc" })
	end)

	helpers.it("(feeder-repeat) takes a close answered twice only once", function()
		local h = World.feed(World.new())
		World.stream(h)
		local close = World.answer(h, "close")
		close.done("EBADF")
		World.finish(h, { ok = true, stdout = "" })
		helpers.assert_eq({ h.results[1].ok, h.supervisor.cancels }, { true, 0 })
	end)

	helpers.it("(feeder-close-refused) never claims a close its request refused", function()
		local h = World.feed(World.new({ submit = { close = function(_, fields) fields.done() end } }))
		h.timer.physical, h.supervisor.physical = true, true
		World.stream(h)
		h.process.done({ ok = true, stdout = "" })
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 0, false })
	end)

	helpers.it("(feeder-close-error) stops tar when the reader cannot be closed", function()
		local h = World.feed(World.new())
		World.stream(h)
		World.answer(h, "close", "EBADF")
		helpers.assert_eq(h.supervisor.cancels, 1)
	end)

	helpers.it("(feeder-late-report) answers a report arriving after the process settled", function()
		local h = World.feed(World.new())
		World.stream(h)
		World.answer(h, "close")
		h.supervisor.settle()
		h.timer.physical = true
		h.process.done({ ok = true, stdout = "names" })
		helpers.assert_eq({ #h.results, h.results[1].stdout }, { 1, "names" })
	end)

	helpers.it("(feeder-report-reentry) withholds the listing of a process that reports again", function()
		local h = World.feed(World.new())
		World.stream(h)
		h.process.done({ ok = true, stdout = "first" })
		World.answer(h, "close")
		h.current_hook = function(world)
			world.current_hook = nil
			world.process.done({ ok = true, stdout = "second" })
			return true
		end
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq({ h.results[1].ok, h.results[1].stdout }, { false })
	end)

	helpers.it("(feeder-exit-code) keeps a failing zstd exit status", function()
		local h = World.complete({ ollama = true }, { mode = "extract" }, { ok = false, stdout = "", exit_code = 1 })
		helpers.assert_eq(h.results[1].exit_code, 1)
	end)
end)

helpers.describe("archive tar feeder reentrant settlement", function()
	helpers.it("(feeder-drain) reports nothing from inside a settlement question", function()
		local h = World.feed(World.new())
		World.stream(h)
		h.process.done({ ok = true, stdout = "" })
		World.answer(h, "close")
		h.timer.physical, h.supervisor.physical = true, true
		local inside
		h.probes.supervisor = function(world)
			world.probes.supervisor = nil
			for _, listener in ipairs(world.timer.listeners) do listener() end
			inside = #world.results
		end
		for _, listener in ipairs(h.supervisor.listeners) do listener() end
		helpers.assert_eq({ inside, #h.results }, { 0, 1 })
	end)

	helpers.it("(feeder-unarmed) starts no report before the process is over", function()
		local h = World.feed(World.new({ shape = { timer = function(actor)
			actor.started, actor.physical = false, true
			return actor
		end }, submit = { close = function(_, fields) fields.done(); return {} end } }))
		helpers.assert_eq({ #h.results, h.supervisor.cancels }, { 0, 1 })
		h.supervisor.settle()
		helpers.assert_eq({ #h.results, h.results[1].ok, h.results[1].receipt.stage }, { 1, false, "file_read" })
	end)

	helpers.it("(feeder-refused-read) names the reader when a read could not be submitted", function()
		local h = World.feed(World.new({ submit = { read = function() return nil end } }))
		World.answer(h, "close")
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq(h.results[1].receipt.stage, "file_read")
	end)
end)
