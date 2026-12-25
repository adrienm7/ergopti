--- tests/unit/core/network/adapters/pac/test_pac_engine_heap.lua

--- ==============================================================================
--- MODULE: PAC Engine Heap Over a Scripted Engine
--- DESCRIPTION:
--- The accounting allocator of core/network/adapters/pac_runtime.lua, block by block:
--- the heap cap, resizes, a system without memory, and the release of the native
--- callbacks once the engine is gone.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")
local Ports = require("tests.support.core.network.pac_engine_ports")

-- Native callbacks run from this file's calls: a compiled caller would forbid them.
if jit then jit.off(true, true) end

--- Whether an evaluation whose script runs `body` is admitted.
--- @param body function
--- @param options table|nil
--- @return boolean
local function admitted(body, options)
	local proxies, refusal, _, Runtime = Ports.evaluate(Ports.answering(body), options)
	helpers.assert_eq(refusal, not proxies and Runtime.EVALUATION_FAILED or nil)
	return proxies ~= nil
end

helpers.describe("PAC engine calls: the heap cap", function()
	helpers.it("(pac-engine-calls) counts each block with its 16-byte header against the cap", function()
		--- Allocates and releases blocks of the given sizes at once.
		local function blocks(...)
			local sizes = { ... }
			return function(world)
				local held = {}
				for index, size in ipairs(sizes) do held[index] = world.allocate(nil, size) end
				for index = 1, #sizes do if held[index] ~= nil then world.release(nil, held[index]) end end
			end
		end
		local cap = { limits = { max_heap_bytes = 200 } }
		helpers.assert_true(admitted(blocks(184), cap))
		helpers.assert_true(not admitted(blocks(185), cap))
		helpers.assert_true(admitted(blocks(84, 84), cap))
		helpers.assert_true(not admitted(blocks(84, 85), cap))
		helpers.assert_true(admitted(blocks(0), cap), "an empty block is no refusal")
		helpers.assert_true(admitted(function(world)
			for _ = 1, 3 do blocks(184)(world) end
			world.release(nil, nil)
			helpers.assert_true(world.allocate(nil, 0) == nil)
		end, cap), "a released block gives its bytes back")
	end)

	helpers.it("(pac-engine-calls) keeps content, alignment and the count across a resize", function()
		local cap = { limits = { max_heap_bytes = 200 } }
		--- Runs one resize scenario: from, to, then a second block of `rest`.
		local function moved(from, to, rest)
			return function(world)
				local block = world.resize(nil, nil, from)
				helpers.assert_eq(tonumber(ffi.cast("uintptr_t", block)) % 16, 0)
				ffi.copy(block, "abcdefg", 8)
				local next_block = world.resize(nil, block, to)
				if next_block == nil then world.release(nil, block); return end
				helpers.assert_eq(ffi.string(next_block), "abcdefg")
				local second = world.allocate(nil, rest)
				if second ~= nil then world.release(nil, second) end
				world.release(nil, next_block)
			end
		end
		helpers.assert_true(admitted(moved(20, 184, 0), cap))
		helpers.assert_true(not admitted(moved(20, 185, 0), cap))
		helpers.assert_true(not admitted(moved(180, 185, 0), cap), "a small growth counts its header too")
		helpers.assert_true(admitted(moved(20, 100, 68), cap))
		helpers.assert_true(not admitted(moved(20, 100, 69), cap))
		helpers.assert_true(admitted(moved(100, 20, 148), cap))
		helpers.assert_true(not admitted(moved(100, 20, 149), cap))
		helpers.assert_true(admitted(moved(184, 184, 0), cap))
		helpers.assert_true(not admitted(function(world) helpers.assert_true(world.resize(nil, nil, 185) == nil) end, cap))
		helpers.assert_true(admitted(function(world)
			helpers.assert_true(world.resize(nil, nil, 0) == nil)
			local aligned = world.allocate(nil, 8)
			helpers.assert_eq(tonumber(ffi.cast("uintptr_t", aligned)) % 16, 0)
			helpers.assert_true(world.resize(nil, aligned, 0) == nil)
			local full = world.allocate(nil, 184)
			world.release(nil, full)
			helpers.assert_eq(world.frees, 2)
			helpers.assert_eq(world.requests, { 24, 200 }, "an empty request takes no memory")
		end, cap), "a resize to nothing releases the block")
	end)
end)

helpers.describe("PAC engine calls: memory failures and callbacks", function()
	helpers.it("(pac-engine-calls) asks the system for each block and its header", function()
		helpers.assert_true(admitted(function(world)
			local block = world.resize(nil, world.resize(nil, nil, 8), 40)
			world.release(nil, world.allocate(nil, 24))
			world.release(nil, block)
			helpers.assert_eq(world.requests, { 24, 56, 40 })
		end))
	end)

	helpers.it("(pac-engine-calls) refuses the evaluation when the system has no memory left", function()
		helpers.assert_true(not admitted(function(world) world.no_memory = true; world.allocate(nil, 8) end))
		helpers.assert_true(not admitted(function(world) world.no_memory = true; world.resize(nil, nil, 8) end))
		helpers.assert_true(not admitted(function(world)
			local block = world.allocate(nil, 8)
			world.no_memory = true
			helpers.assert_true(world.resize(nil, block, 16) == nil)
			world.release(nil, block)
		end))
	end)

	helpers.it("(pac-engine-calls) admits the allocations a helper's answer needs, and only those", function()
		helpers.assert_true(admitted(function(world)
			local held
			world.on_push = function() held = world.allocate(nil, 184) end
			world.call("__ergoptiSortAddresses", "192.0.2.1")
			world.on_push = nil
			-- Keeping a block's size asks for no new byte, even over the cap.
			world.release(nil, world.resize(nil, held, 184))
		end, { limits = { max_heap_bytes = 100 } }), "an engine error must not unwind through a helper")
		helpers.assert_true(not admitted(function(world)
			world.call("__ergoptiSortAddresses", "192.0.2.1")
			world.release(nil, world.allocate(nil, 184))
		end, { limits = { max_heap_bytes = 100 } }))
	end)

	helpers.it("(pac-engine-calls) refuses a leaked heap and leaves its callbacks valid", function()
		local block
		local proxies, refusal, world = Ports.evaluate(Ports.answering(function(world) block = world.allocate(nil, 8) end))
		helpers.assert_nil(proxies)
		helpers.assert_eq(refusal, "proxy-pac-evaluation-failed")
		world.release(nil, block)
		helpers.assert_eq(world.frees, 1, "the engine can still give the block back")
	end)

	helpers.it("(pac-engine-calls) releases its native callbacks after each evaluation", function()
		local fake = Ports.scripted(function() return "DIRECT" end)
		local Runtime = helpers.fresh_module(Ports.MODULE)
		-- LuaJIT holds under a thousand callbacks; each evaluation takes seven.
		for index = 1, 300 do
			local ok, proxies = pcall(Ports.with_ffi, fake, function() return Runtime.evaluate("s", "h", Ports.URL, Ports.limits()) end)
			helpers.assert_true(ok and proxies ~= nil, "evaluation " .. index)
		end
	end)
end)

return helpers
