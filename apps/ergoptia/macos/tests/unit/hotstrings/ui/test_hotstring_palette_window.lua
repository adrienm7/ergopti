--- tests/unit/hotstrings/ui/test_hotstring_palette_window.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Window Test (macOS driver)
--- DESCRIPTION:
--- The macOS host of the hotstring palette over stubbed native owners: the
--- window takes its size from the shared manifest, the page receives the live
--- hotstrings with ⌘ and the digit row of the active input source, a chosen
--- hotstring is typed into the application the palette was opened from once
--- the window closed, and New hands the hotstring to the personal editor.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- Runs `run` with the palette window over stubbed native owners.
--- @param run function Receives the window module and the recorded context.
local function with_window(run)
	local context = { views = {}, callbacks = {}, scripts = {}, timers = {}, typed = {}, intents = {}, activated = 0 }
	local current_hs = _G.hs
	-- The insertion delay is read from the real timing registry.
	helpers.provide_timings()
	local logger = {}
	for _, name in ipairs({ "start", "success", "info", "warn", "error", "debug" }) do logger[name] = function() end end
	local stubs = {
		["core.logger.engine.logger"] = logger,
		["core.ui.ui.builder"] = {
			get_app_geometry = function(app_id) context.geometry = app_id; return { width = 600, height = 480 } end,
			force_focus = function() context.focused = true; return true end,
			get_centered_frame = function(width, height) return { x = 0, y = 0, w = width, h = height } end,
			show_webview = function(options)
				context.options = options
				local view = { deleted = 0 }
				function view:delete() self.deleted = self.deleted + 1; return true end
				function view:evaluateJavaScript(script) context.scripts[#context.scripts + 1] = script; return self end
				context.views[#context.views + 1] = view
				options.on_webview_created(view)
				return view
			end,
		},
		["hotstrings.engine.expander"] = {
			palette_mappings = function()
				return {
					{ trigger = "brb", output = "be right back", repl = "be right back", group = "personal",
						section = "main", personal = true, kind = "text" },
					{ trigger = "go", output = "", repl = "{Left}", group = "magickey", section = "s", kind = "keys" },
				}
			end,
			get_meta_description = function() return nil end,
		},
		["hotstrings.engine.expander.utils"] = {
			emit_text = function(text) context.typed[#context.typed + 1] = text; return #text end,
			tokens_from_repl = function(repl) return { repl } end,
			emit_tokens = function(tokens) context.typed[#context.typed + 1] = tokens; return 1 end,
		},
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn) context.timers[#context.timers + 1] = { seconds = seconds, fn = fn }; return {} end,
		},
		["clipboard.adapters.clipboard"] = {
			read_for_preview = function() return { concealed = true } end,
			write = function(text) context.copied = text; return true end,
		},
		["hotstrings.ui.hotstring_editor"] = {
			open = function(mode, intent) context.intents[#context.intents + 1] = { mode = mode, intent = intent }; return true end,
		},
	}
	local digits = { [18] = "&", [19] = "é", [20] = "\"", [21] = "'", [23] = "(", [22] = "§", [26] = "è", [28] = "!", [25] = "ç" }
	-- The suite's own hs stays behind the native owners this test replaces.
	_G.hs = setmetatable({
		keycodes = { map = digits },
		application = { frontmostApplication = function()
			return { activate = function() context.activated = context.activated + 1 end }
		end },
		webview = { windowMasks = { titled = 1, closable = 2, resizable = 8 }, usercontent = { new = function(name)
			context.bridge = name
			return { setCallback = function(self, callback)
				if callback then context.callbacks[#context.callbacks + 1] = callback end
				return self
			end }
		end } },
	}, { __index = current_hs })
	local saved, names = {}, { "hotstrings.ui.hotstring_palette" }
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = { package.loaded[name] }; package.loaded[name] = stubs[name] end
	local ok, detail = xpcall(function() run(require("hotstrings.ui.hotstring_palette"), context) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name][1] end
	_G.hs = current_hs
	if not ok then error(detail, 0) end
end

--- The state the page last received.
local function last_state(context)
	return Json.decode(context.scripts[#context.scripts]:match("receiveHotstringPalette%((.*)%)$"))
end

helpers.describe("hotstring palette window (macOS)", function()
	helpers.it("lists the live hotstrings with ⌘ and the keys of the active input source", function()
		with_window(function(window, context)
			helpers.assert_eq(window.open(), true)
			helpers.assert_eq(context.bridge, "hotstring_palette_bridge")
			helpers.assert_eq(context.geometry, "hotstring_palette", "the shared manifest sizes the window")
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			helpers.assert_eq(#state.entries, 2)
			helpers.assert_eq(state.keys.modifier, "meta")
			helpers.assert_eq(state.keys.digits[1], "&", "an AZERTY Mac names the key the user presses")
			helpers.assert_eq(state.keys.digits[2], "é", "a letter outside ASCII keeps its case")
			helpers.assert_true(state.clipboard.concealed == true, "a password manager's secret is never sent")
		end)
	end)

	helpers.it("types the chosen hotstring into the application it was opened from, once closed", function()
		with_window(function(window, context)
			window.open()
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			context.callbacks[1]({ body = { action = "insert", session = state.session, id = state.entries[2].id } })
			helpers.assert_eq(context.views[1].deleted, 1, "the window closes first")
			helpers.assert_eq(context.activated, 1, "the application the user came from comes forward")
			helpers.assert_eq(#context.typed, 0, "nothing is typed before the focus is back")
			context.timers[1].fn()
			helpers.assert_eq(context.typed[1], { "{Left}" }, "a key output presses its keys")
		end)
	end)

	helpers.it("hands New to the personal editor and copies the share line", function()
		with_window(function(window, context)
			window.open()
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			context.callbacks[1]({ body = { action = "create", session = state.session, trigger = "ty", output = "thank you" } })
			helpers.assert_eq(context.intents[1].intent, { kind = "create", trigger = "ty", output = "thank you" })
			window.open()
			context.callbacks[#context.callbacks]({ body = "ready" })
			state = last_state(context)
			context.callbacks[#context.callbacks]({ body = { action = "share", session = state.session, id = state.entries[1].id } })
			helpers.assert_eq(context.copied, '"brb" = { output = "be right back" }')
		end)
	end)
end)
