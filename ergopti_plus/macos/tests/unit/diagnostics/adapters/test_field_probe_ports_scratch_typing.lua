--- tests/unit/diagnostics/adapters/test_field_probe_ports_scratch_typing.lua

--- ==============================================================================
--- MODULE: Field Run Scratch Typing Uses the Selftest Path
--- DESCRIPTION:
--- The scratch typing port types through the selftest class only, publishes its
--- own scratch window for the keymap's selftest gate while it types, and
--- retracts it before the window closes. It types nothing while the keymap taps
--- that would consume a stray selftest key are off, and nothing once the
--- scratch window lost the focus. Its page says what happens, counts its bound
--- down and offers a skip (field report 2026-12-09: an empty field with no
--- word), and the keymap gate's refusal reaches the outcome.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.logger.engine.logger", "diagnostics.adapters.field_probe_ports", "core.events.timer_scheduler", "core.ui.adapters.own_window",
	"platform.input.synthetic_input", "core.ui.ui.builder", "hotstrings.engine.expander", "diagnostics.engine.field_run.selftest",
	"hotstrings.engine.expander.utils", "core.i18n.engine.i18n", "core.ui.adapters.webview_channel",
	"hotstrings.engine.expander.selftest_gate",
}

local OWN_PID = 1234
local SCRATCH_WINDOW = 99

-- The virtual clock of the scripted timers, in seconds.
local now = 0

--- Runs scratch_typing over scripted system pieces until every timer fired.
--- @param world table { taps = "enabled"|"disabled", focus = fn(index)->boolean }
--- @param keys table Keys.
--- @return table world With outcome, emitted keys, publications seen per key.
local function run(world, keys, options)
	world.emitted, world.published_at_key = {}, {}
	helpers.with_stub_scope(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "[" .. key .. "]" end }
		package.loaded["hotstrings.engine.expander.selftest_gate"] = world.gate
		-- A virtual clock: the earliest pending timer fires next.
		local queue = {}
		now = 0
		package.loaded["core.events.timer_scheduler"] = {
			after = function(seconds, fn)
				local entry = { at = now + seconds, fn = fn }
				queue[#queue + 1] = entry
				return entry
			end,
			cancel = function(entry) entry.cancelled = true; return true end,
		}
		package.loaded["core.ui.adapters.own_window"] = { for_webview = function() return { id = function() return SCRATCH_WINDOW end } end }
		-- The shared chrome is its own owner's concern; the steps are recorded only
		package.loaded["core.ui.ui.builder"] = {
			-- macOS tells the window it has the focus, unless the world scripts silence
			force_focus = function()
				world.refocused = (world.refocused or 0) + 1
				if world.window_callback and world.report_focus ~= false then
					world.window_callback("focusChange", nil, true)
				end
			end,
			window_chrome_steps = function()
				world.chrome_applied = true
				return {}
			end,
		}
		package.loaded["hotstrings.engine.expander"] = {
			tap_states = function()
				return { started = true, taps = { { name = "keyDown", state = world.taps }, { name = "loopbackKeyUp", state = world.taps } } }
			end,
		}
		package.loaded["diagnostics.engine.field_run.selftest"] = nil
		local Selftest = require("diagnostics.engine.field_run.selftest")
		world.selftest = Selftest
		-- The keymap's classification of the published window, when the world scripts one
		if world.context then
			world.polls = 0
			package.loaded["hotstrings.engine.expander.utils"] = {
				selftest_window_context = function()
					world.polls = world.polls + 1
					world.published_at_poll = world.published_at_poll or Selftest.window_id()
					return world.context(world.polls)
				end,
			}
		end
		package.loaded["platform.input.synthetic_input"] = {
			emit_selftest_key_stroke = function(modifiers, key)
				world.emitted[#world.emitted + 1] = key
				world.polls_at_first_key = world.polls_at_first_key or world.polls
				if world.on_key then world.on_key(#world.emitted, view) end
				world.published_at_key[#world.published_at_key + 1] = Selftest.window_id()
				return true
			end,
			emit_key_stroke = function() error("scratch typing must not use ordinary synthetic keys") end,
		}
		local key_index = 0
		local own_app = { pid = function() return OWN_PID end, activate = function() end }
		local view = {}
		for _, name in ipairs({ "windowStyle", "windowTitle", "allowTextEntry", "level", "html", "show" }) do
			view[name] = function(self) return self end
		end
		view.delete = function() world.window_id_at_close = Selftest.window_id() end
		view.windowCallback = function(self, fn) world.window_callback = fn; return self end
		view.html = function(self, html) world.html = html; return self end
		view.windowTitle = function(self, title) world.title = title; return self end
		local usercontent = {
			setCallback = function(_, fn) world.page_message = fn; return true end,
		}
		view.evaluateJavaScript = function(_, _, fn)
			world.reads = (world.reads or 0) + 1
			fn(world.field_text and world.field_text(world.reads) or table.concat(world.emitted))
		end
		_G.hs = {
			application = { frontmostApplication = function() return own_app end },
			processInfo = { processID = OWN_PID },
			window = {
				focusedWindow = function()
					key_index = key_index + 1
					if world.focus and not world.focus(key_index) then return { id = function() return 7 end } end
					return { id = function() return SCRATCH_WINDOW end }
				end,
			},
			screen = { mainScreen = function() return { frame = function() return { x = 0, y = 0, w = 800, h = 600 } end } end },
			webview = { new = function(_, _, channel)
				world.channel = channel
				return view
			end, usercontent = { new = function(name) world.bridge = name; return usercontent end } },
			drawing = { windowLevels = { floating = 3 } },
			timer = { absoluteTime = function() return math.floor(now * 1e9) end },
		}
		package.loaded["diagnostics.adapters.field_probe_ports"] = nil
		local Ports = require("diagnostics.adapters.field_probe_ports")
		Ports.new().scratch_typing(keys, function(outcome) world.outcome = outcome end, options)
		while #queue > 0 do
			table.sort(queue, function(a, b) return a.at < b.at end)
			local entry = table.remove(queue, 1)
			now = entry.at
			if not entry.cancelled then entry.fn() end
		end
	end)
	return world
end

helpers.describe("field run scratch typing", function()
	-- Field report 2026-11-05: typing into a window the keymap had not classified
	-- dropped the leading space and the trigger's word start.
	helpers.it("types only once the keymap classifies the published window with one generation", function()
		local world = run({ taps = "enabled", context = function(poll)
			if poll <= 2 then return nil, 4 end
			if poll == 3 then return false, 5 end
			return false, 6
		end }, { " ", "w" })
		helpers.assert_eq(world.published_at_poll, SCRATCH_WINDOW, "the window is published before it is classified")
		helpers.assert_eq(world.polls_at_first_key, 7, "three repeated polls of generation 6 before the first key")
		helpers.assert_eq(table.concat(world.emitted, ","), " ,w")
	end)

	helpers.it("types nothing into a published window the keymap ignores", function()
		local world = run({ taps = "enabled", context = function() return true, 1 end }, { "w" })
		helpers.assert_eq(#world.emitted, 0)
		helpers.assert_eq(world.outcome.aborted, "scratch_ignored")
	end)

	helpers.it("types selftest keys only while its published window has the focus", function()
		local world = run({ taps = "enabled" }, { "w", "k" })
		helpers.assert_eq(table.concat(world.emitted, ","), "w,k", tostring(world.outcome and world.outcome.aborted))
		helpers.assert_eq(world.published_at_key[1], SCRATCH_WINDOW, "the gate must know the window before the first key")
		helpers.assert_eq(world.published_at_key[2], SCRATCH_WINDOW)
		helpers.assert_nil(world.window_id_at_close, "the window must be retracted before it closes")
		helpers.assert_nil(world.selftest.window_id())
		helpers.assert_eq(world.outcome.posted, 2)
		helpers.assert_eq(world.outcome.text, "wk")
	end)

	helpers.it("types nothing while the keymap taps are off", function()
		local world = run({ taps = "disabled" }, { "w", "k" })
		helpers.assert_eq(#world.emitted, 0, "with the keymap tap off a selftest key would reach any focused app")
		helpers.assert_eq(world.outcome.aborted, "keymap_tap_off")
		helpers.assert_nil(world.selftest.window_id())
	end)

	helpers.it("stops and retracts once the scratch window lost the focus", function()
		local world = { taps = "enabled" }
		-- macOS reports the focus loss to the window itself after the first key
		world.on_key = function(index, view)
			if index == 1 then world.window_callback("focusChange", view, false) end
		end
		run(world, { "w", "k" })
		helpers.assert_eq(table.concat(world.emitted, ","), "w")
		helpers.assert_eq(world.outcome.aborted, "focus_lost_window_unfocused")
		helpers.assert_nil(world.selftest.window_id())
	end)

	helpers.it("refuses the first key when Accessibility does not show the scratch window focused", function()
		local world = run({ taps = "enabled", focus = function() return false end }, { "w", "k" })
		helpers.assert_eq(#world.emitted, 0)
		helpers.assert_eq(world.outcome.aborted, "ax_window_mismatch", "distinct from the window's own focus report")
	end)

	-- Field report 2026-11-05: the first key asked Accessibility once, and a
	-- 523 ms main-thread hold made it miss; the two refusals shared one token.
	helpers.it("waits for the window's own focus report before asking Accessibility (scratch-focus-report)", function()
		local world = { taps = "enabled", report_focus = false }
		world.focus = function()
			world.ax_reads = (world.ax_reads or 0) + 1
			return true
		end
		run(world, { "w" })
		helpers.assert_eq(#world.emitted, 0)
		helpers.assert_eq(world.outcome.aborted, "focus_unreported")
		helpers.assert_nil(world.ax_reads, "no Accessibility read before the window's focus report")
	end)

	-- Field reports 2026-11-05 and 2026-11-06: one focus look 0.6 s after show
	-- failed every typing selftest while the window was still activating.
	helpers.it("waits for a scratch window that gains the focus late and asks for it again", function()
		local world = run({ taps = "enabled", focus = function(index) return index >= 15 end }, { "w", "k" })
		helpers.assert_eq(table.concat(world.emitted, ","), "w,k", tostring(world.outcome.aborted))
		helpers.assert_nil(world.outcome.aborted)
		helpers.assert_true((world.refocused or 0) >= 2, "the focus is asked for again while waiting")
	end)

	-- 2026-10-31 14:13:39: the focused-window read of this process waited out
	-- the messaging timeout after the preview tooltip showed, and the round trip
	-- stopped at its third key (scratch-focus-native).
	helpers.it("keeps typing on the native focus once the first key proved the window (scratch-focus-native)", function()
		local world = run({ taps = "enabled", focus = function(index) return index == 1 end }, { "w", "k", "a" })
		helpers.assert_eq(table.concat(world.emitted, ","), "w,k,a",
			"a later unanswered Accessibility read is not a focus loss")
		helpers.assert_nil(world.outcome.aborted)
	end)

	helpers.it("names the time from the last key to the awaited text", function()
		local world = run({ taps = "enabled", field_text = function(reads) return reads >= 3 and " ASA " or " asa" end },
			{ "a" }, { until_text = " ASA ", wait_seconds = 1, bound_seconds = 10 })
		helpers.assert_eq(world.outcome.text, " ASA ")
		helpers.assert_not_nil(world.outcome.effect_ms, "the expansion was seen, so its delay is named")
		helpers.assert_true(world.outcome.effect_ms > 0 and world.outcome.effect_ms < 1000)
		helpers.assert_nil(world.outcome.aborted)
	end)

	helpers.it("says what happens, counts its bound down and offers a skip that takes no focus", function()
		local world = run({ taps = "enabled" }, { "w" }, { bound_seconds = 15 })
		helpers.assert_eq(world.title, "[field_check.scratch.title]")
		helpers.assert_contains(world.html, "[field_check.scratch.instruction]")
		helpers.assert_contains(world.html, 'data-template="[field_check.scratch.countdown]"')
		helpers.assert_contains(world.html, "var left=15;")
		helpers.assert_contains(world.html, '<button id="skip" type="button" tabindex="-1">[field_check.scratch.skip]</button>')
		helpers.assert_eq(world.bridge, "field_scratch")
		helpers.assert_not_nil(world.channel, "the page posts through the window's own channel")
	end)

	helpers.it("ends at once when the person skips it", function()
		local world = { taps = "enabled" }
		world.on_key = function(index)
			if index == 1 then world.page_message({ body = "skip" }) end
		end
		run(world, { "w", "k" })
		helpers.assert_eq(world.outcome.aborted, "skipped_by_person")
		helpers.assert_eq(table.concat(world.emitted, ","), "w", "no key after the skip")
		helpers.assert_nil(world.selftest.window_id())
	end)

	-- Field report 2026-12-09: every key posted, the field stayed empty, and
	-- the gate's refusal was only logged
	helpers.it("names the keymap gate's refusal of the run's keys", function()
		local world = { taps = "enabled", gate = { refusal = function(generation)
			return generation ~= nil and "other_window" or nil
		end } }
		world.field_text = function() return "" end
		run(world, { "w" })
		helpers.assert_eq(world.outcome.gate_refusal, "other_window")
	end)

	helpers.it("gives up on an effect that never comes and names no delay", function()
		local world = run({ taps = "enabled", field_text = function() return " asa " end },
			{ "a" }, { until_text = " ASA ", wait_seconds = 0.5, bound_seconds = 10 })
		helpers.assert_eq(world.outcome.text, " asa ")
		helpers.assert_nil(world.outcome.effect_ms)
		helpers.assert_nil(world.outcome.aborted, "the wait ends before the bound")
	end)
end)
