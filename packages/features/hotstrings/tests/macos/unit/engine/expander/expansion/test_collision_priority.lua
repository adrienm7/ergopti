--- tests/unit/hotstrings/engine/expander/expansion/test_collision_priority.lua

--- ==============================================================================
--- MODULE: Hotstring masks and collision priority (macOS)
--- DESCRIPTION:
--- Replays the shared collision_priority_vectors.json corpus through the real
--- registry and expander (try_expand, which runs the typed-character arbitration
--- the event tap runs, Expander.expand_typed; expand_magic for the magic key), with a virtual screen fed by the
--- replacement transaction. The tap owns the completing event, so a key that
--- fires nothing is what reaches the application. The same corpus runs on
--- Windows (test_collision_priority.ahk) and Linux (test_collision_priority.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

local _     = helpers.load_with_stubs("core.logger.engine.logger")
local State = helpers.load_with_stubs("hotstrings.engine.expander.state")

--- Reads the shared corpus.
--- @return table corpus
local function load_corpus()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/hotstrings/collision_priority_vectors.json"
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw), "collision_priority_vectors.json must be valid JSON")
end

--- Builds a live registry and expander with the OS-facing collaborators stubbed.
--- @param vector table One corpus vector.
--- @param magic string|nil The magic key, ★ by default.
--- @return table state, table expander, table view
local function fresh_engine(vector, magic)
	package.loaded["core.ui.ui.tooltip"]        = { hide = function() end, hide_forced = function() end }
	package.loaded["metrics.engine"] = {
		notify_synthetic = function() end,
		set_buffer       = function() end,
		log_hotstring    = function() end,
	}
	for name in pairs(package.loaded) do
		if type(name) == "string" and helpers.in_module_family(name, "hotstrings.engine.expander", true)
			and name ~= "hotstrings.engine.expander.state" then
			package.loaded[name] = nil
		end
	end
	package.loaded["core.text.engine.utils"] = nil
	package.loaded["core.text.engine.utils_core"]       = nil

	local Registry = require("hotstrings.engine.expander.registry")
	local Expander = require("hotstrings.engine.expander.expander")
	local state = State.new({ trigger_char = magic or "\xe2\x98\x85", expansion_delay = 0.4 }, {})
	Registry.init(state)
	Expander.init(state, Registry, {
		update_preview  = function() end,
		get_llm_enabled = function() return false end,
		start_timer     = function() end,
	})
	for index, rule in ipairs(vector.rules) do
		-- One source per rule: the same trigger from one source is one entry.
		state.current_group = "source_" .. index
		Registry.add(rule.trigger, rule.replacement, {
			auto_expand              = rule.auto == true,
			is_word                  = rule.word_start == true,
			priority                 = rule.priority,
			final_result             = rule.final_result == true,
			is_case_sensitive        = rule.case_sensitive == true,
			is_case_sensitive_strict = rule.case_sensitive == true,
			action                   = rule.action,
			erase_trigger            = rule.erase_trigger,
		})
	end
	Registry.sort_mappings()
	state.start_is_word_boundary = vector.start_unknown ~= true
	state.CASCADE_MAX_ARROWS = vector.max_arrows

	-- The corpus names its own end characters, whatever the local catalogue says.
	local catalogue_terminator = Registry.is_terminator
	Registry.is_terminator = function(char)
		return char == " " or char == "\t" or char == "\n" or catalogue_terminator(char)
	end

	local view = { screen = "" }
	package.loaded["hotstrings.engine.action_runner"] = {
		run = function() view.screen = view.screen .. "⟦run⟧" end,
	}
	local typed
	require("hotstrings.engine.expander.utils").emit_text = function(text)
		typed = text
		return require("core.text.engine.utils").utf8_len(text), text, text
	end
	Expander.perform_text_replacement = function(deletes, emit_action, buffer_action, is_final,
		_ignored, _source, _variant, _is_private, terminator_spec)
		typed = nil
		emit_action()
		buffer_action()
		-- The real commit half of a final replacement, which forgets the buffer.
		if is_final then state.suppress_rescan() end
		-- The deletions count codepoints (« arrête » holds a two-byte ê).
		local kept = view.screen
		for _ = 1, deletes do kept = kept:gsub("[%z\1-\127\194-\244][\128-\191]*$", "", 1) end
		view.screen = kept .. (typed or "")
			.. (terminator_spec and terminator_spec.chars or "")
		return true
	end
	return state, Expander, view
end

local BACKSPACE = "\8"
local LAST_CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*$"

--- Types a vector and returns what the application shows.
--- @param vector table One corpus vector.
--- @param magic string|nil A key that takes the magic key's own path.
--- @return string screen
local function replay(vector, magic)
	local state, expander, view = fresh_engine(vector, magic)
	local function press(ch)
		if ch ~= magic then return expander.try_expand(ch, false) == true end
		local before = state.buffer
		local offered = expander.resolve_magic_action(before)
		state.buffer = before .. ch
		local fired = expander.expand_magic(ch, 1)
		-- The bubble asked this question before the key. A word to protect has no row:
		-- its letters only come back.
		helpers.assert_eq(offered ~= nil and (offered.winner ~= nil or offered.over ~= nil), fired,
			"the preview must agree with the key")
		return fired
	end
	for ch in vector.typed:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		if ch == BACKSPACE then
			-- What the keymap does with a Backspace that undoes nothing.
			view.screen, state.buffer = (view.screen:gsub(LAST_CODEPOINT, "", 1)), (state.buffer:gsub(LAST_CODEPOINT, "", 1))
		elseif not press(ch) then
			view.screen = view.screen .. ch
		end
	end
	return view.screen
end

--- The last letter of a vector's longest trigger, when every rule fires at once: as
--- the magic key, which has its own path, it must give the same screen.
--- @param vector table One corpus vector.
--- @return string|nil
local function last_key_of_the_longest(vector)
	local longest = ""
	for _, rule in ipairs(vector.rules) do
		if not rule.auto then return nil end
		if #rule.trigger > #longest then longest = rule.trigger end
	end
	local key = longest:match(LAST_CODEPOINT)
	return key ~= " " and key or nil
end

local CORPUS = load_corpus()

helpers.describe("macOS expander: the shared collision_priority_vectors.json corpus", function()
	helpers.it("the corpus holds vectors (hotstring-collision-priority)", function()
		helpers.assert_true(#CORPUS.vectors >= 10, "collision_priority_vectors.json must hold its vectors")
	end)

	for _, vector in ipairs(CORPUS.vectors) do
		helpers.it(vector.id .. " (hotstring-collision-priority)", function()
			helpers.assert_eq(replay(vector), vector.expect_screen, vector.description)
		end)
		local magic = last_key_of_the_longest(vector)
		if magic then
			helpers.it(vector.id .. ", its last key being the magic key", function()
				helpers.assert_eq(replay(vector, magic), vector.expect_screen, vector.description)
			end)
		end
	end
end)
