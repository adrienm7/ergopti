--- tests/unit/metrics/engine/keystats/test_trigger_roi.lua

--- The portable trigger metrics corpus runs under the Linux LuaJIT ABI.
local helpers = require("tests.helpers")
local corpus = assert(loadfile(helpers.driver_root() .. "/../_shared/tests/corpus/keystats/trigger_roi.lua"))()
corpus(helpers)

local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")
local Json = require("core.text.engine.json")

local function context(window)
	return { app_id = "Editor", title = "Document", native_identity = window or "x11:owner:1" }
end

local function unknown() return false end

local function start(collector)
	helpers.assert_true(collector.init(Home.options({ sqlite_path = Home.fresh_db() })))
	require("tests.support.metrics.consent_fixture").enable(collector)
	return require("metrics.engine.journal.sqlite_writer")
end

local function rows(writer)
	local result = {}
	for _, encoded in ipairs(assert(writer.query_rows("SELECT json_object('kind',kind,'app',app,'ts',ts,'meta',json(meta_json)) FROM events_roi ORDER BY id;"))) do
		result[#result + 1] = assert(Json.decode(encoded))
	end
	return result
end

Home.it("Linux trigger ROI: native snapshots survive refusal and finish once with private gains", function()
	Native.with(function(collector)
		local writer = start(collector)
		local now = require("core.logger.engine.monotonic").now_ms()
		for index = 1, 10 do collector.record_hotstring("Editor", "😀", "😀😀", now + index, "static", 1, index == 10) end
		collector.record_hotstring("Editor", "SECRET", "x", now + 11, "static", 6, true)
		collector.record_hotstring("Editor", "empty", "", now + 12, "static", 5, false)
		local start_flush, captured = writer.start_flush
		writer.start_flush = function(_, payload) captured = payload; return nil end
		local called, failure = pcall(function()
			helpers.assert_eq(collector.flush(), false, "a refused acquisition cannot acknowledge the ROI source")
			helpers.assert_eq(#captured.raw.roi, 1)
			helpers.assert_eq(captured.raw.roi[1].meta, { session_saved = 20, session_fired = 10 })
		end)
		writer.start_flush = start_flush
		if not called then error(failure, 0) end
		Native.flush(collector)
		local actual = rows(writer)
		helpers.assert_eq(#actual, 1)
		helpers.assert_eq(actual[1].ts, captured.raw.roi[1].ts, "retry preserves the event's original capture stamp")
		helpers.assert_eq(actual[1].meta, { session_saved = 20, session_fired = 10 })
		Native.flush(collector)
		helpers.assert_eq(#rows(writer), 1, "a second flush never replays a committed snapshot")
		collector.stop()
		for _ = 1, 1000 do
			if collector.stop() then break end
			require("luv").run("nowait")
			require("luv").sleep(1)
		end
		helpers.assert_true(collector.stop())
		actual = rows(writer)
		helpers.assert_eq(#actual, 2)
		helpers.assert_eq(actual[2].meta, { session_saved = 20, session_fired = 12 }, "zero-gain private and empty expansions count without content")
		helpers.assert_nil(Json.encode(actual):find("SECRET", 1, true))
	end)
end)

Home.it("Linux trigger ROI: native candidates respect context, edits, privacy and pause boundaries", function()
	Native.with(function(collector)
		local writer = start(collector)
		local function text(value, owner) return collector.record_roi_text(value, owner or context(), unknown) end
		for _ = 1, 4 do text("ÉCOLE ") end
		text("Écolex")
		collector.record_roi_key("backspace", {}, context(), unknown)
		collector.record_roi_key("enter", {}, context(), unknown)
		for _ = 1, 5 do
			text("frag")
			collector.observe_roi_context(context("x11:owner:2"))
			collector.observe_roi_context(context())
			text("ment ")
			text("cross")
			collector.discard_roi()
			text("ing ")
			text("secure")
			collector.set_secure_field(true)
			text("withheld ")
			collector.set_secure_field(false)
			text("slice ", { app_id = "Editor", title = "Document" })
			text("nav")
			collector.record_roi_key("left", {}, context(), unknown)
			text("tail ")
			collector.record_roi_text("KNOWN ", context(), function() return true end)
		end
		text("parity ")
		collector.set_script_paused(true)
		helpers.assert_eq(text("paused "), false)
		collector.set_script_paused(false)
		for _ = 1, 4 do text("parity ") end
		Native.flush(collector)
		local words = {}
		for _, event in ipairs(rows(writer)) do words[event.meta.word] = event.meta.occurrences end
		helpers.assert_eq(words, { ["École"] = 5, ment = 5, tail = 5, parity = 5 })
	end)
end)

helpers.it("Linux trigger ROI: the real engine excludes strict Unicode triggers only after catalogue admission", function()
	local engine = require("hotstrings.engine.engine").new()
	helpers.assert_nil(engine:is_known_trigger("école"))
	helpers.assert_true(engine:load_mappings({ { trigger = "ÉCOLE", replacement = "class", is_case_sensitive_strict = true } }))
	helpers.assert_true(engine:is_known_trigger("école"))
	helpers.assert_eq(engine:is_known_trigger("other"), false)
	helpers.assert_eq(engine:load_mappings({ { trigger = "other", replacement = "x", personal_source = {} } }), false)
	helpers.assert_true(engine:is_known_trigger("école"), "a refused reload retains the admitted exclusion set")
	helpers.assert_eq(engine:is_known_trigger("other"), false)
	helpers.assert_true(engine:load_mappings({}))
	helpers.assert_eq(engine:is_known_trigger("école"), false, "an admitted empty catalogue removes old exclusions")
end)

Home.it("Linux trigger ROI: refused collection never captures physical metadata or the calendar", function()
	Native.with(function(collector)
		local writer = start(collector)
		local hook, calendar = require("platform.input.keyboard_hook"), require("metrics.engine.calendar")
		local original_layout, original_capture = hook.get_layout, calendar.capture
		local function refused(owner)
			local physical, clocks = 0, 0
			hook.get_layout = function() physical = physical + 1; error("refused input consulted its physical provider") end
			calendar.capture = function() clocks = clocks + 1; error("refused input consulted its calendar") end
			local ok, failure = xpcall(function()
				helpers.assert_eq(collector.observe_roi_context(owner), false)
				helpers.assert_eq(collector.record_roi_text("withheld ", owner, unknown), false)
				helpers.assert_eq(collector.record_roi_key("backspace", {}, owner, unknown), false)
			end, debug.traceback)
			hook.get_layout, calendar.capture = original_layout, original_capture
			if not ok then error(failure, 0) end
			helpers.assert_eq({ physical, clocks }, { 0, 0 }, "refusal precedes both metadata owners")
		end
		local configuration = assert(collector.configuration_snapshot())
		configuration.enabled = false; helpers.assert_true(collector.apply_configuration(configuration))
		refused(context())
		configuration.enabled = true; helpers.assert_true(collector.apply_configuration(configuration))
		collector.set_script_paused(true); refused(context()); collector.set_script_paused(false)
		collector.set_secure_field(true); refused(context()); collector.set_secure_field(false)
		configuration.disabled_apps = { "Editor" }; helpers.assert_true(collector.apply_configuration(configuration))
		refused(context())
		configuration.disabled_apps = {}; helpers.assert_true(collector.apply_configuration(configuration))
		refused(nil)
		refused("unknown")
		for _, owner in ipairs({ {}, { app_id = "Editor", title = "Document" },
			{ app_id = "Unknown", title = "Document", native_identity = "owned" },
			{ app_id = "Editor", native_identity = "owned" },
			{ app_id = "Editor", title = "Document", native_identity = 0 },
			{ app_id = "Editor", title = "Document", native_identity = math.huge } }) do refused(owner) end
		local physical, clocks = 0, 0
		hook.get_layout = function() physical = physical + 1; return original_layout() end
		calendar.capture = function() clocks = clocks + 1; return original_capture() end
		local ok, failure = xpcall(function()
			helpers.assert_true(collector.observe_roi_context(context()))
			helpers.assert_true(collector.record_roi_text("x", context(), unknown))
			helpers.assert_true(collector.record_roi_key("backspace", {}, context(), unknown))
		end, debug.traceback)
		hook.get_layout, calendar.capture = original_layout, original_capture
		if not ok then error(failure, 0) end
		helpers.assert_eq({ physical, clocks }, { 3, 3 }, "admitted observations retain both real capture owners")
		for _ = 1, 5 do collector.record_roi_text("admitted ", context(), unknown) end
		Native.flush(collector)
		local actual = rows(writer)
		helpers.assert_eq(#actual, 1)
		helpers.assert_eq(actual[1].meta.word, "admitted")
	end)
end)

Home.it("Linux trigger ROI: actual daemon callbacks exclude synthetic output and interrupted physical fragments", function()
	Native.with(function(collector)
		local writer = start(collector)
		local engine = require("hotstrings.engine.engine").new()
		assert(engine:load_mappings({ { trigger = "KNOWN", replacement = "expansion", is_case_sensitive_strict = true } }))
		local stop, matched = {}, 0
		engine.on_char = function() matched = matched + 1; error(stop) end
		local admitted, paused = true, false
		local environment = setmetatable({
			keystats = collector, engine = engine, _cached_app_id = "Editor",
			injector = { _is_injecting = function() return false end },
			script_actions = { is_paused = function() return paused end },
			secure_focus_guard = { blocks_text = function() return not admitted end,
				text_automation = function()
					if admitted then return true, "field", "field_admitted" end
					return false, "closed", "password_field"
				end,
				capture_text_owner = function() return {} end, current_context = context,
				invalidate = collector.discard_roi },
			TapHold = { observe_copy_activity = function() end },
			wrap_on_type = { on_pointer_down = function() end }, Logger = { debug = function() end },
			keyboard_hook = { held_modifiers = function() return {} end },
			Monotonic = require("core.logger.engine.monotonic"),
			WordReset = { observe_key = function() return false end, backspace_restore_enabled = function() return false end, cascade_max_arrows = function() return 0 end,
				click_resets_word = function() return false end },
			terminators_mod = { is_terminator = function() return false end },
			_navigation = { last = false },
		}, { __index = _G })
		local handle = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local source = assert(handle:read("*a")); assert(handle:close())
		local function compile(body)
			local chunk
			if loadstring then chunk = assert(loadstring(body)); setfenv(chunk, environment)
			else chunk = assert(load(body, "actual ROI daemon owner", "t", environment)) end
			return chunk()
		end
		local first = assert(source:find("\tlocal function handle_char(", 1, true))
		local last = assert(source:find("\n\ton_char = input_capture_gate.guard(handle_char)", first, true))
		local character = compile(source:sub(first, last - 1) .. "\nreturn handle_char")
		first = assert(source:find("if not injector.set_output_observer(", 1, true)) + #"if not injector.set_output_observer("
		last = assert(source:find("\n\tend, keystats.discard_roi) then", first, true)) + #"\n\tend"
		local synthetic = compile("return " .. source:sub(first, last - 1))
		first = assert(source:find("\tlocal function on_pointer_event(", 1, true))
		last = assert(source:find("\n\t-- Text the daemon types itself", first, true))
		local pointer = compile(source:sub(first, last - 1) .. "\nreturn on_pointer_event")
		first = assert(source:find("\tlocal function on_click(code)", 1, true))
		last = assert(source:find("\n\t-- A pointer event", first, true))
		local click = compile(source:sub(first, last - 1) .. "\nreturn on_click")
		local function type_text(text)
			for _, cp in require("core.lifecycle.engine.compat.utf8").codes(text) do
				local ok, failure = pcall(character, require("core.lifecycle.engine.compat.utf8").char(cp), 30)
				if admitted and not paused then helpers.assert_eq(ok, false); helpers.assert_eq(failure, stop)
				else helpers.assert_true(ok) end
			end
		end
		for _ = 1, 5 do
			type_text("physical ")
			for char in ("remapped "):gmatch(".") do synthetic(char, true); type_text(char) end
			type_text("known ")
			type_text("frag")
			synthetic("GENERATED ")
			type_text("ment ")
			type_text("prefix")
			pointer("motion", 0, 1, "fixture")
			type_text("tail ")
			type_text("cut")
			click()
			type_text("tail ")
			type_text("sta")
			environment.physical_privacy_admission = { code = 30, allowed = false }
			local before = matched
			character("x", 30)
			helpers.assert_eq(matched, before, "the physical press's refusal keeps its text out of the matcher")
			type_text("le ")
		end
		admitted = false
		type_text("hidden hidden hidden hidden hidden ")
		admitted, paused = true, true
		type_text("paused paused paused paused paused ")
		paused = false
		Native.flush(collector)
		local words = {}
		for _, event in ipairs(rows(writer)) do words[event.meta.word] = event.meta.occurrences end
		helpers.assert_eq(words, { physical = 5, remapped = 5, ment = 5, prefixtail = 5, tail = 5 })
	end)
end)
require("tests.lua.metrics.typing.trigger_roi_edge_contract").register(helpers)
