--- tests/unit/metrics/engine/log_manager/test_deferred_action_order.lua

--- ==============================================================================
--- MODULE: Deferred keystats action-boundary ordering
--- DESCRIPTION:
--- Proves the eventtap-safe flush path only swaps the live buffer into an
--- in-memory FIFO. Serialization and Rotation.append_log happen when the retained
--- timer fires, and later log entries cannot overtake the detached typing run.
--- ==============================================================================

local helpers = require("tests.helpers")
local EmptyLedger = require("tests.support.keystats.absent_ledger_file_system")

local function load_fixture(options)
	options = options or {}
	package.loaded["metrics.engine.journal.log_manager"] = nil
	package.loaded["metrics.engine.journal.rotation"] = nil
	package.loaded["metrics.engine.journal.sqlite_writer"] = nil
	package.loaded["metrics.engine.aggregator.aggregator"] = nil
	package.loaded["metrics.engine.reader.export"] = nil
	package.loaded["metrics.engine.metrics"] = nil
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.events.timer_scheduler"] = nil

	local appended, batches = {}, {}
	local sink_failures = options.sink_failures or 0
	package.loaded["metrics.engine.journal.rotation"] = {
		init = function() end,
		is_initialized = function() return true end,
		append_log = function(entry)
			if sink_failures > 0 then
				sink_failures = sink_failures - 1
				error("transient JSONL failure")
			end
			appended[#appended + 1] = entry
			return true
		end,
		-- One write per batch, all or nothing, as the real journal.
		append_batch = function(entries)
			if sink_failures > 0 then
				sink_failures = sink_failures - 1
				error("transient JSONL failure")
			end
			batches[#batches + 1] = #entries
			for _, entry in ipairs(entries) do appended[#appended + 1] = entry end
			return true
		end,
		pending_entries = function() return nil end,
		read_new_entries = function() return {}, 0 end,
		get_offset = function() return 0 end,
		get_date = function() return os.date("%Y-%m-%d") end,
		set_offset = function() end,
		rollover = function() end,
	}
	package.loaded["metrics.engine.journal.sqlite_writer"] = {
		init = function() end,
		open_db = function() return true end,
		close_db = function() end,
		get_db = function() return nil end,
		build_inserts = function() return {} end,
		persist_next_event_id = function() end,
	}
	package.loaded["metrics.engine.aggregator.aggregator"] = {
		init = function() end,
		get_ngram_ctx = function() return {} end,
		set_ngram_ctx = function() end,
		reset_ngram_ctx = function() end,
	}
	package.loaded["metrics.engine.reader.export"] = {
		cleanup = function() return true end,
		init = function() end,
		sync_foreign_data_sql = function() end,
		get_native_app_category = function() return "other" end,
		get_device_short_id = function() return "test" end,
		get_sqlite_path = function() return nil end,
		get_db_rev = function() return 0 end,
	}

	local wpm_calls = 0
	-- A fresh cache retires Ergopti Studio's saved read at init. Its real owner
	-- would load the file-system adapter under this fixture's hs.fs and keep
	-- that stub for the plaintext cipher's real config read below.
	package.loaded["metrics.engine.studio_snapshot"] = { retire = function() return true end }
	package.loaded["metrics.engine.metrics"] = {
		compute_wpm_from_events = function()
			wpm_calls = wpm_calls + 1
			return 0
		end,
	}

	local delayed = {}
	local failed_allocations = options.failed_allocations or 0
	local deferred_stop_failures = options.deferred_stop_failures or 0
	local deferred_stop_calls = 0
	local now_ns = 1000000000
	local function timer_handle(delay, callback, recurring, is_deferred, starts_running)
		local handle = {
			delay = delay,
			callback = callback,
			running = starts_running == true,
		}
		function handle:stop()
			if is_deferred then
				deferred_stop_calls = deferred_stop_calls + 1
				if deferred_stop_failures > 0 then
					deferred_stop_failures = deferred_stop_failures - 1
					return false
				end
			end
			self.running = false
			return self
		end
		function handle:start()
			self.running = true
			if is_deferred and options.deferred_activate_then_throw then
				error("deferred timer activated before start raised")
			end
			return self
		end
		function handle:fire()
			if not self.running then return end
			if not recurring then self.running = false end
			self.callback()
		end
		return handle
	end
	local timer_stub = {
		absoluteTime = function()
			now_ns = now_ns + 1000000
			return now_ns
		end,
		new = function(delay, callback)
			-- The drain waits for the coalescing window (1 s); the ingest tick is 5 s.
			local is_deferred = delay <= 1
			if is_deferred and failed_allocations > 0 then
				failed_allocations = failed_allocations - 1
				return nil
			end
			local handle = timer_handle(delay, callback, true, is_deferred, false)
			if is_deferred then delayed[#delayed + 1] = handle end
			return handle
		end,
		doAfter = function(delay, callback)
			if failed_allocations > 0 then
				failed_allocations = failed_allocations - 1
				return nil
			end
			local handle = timer_handle(delay, callback, false, true, true)
			delayed[#delayed + 1] = handle
			if options.deferred_activate_then_throw then
				error("deferred timer activated before doAfter raised")
			end
			return handle
		end,
	}

	local saved_file_system = package.loaded["core.fs.adapters.file_system"]
	package.loaded["core.fs.adapters.file_system"] = {
		write = function() return true end,
		create_if_absent = function() return true, "created" end,
		read = function() return nil end,
	}
	local log_manager = EmptyLedger.load({
		timer = timer_stub,
		fs = {
			attributes = function() return nil end,
			dir = function() return function() return nil end end,
		},
		execute = function() return "" end,
	})
	package.loaded["core.fs.adapters.file_system"] = saved_file_system
	local state = {
		LOG_DIR = "/tmp/ergopti_action_epoch_order",
		CACHE_DIR = "/tmp/ergopti_action_epoch_order/cache",
		buffer_events = { { "old", 20, {} } },
		buffer_text = "old",
		rich_chunks = { { type = "text", text = "old" } },
		last_time = 20,
		pending_keyup = { [1] = true },
		session_mouse_clicks = 0,
		session_mouse_scrolls = 0,
		mouse_distance_px = 0,
		last_flush_time = 0,
		session_app_name = "Editor",
		session_win_title = "Document",
		session_layout = "ABC",
		current_session_pause = 50,
		today_idx = {},
		manifest = {},
	}
	log_manager.init(state)

	return {
		log_manager = log_manager,
		state = state,
		appended = appended,
		batches = batches,
		wpm_calls = function() return wpm_calls end,
		deferred_timer_count = function() return #delayed end,
		deferred_stop_calls = function() return deferred_stop_calls end,
		fire_next = function()
			for _, handle in ipairs(delayed) do
				if handle.running then handle:fire(); return true end
			end
			return false
		end,
	}
end


helpers.describe("log_manager coalesces keystroke rows into one journal write (journal-coalesce)", function()
	-- A physical press and its release are two rows per keystroke. Each used to
	-- arm a drain on the next run-loop turn and write today.log once per row:
	-- with the configuration folder on a network share every write is a round
	-- trip on the thread that serves the event taps.
	helpers.it("writes a burst of accepted rows once, in order, after the coalescing window", function()
		local fixture = load_fixture()
		fixture.state.buffer_events, fixture.state.buffer_text, fixture.state.rich_chunks = {}, "", {}
		local before = fixture.deferred_timer_count()
		for index = 1, 20 do
			helpers.assert_true(fixture.log_manager.append_log({ type = "system_event", action = "physical_press", n = index }))
		end
		helpers.assert_eq(#fixture.appended, 0, "accepting a row writes nothing")
		helpers.assert_eq(fixture.deferred_timer_count() - before, 1, "the whole burst shares one drain")
		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.batches, 1, "one journal write for the burst")
		helpers.assert_eq(fixture.batches[1], 20)
		for index = 1, 20 do
			helpers.assert_eq(fixture.appended[index].n, index, "FIFO order is kept")
		end
		fixture.log_manager.stop()
	end)
end)

helpers.describe("log_manager deferred action boundaries", function()
	helpers.it("detaches without a sink call and preserves order with later appends", function()
		local fixture = load_fixture()
		helpers.assert_true(fixture.log_manager.defer_flush_buffer())

		helpers.assert_eq(#fixture.appended, 0,
			"the eventtap-safe path must not touch Rotation.append_log")
		helpers.assert_eq(fixture.wpm_calls(), 0,
			"even WPM iteration/serialization must stay outside the eventtap")
		helpers.assert_eq(fixture.state.buffer_text, "")
		helpers.assert_eq(#fixture.state.buffer_events, 0)

		fixture.log_manager.append_log({ type = "shortcut", key = "Cmd+K" })
		helpers.assert_eq(#fixture.appended, 0,
			"a later entry must queue behind the detached typing run")
		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.appended, 2)
		helpers.assert_eq(fixture.appended[1].type, "typing")
		helpers.assert_eq(fixture.appended[1].text, "old")
		helpers.assert_eq(fixture.appended[2].type, "shortcut")
		helpers.assert_eq(fixture.wpm_calls(), 1)
		fixture.log_manager.stop()
	end)

	helpers.it("a failed timer allocation retains the snapshot for a later retry", function()
		local fixture = load_fixture({ failed_allocations = 1 })
		helpers.assert_true(fixture.log_manager.defer_flush_buffer(),
			"the detached snapshot is accepted once it enters the ordered outbox")
		helpers.assert_eq(#fixture.appended, 0)

		helpers.assert_true(fixture.log_manager.append_log({
			type = "system_event", action = "after",
		}), "a sibling queued behind the snapshot is accepted independently of scheduling")
		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.appended, 2)
		helpers.assert_eq(fixture.appended[1].text, "old")
		helpers.assert_eq(fixture.appended[2].action, "after")
		fixture.log_manager.stop()
	end)

	helpers.it("a transient sink failure retries the same head before its siblings", function()
		local fixture = load_fixture({ sink_failures = 1 })
		helpers.assert_true(fixture.log_manager.defer_flush_buffer())
		fixture.log_manager.append_log({ type = "system_event", action = "after" })

		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.appended, 0,
			"the failing head must remain queued and block later entries")
		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.appended, 2)
		helpers.assert_eq(fixture.appended[1].text, "old")
		helpers.assert_eq(fixture.appended[2].action, "after")
		fixture.log_manager.stop()
	end)

	helpers.it("retains an activated candidate when start and rollback both fail", function()
		local fixture = load_fixture({
			deferred_activate_then_throw = true,
			deferred_stop_failures = 1,
		})
		helpers.assert_true(fixture.log_manager.defer_flush_buffer())
		helpers.assert_eq(fixture.deferred_timer_count(), 1,
			"the failed acquisition must still have one exact native candidate")

		fixture.log_manager.append_log({ type = "system_event", action = "after" })
		helpers.assert_eq(fixture.deferred_timer_count(), 1,
			"cleanup debt must block a sibling drain timer")
		helpers.assert_true(fixture.fire_next())
		helpers.assert_eq(#fixture.appended, 0,
			"an uncommitted candidate callback must stay fenced")

		helpers.assert_true(fixture.log_manager.stop(),
			"teardown must retry the exact candidate and synchronously drain its FIFO")
		helpers.assert_eq(fixture.deferred_stop_calls(), 2)
		helpers.assert_eq(#fixture.appended, 2)
		helpers.assert_eq(fixture.appended[1].text, "old")
		helpers.assert_eq(fixture.appended[2].action, "after")
	end)
	helpers.it("(vault-always) holds the rows while the Keychain is asked, and keeps their order", function()
		helpers.with_stub_scope({ "metrics.engine.privacy.text_cipher" }, function()
			local waiting = true
			package.loaded["metrics.engine.privacy.text_cipher"] = { is_waiting = function() return waiting end }
			local fixture = load_fixture()
			local built = 0
			helpers.assert_true(fixture.log_manager.defer_entry_builder(function()
				built = built + 1
				return { type = "system_event", action = "first" }
			end))
			helpers.assert_true(fixture.log_manager.append_log({ type = "system_event", action = "second" }))
			helpers.assert_true(fixture.fire_next())
			helpers.assert_eq({ #fixture.appended, built }, { 0, 0 }, "nothing is written in clear meanwhile")
			waiting = false
			helpers.assert_true(fixture.fire_next())
			helpers.assert_eq({ fixture.appended[1].action, fixture.appended[2].action }, { "first", "second" })
		end)
	end)
end)

for _, name in ipairs({
	"core.fs.adapters.ledger_append", "metrics.engine.journal.log_manager", "metrics.engine.journal.rotation",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.aggregator.aggregator",
	"metrics.engine.reader.export", "metrics.engine.metrics", "core.logger.engine.logger",
	"core.events.timer_scheduler", "metrics.engine.studio_snapshot",
}) do
	package.loaded[name] = nil
end
