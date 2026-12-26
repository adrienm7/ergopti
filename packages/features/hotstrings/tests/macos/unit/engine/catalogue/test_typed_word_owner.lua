--- tests/unit/hotstrings/engine/catalogue/test_typed_word_owner.lua

--- ==============================================================================
--- MODULE: Last Word Typed Owner (macOS)
--- DESCRIPTION:
--- What the keymap's owner hands the memory of the last word typed at each
--- thing that happens to the buffer, what it withholds, how its delay is armed
--- and what a lock or a sleep does.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.typed_word_owner"

--- Runs a case against the owner over recording ports.
local function with_owner(callback)
	local world = { seconds = 10, timers = {}, committed = true, errors = {}, watchers = {}, starts = true,
		stops = true }
	helpers.with_fresh_modules({ NAME, "core.events.timer_scheduler", "core.events.wake_watcher",
		"hotstrings.engine.catalogue.typed_word", "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({
			error = function(_, message) world.errors[#world.errors + 1] = message end,
		}, { __index = function() return function() end end })
		package.loaded["core.events.timer_scheduler"] = {
			hotstring_time = function() return world.seconds end,
			after = function(seconds, fn)
				world.timers[#world.timers + 1] = { seconds = seconds, fn = fn }
				return {}, world.committed
			end,
		}
		package.loaded["core.events.wake_watcher"] = { new = function(fn, events)
			local watcher = { fn = fn, events = events, started = 0, stopped = 0 }
			watcher.start = function() watcher.started = watcher.started + 1; return world.starts end
			watcher.stop = function() watcher.stopped = watcher.stopped + 1; return world.stops end
			world.watchers[#world.watchers + 1] = watcher
			return watcher
		end }
		package.loaded["hotstrings.engine.catalogue.typed_word"] = {
			public_part = function(buffer, mark, cut)
				world.public = { buffer, mark, cut }
				return "public:" .. buffer, false
			end,
			new = function(options)
				local memory = { options = options, calls = {} }
				for _, name in ipairs({ "leave", "delete_word", "backspace", "restored", "forget" }) do
					memory[name] = function(_, ...) memory.calls[#memory.calls + 1] = { name, ... } end
				end
				memory.find = function(_, ...)
					memory.calls[#memory.calls + 1] = { "find", ... }
					return "word"
				end
				world.memory = memory
				return memory
			end,
		}
		callback(require(NAME), world)
	end)
end

local function typed(Owner)
	local state = { buffer = "hello", llm_private_mark = "mark", last_typed_sec = 4,
		longer_over = {}, longer_wait = {} }
	Owner.attach(state)
	return state
end

helpers.describe("last word typed: the memory of a state", function()
	helpers.it("gives a state one memory, and refuses a second", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			helpers.assert_true(state.typed_word == world.memory)
			local ok, err = pcall(Owner.attach, state)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "already has a memory")
			helpers.assert_true(state.typed_word == world.memory)
		end)
	end)

	helpers.it("measures in milliseconds and arms the delay in seconds", function()
		with_owner(function(Owner, world)
			typed(Owner)
			local options = world.memory.options
			helpers.assert_eq(options.now_ms(), 10000)
			local fired = function() end
			options.after(1500, fired)
			helpers.assert_eq(world.timers[1].seconds, 1.5)
			helpers.assert_true(world.timers[1].fn == fired)
			helpers.assert_eq(#world.errors, 0)
			world.committed = false
			options.after(1500, fired)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)
end)

helpers.describe("last word typed: the buffer is emptied", function()
	helpers.it("hands over the public text, the caret and when it was typed", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.leave(state, "here")
			helpers.assert_eq(world.public, { "hello", "mark", false })
			helpers.assert_eq(world.memory.calls[1], { "leave", "public:hello", false, "here", 4000 })
			helpers.assert_nil(state.longer_over)
			helpers.assert_nil(state.longer_wait)
			helpers.assert_eq(state.typed_word_withheld, false)
			state.last_typed_sec = nil
			Owner.leave(state, "word_deleted")
			helpers.assert_eq(world.memory.calls[2], { "delete_word", "public:hello", false, 0 })
		end)
	end)

	helpers.it("says nothing of a buffer that no longer reads the screen", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.leave(state, "gone")
			helpers.assert_eq(world.memory.calls[1], { "leave", "", true, "unsure" })
			helpers.assert_nil(world.public)
		end)
	end)

	helpers.it("withholds text that may be secret, once", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			state.typed_word_withheld = true
			Owner.leave(state, "here")
			helpers.assert_eq(world.memory.calls[1], { "leave", "", true, "here", 4000 })
			Owner.leave(state, "here")
			helpers.assert_eq(world.memory.calls[2][2], "public:hello")
		end)
	end)

	helpers.it("still ends the longer hotstring for a state without a memory", function()
		with_owner(function(Owner)
			local state = { buffer = "x", longer_over = {}, longer_wait = {}, typed_word_withheld = true }
			Owner.leave(state, "here")
			helpers.assert_nil(state.longer_over)
			helpers.assert_nil(state.longer_wait)
			helpers.assert_eq(state.typed_word_withheld, true)
		end)
	end)

	helpers.it("empties the buffer and its private mark after the word left it", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.empty(state, "elsewhere", true, true)
			helpers.assert_eq(world.memory.calls[1], { "leave", "public:hello", false, "elsewhere", 4000 })
			helpers.assert_eq({ state.buffer, state.llm_private_mark }, { "", "" })
			helpers.assert_eq({ state.start_is_word_boundary, state.start_is_line_start }, { true, true })
			Owner.empty(state, "here", false)
			helpers.assert_eq({ state.start_is_word_boundary, state.start_is_line_start }, { false, false })
			Owner.empty(state, "here", "yes", 1)
			helpers.assert_eq({ state.start_is_word_boundary, state.start_is_line_start }, { false, false })
		end)
	end)
end)

helpers.describe("last word typed: keys after it", function()
	helpers.it("follows a Backspace and ends the longer hotstring", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.backspace(state)
			helpers.assert_eq(world.memory.calls, { { "backspace" } })
			helpers.assert_nil(state.longer_over)
			helpers.assert_nil(state.longer_wait)
			local bare = { longer_over = {}, longer_wait = {} }
			Owner.backspace(bare)
			helpers.assert_nil(bare.longer_over)
			helpers.assert_nil(bare.longer_wait)
		end)
	end)

	helpers.it("follows an undone expansion and dates the trigger now", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.restored(state)
			helpers.assert_eq(world.memory.calls, { { "restored" } })
			helpers.assert_eq(state.last_typed_sec, 10)
			local bare = { last_typed_sec = 1 }
			Owner.restored(bare)
			helpers.assert_eq(bare.last_typed_sec, 1)
		end)
	end)

	helpers.it("finds the word as it reads on screen", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			helpers.assert_eq(Owner.find(state), "word")
			helpers.assert_eq(world.memory.calls[1], { "find", "public:hello", false, 4000 })
			state.typed_word_withheld, state.last_typed_sec = true, nil
			Owner.find(state)
			helpers.assert_eq(world.memory.calls[2], { "find", "", true, 0 })
			helpers.assert_nil(Owner.find({ buffer = "x" }))
		end)
	end)
end)

helpers.describe("last word typed: the session ends", function()
	helpers.it("watches locks, sleeps and user switches once", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			helpers.assert_eq(Owner.start(state), true)
			helpers.assert_eq(Owner.start(state), true)
			helpers.assert_eq(#world.watchers, 1)
			helpers.assert_eq(world.watchers[1].started, 1)
			helpers.assert_eq(world.watchers[1].events,
				{ "screensDidLock", "systemWillSleep", "sessionDidResignActive" })
			world.watchers[1].fn()
			helpers.assert_eq(world.memory.calls, { { "forget" } })
		end)
	end)

	helpers.it("reports a watcher that could not start", function()
		with_owner(function(Owner, world)
			world.starts = false
			helpers.assert_eq(Owner.start(typed(Owner)), false)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	helpers.it("forgets the word at stop and keeps a watcher that refused to stop", function()
		with_owner(function(Owner, world)
			local state = typed(Owner)
			Owner.start(state)
			world.stops = false
			helpers.assert_eq(Owner.stop(state), false)
			helpers.assert_eq(world.memory.calls, { { "forget" } })
			world.stops = true
			helpers.assert_eq(Owner.stop(state), true)
			helpers.assert_eq(world.watchers[1].stopped, 2)
			helpers.assert_eq(Owner.stop(state), true)
			helpers.assert_eq(world.watchers[1].stopped, 2)
			Owner.start(state)
			helpers.assert_eq(#world.watchers, 2)
			helpers.assert_eq(Owner.stop({}), true)
		end)
	end)
end)
