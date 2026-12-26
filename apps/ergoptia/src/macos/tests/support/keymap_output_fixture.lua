--- tests/support/keymap_output_fixture.lua

--- ==============================================================================
--- MODULE: Keymap Output Fixture
--- DESCRIPTION:
--- A controllable world around the keymap output module: a pasteboard
--- with change counts, retained timers, synthetic transactions and a log
--- recorder. Tests read what reached the focused application and the clipboard.
---
--- FEATURES & RATIONALE:
--- 1. Every native refusal is a named switch, so each branch is reached directly.
--- 2. The insertion rules are the shipped macOS ones.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = {}

local complete_transaction

local FAKED = {
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"platform.input.synthetic_input",
	"platform.input.text_sender",
	"clipboard.adapters.clipboard",
}

--- Records every log call as "level: formatted message".
local function make_logger(world)
	return setmetatable({}, {
		__index = function(_, level)
			return function(tag, message, ...)
				world.tags[tag] = true
				local ok, text = pcall(string.format, message, ...)
				world.logs[#world.logs + 1] = level .. ": " .. (ok and text or message)
			end
		end,
	})
end

--- The native pasteboard: every write is one change count.
local function make_pasteboard(world)
	local board = world.board
	local function native(name, apply)
		return function(value)
			world.calls[#world.calls + 1] = name
			local mode = world.refuse[name]
			if type(mode) == "function" then return mode(value) end
			if mode == "false" then return false end
			if mode == "throw" then error(name .. " refused") end
			apply(value)
			board.count = board.count + 1
			return true
		end
	end
	return {
		changeCount = function()
			if world.refuse.changeCount then return world.refuse.changeCount() end
			return board.count
		end,
		setContents = native("setContents", function(value) board.data = { text = value } end),
		writeAllData = native("writeAllData", function(value) board.data = value end),
		clearContents = native("clearContents", function() board.data = {} end),
	}
end

local function make_scheduler(world)
	local scheduler = {}
	local function arm(kind, delay, fn)
		local mode = world.refuse[kind]
		if mode == "throw" then error(kind .. " allocation refused") end
		local handle = { kind = kind, delay = delay, fn = fn, timer = {}, observers = {} }
		world.timers[#world.timers + 1] = handle
		if mode == "uncommitted" then return handle, false end
		if mode == "dead" then
			handle.timer = nil
			return handle, true
		end
		if mode == "early" then fn() end
		return handle, true
	end
	function scheduler.after(delay, fn) return arm("after", delay, fn) end
	function scheduler.every(delay, fn) return arm("every", delay, fn) end
	function scheduler.cancel(handle)
		world.cancels[#world.cancels + 1] = handle
		local mode = world.refuse.cancel
		if mode == "false" then return false end
		if mode == "throw" then error("cancel refused") end
		if handle.timer ~= nil then
			handle.timer = nil
			for _, observer in ipairs(handle.observers) do observer() end
		end
		return true
	end
	function scheduler.onSettled(handle, observer)
		if world.refuse.onSettled or type(handle) ~= "table" then return false end
		if handle.timer == nil then
			observer()
			return true
		end
		handle.observers[#handle.observers + 1] = observer
		return true
	end
	function scheduler.awake_time() return world.clock end
	function scheduler.now_ns() return world.clock * 1e9 end
	return scheduler
end

local add_emitters

--- Synthetic transactions: what was emitted, and their completion on demand.
local function make_synthetic(world)
	local input = {}
	local stack = {}
	local function refuse(name)
		local mode = world.refuse[name]
		if mode == "throw" then error(name .. " refused") end
		return mode
	end
	function input.begin(owner, effect, publication)
		refuse("begin")
		local tx = { owner = owner, effect = effect, publication = publication,
			retains = {}, complete_callbacks = {}, dispatched_callbacks = {} }
		world.transactions[#world.transactions + 1] = tx
		return tx
	end
	function input.retain(tx)
		refuse("retain")
		local token = { active = true }
		tx.retains[#tx.retains + 1] = token
		return token
	end
	--- A sealed transaction with no retain left completes, as the adapter's does.
	function input.release(tx, token)
		if refuse("release") == "false" then return false end
		token.active = false
		if not tx.sealed or tx.completed or tx.cancelled then return true end
		for _, held in ipairs(tx.retains) do
			if held.active then return true end
		end
		complete_transaction(tx, tx.failed and "failed" or "complete")
		return true
	end
	function input.seal(tx)
		if refuse("seal:" .. tx.owner) == "false" or refuse("seal") == "false" then return false end
		tx.sealed = true
		return true
	end
	function input.cancel(tx) tx.cancelled = true end
	function input.fail(tx, detail)
		if refuse("fail") == "false" then return false end
		tx.failed, tx.detail = true, detail
		return true
	end
	function input.current_transaction() return stack[#stack] end
	function input.with_transaction(tx, fn)
		stack[#stack + 1] = tx
		local results = table.pack(pcall(fn))
		stack[#stack] = nil
		if not results[1] then error(results[2], 0) end
		return table.unpack(results, 2, results.n)
	end
	add_emitters(world, input, refuse)
	return input
end

--- Completion registrations and the keys and text that reach the application.
add_emitters = function(world, input, refuse)
	function input.on_complete(tx, callback)
		refuse("on_complete")
		if tx.completed then return callback(tx, "complete") end
		tx.complete_callbacks[#tx.complete_callbacks + 1] = callback
	end
	function input.on_dispatched(tx, callback)
		refuse("on_dispatched")
		tx.dispatched_callbacks[#tx.dispatched_callbacks + 1] = callback
	end
	function input.emit_key_stroke(modifiers, key, delay)
		assert(delay == 0, "keys are emitted without delay")
		local mode = refuse("stroke")
		if type(mode) == "function" then return mode(modifiers, key) end
		if mode == "false" then return false end
		local batch = { key = key }
		world.batches[#world.batches + 1] = batch
		world.output[#world.output + 1] = table.concat(modifiers, "+") .. (#modifiers > 0 and "+" or "")
			.. "<" .. key .. ">"
		if key == "v" and modifiers[1] == "cmd" then
			world.pasted[#world.pasted + 1] = world.board.data.text
			if mode == "nobatch" then return true end
		end
		return true, batch
	end
	function input.emit_key_strokes(text)
		if refuse("strokes") == "false" then return false end
		world.output[#world.output + 1] = text
		return true
	end
	if not world.no_defer then
		function input.defer_after_callback(label, fn)
			if refuse("defer") == "false" then return false end
			if world.refuse.defer == "early" then fn() end
			world.deferred[#world.deferred + 1] = { label = label, run = fn }
			return true
		end
	end
	return input
end

local function install_fakes(world)
	package.loaded["core.logger.engine.logger"] = make_logger(world)
	package.loaded["core.events.timer_scheduler"] = make_scheduler(world)
	package.loaded["platform.input.synthetic_input"] = make_synthetic(world)
	package.loaded["platform.input.text_sender"] = {
		focusedAppIdentity = function() return world.bundle, "Editor" end,
		insertionRule = function(bundle)
			return require("hotstrings.engine.matcher.insertion_policy").shipped("macos").rule(bundle)
		end,
	}
	package.loaded["clipboard.adapters.clipboard"] = {
		save = function(quiet)
			assert(quiet == true, "the snapshot is taken without its own error log")
			if world.refuse.save then return world.refuse.save() end
			return world.board.data, true, world.board.count
		end,
		mark_transient = function() world.transient = world.transient + 1 end,
	}
end

Fixture.logger = make_logger
Fixture.scheduler = make_scheduler

--- Builds a fresh module instance in a fresh world.
--- @param options table|nil { no_defer = true } removes the lifecycle queue.
--- @return table utils
--- @return table world
function Fixture.new(options)
	local world = {
		clock = 100, logs = {}, tags = {}, calls = {}, timers = {}, cancels = {}, transactions = {},
		output = {}, batches = {}, pasted = {}, deferred = {}, refuse = {}, transient = 0,
		board = { count = 7, data = { text = "user copy" } },
		no_defer = options and options.no_defer,
	}
	helpers.load_with_stubs("hotstrings.engine.expander.utils")
	local saved = {}
	for _, name in ipairs(FAKED) do saved[name] = package.loaded[name] end
	install_fakes(world)
	package.loaded["clipboard.borrowers"] = nil
	package.loaded["hotstrings.engine.expander.utils"] = nil
	_G.hs.pasteboard = make_pasteboard(world)
	local utils = require("hotstrings.engine.expander.utils")
	world.borrowers = require("clipboard.borrowers")
	world.synthetic = package.loaded["platform.input.synthetic_input"]
	for _, name in ipairs(FAKED) do package.loaded[name] = saved[name] end
	package.loaded["hotstrings.engine.expander.utils"] = nil
	package.loaded["clipboard.borrowers"] = nil
	return utils, world
end

--- Runs the armed timers once, newest ones excluded; repeating ones stay armed.
--- @param world table
--- @param advance number|nil Seconds that elapse first.
function Fixture.tick(world, advance)
	world.clock = world.clock + (advance or 1)
	local last = #world.timers
	for index = 1, last do
		local handle = world.timers[index]
		if handle.timer ~= nil then
			if handle.kind == "after" then handle.timer = nil end
			handle.fn()
			if handle.kind == "after" then
				for _, observer in ipairs(handle.observers) do observer() end
			end
		end
	end
end

--- @return string A text long enough to be pasted by every ordinary application.
Fixture.LONG = string.rep("x", 60)

--- A paste token as a template's {paste:TEXT} gives it.
function Fixture.paste(value, typed)
	return { kind = "text", value = value, paste = true, typed = typed }
end

--- Runs `fn` inside a programmable publication transaction.
--- @param current function|nil The publication's freshness guard.
--- @return table tx
--- @return table results pcall results of fn.
function Fixture.published(world, fn, current)
	local tx = world.synthetic.begin("script.publication", "action", {
		current = current or function() return true end,
		cached = function() return true end,
	})
	return tx, table.pack(pcall(world.synthetic.with_transaction, tx, fn))
end

--- Delivers the handoff then the completion of a transaction's batches.
--- @param tx table
--- @param batch table|nil
--- @param status string
function Fixture.dispatch(tx, batch, status)
	for _, callback in ipairs(tx.dispatched_callbacks) do callback(tx, batch, status) end
end

function Fixture.complete(tx, status)
	tx.completed = true
	for _, callback in ipairs(tx.complete_callbacks) do callback(tx, status) end
end
complete_transaction = Fixture.complete

--- @return number Armed timers of one kind.
function Fixture.armed(world, kind)
	local count = 0
	for _, handle in ipairs(world.timers) do
		if handle.timer ~= nil and handle.kind == kind then count = count + 1 end
	end
	return count
end

--- @return boolean Whether a log line holds every fragment.
function Fixture.logged(world, ...)
	local fragments = { ... }
	for _, line in ipairs(world.logs) do
		local all = true
		for _, fragment in ipairs(fragments) do
			all = all and line:find(fragment, 1, true) ~= nil
		end
		if all then return true end
	end
	return false
end

return Fixture
