--- tests/unit/hotstrings/engine/expander/expansion/test_clipboard_synthetic_telemetry.lua

--- ==============================================================================
--- MODULE: Clipboard output telemetry and provenance
--- DESCRIPTION:
--- Clipboard text must reach logical keystats telemetry even though Quartz only
--- carries a tagged Cmd+V pair. This suite checks both channels independently:
--- exact event tags for ownership, and the full logical payload for statistics.
--- ==============================================================================

local helpers = require("tests.helpers")
local SyntheticStack = require("tests.support.core.synthetic_input_stack")


local function load_fixture(keystats)
	for name in pairs(package.loaded) do
		if type(name) == "string" and (
			helpers.in_module_family(name, "hotstrings.engine.expander")
			or name == "metrics.engine"
			or helpers.is_driver_module(name)
			or name == "core.logger.engine.logger"
			or name == "core.timing.engine.timings"
		) then
			package.loaded[name] = nil
		end
	end
	package.loaded["tests.stubs.hs"] = nil
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	local clock = SyntheticStack.install_timer_clock(hs_stub)
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.timing.engine.timings"] = {
		count = function() return 1 end,
		-- The hot-path profiler, loaded through the expander, reads its slow threshold.
		ms = function(_, key)
			assert(key == "hotpath_slow_ms", "unexpected millisecond timing " .. tostring(key))
			return 5
		end,
		sec = function(_, key)
			return key == "clipboard_restore_ms" and 0.15 or 0.08
		end,
	}
	if keystats then package.loaded["metrics.engine"] = keystats end

	return {
		hs = hs_stub,
		clock = clock,
		synthetic = require("platform.input.synthetic_input"),
		utils = require("hotstrings.engine.expander.utils"),
	}
end


local function collect(fixture, emitter)
	fixture.synthetic.enter_callback()
	local results = table.pack(emitter())
	local consume, events = fixture.synthetic.leave_callback(results[1] ~= false)
	return results, consume, events
end


local function metadata(fixture, event)
	local property = fixture.hs.eventtap.event.properties.eventSourceUserData
	return fixture.synthetic.lookup_tag(event:getProperty(property))
end


helpers.describe("clipboard output reaches synthetic telemetry", function()
	helpers.it("shares native time across parallel restore timers and rearms (clipboard-native-fixture-clock)", function()
		local fixture = load_fixture()
		local interval = require("core.timing.engine.timings").sec("debounce", "clipboard_restore_ms")
		local observed = {}
		local function delivered() observed[#observed + 1] = fixture.clock.now() end
		local first = fixture.hs.timer.new(interval, delivered)
		local second = fixture.hs.timer.new(interval, delivered)
		first:start(); second:start()
		first:fire(); second:fire()
		helpers.assert_eq(observed, { interval, interval },
			"concurrently armed native timers spend one shared interval, not two")
		helpers.assert_eq(fixture.clock.now(), interval)
		first:start(); first:fire()
		helpers.assert_eq(fixture.clock.now(), interval * 2, "a native rearm owns a fresh deadline")
		local delivered_count = #observed
		first:stop(); first:fire()
		helpers.assert_eq(#observed, delivered_count, "stopped native timers deliver no callback")
		helpers.assert_eq(fixture.clock.now(), interval * 2, "a stopped timer spends no native time")
		local delayed = fixture.hs.timer.delayed.new(interval, delivered)
		local entry = fixture.hs.timer.__timers[#fixture.hs.timer.__timers]
		delayed:start(); delayed:start(interval * 2); entry:fire()
		helpers.assert_eq(fixture.clock.now(), interval * 4, "delayed rearming replaces the pending deadline")
		helpers.assert_true(not delayed:running())
	end)

	helpers.it("keeps paste echoes event-only while returning the full logical output", function()
		local fixture = load_fixture()
		local logical = ("p"):rep(60)
		local original = {
			["public.utf8-plain-text"] = "User clipboard",
			["public.rtf"] = "{\\rtf1 User clipboard}",
			["public.png"] = "\137PNG\0\255",
		}
		helpers.assert_eq(fixture.hs.pasteboard.writeAllData(original), true)
		local handoff = nil
		local transaction = fixture.synthetic.begin("test.telemetry", "action")
		fixture.synthetic.on_complete(transaction, function(_, status)
			-- Completion callbacks are protected in production; observe here and
			-- assert after the owner has returned to the test harness.
			handoff = { status = status, text = fixture.hs.pasteboard.getContents() }
		end)
		local results, consume, events = collect(fixture, function()
			local emitted = table.pack(fixture.synthetic.with_transaction(transaction, function()
				return fixture.utils.emit_text(logical)
			end))
			fixture.synthetic.seal(transaction)
			return table.unpack(emitted, 1, emitted.n)
		end)

		helpers.assert_true(consume)
		helpers.assert_eq(results[1], 60)
		helpers.assert_eq(results[2], "")
		helpers.assert_eq(results[3], logical)
		helpers.assert_eq(#events, 2, "a clipboard write emits only Cmd+V down/up")
		local down = metadata(fixture, events[1])
		local up = metadata(fixture, events[2])
		helpers.assert_eq(events[1].key, "v")
		helpers.assert_eq(down.generation, up.generation)
		helpers.assert_eq(down.ordinal, up.ordinal)
		helpers.assert_eq(down.phase, "down")
		helpers.assert_eq(up.phase, "up")
		helpers.assert_eq(fixture.hs.pasteboard.getContents(), logical,
			"the returned Cmd+V batch must have its exact clipboard payload")
		-- The first turn confirms the returned batch; the second lets the
		-- retained lifecycle dispatcher deliver completion observers.
		for _ = 1, 2 do
			for _, timer in ipairs(fixture.hs.timer.__timers) do
				if timer.running and timer.delay == 0 then timer:fire() end
			end
		end
		helpers.assert_not_nil(handoff, "the real completion owner must observe the handoff")
		helpers.assert_eq(handoff.status, "complete")
		helpers.assert_eq(handoff.text, logical,
			"restoration must wait until after Cmd+V has been handed off")
		helpers.assert_eq(fixture.clock.now(), 0,
			"zero-delay handoff turns must not spend the receiving host interval")
		local restores = 0
		for _, timer in ipairs(fixture.hs.timer.__timers) do
			if timer.running and timer.delay == 0.15 then
				restores = restores + 1
				timer:fire()
			end
		end
		helpers.assert_eq(restores, 1, "one exact completion must own one clipboard restoration")
		helpers.assert_true(fixture.clock.now() >= require("core.timing.engine.timings").sec("debounce", "clipboard_paste_settle_ms"),
			"delivering the restoration timer must spend the native host interval")
		helpers.assert_eq(fixture.hs.pasteboard.readAllData(), original,
			"the production restore must retain every original type and binary byte")
	end)

	helpers.it("keeps typed and pasted token output in one ordered generation", function()
		local fixture = load_fixture()
		local pasted = ("a"):rep(60)
		fixture.synthetic.enter_callback()
		local transaction = fixture.synthetic.begin("test.telemetry", "replacement")
		local results = table.pack(fixture.synthetic.with_transaction(transaction, function()
			return fixture.utils.emit_tokens({
				{ kind = "text", value = "Hi " },
				{ kind = "text", value = pasted, paste = true },
			})
		end))
		fixture.synthetic.seal(transaction)
		local _, events = fixture.synthetic.leave_callback(true)

		helpers.assert_eq(results[1], 63)
		helpers.assert_eq(results[2], "Hi ")
		helpers.assert_eq(results[3], "Hi " .. pasted)
		helpers.assert_eq(#events, 8,
			"three character pairs followed by one Cmd+V pair must be returned")
		local first = metadata(fixture, events[1])
		local paste = metadata(fixture, events[7])
		helpers.assert_eq(first.owner, "test.telemetry")
		helpers.assert_eq(first.effect, "replacement")
		helpers.assert_eq(first.generation, paste.generation)
		helpers.assert_eq(first.batch, paste.batch)
		helpers.assert_eq(first.ordinal, 1)
		helpers.assert_eq(paste.ordinal, 4)
		helpers.assert_eq(events[7].key, "v")
	end)

	helpers.it("forwards logical clipboard output beside the replacement's exact tagged batch", function()
		local received = nil
		local fixture = load_fixture({
			notify_synthetic = function(text, source, deletes, variant, physical)
				received = {
					text = text, source = source, deletes = deletes,
					variant = variant, physical = physical,
				}
			end,
			set_buffer = function() end,
		})
		local expander = require("hotstrings.engine.expander.expander")
		local state = {
			buffer = "abc",
			magic_key = "*",
			start_is_word_boundary = true,
			is_repeat_feature_enabled = function() return false end,
			suppress_rescan = function() end,
		}
		expander.init(state, { is_terminator = function() return false end }, {
			get_llm_enabled = function() return false end,
			update_preview = function() end,
		})
		local pasted = ("z"):rep(60)

		local results, consume, events = collect(fixture, function()
			return expander.perform_text_replacement(3,
				function() return fixture.utils.emit_text(pasted) end,
				function() state.buffer = pasted end,
				false, false, "llm", "test")
		end)

		helpers.assert_true(results[1])
		helpers.assert_true(consume)
		helpers.assert_eq(#events, 8,
			"three Delete pairs and one Cmd+V pair form one atomic replacement")
		local first = metadata(fixture, events[1])
		local paste = metadata(fixture, events[7])
		helpers.assert_eq(first.owner, "test")
		helpers.assert_eq(first.effect, "replacement")
		helpers.assert_eq(first.generation, paste.generation)
		helpers.assert_eq(first.batch, paste.batch)
		helpers.assert_eq(first.ordinal, 1)
		helpers.assert_eq(paste.ordinal, 4)
		helpers.assert_eq(events[7].key, "v")

		helpers.assert_not_nil(received, "keystats must receive the logical paste")
		helpers.assert_eq(received.text, pasted)
		helpers.assert_eq(received.physical, "")
		helpers.assert_eq(received.deletes, 3)
		helpers.assert_eq(received.source, "llm")
		helpers.assert_eq(received.variant, "test")
	end)

	helpers.it("cancels the whole replacement when the pasteboard rejects its payload", function()
		local received = nil
		local fixture = load_fixture({
			notify_synthetic = function(...)
				received = table.pack(...)
			end,
			set_buffer = function() end,
		})
		local native_set_contents = fixture.hs.pasteboard.setContents
		local native_write_all_data = fixture.hs.pasteboard.writeAllData
		local write_attempts = 0
		local original = { ["public.utf8-plain-text"] = "ORIGINAL" }
		local current = original
		fixture.hs.pasteboard.allContentTypes = function() return { { "public.utf8-plain-text" } } end
		fixture.hs.pasteboard.readAllData = function() return original end
		fixture.hs.pasteboard.writeAllData = function(saved)
			native_write_all_data(saved)
			current = saved
			return true
		end
		fixture.hs.pasteboard.setContents = function(value)
			native_set_contents(value)
			write_attempts = write_attempts + 1
			current = value -- native APIs may mutate before reporting refusal
			return false
		end

		local expander = require("hotstrings.engine.expander.expander")
		local state = {
			buffer = "abc",
			magic_key = "*",
			start_is_word_boundary = true,
			is_repeat_feature_enabled = function() return false end,
			suppress_rescan = function() end,
		}
		expander.init(state, { is_terminator = function() return false end }, {
			get_llm_enabled = function() return false end,
			update_preview = function() end,
		})
		local payload = ("z"):rep(60)

		local results, consume, events = collect(fixture, function()
			return expander.perform_text_replacement(3,
				function() return fixture.utils.emit_text(payload) end,
				function() state.buffer = payload end,
				false, false, "llm", "pasteboard-rejection")
		end)

		helpers.assert_eq(write_attempts, 1,
			"one rejected native write must not be retried as if it had committed")
		helpers.assert_eq(results[1], false,
			"pcall success around setContents(false) is not a successful paste")
		helpers.assert_true(not consume,
			"the physical trigger must pass through when no replacement batch committed")
		helpers.assert_nil(events,
			"the rejected payload must cancel both the Delete prefix and Cmd+V")
		helpers.assert_eq(state.buffer, "abc",
			"logical text must remain unchanged when the target received no replacement")
		helpers.assert_nil(received,
			"a rejected paste must not be persisted as successful synthetic output")
		helpers.assert_true(current == original,
			"a mutate-then-false native write must restore the exact all-type snapshot")
	end)
end)
