--- tests/unit/core/process/contract/test_owned_program_admission.lua

--- ==============================================================================
--- MODULE: Owned Program Admission
--- DESCRIPTION:
--- Which requests reach the supervisor, the exact request it receives, and the
--- answers of a handle that owns nothing.
---
--- WHY:
--- The supervisor runs what it is asked to. A path that is not absolute, a proof
--- cut short or an argument list with a hole must stop before any process exists.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.owned_program_world")

local function boom() error("boom", 0) end

--- Asserts that a handle owns nothing and says so.
local function assert_refused(f, handle, label)
	local observed = 0
	helpers.assert_eq({ handle.start(), handle.isSettled(), handle.hasCleanupDebt() }, { false, true, false }, label)
	helpers.assert_eq({ handle.terminate() }, { true, "settled" }, label)
	helpers.assert_eq({ handle.onSettled("text"), handle.onSettled(function() observed = observed + 1 end), observed }, { false, true, 1 }, label)
	helpers.assert_eq({ f.calls, f.results, next(f.runner._active_tasks) }, { {}, {}, nil }, label)
end

helpers.describe("owned program: a request", function()
	helpers.it("reaches the supervisor with its version and its proof", function()
		World.with(function(f)
			local handle = f.spawn()
			helpers.assert_eq({ f.given[1], f.given[2], f.given[5], f.given[6], f.given[7] }, { "/helper", { "--owned-program-worker" }, nil, true, true })
			helpers.assert_eq({ f.given.n, f.request }, { 7, { version = 1, executable = "/bin/tool", arguments = { list = { "one", "" } },
				source_path = "/private/tool", source_sha256 = World.SOURCE.source_sha256 } })
			helpers.assert_eq(f.runner._active_tasks, { [handle] = true })
			helpers.assert_eq({ handle.start(), f.took(), f.asked }, { true, { "start", "set_input REQUEST\n" }, 1 })
		end)
	end)

	helpers.it("is refused when any part of it is unusable", function()
		local digest = World.SOURCE.source_sha256
		for _, changes in ipairs({
			{ transport = "none" }, { admitted = "none" }, { executable = "none" }, { executable = "bin" }, { executable = "/b\0" }, { executable = "\0/b" },
			{ arguments = "none" }, { arguments = { "a", 5 } }, { arguments = { "a\0" } }, { arguments = { [2] = "b" } },
			{ arguments = { "a", nil, "c" } }, { arguments = { "a", [0] = "z" } }, { arguments = { "a", [1.5] = "z" } }, { arguments = { "a", name = "z" } },
			{ source = "none" }, { source = { source_sha256 = digest } }, { source = { source_path = "tool", source_sha256 = digest } },
			{ source = { source_path = "/tool" } }, { source = { source_path = "/tool", source_sha256 = digest .. "a" } },
			{ source = { source_path = "/tool", source_sha256 = digest:sub(2) } }, { source = { source_path = "/tool", source_sha256 = "g" .. digest:sub(2) } },
		}) do
			World.with(function(f) assert_refused(f, f.spawn(changes), helpers.inspect and helpers.inspect(changes) or nil) end)
		end
	end)

	helpers.it("is refused when the helper or the request cannot be made", function()
		for _, change in ipairs({
			function(f) f.helper = boom end, function(f) f.helper = nil end, function(f) f.encode = boom end, function(f) f.encode = function() end end,
			function(f) f.on.transport = function() end end, function(f) f.settled = true end,
		}) do
			World.with(function(f)
				change(f)
				assert_refused(f, f.spawn())
			end)
		end
	end)

	helpers.it("may have no argument", function()
		World.with(function(f) helpers.assert_eq(f.spawn({ arguments = {} }).start(), true) end)
	end)
end)

helpers.describe("owned program: the supervisor", function()
	helpers.it("is available with a helper and native tasks", function()
		World.with(function(f)
			helpers.assert_eq(f.runner.available(), true)
			for _, helper in ipairs({ boom, false, 5 }) do
				f.helper = helper
				helpers.assert_eq(f.runner.available(), false)
			end
		end)
		for _, native in ipairs({ false, {}, { task = {} }, { task = { new = "text" } } }) do
			World.with(function()
				_G.hs, package.loaded[World.MODULE] = native or nil, nil
				helpers.assert_eq(require(World.MODULE).available(), false)
			end)
		end
	end)
end)

return true
