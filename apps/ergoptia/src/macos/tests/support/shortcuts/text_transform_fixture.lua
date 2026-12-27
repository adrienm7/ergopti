--- tests/support/shortcuts/text_transform_fixture.lua

--- ==============================================================================
--- MODULE: Text Transform Fixture
--- DESCRIPTION:
--- Loads the real text actions and timer scheduler over small native doubles: a
--- pasteboard, hs.timer and a synthetic input adapter whose transactions end only
--- when the test says so. Every user-visible effect is kept in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Destination = require("tests.support.core.text_destination_receipt")

local M = {}

--- Debounce delays handed to the module, distinct so a timer names its stage.
M.COPY, M.PASTE, M.RESELECT, M.RESTORE = 0.1, 0.2, 0.3, 0.4
--- The module's own ownership failsafe delay.
M.FAILSAFE = 2.0

local DELAY_BY_KEY = {
	clipboard_copy_settle_ms = M.COPY,
	clipboard_paste_settle_ms = M.PASTE,
	clipboard_reselect_ms = M.RESELECT,
	clipboard_restore_ms = M.RESTORE,
}

local FRESH = {
	"shortcuts.engine.actions.text", "shortcuts.engine.actions.text_continuation",
	"shortcuts.engine.actions.text_dispatch", "shortcuts.engine.actions.text_transform_grace",
	"clipboard.adapters.clipboard", "clipboard.borrowers", "core.events.timer_scheduler",
	"core.logger.engine.logger", "core.fs.engine.paths", "core.timing.engine.timings",
	"platform.input.synthetic_input", "core.text.engine.unicode_case",
	"hotstrings.engine.expander.utils",
}

local function copy_of(value)
	local out = {}
	for key, child in pairs(value) do out[key] = child end
	return out
end

local function install_logger(f)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "trace", "debug", "info", "done", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			local line = level .. ": " .. string.format(format, ...)
			f.logs[#f.logs + 1] = line
			if f.raising_log and line:find(f.raising_log, 1, true) then error("log sink exploded") end
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

local function native_pasteboard(f)
	local function changed()
		f.change_count = f.change_count + 1
	end
	return {
		changeCount = function()
			if f.on_count then f.on_count() end
			return f.change_count
		end,
		allContentTypes = function()
			local types = {}
			for uti in pairs(f.clipboard) do types[#types + 1] = uti end
			return #types > 0 and { types } or {}
		end,
		readAllData = function()
			if f.snapshot_raises then error("snapshot refused") end
			return copy_of(f.clipboard)
		end,
		getContents = function()
			if f.on_read then f.on_read() end
			if f.read_result ~= nil then return f.read_result end
			return f.clipboard["public.utf8-plain-text"]
		end,
		setContents = function(value)
			if f.write_mode == "raise" then error("write exploded") end
			if f.write_mode == "false" then return false end
			changed()
			f.clipboard = { ["public.utf8-plain-text"] = value }
			f.events[#f.events + 1] = "write:" .. value
			return true
		end,
		writeDataForUTI = function() return true end,
		writeAllData = function(snapshot)
			f.restore_attempts = f.restore_attempts + 1
			if f.restore_mode == "false" then return false end
			if f.restore_mode == "raise" then error("restore exploded") end
			changed()
			f.clipboard = copy_of(snapshot)
			f.events[#f.events + 1] = "restore"
			return true
		end,
		clearContents = function()
			if f.clear_raises then error("clear exploded") end
			changed()
			f.clipboard = {}
			f.events[#f.events + 1] = "clear"
		end,
	}
end

local function native_timers(f)
	return {
		absoluteTime = function() return f.clock * 1e9 end,
		secondsSinceEpoch = function() return f.clock end,
		new = function(delay, callback)
			local timer = { delay = delay, callback = callback, live = false }
			function timer:start()
				if f.refused_delays[delay] then return false end
				self.live = true
				if f.on_timer_start then f.on_timer_start(self) end
				return self
			end
			function timer:stop()
				if f.stop_refused or self.refuse_stop then return false end
				self.live = false
				return self
			end
			function timer:running() return self.live end
			f.timers[#f.timers + 1] = timer
			return timer
		end,
	}
end

local function stroke(modifiers, key)
	local parts = copy_of(modifiers)
	parts[#parts + 1] = key
	return table.concat(parts, "+")
end

local function finish(tx, status)
	if tx.done then return end
	tx.done = true
	for _, callback in ipairs(tx.complete) do callback(tx, status) end
end

local function synthetic_double(f)
	local double = {}
	local function emit(modifiers, key, tx)
		if f.emit_mode == "raise" then error("key stroke exploded") end
		if f.emit_mode == "false" then return false end
		tx.strokes[#tx.strokes + 1] = stroke(modifiers, key)
		f.events[#f.events + 1] = stroke(modifiers, key)
		return true
	end
	function double.begin(owner, effect, publication)
		local tx = { owner = owner, effect = effect, publication = publication,
			strokes = {}, dispatched = {}, complete = {} }
		f.transactions[#f.transactions + 1] = tx
		if f.on_begin then f.on_begin(tx) end
		return tx
	end
	function double.on_dispatched(tx, callback) tx.dispatched[#tx.dispatched + 1] = callback end
	function double.on_complete(tx, callback) tx.complete[#tx.complete + 1] = callback end
	function double.seal(tx) tx.sealed = true; return true end
	function double.cancel(tx)
		tx.cancels = (tx.cancels or 0) + 1
		if f.cancel_mode == "hold" then return false end
		finish(tx, "cancelled")
		return true
	end
	function double.emit_key_stroke(modifiers, key, _, tx) return emit(modifiers, key, tx) end
	function double.emit_guarded_key_stroke(modifiers, key, tx) return emit(modifiers, key, tx) end
	function double.begin_batch(tx) return { tx = tx, strokes = {} } end
	function double.keyStroke(batch, modifiers, key)
		if f.on_batch_stroke then f.on_batch_stroke() end
		if f.batch_refuses == stroke(modifiers, key) then return false end
		batch.strokes[#batch.strokes + 1] = stroke(modifiers, key)
		return true
	end
	function double.dispatch(batch)
		for _, entry in ipairs(batch.strokes) do batch.tx.strokes[#batch.tx.strokes + 1] = entry end
		f.events[#f.events + 1] = "reselect:" .. #batch.strokes
		if f.on_dispatch then f.on_dispatch() end
		return true
	end
	function double.defer_after_callback(label, callback)
		if f.defer_mode == "false" then return false end
		if f.defer_mode == "raise" then error("defer exploded") end
		if f.defer_mode == "inline" then callback(); return true end
		f.deferred[#f.deferred + 1] = { label = label, callback = callback }
		return true
	end
	return double
end

local function drive(f)
	--- Ends the oldest open transaction, first reporting its native handoff.
	--- @param status string|nil Terminal status, "complete" by default.
	--- @param options table|nil handoff="dispatched", down=true for a native Down.
	function f.complete(status, options)
		options = options or {}
		for _, tx in ipairs(f.transactions) do
			if not tx.done then
				for _, callback in ipairs(tx.dispatched) do
					callback(tx, { native_down_attempted = options.down == true },
						options.handoff or (status == nil and "dispatched" or status))
				end
				finish(tx, status or "complete")
				return tx
			end
		end
		error("no open transaction")
	end
	function f.live(delay)
		local found = {}
		for _, timer in ipairs(f.timers) do
			if timer.live and (delay == nil or timer.delay == delay) then found[#found + 1] = timer end
		end
		return found
	end
	function f.fire(delay)
		local timer = assert(f.live(delay)[1], "no live timer of " .. tostring(delay) .. " s")
		f.clock = f.clock + delay
		timer.callback()
	end
	--- Delivers what the application copies for the pending Cmd+C.
	function f.app_copies(text)
		f.change_count = f.change_count + 1
		f.clipboard = text and { ["public.utf8-plain-text"] = text } or {}
	end
	--- Takes a started transform up to the end of one stage.
	--- @param stage string copy|read|paste|reselect|restore.
	--- @param selection string|nil Text the application copies.
	function f.advance(stage, selection)
		local steps = {
			{ "copy", function() f.complete(); f.app_copies(selection) end },
			{ "read", function() f.fire(M.COPY) end },
			{ "paste", function() f.fire(M.PASTE); f.complete() end },
			{ "reselect", function() f.fire(M.RESELECT); f.complete() end },
			{ "restore", function() f.fire(M.RESTORE) end },
		}
		for index, step in ipairs(steps) do
			if index > (f.step or 0) then
				step[2]()
				f.step = index
			end
			if step[1] == stage then return end
		end
		error("unknown stage " .. stage)
	end
	function f.logged(part)
		local count = 0
		for _, line in ipairs(f.logs) do
			if line:find(part, 1, true) then count = count + 1 end
		end
		return count
	end
	function f.restored()
		return f.clipboard["public.html"] == "<b>user</b>"
			and f.clipboard["public.utf8-plain-text"] == "user"
	end
end

--- Runs one case with fresh modules and native doubles.
--- @param callback function Receives the fixture.
function M.run(callback)
	helpers.with_stub_scope(FRESH, function()
		local f = { clock = 100, change_count = 7, timers = {}, transactions = {}, events = {},
			logs = {}, deferred = {}, refused_delays = {}, restore_attempts = 0,
			clipboard = { ["public.utf8-plain-text"] = "user", ["public.html"] = "<b>user</b>" },
			transform = string.upper }
		for _, key in ipairs({ "COPY", "PASTE", "RESELECT", "RESTORE", "FAILSAFE" }) do f[key] = M[key] end
		_G.hs = { pasteboard = native_pasteboard(f), timer = native_timers(f) }
		install_logger(f)
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		package.loaded["core.timing.engine.timings"] = {
			sec = function(_, key) return DELAY_BY_KEY[key] or 0.01 end,
		}
		local function transform(sel) return f.transform(sel) end
		package.loaded["core.text.engine.unicode_case"] = {
			upper = transform, lower = transform, title = transform,
			toggle_title = transform, toggle_upper = transform,
		}
		f.destination = Destination.install()
		f.synthetic = synthetic_double(f)
		package.loaded["platform.input.synthetic_input"] = f.synthetic
		drive(f)
		f.text = require("shortcuts.engine.actions.text")
		callback(f)
	end)
end

return M
