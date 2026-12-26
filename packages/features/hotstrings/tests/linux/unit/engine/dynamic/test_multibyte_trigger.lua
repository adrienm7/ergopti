--- tests/unit/hotstrings/engine/dynamic/test_multibyte_trigger.lua

--- ==============================================================================
--- MODULE: Dynamic Hotstrings with the Canonical Multibyte Trigger
--- DESCRIPTION:
--- Drives the real Linux manager with the shipped `★` trigger. Lua substring
--- indexes are bytes, so removing or comparing one trailing byte cannot represent
--- this one-codepoint, three-byte trigger.
--- ==============================================================================

local helpers = require("tests.helpers")
local restore_family_preferences = require("tests.support.dynamic_hotstrings_fixture").install()


--- Runs one body with an observable injector and restores the package cache.
--- @param body function Receives manager, captured injections, and shared engine.
local function with_manager(body)
	local saved_manager = package.loaded["hotstrings.engine.dynamic.manager"]
	local saved_engine = package.loaded["hotstrings.engine.dynamic.core"]
	local saved_injector = package.loaded["hotstrings.engine.injector"]
	package.loaded["hotstrings.engine.dynamic.manager"] = nil
	package.loaded["hotstrings.engine.dynamic.core"] = nil

	local injections = {}
	package.loaded["hotstrings.engine.injector"] = {
		inject = function(count, text)
			injections[#injections + 1] = { count = count, text = text }
			return { ok = true }
		end,
	}

	local ok, err = xpcall(function()
		local manager = require("hotstrings.engine.dynamic.manager")
		manager.init({ personal_info_path = "/definitely/missing/personal_info.toml" })
		manager.set_enabled(true)
		body(manager, injections, require("hotstrings.engine.dynamic.core"))
	end, debug.traceback)

	package.loaded["hotstrings.engine.injector"] = saved_injector
	package.loaded["hotstrings.engine.dynamic.core"] = saved_engine
	package.loaded["hotstrings.engine.dynamic.manager"] = saved_manager
	if not ok then error(err, 0) end
end


helpers.describe("dynamic hotstrings: multibyte trigger", function()
	helpers.it("fires and previews through the shipped star trigger", function()
		with_manager(function(manager, injections)
			helpers.assert_not_nil(manager.preview("td★", true),
				"the tooltip must resolve the same canonical trigger as the fire path")
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(manager, "td★", "★", true)
			helpers.assert_true(fired == true,
				"the shipped three-byte trigger must fire as one screen character")
			helpers.assert_eq(#injections, 1)
			helpers.assert_eq(injections[1].count, 3,
				"two suffix codepoints plus one trigger codepoint must be deleted")
			helpers.assert_eq(event.backspace_count, 3)
			helpers.assert_eq(event.trigger, "td★")
		end)
	end)

	helpers.it("rejects a non-magic character passed by the daemon", function()
		with_manager(function(manager, injections)
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(manager, "tdx", "x")
			helpers.assert_true(fired == false,
				"the daemon passes every live character; only the configured magic key may open matching")
			helpers.assert_true(event == nil, "a rejected ordinary character must publish no expansion event")
			helpers.assert_eq(#injections, 0, "tdx must not inject the td date expansion")
		end)
	end)

	helpers.it("rejects an explicitly malformed or multi-codepoint trigger", function()
		local manager = helpers.load_module("hotstrings.engine.dynamic.manager")
		helpers.assert_true(manager.init({
			trigger_char = "ab",
			personal_info_path = "/definitely/missing/personal_info.toml",
		}) == false, "invalid configured triggers must fail closed rather than reuse a prior default")
		helpers.assert_true(manager.is_enabled() == false)
	end)
end)


require("tests.lua.dynamic_word_boundary_contract")(helpers)

local function daemon_source()
	-- The daemon's resets include the commit follow-up's, which main() delegates
	-- to its own owner to stay within LuaJIT's upvalue budget.
	local source = {}
	for _, module_name in ipairs({ "ergopti_hotstrings", "hotstrings.engine.expander.commit_followup" }) do
		source[#source + 1] = assert(helpers.read_module_source(module_name), module_name)
	end
	return table.concat(source, "\n")
end

helpers.describe("Linux owned unknown-context reset boundaries", function()
	helpers.it("three actual reset prefixes cannot donate a beginning-of-word grant; a focus change starts a word", function()
		local retained = require("hotstrings.engine.dynamic.core")
		local retained_rules = retained.get_rules()
		local completed, failure = xpcall(function()
			with_manager(function(_, _, Dynamic)
				local source = daemon_source()
				local Core = require("hotstrings.engine.matcher")
				Dynamic.reset_rules()
				Dynamic.register_date_rules("★", function() return os.date("*t") end)
				local count = 0
				local gate_clears, wrap_clears = 0, 0
				local privacy_owners = { end_wrap_selection = function() gate_clears = gate_clears + 1 end }
				local wrap_on_type = { end_selection_window = function() wrap_clears = wrap_clears + 1 end }
				local focus_marker = "process_lifecycle.onFocusChange(function(appName, windowTitle, moved)"
				for _, marker in ipairs({ "on_text_injected = function()", "reset_text = function()",
					"on_block = function()", focus_marker }) do
					local start = assert(source:find(marker, 1, true), "actual callback must exist") + #marker
					-- The rest of the reset's line closes a guard around it (the focus
					-- change resets unless a retitle keeps the field).
					local prefix = assert(source:sub(start):match("^(.-engine:reset%b()[^\n]*)"), "callback reset must exist")
					local compile = loadstring or load
					local callback = assert(compile("return function(engine, privacy_owners, wrap_on_type, moved, _navigation)\nlocal keystats = require(\"metrics.engine.keystats\")\nlocal _undoable, _last_offered, tooltip_preview, llm_overlay\n"
						.. prefix .. "\nend", "@actual-unknown-reset-prefix"))()
					local engine = Core.new()
					helpers.assert_true(engine:load_mappings({ { trigger = "date", replacement = "owned-result", is_word = true } }))
					engine:reset(false)
					-- The focus case is a move to another window (moved), which starts a word.
					callback(engine, privacy_owners, wrap_on_type, true, { last = false })
					-- A focus change starts a word, as a new focused control does on
					-- Windows: at an unknown start a mid-word rule beat its word-start
					-- mask (« arrête » became « arrute »). The other resets stay unknown.
					local starts_word = marker == focus_marker
					helpers.assert_eq(engine:buffer_starts_at_word_boundary(), starts_word, marker)
					for _, character in ipairs({ "d", "a", "t", "e" }) do engine:on_char(character) end
					local ordinary = engine:candidates()
					helpers.assert_eq(#ordinary, 1, "ordinary preview keeps the one candidate row")
					helpers.assert_eq(ordinary[1].blocked, not starts_word,
						"ordinary matcher follows the reset's word start: " .. marker)
					if not starts_word then helpers.assert_eq(ordinary[1].fires, false) end
					local dynamic = Dynamic.match_buffer(engine:current_buffer(), "dynamic", nil,
						engine:buffer_starts_at_word_boundary())
					helpers.assert_eq(dynamic ~= nil, starts_word, "dynamic matcher consumes the same exact boundary: " .. marker)
					count = count + 1
				end
				helpers.assert_eq(count, 4)
				helpers.assert_true(gate_clears >= 1, "the actual capture-gate prefix must revoke its wrap owner")
				helpers.assert_true(wrap_clears >= 1, "the actual focus prefix must close its selection window")
				Dynamic.reset_rules()
			end)
		end, debug.traceback)
		helpers.assert_true(rawequal(package.loaded["hotstrings.engine.dynamic.core"], retained), "the exact prior module owner must survive")
		helpers.assert_true(rawequal(retained.get_rules(), retained_rules), "the exact prior rule array must survive")
		if not completed then error(failure, 0) end
	end)
end)

-- unknown-context-resets: a pause, an uncommitted output, a replaced selection,
-- a typed action result and lost input all leave the caret after text this
-- engine never buffered. A plain reset declared a word start there, so "adn"
-- restored by Undo followed by "dt★" fired the date inside the word. The undo
-- now gives the buffer the restored text instead (decision of 2026-11-20), so
-- the word it continues is known: injector/test_backspace_restore.lua pins that
-- « pk★ », Backspace, « adn » and Space stays « pkadn ».
local UNKNOWN_CONTEXT_MARKERS = {
	"reset = function()",
	"invalidated = true",
	"onDesync = function()",
}

-- Plain resets are reserved for genuine word starts: an idle pause, a
-- final_result expansion and a consumed dynamic trigger.
-- The idle pause starts its word through engine:reset_after_pause(), which
-- keeps an empty line it knows of (the next test checks that call).
local BOUNDARY_RESET_CONTEXTS = {
	"if result.final_result then",
	"Dynamic expansion consumed the trigger",
}

helpers.describe("Linux reviewed unknown-context resets (unknown-context-resets)", function()
	helpers.it("each reviewed daemon reset leaves the next word start unknown", function()
		local source = daemon_source()
		local Core = require("hotstrings.engine.matcher")
		local compile = loadstring or load
		local count = 0
		for _, marker in ipairs(UNKNOWN_CONTEXT_MARKERS) do
			local first = source:find(marker, 1, true)
			helpers.assert_true(first ~= nil, "reviewed reset site must exist: " .. marker)
			helpers.assert_nil(source:find(marker, first + 1, true), "reviewed marker must be unique: " .. marker)
			local prefix = assert(source:sub(first + #marker):match("^(.-engine:reset%b())"), "site must reset: " .. marker)
			local callback = assert(compile("return function(engine, injector, Logger)\n"
				.. "local keystats = require(\"metrics.engine.keystats\")\n"
				.. "local _undoable, _last_offered, tooltip_preview, llm_overlay, prediction_engine\n"
				.. "local LOG, undo, text, publication = \"fixture\", { trigger = \"adn\" }, \"owned\", {}\n"
				-- The marker line itself is not part of the prefix: seed what it bound.
				.. "local result = { ok = true }\n"
				.. prefix .. "\nend", "@reviewed-unknown-reset-prefix"))()
			local engine = Core.new()
			helpers.assert_true(engine:load_mappings({ { trigger = "dt", replacement = "owned-date",
				is_word = true, auto_expand = true } }))
			-- Positive control: the same mapping fires from a genuine word start.
			engine:reset(true)
			engine:on_char("d")
			helpers.assert_not_nil(engine:on_char("t"), "the control mapping fires at a known word start")
			engine:reset(true)
			callback(engine, { inject = function() return { ok = true } end }, { info = function() end })
			helpers.assert_eq(engine:buffer_starts_at_word_boundary(), false, marker)
			engine:on_char("d")
			helpers.assert_nil(engine:on_char("t"), "no word-start mapping fires after " .. marker)
			count = count + 1
		end
		helpers.assert_eq(count, #UNKNOWN_CONTEXT_MARKERS)
	end)

	helpers.it("wrap output resets unknown context only when delivery was attempted and ownership survives", function()
		local source = daemon_source()
		local first = assert(source:find("local function retained(check)", 1, true))
		local last = assert(source:find("if not injected then error(result, 0) end", first, true))
		local body = source:sub(first, last - 1)
		local compile = loadstring or load
		local run = assert(compile("return function(owner, destination, injector, engine)\n"
			.. "local current, cached = owner.current, owner.cached\n"
			.. "local text, on_payload_attempt, _undoable = 'x', nil, true\n"
			.. body .. "\nend", "@wrap-output-reset"))()
		local function check(attempted, success, owned, expected)
			local owner = { current = function() return owned end, cached = function() return owned end }
			local destination = { current = function() return owned end, cached = function() return owned end }
			local resets = {}
			local engine = { reset = function(_, boundary) resets[#resets + 1] = boundary == false and "unknown" or "other" end }
			local injector = { inject = function(_, _, _, _, _, on_attempt)
				if attempted then on_attempt() end
				return { ok = success }
			end }
			run(owner, destination, injector, engine)
			helpers.assert_eq(#resets, expected and 1 or 0)
			if expected then helpers.assert_eq(resets[1], "unknown") end
		end
		check(true, false, true, true) -- failed after payload attempt still invalidates
		check(false, true, true, true) -- committed output invalidates too
		check(false, false, true, false) -- failure before output preserves context
		check(true, false, false, false) -- successor focus owns its own buffer
	end)

	helpers.it("every daemon reset names whether a word starts", function()
		local source = daemon_source()
		local plain, explicit = 0, 0
		local position = 1
		while true do
			local first, last, argument = source:find("engine:reset(%b())", position)
			if not first then break end
			position = last + 1
			-- The last argument says what the reset means for the last word typed.
			local inner = argument:sub(2, -2):gsub(', "%a+"$', function(caret)
				if caret == ', "gone"' or caret == ', "here"' or caret == ', "elsewhere"' then return "" end
			end):gsub(", nil, nil$", "")
			-- A final_result or dynamic expansion drops the word buffer at a boundary
			-- and tells the engine the AI context already mirrors the produced text.
			if inner == "" or inner == 'nil, nil, "keep"' then
				local context = source:sub(math.max(1, first - 900), first)
				local allowed = false
				for _, marker in ipairs(BOUNDARY_RESET_CONTEXTS) do
					if context:find(marker, 1, true) then allowed = true end
				end
				helpers.assert_true(allowed, "a plain reset outside a known word start, near byte " .. first)
				plain = plain + 1
			else
				-- A focus change is the one explicit word start (focus-word-start).
				local context = source:sub(math.max(1, first - 2400), first)
				helpers.assert_true(inner == "false" or inner == "at_word_start"
					or inner == 'at_word_start, nil, "navigation"'
					or ((inner == "true" or inner == 'focus_effect == "word_start"')
						and context:find("process_lifecycle.onFocusChange(", 1, true) ~= nil),
					"a reset argument must be false, the click setting or a focus change's word start, got " .. inner)
				explicit = explicit + 1
			end
		end
		helpers.assert_eq(plain, #BOUNDARY_RESET_CONTEXTS, "each genuine word-start reset is accounted for")
		local idle = source:find("if WordReset.observe_key(now_ms) then", 1, true)
		local pause = source:find("if engine:reset_after_pause() then", 1, true)
		helpers.assert_true(idle ~= nil and pause ~= nil and idle < pause,
			"the idle pause starts a word through the engine (bs-word-start)")
		helpers.assert_true(explicit >= #UNKNOWN_CONTEXT_MARKERS, "the reviewed sites pass an explicit boundary")
	end)
end)

helpers.describe("Linux builtin dynamic word-start owners", function()
	helpers.it("dynamic family fixture owns different paths in concurrent processes", function()
		local uv = require("luv")
		local code = "package.path = " .. string.format("%q", package.path) .. "; " .. [[
			package.loaded["hotstrings.engine.matcher.preferences"] = { _set_file_for_test = function() return true end }
			os.time = function() return 42 end
			math.random = function() return 123456 end
			local restore, path = require("tests.support.dynamic_hotstrings_fixture").route()
			print(path)
			restore()
		]]
		local outputs, completed, closed = { "", "" }, 0, 0
		for index = 1, 2 do
			local pipe = assert(uv.new_pipe(false))
			local child
			child = assert(uv.spawn(assert(arg[-1]), { args = { "-e", code }, stdio = { nil, pipe, nil } },
				function(status, signal)
					assert(status == 0 and signal == 0, "fixture child failed")
					completed = completed + 1
					child:close()
				end))
			pipe:read_start(function(err, chunk)
				assert(not err, err)
				if chunk then outputs[index] = outputs[index] .. chunk
				else pipe:read_stop(); pipe:close(); closed = closed + 1 end
			end)
		end
		while completed < 2 or closed < 2 do uv.run("once") end
		helpers.assert_true(outputs[1] ~= "" and outputs[2] ~= "", "both processes must return a path")
		helpers.assert_true(outputs[1] ~= outputs[2], "process-local clocks and random generators cannot own a path")
	end)

	helpers.it("the actual daemon captures boundary with its buffer before prediction callbacks", function()
		with_manager(function(manager, injections)
			local source = daemon_source()
			local first = assert(source:find("if prediction_engine or (dyn_hotstrings and dyn_hotstrings.is_enabled()) then", 1, true))
			local last = assert(source:find("\t\t-- Finish the triggering character's prediction work", first, true))
			local slice = source:sub(first, last - 1)
			local compile = loadstring or load
			local actor = assert(compile("return function(engine, prediction_engine, dyn_hotstrings, keystats)\n"
				.. "local ch, app_id, tooltip_preview, result, now_ms = '★', 'owned-fixture', nil, nil, 0\n"
				.. "local opts = { dry_run = false }\n"
				-- A key of an admitted field: the window mode feeds no prediction.
				.. "local _metrics_admitted = true\n"
				-- The field that admission proved, handed to the prediction.
				.. "local secure_focus_guard = { admitted_text_identity = function() return 'atspi::1.10:/owned' end }\n"
				.. slice .. "\nend", "@actual-dynamic-daemon-parent"))()
			local engine = require("hotstrings.engine.matcher").new()
			-- The daemon's engine wrapper also carries the AI context; this slice only
			-- needs it to hand the prediction callback the text just typed.
			engine.ai_context = function() return { text = function() return engine:current_buffer() end } end
			engine.replaced = function() end
			engine.forget_ai_context = function() end
			engine:reset(false)
			for _, character in ipairs({ "d", "a", "t", "e", "★" }) do engine:on_char(character) end
			local predicted, recorded = 0, 0
			actor(engine, { on_char = function(_, buffer)
				predicted = predicted + 1
				helpers.assert_eq(buffer, "date★")
				engine:reset(true)
			end }, manager, { record_hotstring = function() recorded = recorded + 1 end })
			helpers.assert_eq(predicted, 1)
			helpers.assert_eq(#injections, 0, "the captured unknown buffer must not borrow a later boundary")
			helpers.assert_eq(recorded, 0)
		end)
	end)
	helpers.it("rejects update in the actual manager preview and firing paths", function()
		with_manager(function(manager, injections, Engine)
			local calls = 0
			for _, rule in ipairs(Engine.get_rules()) do
				local original = rule.resolver
				rule.resolver = function() calls = calls + 1; return original() end
			end
			helpers.assert_nil(manager.preview("update★", true))
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(manager, "update★", "★", true)
			helpers.assert_eq(fired, false)
			helpers.assert_nil(event)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(#injections, 0)
		end)
	end)
	helpers.it("uses the retained engine boundary through full magic-key buffers", function()
		with_manager(function(manager, injections)
			local engine = require("hotstrings.engine.matcher").new()
			engine:reset(false)
			for _, char in ipairs({ "d", "a", "t", "e", "★" }) do engine:on_char(char) end
			local buffer = engine:current_buffer()
			local boundary = engine:buffer_starts_at_word_boundary()
			helpers.assert_eq(buffer, "date★")
			helpers.assert_eq(boundary, false)
			helpers.assert_nil(manager.preview(buffer, boundary))
			helpers.assert_eq(require("tests.support.dynamic_hotstrings_fixture").trigger(manager, buffer, "★", boundary), false)
			helpers.assert_eq(#injections, 0)
			engine:reset(true)
			for _, char in ipairs({ "d", "a", "t", "e", "★" }) do engine:on_char(char) end
			helpers.assert_not_nil(manager.preview(engine:current_buffer(), engine:buffer_starts_at_word_boundary()))
			helpers.assert_eq(require("tests.support.dynamic_hotstrings_fixture").trigger(manager, engine:current_buffer(), "★", engine:buffer_starts_at_word_boundary()), true)
			helpers.assert_eq(#injections, 1)
		end)
	end)
	helpers.it("keeps every personal prefix under the genuine ordinary matcher gate", function()
		local Prefix = require("hotstrings.engine.dynamic.prefix_rules")
		local Core = require("hotstrings.engine.matcher")
		local entries = Prefix.build({ phone_number = "0612345678", phone_number_clean = "06 12 34 56 78",
			social_security_number = "1 99 99 99 999 999 99", iban = "FR00 0000 0000 0000" }, function() return true end)
		local count = 0
		for _, entry in ipairs(entries) do
			count = count + 1
			helpers.assert_true(entry.is_word == true)
			local mapping = { trigger = entry.trigger, match_mode = "exact", is_word = entry.is_word }
			helpers.assert_not_nil(Core.decide(mapping, "owned-result", entry.trigger, nil, true))
			helpers.assert_nil(Core.decide(mapping, "owned-result", entry.trigger, nil, false))
			for _, previous in ipairs({ "x", "1", "_", "é", "@" }) do
				helpers.assert_nil(Core.decide(mapping, "owned-result", entry.trigger, previous, true))
			end
		end
		helpers.assert_eq(count, 10)
	end)
end)

restore_family_preferences()
