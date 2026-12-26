--- tests/unit/hotstrings/engine/expander/test_programmable_runtime.lua

--- ==============================================================================
--- MODULE: Programmed hotstring around the daemon (Linux)
--- DESCRIPTION:
--- A programmed hotstring runs its code after the key that fired it, so it may
--- write only if nothing moved meanwhile: the same field, the same text before
--- the cursor, no other key, no pause, no password field or private window.
--- ==============================================================================

local helpers = require("tests.helpers")

local RULE = { suffix = "dd" }

--- A daemon around the runtime, every guard open.
local function world()
	local w = {
		buffer = "add*", magic = "*", focus_epoch = 7, injecting = false, paused = false,
		capture_blocks = false, focus_blocks = false, enabled = true, app = "editor",
		title = "Notes", password = false, private = false, field = true,
		elapsed_ms = 10, injected = {}, resets = {}, replayed = {}, replay_ok = true,
		delivery = { ok = true }, queued = { "q" },
	}
	local engine = {
		current_buffer = function() return w.buffer end,
		tail_timing_receipt = function(_, count)
			w.counted = count
			return { elapsed_ms = w.elapsed_ms, expander_gap_ms = w.elapsed_ms }
		end,
		reset = function(_, ...) w.resets[#w.resets + 1] = table.concat({ select("#", ...), tostring((select(4, ...))) }, ":") end,
	}
	local injector = {
		_is_injecting = function() return w.injecting end,
		_begin_injection = function() w.began = (w.began or 0) + 1 end,
		_end_injection = function() return w.queued end,
		inject = function(erase, text, plain, _, publication)
			w.injected[#w.injected + 1] = { erase = erase, text = text, plain = plain, publication = publication }
			if w.raise then error("refused by the device") end
			return w.delivery
		end,
	}
	local destination = {
		capture = function() return w.field and { bus = ":1.1", path = "/1" } or nil end,
		current = function(receipt) return w.field and receipt.path == "/1" end,
	}
	local module = helpers.load_module_with_dependency("hotstrings.engine.user_hotstring_runtime",
		"hotstrings.adapters.user_hotstring_destination", destination)
	package.loaded["hotstrings.engine.user_hotstring_runtime"] = nil
	w.native = module.new({
		engine = engine, injector = injector,
		magic = { get = function() return w.magic end },
		detector = { currentEpoch = function() return w.focus_epoch end },
		paused = function() return w.paused end,
		capture_gate = { blocks_text = function() return w.capture_blocks end },
		focus_guard = { blocks_text = function() return w.focus_blocks end },
		dynamic = { is_enabled = function() return w.enabled end },
		window_info = { getFocused = function()
			if w.app == nil then return nil end
			return { appId = w.app, windowTitle = w.title }
		end },
		keystats = {
			is_password_app = function(app) return app == w.app and w.password end,
			is_private_window = function(title) return title == w.title and w.private end,
		},
		replay_input = function(queued) w.replayed[#w.replayed + 1] = queued; return w.replay_ok end,
	})
	return w
end

local function captured(w)
	local capture = w.native.capture(RULE, 0.5)
	helpers.assert_true(capture ~= nil, "the fixture captures")
	return capture
end

--- What each change does to the three checks of a captured hotstring.
local CHANGES = {
	{ "a key was typed", function(w) w.native.observe_input() end, false },
	{ "a pause", function(w) w.paused = true end, false },
	{ "a capture in progress", function(w) w.capture_blocks = true end, false },
	{ "a password field", function(w) w.focus_blocks = true end, false },
	{ "the feature was switched off", function(w) w.enabled = false end, false },
	{ "the magic key changed", function(w) w.magic = "~" end, false },
	{ "the focus moved", function(w) w.focus_epoch = 8 end, false },
}

--- Changes only the fresh checks see: the cached one reads no window.
local WINDOW_CHANGES = {
	{ "no focused window", function(w) w.app = nil end },
	{ "an unnamed application", function(w) w.app = "" end },
	{ "a password manager", function(w) w.password = true end },
	{ "a private window", function(w) w.private = true end },
	{ "another field", function(w) w.field = false end },
}

helpers.describe("the capture of a programmed hotstring (linux-programmable-runtime)", function()
	helpers.it("takes the text, the magic key and the field as they are", function()
		local w = world()
		local capture = captured(w)
		helpers.assert_eq(capture.buffer, "add*")
		helpers.assert_eq(capture.magic, "*")
		helpers.assert_eq(capture.focus_epoch, 7)
		helpers.assert_eq(capture.destination.path, "/1")
		helpers.assert_eq(w.counted, 3, "the timing covers the suffix and the magic key")
	end)

	helpers.it("captures nothing without a field, the typed suffix or a quick enough hand", function()
		for _, spoil in ipairs({
			function(w) w.field = false end,
			function(w) w.buffer = "ad*" end,
			function(w) w.buffer = "add" end,
			function(w) w.elapsed_ms = 900 end,
		}) do
			local w = world()
			spoil(w)
			helpers.assert_nil(w.native.capture(RULE, 0.5))
		end
	end)
end)

helpers.describe("the checks before a programmed hotstring writes (linux-programmable-runtime)", function()
	helpers.it("passes while nothing moved", function()
		local w = world()
		local capture = captured(w)
		helpers.assert_true(w.native.current(capture))
		helpers.assert_true(w.native.publication_cached(capture))
		helpers.assert_true(w.native.publication_current(capture))
	end)

	helpers.it("refuses after any change the daemon sees", function()
		for _, case in ipairs(CHANGES) do
			local w = world()
			local capture = captured(w)
			case[2](w)
			helpers.assert_true(not w.native.current(capture), case[1])
			helpers.assert_true(not w.native.publication_cached(capture), case[1])
			helpers.assert_true(not w.native.publication_current(capture), case[1])
		end
	end)

	helpers.it("re-reads the window and the field before each output", function()
		for _, case in ipairs(WINDOW_CHANGES) do
			local w = world()
			local capture = captured(w)
			case[2](w)
			helpers.assert_true(not w.native.current(capture), case[1])
			helpers.assert_true(not w.native.publication_current(capture), case[1])
			helpers.assert_true(w.native.publication_cached(capture), case[1])
		end
	end)

	helpers.it("lets its own output change the text but not an injection or a typed change", function()
		local w = world()
		local capture = captured(w)
		w.buffer, w.injecting = "other", false
		helpers.assert_true(not w.native.current(capture), "the text before the cursor changed")
		helpers.assert_true(w.native.publication_current(capture))
		w.buffer, w.injecting = "add*", true
		helpers.assert_true(not w.native.current(capture), "another output is in flight")
	end)

	helpers.it("refuses a change that lands while the field is being read", function()
		local w = world()
		local capture = captured(w)
		local read = w.native.publication_cached
		local reads = 0
		w.native.publication_cached = function(receipt)
			reads = reads + 1
			if reads == 2 then w.paused = true end
			return read(receipt)
		end
		helpers.assert_true(not w.native.publication_current(capture))
		helpers.assert_eq(reads, 2)
	end)
end)

helpers.describe("the commit of a programmed hotstring (linux-programmable-runtime)", function()
	local function admit() return true end

	helpers.it("erases the suffix and the magic key and types the answer, then replays the queue", function()
		local w = world()
		local capture, publication = captured(w), {}
		helpers.assert_true(w.native.commit("Addendum", capture, RULE, admit, publication))
		local sent = w.injected[1]
		helpers.assert_eq(sent.erase, 3)
		helpers.assert_eq(sent.text, "Addendum")
		helpers.assert_true(sent.plain)
		helpers.assert_true(sent.publication == publication)
		helpers.assert_eq(w.began, 1)
		helpers.assert_eq(w.resets[1], "4:gone", "the text behind the cursor is no longer known")
		helpers.assert_true(w.replayed[1] == w.queued)
	end)

	helpers.it("writes nothing for a cancellation or an action that already ran", function()
		local w = world()
		local capture = captured(w)
		helpers.assert_true(w.native.commit(false, capture, RULE, admit))
		helpers.assert_eq(#w.resets, 0)
		helpers.assert_true(w.native.commit(true, capture, RULE, admit))
		helpers.assert_eq(w.resets[1], "0:nil")
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("writes nothing without the daemon's admission", function()
		local w = world()
		local capture = captured(w)
		for _, gate in ipairs({ false, function() return false end, function() return 1 end }) do
			helpers.assert_true(not w.native.commit("x", capture, RULE, gate))
		end
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("reports an output that did not land, after giving the keys back", function()
		for _, spoil in ipairs({
			function(w) w.raise = true end,
			function(w) w.delivery = { ok = false } end,
			function(w) w.delivery = "sent" end,
			function(w) w.delivery = 5 end,
			function(w) w.delivery = false end,
		}) do
			local w = world()
			local capture = captured(w)
			spoil(w)
			helpers.assert_true(not w.native.commit("x", capture, RULE, admit))
			helpers.assert_eq(#w.resets, 1)
			helpers.assert_eq(#w.replayed, 0)
		end
		local w = world()
		w.replay_ok = false
		helpers.assert_true(not w.native.commit("x", captured(w), RULE, admit))
	end)
end)
