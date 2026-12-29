--- tests/unit/updater/engine/install/test_tar_feeder_admission.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder Admission
--- DESCRIPTION:
--- What the feeder requires before it duplicates the sealed archive's reader or
--- starts tar, and the exact command each mode runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

local function untouched(h, label)
	helpers.assert_eq({ h.operation, h.allocations, h.process, h.timer }, { nil, 0 }, label)
end

helpers.describe("archive tar feeder construction", function()
	helpers.it("(feeder-cap) needs a whole positive listing cap, none for the zstd feeder", function()
		for _, cap in ipairs({ false, "4096", 0, -1, 1.5 }) do
			helpers.assert_nil(World.new({ cap = cap }).feeder, tostring(cap))
		end
		helpers.assert_eq(type(World.new({ cap = 1 }).feeder), "function")
		helpers.assert_eq(type(World.new({ ollama = true }).feeder), "function")
		helpers.assert_nil(World.new({ ollama = true, cap = 4096 }).feeder)
		helpers.assert_nil(World.new({ ollama = "yes" }).feeder, "only true selects the zstd feeder")
	end)

	helpers.it("(feeder-capability) refuses a libuv without one of the calls it needs", function()
		local h = World.new()
		for _, name in ipairs({ "new_pipe", "fs_read", "fs_close", "write", "shutdown", "hrtime" }) do
			local held = h.stubs.luv[name]
			h.stubs.luv[name] = nil
			local ok, failure = pcall(World.swapped, h, function()
				return require("updater.engine.archive_tar_feeder").new(h.backend, World.CAP)
			end)
			h.stubs.luv[name] = held
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(tostring(failure), "retained tar native capability unavailable", name)
		end
	end)
end)

helpers.describe("archive tar feeder request", function()
	helpers.it("(feeder-record) feeds only a committed record of known length and deadline", function()
		for index, given in ipairs({
			{ record = false }, { record = "record" }, { record = { committed = true } },
			{ record = { pointer = {}, committed = "yes" } }, { record = { pointer = {} } },
			{ length = false }, { length = "6" }, { length = 0 }, { length = -6 }, { length = 6.5 },
			{ length = 9007199254740992 }, { length = 0 / 0 },
			{ deadline = false }, { deadline = -1 }, { deadline = "5000" },
			{ current = false }, { current = true }, { callback = false }, { callback = "done" },
		}) do
			untouched(World.feed(World.new(), given), "case " .. index)
		end
		helpers.assert_not_nil(World.feed(World.new(), { length = 9007199254740991 }).operation)
	end)

	helpers.it("(feeder-mode) accepts the three tar modes and an absolute extraction folder", function()
		for index, given in ipairs({
			{ mode = "list" }, { mode = false }, { mode = "extract", work_dir = "relative" },
			{ mode = "extract", work_dir = false }, { mode = "extract", work_dir = 7 },
			{ mode = "extract", work_dir = "/a\0b" },
		}) do
			untouched(World.feed(World.new(), given), "case " .. index)
		end
		for _, case in ipairs({
			{ "names", { "-tzf", "-" }, World.CAP },
			{ "verbose", { "-tvzf", "-" }, World.CAP },
			{ "extract", { "-xzf", "-", "-C", World.WORK, "--no-same-owner", "--no-same-permissions" } },
		}) do
			local h = World.feed(World.new(), { mode = case[1] })
			helpers.assert_eq({ h.process.program, h.process.args, h.process.options.max_output_bytes },
				{ "tar", case[2], case[3] }, case[1])
		end
	end)

	helpers.it("(feeder-zstd) extracts only, with the zstd program the runtime owns", function()
		for index, given in ipairs({
			{ mode = "names" }, { mode = "verbose" }, { mode = "extract", work_dir = "relative" },
			{ mode = "extract", work_dir = 7 }, { mode = "extract", work_dir = "/a\0b" },
		}) do
			untouched(World.feed(World.new({ ollama = true }), given), "case " .. index)
		end
		untouched(World.feed(World.new({ ollama = true, zstd = false }), { mode = "extract" }), "no zstd")
		local h = World.feed(World.new({ ollama = true }), { mode = "extract" })
		helpers.assert_eq({ h.process.args, h.process.options.max_output_bytes },
			{ { "--use-compress-program=zstd", "--extract", "--file", "-", "--directory", World.WORK,
				"--no-same-owner", "--no-same-permissions" } })
	end)

	helpers.it("(feeder-admission) acquires nothing once consent or the deadline is gone", function()
		for index, spoil in ipairs({
			function(h) h.active = false end,
			function(h) h.active = "yes" end,
			function(h) h.current_hook = function() error("source failed") end end,
			function(h) h.clock_fails = true end,
			function(h) h.now_ms = World.DEADLINE_MS end,
			function(h) h.now_ms = -1 end,
		}) do
			local h = World.new()
			spoil(h)
			untouched(World.feed(h), "case " .. index)
		end
		local inside = World.new()
		inside.now_ms = World.DEADLINE_MS - 1
		helpers.assert_not_nil(World.feed(inside).operation)
	end)

	helpers.it("(feeder-acquisition) duplicates the reader and arms the timer within the deadline", function()
		local h = World.feed(World.new())
		helpers.assert_true(h.allocated.pointer == h.record.pointer)
		helpers.assert_eq({ h.allocated.deadline, h.timer_deadline, h.allocations },
			{ World.DEADLINE_MS, World.DEADLINE_MS, 1 })
		local options = h.process.options
		helpers.assert_true(options.stdin_owner.handle == h.pipe, "tar reads the private pipe")
		helpers.assert_contains(options.owner, "retained-tar:")
		helpers.assert_eq(options.authorized(), true)
		h.active = false
		helpers.assert_eq(options.authorized(), false)
	end)
end)
