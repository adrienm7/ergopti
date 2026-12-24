--- tests/support/platform/synthetic_input_publication_fixture.lua

--- ==============================================================================
--- MODULE: Synthetic Input Publication World
--- DESCRIPTION:
--- One isolated synthetic-input adapter over the shared Quartz and timer fixture,
--- with the scenario verbs of its publication half: paced, reserved, deferred and
--- physical output, exact run-loop turns, and a journal of what Quartz accepted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")

local M = {}

local World = {}
World.__index = World

-- Modules whose load-time `hs` or state belongs to one world only.
local OWNED_MODULES = {
	"platform.input.synthetic_input", "platform.input.unicode_carrier",
	"diagnostics.adapters.event_provenance", "core.fs.adapters.storage",
	"core.events.timer_scheduler", "core.events.clock", "core.timing.engine.deferred_work",
	"core.logger.engine.logger", "core.logger.engine.keystroke_integrity",
}

M.PACE_SEC = 0.02
local PACE_US = 20000

local MAX_TURNS = 300
local SAME_DELAY = 0.000001

--- Names one key edge as "text:phase", the form every journal assertion reads.
--- @param event table Fixture event.
--- @return string label
local function edge_label(event)
	return tostring(event.unicode or event.key) .. (event.isDown and ":down" or ":up")
end

--- Journals each accepted post; a refused one raises as Quartz bindings do.
--- @param world table World.
local function observe_posts(world)
	world.native.key_observer = function(event, app)
		if world.before_post then world.before_post(event, app) end
		if world.refuse and world.refuse(event) then
			world.refusals = world.refusals + 1
			error("native refusal")
		end
		world.journal[#world.journal + 1] = edge_label(event)
		world.posted_events[#world.posted_events + 1] = event
		world.targets[#world.targets + 1] = app or "global"
	end
end

--- Remembers every one-shot native handle weakly, so that a test can tell a
--- released timer from one the adapter still holds.
--- @param world table World.
local function observe_one_shots(world)
	local timer = world.native.hs_overrides.timer
	local native_after = timer.doAfter
	timer.doAfter = function(delay, callback)
		local handle = native_after(delay, callback)
		if handle then world.one_shots[#world.one_shots + 1] = handle end
		return handle
	end
end

--- Runs one scenario in an adapter instance of its own.
--- @param options table|nil Options of the shared native fixture.
--- @param scenario function Receives the world.
function M.with_world(options, scenario)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local native = Native.make(options or {})
		local world = setmetatable({
			native = native, journal = {}, posted_events = {}, targets = {}, refusals = 0,
			one_shots = setmetatable({}, { __mode = "v" }),
		}, World)
		observe_posts(world)
		observe_one_shots(world)
		world.api, world.provenance = native.load()
		world.scheduler = require("core.events.timer_scheduler")
		world.integrity = require("core.logger.engine.keystroke_integrity")
		scenario(world)
	end)
end

--- Asserts that a call is refused and that its error carries the cause behind at
--- most one source position: a rethrown error must not collect a second one.
--- @param call function Refused call.
--- @param cause string Text the error must carry.
--- @param message string Broken promise.
function M.assert_refused(call, cause, message)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false, message .. ": must be refused")
	failure = tostring(failure)
	helpers.assert_contains(failure, cause, message .. ": names its cause")
	local _, positions = failure:sub(1, failure:find(cause, 1, true)):gsub(":%d+: ", "")
	helpers.assert_true(positions <= 1, message .. ": opens with one position at most: " .. failure:sub(1, 200))
end

--- Builds a revocable publication authority with separate full and cached guards.
--- @return table authority { full, cached, guard }.
function M.authority()
	local authority = { full = true, cached = true }
	authority.guard = {
		current = function()
			if authority.on_full then authority.on_full() end
			return authority.full
		end,
		cached = function()
			if authority.on_cached then authority.on_cached() end
			return authority.cached
		end,
	}
	return authority
end




-- =========================================
-- =========================================
-- ======= 1/ Producers ====================
-- =========================================
-- =========================================

--- Emits erases then text into the current collector under a new transaction.
--- @param spec table { deletes, text, effect, authority }.
--- @return table tx
function World:collect(spec)
	local tx = self.api.begin("unit.publication", spec.effect or "replacement",
		spec.authority and spec.authority.guard)
	self.api.with_transaction(tx, function()
		for _ = 1, spec.deletes or 1 do self.api.emit_key_stroke({}, "delete", 0) end
		if spec.text ~= "" then self.api.emit_key_strokes(spec.text or "X") end
	end)
	return tx
end

--- Enters a callback and prepares paced output without committing it.
--- @param spec table|nil See collect(), plus { app, delay_us, settle_us }.
--- @return table|nil owner
--- @return table tx
--- @return table collector
function World:prepare_paced(spec)
	spec = spec or {}
	local collector = self.api.enter_callback()
	local tx = self:collect(spec)
	local owner = self.api.prepare_collected_paced(tx, spec.deletes or 1,
		spec.delay_us or PACE_US, spec.app or { id = "terminal" }, spec.settle_us)
	return owner, tx, collector
end

--- Commits paced output and returns from its originating callback.
--- @param spec table|nil See prepare_paced().
--- @return table owner
--- @return table tx
function World:paced(spec)
	local owner, tx = self:prepare_paced(spec)
	helpers.assert_not_nil(owner, "paced output needs its owner")
	self.api.seal(tx)
	self.api.authorize_collected_paced(owner)
	self.api.commit_collected_paced(owner)
	self.api.leave_callback(true)
	return owner, tx
end

--- Queues one key pair for the deferred pump.
--- @param key string Key.
--- @param spec table|nil { tx, token, effect, authority }.
--- @return table batch
--- @return table tx
function World:deferred(key, spec)
	spec = spec or {}
	local tx = spec.tx or self.api.begin("unit.deferred", spec.effect or "replacement",
		spec.authority and spec.authority.guard)
	local batch = self.api.begin_batch(tx, spec.token)
	self.api.keyStroke(batch, {}, key)
	helpers.assert_eq(self.api.dispatch(batch), true, "the pair must be queued")
	if not spec.tx then self.api.seal(tx) end
	return batch, tx
end

--- Prepares a reserved successor emitting one key pair.
--- @param predecessor table Predecessor transaction.
--- @param app table|nil Terminal target.
--- @return table owner
function World:prepare_reserved(predecessor, app)
	local owner = self.api.prepare_reserved_successor(predecessor, function()
		return self.api.emit_key_stroke({}, "return", 0)
	end, app)
	helpers.assert_not_nil(owner, "the reservation needs its owner")
	return owner
end

--- Commits a reserved successor behind a retained predecessor.
--- @param app table|nil Terminal target.
--- @return table owner
--- @return table predecessor
--- @return table token Retain token of the predecessor.
function World:reserved(app)
	local predecessor = self.api.begin("unit.predecessor", "replacement")
	local token = self.api.retain(predecessor)
	self.api.seal(predecessor)
	local owner = self:prepare_reserved(predecessor, app)
	self.api.authorize_reserved_successor(owner)
	self.api.commit_reserved_successor(owner)
	return owner, predecessor, token
end

--- Queues one guarded clipboard pair.
--- @param authority table|nil Publication authority.
--- @param effect string|nil Transaction effect.
--- @return table tx
--- @return table batch
function World:guarded(authority, effect)
	local tx = self.api.begin("unit.guarded", effect or "action", (authority or M.authority()).guard)
	helpers.assert_eq(self.api.emit_guarded_key_stroke({ "cmd" }, "v", tx), true, "the pair is queued")
	self.api.seal(tx)
	return tx, tx.batches[1]
end

--- Builds one physical key event.
--- @param key string Key text.
--- @param is_down boolean|nil Down by default.
--- @param code number|nil Key code.
--- @return table event
function World:key(key, is_down, code)
	local event = self.native.external_event(nil, 42)
	event.key = key
	event.isDown = is_down ~= false
	event.type = event.isDown and Native.KEY_DOWN or Native.KEY_UP
	event.keycode = code
	return event
end




-- =========================================
-- =========================================
-- ======= 2/ Run-loop Turns ===============
-- =========================================
-- =========================================

--- Delivers the first live native timer of one interval.
--- @param delay number Interval in seconds.
--- @return table|nil entry Delivered timer entry.
function World:tick(delay)
	local timers = self.native.timers
	for index, entry in ipairs(timers) do
		if not entry.stopped and math.abs(entry.delay - delay) < SAME_DELAY then
			table.remove(timers, index)
			entry.callback()
			if entry.recurring and not entry.stopped then timers[#timers + 1] = entry end
			return entry
		end
	end
	return nil
end

--- Counts the live native timers of one interval.
--- @param delay number Interval in seconds.
--- @return integer count
function World:live(delay)
	local count = 0
	for _, entry in ipairs(self.native.timers) do
		if not entry.stopped and math.abs(entry.delay - delay) < SAME_DELAY then count = count + 1 end
	end
	return count
end

--- Delivers turns of one interval and tells how many edges each one posted.
--- @param delay number Interval in seconds.
--- @param count integer Turns to deliver.
--- @return string posts Comma-separated counts; "-" for a turn without a timer.
function World:turns(delay, count)
	local posts = {}
	for index = 1, count do
		local before = #self.journal
		posts[index] = self:tick(delay) and tostring(#self.journal - before) or "-"
	end
	return table.concat(posts, ",")
end

--- Runs the loop until no live timer remains.
function World:settle()
	for _ = 1, MAX_TURNS do
		local entry = table.remove(self.native.timers, 1)
		if entry == nil then return end
		if not entry.stopped then
			entry.callback()
			if entry.recurring and not entry.stopped then
				self.native.timers[#self.native.timers + 1] = entry
			end
		end
	end
	error("synthetic output never settled")
end




-- =========================================
-- =========================================
-- ======= 3/ Observations =================
-- =========================================
-- =========================================

--- Returns every accepted key edge in Quartz order.
--- @return string edges
function World:posted()
	return table.concat(self.journal, " ")
end

--- Counts log lines of one level, optionally naming a cause.
--- @param level string Level.
--- @param cause string|nil Fragment the line must carry.
--- @return integer count
function World:logged(level, cause)
	local count = 0
	for _, line in ipairs(self.native.logs) do
		if line:sub(1, #level + 1) == level .. ":" and (cause == nil or line:find(cause, 1, true)) then
			count = count + 1
		end
	end
	return count
end

--- Asserts that nothing is owned any more and that nothing failed on the way.
--- @param message string Scenario.
--- @param failures integer|nil Expected error lines, none by default.
function World:assert_quiet(message, failures)
	local stats = self.api.stats()
	for _, name in ipairs({ "pending", "active_transactions", "pending_periodic_cleanup",
		"pending_lifecycle_callbacks", "pending_post_callback_actions", "pending_ordered_physical_replays" }) do
		helpers.assert_eq(stats[name], 0, message .. ": " .. name)
	end
	helpers.assert_eq(self:logged("error"), failures or 0, message .. ": error lines")
end

return M
