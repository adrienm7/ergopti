--- hotstrings/engine/expander/expander.lua

--- ==============================================================================
--- MODULE: Keymap Expander
--- DESCRIPTION:
--- Executes text expansions: auto-expanding hotstrings, terminator-triggered
--- hotstrings, and the magic-key "repeat last character" feature.
---
--- FEATURES & RATIONALE:
--- 1. Fail Fast: A require_state guard prevents silent failures when a function
---    is called before the module is initialized.
--- 2. Intelligent Conflict Resolution: Common prefixes between the trigger and
---    the replacement are kept to minimize the number of backspaces issued.
--- 3. Synchronous Terminator Execution: Expansions run directly inside the HID
---    callback without deferral. CGEventPost() is non-blocking, so keyStroke()
---    calls return immediately — identical to how auto-expand already behaves.
--- ==============================================================================

local M = {}

local hs = hs

local text_utils = require("core.text.engine.utils")
-- The shared matcher core. Only M.decide is used: the firing DECISION is shared,
-- the buffer traversal is not — macOS slices a byte string, the core an array of
-- codepoints, and neither has to convert for the other.
local LongerOver = require("hotstrings.engine.matcher.longer_over")
local MagicAction = require("hotstrings.engine.matcher.magic_action")
local HotstringCore = require("hotstrings.engine.matcher.engine")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")
local TypedWordOwner = require("hotstrings.engine.catalogue.typed_word_owner")
local TypographyLayer = require("hotstrings.engine.dynamic.typography.layer")
local MagicKeySpace = require("hotstrings.engine.matcher.magic_key_space")
local TypedSums = require("hotstrings.engine.matcher.typed_sums")
-- Characters as one Backspace deletes them: a whole emoji or accent cluster.
local ComposedText = require("keyboard.engine.composed_text")
local Cascade = require("hotstrings.engine.matcher.cascade")
local InjectionPlan = require("hotstrings.engine.matcher.injection_plan")
local ActionEntry = require("hotstrings.engine.matcher.action_entry")
local km_utils   = require("hotstrings.engine.expander.utils")
local Logger     = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local HotPath    = require("metrics.engine.perf.hotpath_profiler")
local Timings    = require("core.timing.engine.timings")
local CoreStateM = require("hotstrings.engine.expander.state")
local LlmContext = require("ai.engine.api.context")
local TextSender = require("platform.input.text_sender")
local SyntheticInput = require("platform.input.synthetic_input")
local TooltipRenderer  = require("core.ui.adapters.tooltip_renderer")
local TerminatorReplay = require("hotstrings.engine.expander.terminator_replay")
local TemplateRuntime = require("hotstrings.engine.template.runtime")
local TemplateChooser = require("hotstrings.engine.template.chooser")
local Terminators      = require("hotstrings.engine.expander.terminators")
local CapsWordOutput   = require("keyboard.engine.capsword_output")
local ConfigKeys = require("settings.engine.keys")
-- What a Backspace right after an expansion gives back, and until when: the
-- rule the Linux daemon and the AutoHotkey port replay from the same vectors.
local BackspaceRestore = require("hotstrings.engine.backspace_restore")
-- The keystroke clock the tap stamps keys with (seconds, monotonic across sleep).
local TimerScheduler   = require("core.events.timer_scheduler")
local LOG        = "keymap.expander"

-- Optional modules — loaded with pcall because they are not required for core expansion.
local ok_kl, keystats = pcall(require, "metrics.engine")
if not ok_kl then keystats = nil end

local _state    = nil  -- Shared CoreState injected via M.init().
local _registry = nil  -- Registry module injected via M.init().
local _llm      = nil  -- LLMBridge module injected via M.init().
-- The record and the key of a longer hotstring being tried over a shorter one, or nil.
local _over, _over_chars = nil, nil
-- What the magic key's arbitration reads (magic_action.lua), set by M.init().
local _magic = nil

--- Guard: verifies that M.init() was called before any public function that
--- depends on the injected dependencies. Logs an error and returns false on failure.
--- @param func_name string Name of the calling function (for error messages).
--- @return boolean True when all dependencies are ready.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state and _registry and _llm, func_name, "M.init()", "dependencies not initialized")
end





-- ====================================
-- ====================================
-- ======= 1/ Core Replacements =======
-- ====================================
-- ====================================

--- The Backspaces an erase of `deletes` characters needs in the focused field.
--- A browser's inline completion leaves its proposed suffix selected after the
--- typed trigger: the first Backspace only clears that selection, so the trigger
--- kept its first character (« abc★ » left « ab », maintainer, 2026-12-09). One
--- more Backspace clears the selection first; a field with nothing selected
--- keeps the exact count.
--- @param deletes integer Characters of typed text to erase.
--- @return integer backspaces
function M.erase_count_for_field(deletes)
	if deletes < 1 then return deletes end
	local selected = require("ai.engine.prediction.app_filter").inline_completion_length()
	if selected < 1 then return deletes end
	Logger.debug(LOG, "An inline completion of %d character(s) is selected: one more Backspace clears it.", selected)
	return deletes + 1
end

--- Issues backspaces, fires the emit callback, updates the buffer, and
--- re-arms the LLM timer. This is the single choke-point through which
--- every expansion passes, ensuring consistent logging and side-effects.
---
--- @param deletes number Number of backspaces to issue.
--- @param emit_action function Called to type or paste the replacement text.
---   Must return (emitted_count: number, physical_echo: string,
---   logical_text: string). The logical text includes clipboard-pasted output;
---   physical_echo includes only OS key events that must be discarded.
--- @param buffer_action function Called to sync _state.buffer after emission.
--- @param is_final boolean When true, suppresses re-scanning after completion.
--- @param is_ignored boolean When true, skips tooltip and LLM side-effects.
--- @param source_type string Telemetry label passed to the keystats.
--- @param source_variant string|nil Optional sub-type for the keystats.
--- @param publication table|nil Retained programmable output guards.
function M.perform_text_replacement(deletes, emit_action, buffer_action, is_final, is_ignored,
	source_type, source_variant, is_private, terminator_spec, terminal_target_override, publication, pace_override)
	if not require_state("perform_text_replacement") then return false end
	-- Counted once, on the outer call: the terminal branch below re-enters with
	-- its target and the already counted Backspaces.
	if terminal_target_override == nil then deletes = M.erase_count_for_field(deletes) end
	local discovered_terminal = terminal_target_override
	-- Set for an application that loses fast keys: its whole output is paced, and
	-- needs no erase to be. A terminal paces its erases alone.
	local pace = pace_override
	if discovered_terminal == nil and type(TextSender.terminalInputTarget) == "function" then
		local target_ok, target_or_error, target_pace = pcall(TextSender.terminalInputTarget)
		if not target_ok then
			pcall(Logger.error, LOG, "Terminal target discovery failed: %s.",
				tostring(target_or_error))
			return false
		end
		if deletes > 0 or target_pace then discovered_terminal, pace = target_or_error, target_pace end
	end
	if discovered_terminal ~= nil and type(discovered_terminal) ~= "table"
		and type(discovered_terminal) ~= "userdata" then
		pcall(Logger.error, LOG, "Terminal target discovery returned invalid type '%s'.",
			type(discovered_terminal))
		return false
	end
	if discovered_terminal ~= nil
		and type(SyntheticInput.is_collecting_callback) == "function"
		and SyntheticInput.is_collecting_callback() ~= true then
		-- Tooltip acceptance runs from a deferred callback, after its eventtap has
		-- already returned. Give that path the same one-batch terminal transaction
		-- as a raw key callback; otherwise each delete is dispatched separately and
		-- no paced owner can be prepared.
		local entered_ok, entered_or_error = pcall(SyntheticInput.enter_paced_collection)
		if not entered_ok or type(entered_or_error) ~= "table" then
			Logger.error(LOG, "Terminal replacement collector could not be acquired: %s.",
				tostring(entered_or_error))
			return false
		end
		local outcome = table.pack(xpcall(function()
			return M.perform_text_replacement(deletes, emit_action, buffer_action,
				is_final, is_ignored, source_type, source_variant, is_private,
				terminator_spec, discovered_terminal, publication, pace)
		end, debug.traceback))
		if outcome[1] ~= true or outcome[2] ~= true then
			pcall(SyntheticInput.abort_callback)
			if outcome[1] ~= true then
				Logger.error(LOG, "Deferred terminal replacement failed: %s.", tostring(outcome[2]))
				return false
			end
			return table.unpack(outcome, 2, outcome.n)
		end
		local left_ok, left_or_error = pcall(SyntheticInput.leave_paced_collection)
		if not left_ok or left_or_error ~= true then
			-- The paced owner already committed before this memory-only close. Preserve
			-- acceptance so the caller cannot replay its validation key.
			pcall(SyntheticInput.abort_callback)
			Logger.error(LOG, "Deferred terminal collector close failed after commit: %s.",
				tostring(left_or_error))
		end
		return table.unpack(outcome, 2, outcome.n)
	end
	Logger.trace(LOG, "Performing replacement (%d deletion(s))…", deletes)

	-- Every logical producer receives a fresh immutable generation. Terminator
	-- replay owners remain attached to their own replacement and settle fence;
	-- SyntheticInput's FIFO preserves their order across overlapping producers.
	local transaction = SyntheticInput.begin(source_variant or source_type or "replacement", "replacement", publication)
	local terminal_target = discovered_terminal
	local paced_owner = nil
	local paced_settlement_budget = 0
	local replay_owner = nil
	local suppress_deadline = nil
	if not is_ignored then TooltipRenderer.hide({ forced = true }) end

	-- The preview refresh belongs to the same replacement transaction as its
	-- Quartz output. A second raw doAfter timer could be refused independently,
	-- leaving a successful chained expansion with no preview, and its callback
	-- could outlive a stop/re-init. Transaction completion already provides the
	-- required post-eventtap ordering, so make it the sole refresh authority.
	if not is_ignored then
		local preview_state = _state
		local preview_llm = _llm
		local preview_generation = preview_state.lifecycle_generation
		local registered, register_err = pcall(SyntheticInput.on_complete,
			transaction, function(_completed_tx, status)
				if status ~= "complete" or _state ~= preview_state or _llm ~= preview_llm
					or preview_state.lifecycle_generation ~= preview_generation then return end
				-- An unread field admitted plain hotstrings only (window mode): no
				-- preview, whose AI half needs a field verdict.
				if km_utils.window_mode_admits() then return end
				local ok, err = pcall(preview_llm.update_preview, preview_state.buffer)
				if not ok then
					Logger.error(LOG, "Replacement preview refresh failed: %s.", tostring(err))
				end
			end)
		if not registered then
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Replacement preview completion could not be registered: %s.",
				tostring(register_err))
			return false, transaction
		end
	end

	-- The erase + replacement output of every expansion is built here, inside the
	-- key-down callback, so a slow one is a typing hitch.
	local inject_started = HotPath.trace("hotstring.expand")
	local ok, emit_count, emitted_str, logical_text, order_delay = pcall(function()
		return SyntheticInput.with_transaction(transaction, function()
			assert(TextSender.eraseChars(deletes, 0) ~= false,
				"replacement deletion could not be constructed")
			return emit_action()
		end)
	end)
	HotPath.done("hotstring.expand", inject_started, ok and string.format("%s event(s)", tostring(emit_count)) or "failed")
	if not ok then
		-- Nothing in the callback collector has reached Quartz yet. Cancel removes
		-- every already-built prefix, so a producer that emits one token and then
		-- raises cannot leave half a replacement on screen or advance action state.
		pcall(SyntheticInput.cancel, transaction)
		Logger.error(LOG, "emit_action failed: %s.", tostring(emit_count))
		return false, transaction
	end
	if terminal_target then
		local key_delay_us = pace and pace.key_delay_us
			or Timings.ms("debounce", "terminal_hotstring_key_delay_ms") * 1000
		local paced_ok, paced_or_error = pcall(SyntheticInput.prepare_collected_paced,
			transaction, deletes, key_delay_us, terminal_target, pace and pace.erase_settle_us)
		if not paced_ok or paced_or_error == nil then
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Terminal replacement serializer preparation failed: %s.",
				tostring(paced_or_error))
			return false, transaction
		end
		paced_owner = paced_or_error
		local budget_ok, budget_or_error = pcall(
			SyntheticInput.paced_settlement_budget, paced_owner)
		if not budget_ok or type(budget_or_error) ~= "number" then
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Terminal replacement settlement budget failed: %s.",
				tostring(budget_or_error))
			return false, transaction
		end
		paced_settlement_budget = budget_or_error
	end
	emitted_str = emitted_str or ""
	-- Keep extensions that still return the historical two values working. The
	-- built-in clipboard emitter supplies an explicit logical value instead.
	logical_text = logical_text or emitted_str
	if terminator_spec then
		terminator_spec.transaction = transaction
		terminator_spec.min_delay = type(order_delay) == "number" and order_delay > 0
			and order_delay or 0
		terminator_spec.dispatch_budget = paced_settlement_budget
		terminator_spec.target_app = terminal_target
		local replay_ok, replay_or_error = pcall(TerminatorReplay.prepare, terminator_spec)
		if not replay_ok or type(replay_or_error) ~= "table" then
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Terminator replay preparation failed: %s.",
				tostring(replay_or_error))
			return false, transaction
		end
		replay_owner = replay_or_error
	end
	if is_final then
		local clock_ok, deadline_or_error = pcall(
			_state.prepare_suppress_rescan, CoreStateM.FINAL_RESULT_SUPPRESS_SEC)
		if not clock_ok or type(deadline_or_error) ~= "number" then
			if replay_owner then pcall(TerminatorReplay.cancel_prepared, replay_owner) end
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Replacement rescan deadline preparation failed: %s.",
				tostring(deadline_or_error))
			return false, transaction
		end
		suppress_deadline = deadline_or_error
	end

	-- Terminal preparation retained the still-reversible callback batch. Require
	-- an exact seal before publishing the matching engine/telemetry state; a false
	-- native-style result is a refusal, not a successful pcall.
	local seal_call_ok, seal_result = pcall(SyntheticInput.seal, transaction)
	if not seal_call_ok or seal_result ~= true then
		if replay_owner then pcall(TerminatorReplay.cancel_prepared, replay_owner) end
		pcall(SyntheticInput.cancel, transaction)
		Logger.error(LOG, "replacement transaction could not be sealed: %s.",
			tostring(seal_result))
		return false, transaction
	end
	if paced_owner then
		local authorize_ok, authorized_or_error = pcall(
			SyntheticInput.authorize_collected_paced, paced_owner)
		if not authorize_ok or authorized_or_error ~= true then
			if replay_owner then pcall(TerminatorReplay.cancel_prepared, replay_owner) end
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Terminal replacement serializer authorization failed: %s.",
				tostring(authorized_or_error))
			return false, transaction
		end
	end
	if replay_owner then
		local authorize_ok, authorized_or_error = pcall(
			TerminatorReplay.authorize_prepared, replay_owner)
		if not authorize_ok or authorized_or_error ~= true then
			pcall(TerminatorReplay.cancel_prepared, replay_owner)
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "Terminator replay authorization failed: %s.",
				tostring(authorized_or_error))
			return false, transaction
		end
	end

	-- Output is still reversible here. Preserve both logical buffers so a
	-- rejected context edit or privacy mark cannot leave unpublished text live.
	local prior = {
		buffer = _state.buffer, llm_buffer = _state.llm_buffer,
		llm_context_text = _state.llm_context_text, llm_context_mark = _state.llm_context_mark,
		llm_private_mark = _state.llm_private_mark,
		start_is_word_boundary = _state.start_is_word_boundary,
		start_is_line_start = _state.start_is_line_start,
	}
	local function restore_before_output()
		_state.buffer, _state.llm_buffer = prior.buffer, prior.llm_buffer
		_state.llm_context_text, _state.llm_context_mark = prior.llm_context_text, prior.llm_context_mark
		_state.llm_private_mark = prior.llm_private_mark
		_state.start_is_word_boundary, _state.start_is_line_start = prior.start_is_word_boundary, prior.start_is_line_start
		_state.llm_context_generation = (_state.llm_context_generation or 0) + 1
	end
	if type(buffer_action) == "function" then
		local ok_buf, buf_err = pcall(buffer_action)
		if not ok_buf then
			restore_before_output()
			-- Buffer commit and synthetic output are one transaction. Since the batch
			-- is still only being built, roll it back instead of displaying output the
			-- engine cannot describe afterwards.
			if replay_owner then pcall(TerminatorReplay.cancel_prepared, replay_owner) end
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "buffer_action failed: %s.", tostring(buf_err))
			return false, transaction
		end
	end
	if is_private == true then
		-- The replacement is a secret that now sits in the hotstring buffer. The AI
		-- must forget the buffer through it, and a failure to do so is the same
		-- transaction failure as a buffer that cannot be committed: nothing may
		-- be displayed that a prompt could later repeat.
		local ok_mark, mark_err = pcall(_llm.mark_private_context, _state.buffer)
		if not ok_mark then
			restore_before_output()
			if replay_owner then pcall(TerminatorReplay.cancel_prepared, replay_owner) end
			pcall(SyntheticInput.cancel, transaction)
			Logger.error(LOG, "private AI context mark failed: %s.", tostring(mark_err))
			return false, transaction
		end
	end

	-- From this point through ownership publication every operation is a bounded
	-- Lua table mutation. Native clocks, timers, target lookup, callback
	-- registration and snapshot validation all completed while rollback was exact.
	-- The caret has not moved: a quotation around the hotstring stays open.
	if suppress_deadline and not is_private then TypographyLayer.hold(_state.buffer) end
	if suppress_deadline then TypedWordOwner.leave(_state, "here"); _state.commit_suppress_rescan(suppress_deadline) end
	if paced_owner then SyntheticInput.commit_collected_paced(paced_owner) end
	if replay_owner then TerminatorReplay.commit_prepared(replay_owner) end
	-- The replacement is typed output: its delimiters end CapsWord like keys do.
	CapsWordOutput.report(logical_text)

	-- Guard: skip telemetry when nothing was actually injected. This runs only
	-- after the buffer commit succeeded, so a rolled-back replacement cannot be
	-- persisted as output the application never received.
	if (deletes > 0 or logical_text ~= "") and keystats and type(keystats.notify_synthetic) == "function" then
		-- pcall-wrapped like the neighboring buffer_action call above: a truncated
		-- LLM completion cut mid-codepoint (French accents, curly quotes, em-dashes)
		-- can reach notify_synthetic with malformed UTF-8, and its utf8.codes loop
		-- would otherwise raise and abort the expansion mid-flight. is_private is
		-- forwarded so every logical persistence field is redacted; immutable event
		-- tags exclude the later OS echoes independently of payload contents.
		local ok_notify, notify_err = pcall(keystats.notify_synthetic,
			logical_text, source_type or "hotstring", deletes, source_variant, emitted_str,
			is_private)
		if not ok_notify then
			pcall(Logger.error, LOG, "notify_synthetic failed: %s.", tostring(notify_err))
		end
	end

	if keystats and type(keystats.set_buffer) == "function" then
		local ok_set, set_err = pcall(keystats.set_buffer, _state.buffer)
		if not ok_set then
			pcall(Logger.error, LOG, "keystats.set_buffer failed: %s.", tostring(set_err))
		end
	end

	-- Named constant rather than a bare 1.0: it is deliberately DOUBLE the module
	-- default, and that relationship is invisible when the literal sits here.
	if not is_ignored then
		local llm_ok, llm_err = pcall(function()
			if (type(_llm.is_runtime_available) ~= "function" or _llm.is_runtime_available())
				and _llm.get_llm_enabled() then _llm.start_timer() end
		end)
		if not llm_ok then
			pcall(Logger.error, LOG, "Post-commit LLM timer update failed: %s.", tostring(llm_err))
		end
	end
	pcall(Logger.done, LOG, "Replacement complete.")
	return true, transaction
end





-- ===================================
-- ===================================
-- ======= 2/ Shared Internals =======
-- ===================================
-- ===================================

--- Reads the keystroke clock in the milliseconds the shared window rule takes,
--- the same seconds-to-milliseconds reading the tap's idle reset makes.
--- @return number now_ms
local function hotstring_now_ms()
	return TimerScheduler.hotstring_time() * 1000
end

--- Keeps the expansion that just fired for an immediate Backspace, as Linux
--- does: that Backspace means « not what I wanted » and brings the trigger back
--- (M.undo_on_backspace). Only a literal replacement is kept: a token or dynamic
--- output does not say what it typed. The record holds the buffer the expansion
--- left, so any edit, reset or focus change in between voids it, and the time of
--- the commit, so a Backspace after hotstrings.backspace_restore_window_ms is a
--- plain Backspace. With hotstrings.backspace_restore_enabled off nothing is kept.
--- It also holds the buffer before the trigger and the word start it began at,
--- which the undo gives back with the restored text (decision of 2026-11-20).
--- @param is_literal boolean Whether the output is plain text (no key directive).
--- @param trigger string The text the user typed for it, as it was on screen.
--- @param typed string What the expansion typed, replayed terminator included.
--- @param replayed string|nil The terminator typed back after the output, if any.
--- @param is_private boolean The mapping's privacy.
--- @param eligible boolean False for an ignored window or a composite event.
--- @param buffer_before string The buffer before the trigger.
--- @param boundary_before boolean Whether that buffer started at a word boundary.
local function remember_undo(is_literal, trigger, typed, replayed, is_private, eligible,
	buffer_before, boundary_before)
	_state.undoable = nil
	if _state.backspace_restore_enabled ~= true then return end
	if not eligible or not is_literal or type(trigger) ~= "string" or trigger == ""
		or type(typed) ~= "string" or typed == "" or _state.buffer == "" then return end
	_state.undoable = {
		trigger = trigger, typed = typed, replayed = replayed, is_private = is_private == true,
		buffer_after = _state.buffer, committed_ms = hotstring_now_ms(),
		buffer_before = buffer_before, boundary_before = boundary_before == true,
	}
end

--- Puts the trigger back for a Backspace pressed right after an expansion: the
--- Backspace is consumed, what the expansion typed is erased and the trigger is
--- typed again. The buffer then reads the line: what preceded the trigger and
--- the restored text, so the trigger key typed next expands at once (« adn★ »,
--- Backspace, « ★ » gives « ADN » again, decision of 2026-11-20), as on Windows
--- and Linux.
--- What comes back is the shared rule's: the trigger without a final magic key
--- (the key is an action, not text) and then the terminator that was typed after
--- the output, so « adn » and Space come back as « adn » and Space.
--- The erase counts user-perceived characters, the unit one Backspace deletes:
--- an emoji with a skin tone, a ZWJ sequence, a flag or an accent typed as a
--- combining mark is one character of several code points, and counting code
--- points erased the characters typed before the expansion.
--- @param undo table The record remember_undo kept, already taken off the state.
--- @return boolean restored True when the edit went out; the Backspace is consumed.
function M.undo_on_backspace(undo)
	if not require_state("undo_on_backspace") then return false end
	if type(undo) ~= "table" or _state.buffer ~= undo.buffer_after then return false end
	-- The option may have been switched off after the record was kept.
	if _state.backspace_restore_enabled ~= true then return false end
	if not BackspaceRestore.within_window(undo.committed_ms, hotstring_now_ms(),
		undo.window_ms or _state.backspace_restore_window_ms) then
		return false
	end
	local text = BackspaceRestore.restored_text(undo.trigger, _state.magic_key, undo.replayed)
	local restored = M.perform_text_replacement(
		ComposedText.count(undo.typed),
		function()
			-- The repeat key's lone magic key gives nothing back: the erase alone.
			if text == "" then return 0, "", "", 0 end
			return km_utils.emit_text(text)
		end,
		function()
			-- A restored terminator ends the word, and deleting it leaves the
			-- trigger for the next terminator to fire; a word-start rule typed
			-- after a trigger restored without one continues that word.
			_state.buffer = undo.buffer_before .. text
			TypedWordOwner.restored(_state)
			_state.start_is_word_boundary = undo.boundary_before
			_state.start_is_line_start = false
			LlmContext.reset(_state)
		end,
		-- Not final: a final replacement wipes the buffer after this action.
		false, false, "hotstring", "undo", undo.is_private)
	if restored ~= true then return false end
	if undo.on_undone then undo.on_undone() end
	TypographyLayer.undone(text)
	if undo.is_private then
		Logger.info(LOG, "Undo: restored a private trigger (content withheld).")
	else
		Logger.info(LOG, "Undo: restored the trigger (%d char(s)).", text_utils.utf8_len(text))
	end
	return true
end

--- Extracts the one codepoint sitting immediately before a candidate trigger —
--- the only piece of left-hand context the word-boundary rule consults.
---
--- The rule itself is NOT here any more. It moved into the shared matcher core
--- (`HotstringCore.decide`), because macOS, Windows and Linux each carried their
--- own version and no two of them ever agreed at once. What stays here is the
--- part that is genuinely macOS's: pulling that codepoint out of a BYTE-string
--- buffer, which is an O(1) offset rather than the array index the core uses.
---
--- @param buffer string The current rolling buffer.
--- @param trigger_start_byte number 1-based byte index where the trigger starts
---   inside `buffer`. Must be >= 1.
--- @return string|nil The preceding codepoint; nil when the trigger starts the
---   buffer, so the caller falls back to `start_is_word_boundary`; an EMPTY
---   string when a character is there but could not be decoded, which the core
---   treats as "does not open a word" exactly as this function always has.
local function prev_char_before(buffer, trigger_start_byte)
	if trigger_start_byte <= 1 then return nil end
	-- Counted back from the trigger's own first byte: slicing the text before it
	-- first copied the whole buffer for every candidate of every key.
	local ok_utf8, prev_off = pcall(utf8.offset, buffer, -1, trigger_start_byte)
	-- Treat malformed UTF-8 the same as an absent left-hand char: no block
	if not ok_utf8 then prev_off = nil end
	return prev_off and buffer:sub(prev_off, trigger_start_byte - 1) or ""
end

--- Chooses the right emitter for a mapping's replacement: plain_text uses
--- emit_text (fast path, ascii/unicode typing); replacements carrying
--- {Token} directives go through emit_tokens(tokens_from_repl(m.repl)).
--- Extracted so both expansion paths share the exact same dispatch logic.
--- @param m table The mapping entry.
--- @param to_type string The text to emit when the replacement is plain.
--- @return number emit_count The number of codepoints emitted.
--- @return string emitted_str The bytes that will echo as physical key events.
--- @return string logical_text All text inserted, including clipboard output.
local function emit_dispatch(m, to_type)
	-- The tray's « Ne plus jamais corriger « … » » acts on the last bundled entry.
	if m.source_trigger ~= nil then LanguageFilter.note_fired(m) end
	if m.plain_repl == m.repl then
		return km_utils.emit_text(to_type)
	end
	-- Lazy: tokens_from_repl() is only called for replacements that contain
	-- {Token} directives — most hotstrings are plain text and never reach this.
	return km_utils.emit_tokens(km_utils.tokens_from_repl(m.repl))
end

--- Forgets the buffer after an output that pressed a key: {Left} moved the caret
--- into the text just typed and {Tab} may have left the field, so "the text behind
--- the caret" is no longer the replacement. Windows and Linux clear theirs too.
--- @param m table The mapping entry that fired.
local function forget_buffer_after_keys(m)
	if m.plain_repl == m.repl then return end
	TypedWordOwner.empty(_state, "gone", false)
end





-- ======================================
-- ======================================
-- ======= 3/ Expansion Scenarios =======
-- ======================================
-- ======================================

--- Attempts to auto-expand a hotstring when the buffer ends with its trigger.
--- "Auto" hotstrings fire immediately on the last character, without a terminator.
--- @param m table The mapping entry from the registry.
--- @param char_len number UTF-8 length of the latest typed character.
--- @param is_ignored boolean True when the current window suppresses LLM/tooltip.
--- @return boolean True when the expansion fired.
--- Decides whether `m` would expand against `buffer`, WITHOUT emitting anything.
---
--- This is the single source of truth for "will this hotstring fire?". The engine
--- (try_auto_expand, below) and the tooltip preview (llm_bridge.update_preview)
--- both call it, so what the tooltip promises and what the engine produces cannot
--- disagree. They used to be two independent implementations and they diverged in
--- four ways — most visibly at the buffer start, where the preview allowed any
--- match while the engine consulted start_is_word_boundary and refused it.
---
--- Returns the EFFECTIVE plain replacement for this firing: conformed to the typed
--- casing for a "conform" entry, the stored replacement otherwise. nil means
--- the mapping does not fire, for any reason.
---
--- THE DECISION ITSELF IS NO LONGER HERE. It is `HotstringCore.decide`, shared
--- with the Linux engine, and this function is now the macOS half of that split:
--- it does the two slices a BYTE-string buffer makes cheap — the trigger-length
--- tail and the codepoint in front of it — and hands them over. Nothing converts
--- and nothing is duplicated, which is what the adoption was blocked on.
--- @param m table The mapping entry.
--- @param buffer string The buffer to evaluate against, as the engine will see it.
--- @return string|nil eff_plain The plain replacement, or nil when it will not fire.
--- @return string|nil typed The matched trigger text as typed, or nil.
--- @return string|nil eff_repl The raw replacement (may carry {Token} directives).
--- @return boolean is_noop True when it matched but replaces the text with itself.
function M.would_fire(m, buffer)
	if type(buffer) ~= "string" or type(m) ~= "table" then return nil end
	-- « Applications sans hotstrings »: none fires in a listed application, or
	-- only the user's own (hotstrings.personal_only_apps).
	if LanguageFilter.silences(m) then return nil end

	if type(m.tlen) ~= "number" or m.tlen < 1 then return nil end
	local ok, start = pcall(utf8.offset, buffer, -m.tlen)
	if not ok or not start then return nil end
	local typed = buffer:sub(start)

	local eff_plain, is_noop = HotstringCore.decide(
		m,
		m.plain_repl,
		typed,
		prev_char_before(buffer, start),
		_state and _state.start_is_word_boundary
	)

	-- « Je tape aussi en »: a mapping whose tag meets the languages in force is
	-- absent here, so a lower candidate can still win (language_filter.lua).
	if (eff_plain or is_noop) and LanguageFilter.refuses(m.conflicts, buffer, start - 1) then return nil end

	-- Equal visible text is not an identity operation when the raw replacement
	-- also carries key directives: `go -> go{Tab}` must still emit Tab even though
	-- plain_text deliberately strips that action before matching. Unknown
	-- placeholders remain literal, so raw ~= plain identifies a recognised
	-- key/newline directive on this registry path
	if is_noop and m.repl ~= m.plain_repl then
		eff_plain = m.plain_repl
		is_noop = false
	end

	-- A replacement identical to what was typed is a no-op: the engine passes the
	-- keystroke through rather than expanding, so the preview must not offer it.
	-- Reported as a distinct outcome because the engine still has cleanup to do
	-- for it, while the preview treats it exactly like "no match".
	if not eff_plain then
		if is_noop then return nil, typed, nil, true end
		return nil
	end

	-- The raw replacement, which may carry {Token} directives — EXCEPT in conform
	-- mode, where the effective text was re-cased and is plain by construction.
	-- Emitting the stored raw one there would undo the conformance.
	local eff_repl = (m.match_mode == "conform") and eff_plain or m.repl
	return eff_plain, typed, eff_repl, false
end

--- Returns whether a mapping's runtime group currently permits it to fire.
--- The explicit-validation path may bypass typing delay, never feature state.
--- @param mapping table Registry mapping.
--- @return boolean
local function mapping_group_active(mapping)
	if not mapping.group then return true end
	local groups = _state and _state.groups
	local group = groups and groups[mapping.group]
	return not group or not not group.enabled
end

local NNBSP = "\xE2\x80\xAF"  -- U+202F, 3 UTF-8 bytes
local NBSP  = "\xC2\xA0"      -- U+00A0, 2 UTF-8 bytes

--- Resolves the pure matching half of a terminator expansion.
---
--- Both the emitter and the prospective magic-key resolver call this function.
--- It owns terminator enablement, French typography stripping, word/case/no-op
--- matching and consume state, so the tooltip cannot reconstruct a looser
--- answer than the action path.
--- @param mapping table Registry mapping.
--- @param buffer string Buffer including the terminator event.
--- @param chars string Terminator character(s) appended to the buffer.
--- @param explicit_magic boolean|nil True when the configured magic action is
---        being resolved. Bare `:`/`;` are then valid on non-Ergopti layouts.
--- @return table|nil match Matching metadata, including a possible `is_noop`.
local function resolve_terminator_match(mapping, buffer, chars, explicit_magic)
	if type(mapping) ~= "table" or type(buffer) ~= "string" or type(chars) ~= "string" then
		return nil
	end
	if not _registry.is_terminator(chars) then return nil end

	-- A final entry that changed nothing claims the text it matched against the
	-- very next end character (the shared engine's _final_noop_pending).
	-- The rolling cap may have dropped one codepoint (4 bytes at most) on the way.
	local claimed = _state.final_noop_buffer
	if claimed ~= nil then
		local body_bytes = #buffer - #chars
		if body_bytes > 0 and #claimed - body_bytes >= 0 and #claimed - body_bytes <= 4
			and claimed:sub(-body_bytes) == buffer:sub(1, body_bytes) then
			return nil
		end
	end

	local trigger = mapping.trigger
	local tb = mapping.trigger_bytes
	if type(trigger) ~= "string" or type(tb) ~= "number" then return nil end

	local chars_bytes = #chars
	local extra_bs_bytes = 0
	local is_typo_endchar = (chars == ":" or chars == ";")
	if is_typo_endchar then
		local nnbsp_pos = #buffer - chars_bytes - #NNBSP + 1
		local nbsp_pos  = #buffer - chars_bytes - #NBSP + 1
		if nnbsp_pos >= 1 and buffer:sub(nnbsp_pos, nnbsp_pos + #NNBSP - 1) == NNBSP then
			extra_bs_bytes = #NNBSP
		elseif nbsp_pos >= 1 and buffer:sub(nbsp_pos, nbsp_pos + #NBSP - 1) == NBSP then
			extra_bs_bytes = #NBSP
		end
		-- Explicit magic also permits a literal trigger ending in the space.
		-- Preserve that direct match before treating the space as punctuation.
		if explicit_magic and extra_bs_bytes > 0 then
			if #buffer > chars_bytes then
				local direct, _, _, noop = M.would_fire(mapping, buffer:sub(1, #buffer - chars_bytes))
				if direct or noop then extra_bs_bytes = 0 end
			end
		end
	end

	local effective_chars_bytes = chars_bytes + extra_bs_bytes
	if #buffer <= effective_chars_bytes then return nil end
	local body = buffer:sub(1, #buffer - effective_chars_bytes)
	local eff_plain, typed_trigger, eff_repl, is_noop = M.would_fire(mapping, body)
	if not eff_plain and not is_noop then return nil end
	local buf_start = #body - #typed_trigger + 1

	return {
		buf_start       = buf_start,
		eff_plain       = eff_plain,
		typed_trigger   = typed_trigger,
		eff_repl        = eff_repl,
		is_noop         = is_noop == true,
		extra_bs_bytes  = extra_bs_bytes,
		consume_term    = _registry.terminator_is_consumed(chars),
		-- Codepoints up to the caret: a magic colon typed with its own space is one.
		covers          = mapping.tlen + text_utils.utf8_len(chars) + (extra_bs_bytes > 0 and 1 or 0),
	}
end

--- The uppercase form of a letter magic key (magic_action.lua).
M.cased_magic = MagicAction.cased_magic

--- Resolves every static action reachable by pressing the magic key now
--- (magic_action.lua). While a longer hotstring is possible under the text of a
--- shorter one, the letters typed are asked first: `over` then carries their record.
--- @param buffer string Buffer before the magic key is pressed.
--- @param ordinary_auto_allowed function|nil Runtime eligibility for literal autos.
--- @param event_chars string|nil Real physical payload at commit time.
--- @return table|nil resolution
function M.resolve_magic_action(buffer, ordinary_auto_allowed, event_chars)
	if not require_state("resolve_magic_action") then return nil end
	local record = LongerOver.current(_state, buffer)
	if record then
		local boundary = _state.start_is_word_boundary
		_state.start_is_word_boundary = record.boundary
		local ran, resolution = pcall(MagicAction.resolve, _magic, record.text, ordinary_auto_allowed, event_chars)
		_state.start_is_word_boundary = boundary
		if not ran then error(resolution, 0) end
		-- The first attempt is the longest one: only it can cover the shorter one.
		local first = resolution and resolution.attempts[1]
		if first and first.covers >= record.covered + 1 then
			resolution.over, resolution.attempts = record, { first }
			resolution.winner = first.eff_plain and first or nil
			resolution.candidates = { resolution.winner }
			return resolution
		end
	end
	return MagicAction.resolve(_magic, buffer, ordinary_auto_allowed, event_chars)
end





-- ===============================
-- ===============================
-- ======= 2b/ The Cascade =======
-- ===============================
-- ===============================

--- Whether a final end-character entry holds an immediate candidate back: the
--- immediate one would fire on the last letter, before the end character that the
--- final entry, of strictly higher priority and not shorter, is waiting for. The shared engine's final_end_outranks and
--- Windows `_HSE_FinalEndOutranks` apply the same rule.
--- @param m table The immediate mapping.
--- @param buffer string The buffer it matched against.
--- @return boolean
local function final_end_outranks(m, buffer)
	local ok, off = pcall(utf8.offset, buffer, -1)
	if not ok or not off then return false end
	local bucket = _registry.mappings_for_tail(buffer:sub(off):lower(), buffer)
	if not bucket then return false end
	local own_priority = m.priority or 0
	for _, candidate in ipairs(bucket) do
		if not candidate.auto and candidate.final_result and mapping_group_active(candidate)
			and candidate.tlen >= m.tlen and (candidate.priority or 0) > own_priority then
			local eff_plain, _, _, is_noop = M.would_fire(candidate, buffer)
			if eff_plain or is_noop then return true end
		end
	end
	return false
end

--- The identity of a rule for the same-spec guard: the same trigger (case aside,
--- so the lower, Title and UPPER registrations of one rule are one spec) and the
--- same completion kind are one spec, whichever source registered it.
--- @param m table Registry mapping.
--- @return string
local function spec_key(m)
	return text_utils.trig_lower(m.trigger) .. "\0" .. (m.auto and "auto" or "end")
end

--- Whether a mapping can be a link of a cascade. A replacement carrying key
--- directives ({Tab}, {Enter}...) does not leave plain text on the screen, so
--- the text the next step would read is not known; a private mapping (personal
--- information) is never composed into another hotstring's output.
--- @param m table Registry mapping.
--- @return boolean
local function is_cascade_link(m)
	return m.plain_repl == m.repl and not m.is_private and m.template == nil
end

--- Byte index where the last codepoint of `s` starts.
--- @param s string
--- @return number|nil
local function last_cp_start(s)
	local ok, off = pcall(utf8.offset, s, -1)
	if ok and off then return off end
	return nil
end

--- Whether the expansion delay of a further step allows it. A character the
--- earlier steps produced carries the time of the physical expander, so a step
--- whose reference character (the one before its expander) was produced is
--- inside any delay; one that reaches back into typed text measures the real
--- gap before the keystroke.
--- @param m table Registry mapping.
--- @param reference_byte number Byte index of the reference character.
--- @param stable_bytes number Length of the untouched typed prefix.
--- @return boolean
local function cascade_delay_allowed(m, reference_byte, stable_bytes)
	local elapsed = reference_byte <= stable_bytes and (_state.cascade_elapsed or 0) or 0
	local allowed = _state.mapping_delay_remaining(m, elapsed, _state.cascade_complex_mult or 1)
	return allowed == true
end

--- Picks the mapping the virtual buffer completes, the way a typed key would: an
--- auto mapping on the last codepoint, an end-character mapping when a
--- terminator is still waiting to be replayed, and an end-character trigger of
--- strictly longer, or of equal length and strictly higher priority, beats
--- an auto one (HotstringCore.end_beats_auto, the order M.expand_typed applies).
---
--- The link is that winner or nothing. A winner that cannot be a link (private,
--- a key output), an entry that changes nothing (a mask) and an auto winner a final
--- end-character entry holds back all end the chain, exactly as Windows
--- (HSE_FindMatchAtEnd, then _HSE_IsCascadeLink) and the shared engine
--- (select_match, then its refusals) end it. Filtering the bucket on "is a link"
--- before matching stepped over such a winner and fired a lower rule that the
--- same typed text could never reach.
---
--- The delay is asked of the winner only, as on Windows, Linux and the shared
--- engine (maintainer decision HCD-1, 2026-11-21): an expired winner ends the
--- chain, it never lets a shorter or lower rule whose delay still allows it be
--- the link.
--- @param vbuf string The buffer the previous step produced.
--- @param tail string|nil The terminator carried at the end of `vbuf`.
--- @param stable_bytes number Length of the untouched typed prefix.
--- @return table|nil step { mapping, start, text, is_end }
local function pick_cascade_step(vbuf, tail, stable_bytes)
	local auto_step = nil
	-- The auto winner, a mask (an entry that changes nothing) included: it wins
	-- with no edit, so only an end-character trigger that outranks it can still
	-- beat it.
	local auto_winner = nil
	local last = last_cp_start(vbuf)
	if last then
		-- The reference character is the one before the expander (0 = none).
		local reference = last > 1 and last_cp_start(vbuf:sub(1, last - 1)) or 0
		local bucket = _registry.mappings_for_tail(vbuf:sub(last), vbuf)
		for _, m in ipairs(bucket or {}) do
			if m.auto and mapping_group_active(m) then
				local eff_plain, typed, _, is_noop = M.would_fire(m, vbuf)
				if eff_plain then
					auto_step = { mapping = m, start = #vbuf - #typed + 1, text = eff_plain,
						reference = reference }
					auto_winner = m
					break
				end
				if is_noop then
					auto_winner = m
					break
				end
			end
		end
	end
	if auto_winner and final_end_outranks(auto_winner, vbuf) then auto_step, auto_winner = nil, nil end

	local end_step = nil
	if tail and _registry.is_terminator(tail) then
		local body = vbuf:sub(1, #vbuf - #tail)
		local prev = last_cp_start(body)
		if prev then
			local bucket = _registry.mappings_for_tail(body:sub(prev), body)
			for _, m in ipairs(bucket or {}) do
				if not m.auto and (not auto_winner or HotstringCore.end_beats_auto(m, auto_winner))
					and mapping_group_active(m) then
					local match = resolve_terminator_match(m, vbuf, tail, false)
					if match and match.eff_plain then
						end_step = { mapping = m, start = match.buf_start, text = match.eff_plain,
							is_end = true, reference = prev }
						break
					end
					-- An entry that changes nothing masks the lower candidates.
					if match and match.is_noop then return nil end
				end
			end
		end
	end
	-- A step that would swallow the end character ends the chain: the character
	-- the user typed always lands after the final text.
	local winner = end_step or (not tail and auto_step) or nil
	if winner and not is_cascade_link(winner.mapping) then return nil end
	if winner and not cascade_delay_allowed(winner.mapping, winner.reference, stable_bytes) then return nil end
	return winner
end

--- Wipes the buffer like any output that presses a key: the caret is no longer
--- behind the typed text.
local function forget_buffer()
	TypedWordOwner.empty(_state, "gone", false)
	if _state.llm_context_text ~= nil then LlmContext.reset(_state) end
end

--- Lets the text an expansion produced complete further hotstrings, until the
--- chain holds the configured number of arrows (expansions), and returns ONE net
--- edit for the whole chain.
---
--- The chain is resolved on a virtual copy of the buffer before anything is
--- typed, so the application receives a single replacement transaction: no
--- intermediate text, nothing a keystroke can land between. Each step asks the
--- same question a typed key would. It stops at the arrow bound, at a
--- `final_result` link, at no match, at the same spec again (the guard that makes
--- `ab` -> `cab` terminate) or at a link whose delay refuses it.
--- @param buffer string The buffer the first step matched against.
--- @param first table The first step's mapping.
--- @param start_byte number Byte index where the first step's trigger starts.
--- @param repl string The first step's effective plain replacement.
--- @param tail string|nil The end character that completed the first step. It is
---   carried through the whole chain whatever its delimiter's "consumed" choice,
---   so a chain gives the same text either way; an end step takes it as its own
---   terminator, a step that would swallow it ends the chain.
--- @param consume_tail boolean|nil Whether that delimiter is consumed: the carried
---   end character is then swallowed once, at the end, exactly as for a typed key.
--- @return table|nil plan { start, text, tail, final_result, steps }, where
---   `tail` is the end character still to replay (nil once its
---   delimiter is consumed); nil when the chain has no further step.
--- Runs an action entry's action once its edit has landed, out of the event
--- tap (hotstrings/engine/action_runner.lua); the buffer is dropped, since the
--- action changes the context and nothing may chain off it.
--- @param m table The matched mapping.
--- @return boolean true: the expansion fired.
local function run_entry_action(m)
	forget_buffer()
	require("hotstrings.engine.action_runner").run({ action = m.action, workflow = m.workflow })
	return true
end

--- Whether a rendered template only types text: its end character may then follow it
--- as it follows a plain replacement. One that presses a key, moves the caret or waits
--- consumes the end character, which would land wherever the caret ended.
--- @param ops table The rendered operation list.
--- @return boolean
local function types_text_only(ops)
	for _, op in ipairs(ops) do
		if op.text == nil and op.paste == nil then return false end
	end
	return true
end

--- Runs a template entry that matched (packages/features/hotstrings/docs/hotstring-templates.md, "The
--- operation executor contract"). A template that reads the desktop through a slow
--- provider (the browser address, the selection, a file) first keeps the trigger as
--- typed, then fetches its values off the event tap and erases the trigger only once
--- it can render; any other template resolves in this very callback. A refusal at any
--- point leaves the trigger as typed and logs one WARNING (names and lengths only).
--- @param m table The matched mapping; `m.template` is its compiled template.
--- @param spec table { path, trigger_len, event_len, is_ignored, nbsp_stripped,
---   event_text, terminator, consume_term }.
--- @return boolean consumed Whether the key that completed the trigger is consumed.
local function fire_template(m, spec)
	local executor = TemplateRuntime.executor()
	-- Whether the expansion is still wanted: the guard compares the driver's state
	-- with what it was when the trigger was typed (hotstrings/engine/template/runtime.lua).
	local current = TemplateRuntime.guard(_state, km_utils)

	--- Erases the trigger and executes the rendered operations as one transaction.
	local function replace(rendered, event_on_screen, private, mark_typed)
		local execution = executor.begin(rendered, { current = current, finished = function() end })
		local injection = InjectionPlan.build({
			path = spec.path, trigger_len = spec.trigger_len, event_len = spec.event_len,
			event_on_screen = event_on_screen, nbsp_stripped = spec.nbsp_stripped, replacement = "",
			terminator = spec.terminator, consume_terminator = spec.consume_term or not types_text_only(rendered.ops),
			final_result = true,
		})
		local replayed = injection.tail
		local done = M.perform_text_replacement(
			injection.erase,
			function()
				local count, echo, logical, order_delay = execution.emit()
				if replayed then
					count = count + text_utils.utf8_len(replayed)
					echo, logical = echo .. replayed, logical .. replayed
				end
				return count, echo, logical, order_delay
			end,
			forget_buffer,
			true,
			spec.is_ignored,
			"hotstring",
			m.group or nil,
			private,
			injection.replay
		)
		if not done then
			execution.abandon()
			return false
		end
		execution.settled()
		mark_typed()
		-- The trigger and the text are never persisted: the output may hold a
		-- password or an address the expansion read from the desktop.
		if keystats and type(keystats.log_private_hotstring) == "function" then
			pcall(keystats.log_private_hotstring, m.trigger, "")
		end
		return true
	end

	-- The held key that completed the trigger, as it is typed back.
	local kept = ActionEntry.plan({
		path = spec.path, trigger_len = spec.trigger_len, event_len = spec.event_len,
		event_on_screen = spec.is_ignored == true, nbsp_stripped = spec.nbsp_stripped, event_text = spec.event_text,
		terminator = spec.terminator, consume_terminator = spec.consume_term, output = "", erase_trigger = false,
	})
	local function type_back(private)
		return M.perform_text_replacement(0, function() return km_utils.emit_text(kept.text) end,
			forget_buffer, true, spec.is_ignored, "hotstring", m.group or nil, private)
	end

	if TemplateChooser.handles(m.template) then
		local place = km_utils.capture_text_destination()
		return TemplateChooser.run(m.template, {
			executor = executor, palette = TemplateRuntime.palette(), random = TemplateRuntime.random, vocabulary = km_utils.send_vocabulary,
			replace = function(rendered, private, typed) return replace(rendered, spec.is_ignored == true, private, typed) end,
			type_back = function() type_back(true) end,
			forget = forget_buffer,
			resume = function()
				if place and not km_utils.is_back_at(place) then return false end
				current = TemplateRuntime.guard(_state, km_utils)
				return current()
			end,
			wanted = function() return (current()) end,
		})
	end

	-- An entry with several results in random mode types one of them.
	local compiled, mark_typed = TemplateRuntime.take(m.template)
	local private = executor.is_private(compiled)
	if not executor.is_deferred(compiled) then
		local rendered
		executor.resolve(compiled, function(result) rendered = result end)
		if not rendered or not rendered.ok then return false end
		return replace(rendered, spec.is_ignored == true, private, mark_typed)
	end

	-- A slow provider: the trigger stays on screen while the values arrive.
	if not type_back(private) then return false end
	executor.resolve(compiled, function(result)
		local wanted, why = current()
		if not wanted then
			Logger.warn(LOG, "A template hotstring was canceled before it ran: %s.", why)
			return
		end
		if result.ok then replace(result, true, private, mark_typed) end
	end)
	return true
end

local function plan_cascade(buffer, first, start_byte, repl, tail, consume_tail)
	local max_arrows = _state.CASCADE_MAX_ARROWS
	if type(max_arrows) ~= "number" or max_arrows < 2 then return nil end
	if first.final_result or first.action or first.template or not is_cascade_link(first) then return nil end

	-- The loop (virtual buffer, arrow bound, same-spec guard, carried end
	-- character, untouched prefix, net edit) is the shared Cascade; this file only
	-- answers which registry mapping a virtual buffer completes.
	local buffer_cps = Cascade.codepoints(buffer)
	local function pick(vcps, _, carried, stable)
		local vbuf = table.concat(vcps)
		local step = pick_cascade_step(vbuf, carried, #table.concat(vcps, "", 1, stable))
		if not step then return nil end
		return {
			key             = spec_key(step.mapping),
			backspace_count = text_utils.utf8_len(vbuf:sub(step.start)),
			replacement     = step.text,
			final_result    = step.mapping.final_result,
			trigger_length  = step.mapping.tlen,
		}
	end
	local net = Cascade.resolve({
		buffer     = buffer_cps,
		first      = {
			key             = spec_key(first),
			backspace_count = text_utils.utf8_len(buffer:sub(start_byte)),
			replacement     = repl,
			terminator      = tail,
			final_result    = first.final_result,
		},
		max_arrows = max_arrows,
		pick       = pick,
	})
	if not net then return nil end
	return {
		start        = #table.concat(buffer_cps, "", 1, net.stable) + 1,
		text         = net.replacement,
		-- The consumed choice of the delimiter, applied once to the chain's end.
		tail         = (not consume_tail) and net.terminator or nil,
		final_result = net.final_result,
		steps        = net.steps,
	}
end

--- Makes a hotstring that cannot be taken back wait while a longer one is possible.
--- @param m table The mapping that won.
--- @param plain string Its text in the typed case.
--- @param covered number Codepoints it covers, its end character included.
--- @param back string|boolean The end character when it is typed back after its output.
--- @return boolean waits
local function waits_for_longer(m, plain, covered, back)
	if _over or m.waited or not (m.action or m.template or m.plain_repl ~= m.repl) then return false end
	return LongerOver.wait(_state, { mapping = m, plain = plain, covered = covered, back = back or "",
		boundary = _state.start_is_word_boundary })
end

--- Commits one automatic mapping against either the live buffer or an exact
--- prospective buffer supplied by magic-key arbitration.
--- @param m table Mapping entry.
--- @param char_len number Logical codepoint count of the current trigger event.
--- @param is_ignored boolean Whether the physical event is already on screen.
--- @param match_buffer string|nil Immutable buffer used for matching/splicing.
--- @param delay_gate function|nil Asked of the mapping once it matched: false
---        refuses it as an expired winner (reason "expired"), which the caller
---        treats as the end of this keystroke's expansions (HCD-1).
--- @return boolean True when the expansion committed.
--- @return string|nil reason "noop_final" or "expired" when the winner stops the scan.
function M.try_auto_expand(m, char_len, is_ignored, match_buffer, delay_gate)
	if not require_state("try_auto_expand") then return false end
	local active_buffer = type(match_buffer) == "string" and match_buffer or _state.buffer

	-- The `*` flag, and the only place it is checked. An entry that does not opt in
	-- waits for a terminator — "ya" must not fire inside "yaourt". Neither
	-- would_fire, this function, nor the tail index filtered on it, so a non-auto
	-- entry expanded the moment its trigger was complete
	-- (test_auto_expand_flag_gate.lua carries the full account).
	if not m.auto then return false end

	-- One that waited is logged by its own trigger, not by the text typed since.
	local trigger = m.waited and m.waited.trigger or m.trigger

	-- The whole match decision — length, case resolution, word boundary, no-op —
	-- lives in M.would_fire, which the tooltip preview calls too. Keeping it in one
	-- place is what guarantees the preview cannot promise an expansion this
	-- function then declines to perform.
	local eff_plain, typed, _, is_noop = M.would_fire(m, active_buffer)

	if not eff_plain then
		-- No-op guard: when the plain-text expansion equals what was typed, signal
		-- pass-through so onKeyDownRaw does NOT consume the triggering keystroke.
		-- The character must remain on screen — returning true would suppress it
		-- even though nothing was injected (the dropped-char bug).
		if is_noop then
			if not is_ignored then TooltipRenderer.hide({ forced = true }) end
			-- An entry that changes nothing is a mask: it wins with no edit and
			-- blocks the lower candidates of this keystroke (the caller stops on
			-- this reason), as Windows and the shared engine do (maintainer
			-- decision 2026-12-04). A final one also claims its text against the
			-- end character that follows. The buffer stays, so a longer word can
			-- still complete its own trigger.
			if m.final_result then
				_state.final_noop_buffer = active_buffer
				return false, "noop_final"
			end
			return false, "noop"
		end
		return false
	end

	if final_end_outranks(m, active_buffer) then return false end
	if delay_gate and not delay_gate(m) then return false, "expired" end
	if waits_for_longer(m, eff_plain, m.tlen) then return false, "waiting" end

	if m.template then
		local ok_event, event_start = pcall(utf8.offset, active_buffer, -char_len)
		return fire_template(m, {
			path = InjectionPlan.PATH_AUTO, trigger_len = m.tlen, event_len = char_len, is_ignored = is_ignored,
			event_text = ok_event and event_start and active_buffer:sub(event_start) or "",
		})
	end

	local repl_text = eff_plain
	-- 1-based byte index where the matched trigger starts, used below to splice the
	-- replacement into the buffer, using the actual matched spelling.
	local tstart_byte = #active_buffer - #typed + 1

	-- The cascade: the replacement may complete further hotstrings. The chain is
	-- one net edit, so everything below types ONE replacement whose trigger is the
	-- text the user really typed and whose output is the last link's. Without a
	-- chain (one arrow, or nothing to chain) these are the first step's own values.
	local trig_len     = m.tlen
	local is_private   = m.is_private
	local is_final     = m.final_result
	local plan = plan_cascade(active_buffer, m, tstart_byte, repl_text, nil, false)
	if plan then
		repl_text   = plan.text
		tstart_byte = plan.start
		typed       = active_buffer:sub(tstart_byte)
		trig_len    = text_utils.utf8_len(typed)
		is_final    = plan.final_result
	end

	-- Over a shorter hotstring, the text it wrote is erased, and the letters it had
	-- replaced before this trigger come back.
	local over, over_erase = _over, nil
	if over then
		local first
		over_erase, first = LongerOver.reach(over, tstart_byte, _over_chars)
		if first < tstart_byte then
			if m.action or m.plain_repl ~= m.repl then return false end
			repl_text   = active_buffer:sub(first, tstart_byte - 1) .. repl_text
			tstart_byte = first
			typed       = active_buffer:sub(first)
			trig_len    = text_utils.utf8_len(typed)
		end
	end

	-- What to erase and type comes from the shared injection plan: the whole
	-- trigger is erased and the whole replacement typed, the net edit every
	-- driver applies (no shared prefix is kept on screen). The typed event is on
	-- screen only in an ignored window, where it is erased with the trigger.
	-- When a consumed event contains text before the trigger, that text was
	-- never delivered to the app. Re-emit it literally in the same transaction.
	local event_prefix = ""
	if not is_ignored and trig_len < char_len then
		local ok, event_start = pcall(utf8.offset, active_buffer, -char_len)
		if not ok or event_start == nil or event_start > tstart_byte then return false end
		event_prefix = active_buffer:sub(event_start, tstart_byte - 1)
	end
	local buffer_before = active_buffer:sub(1, tstart_byte - 1)
	local boundary_before = _state.start_is_word_boundary
	local injection = InjectionPlan.build({
		path = InjectionPlan.PATH_AUTO, trigger_len = trig_len, event_len = char_len,
		event_on_screen = is_ignored == true, replacement = repl_text, final_result = is_final,
	})
	if m.action then
		-- An action entry: erase and type the output, or keep the text as typed
		-- (the held event typed back), then run the action (action_entry.lua).
		local ok_event, event_start = pcall(utf8.offset, active_buffer, -char_len)
		injection = ActionEntry.plan({
			path = InjectionPlan.PATH_AUTO, trigger_len = trig_len, event_len = char_len,
			event_on_screen = is_ignored == true, output = repl_text, erase_trigger = m.erase_trigger,
			event_text = ok_event and event_start and active_buffer:sub(event_start) or "",
		})
	end
	if over then injection.erase = over_erase + (is_ignored and char_len or 0) end
	local space = MagicKeySpace.extend(_state, injection, m, active_buffer)

	local replaced = M.perform_text_replacement(
		injection.erase,
		function()
			if event_prefix == "" then return emit_dispatch(m, injection.text) end
			assert(SyntheticInput.emit_key_strokes(event_prefix), "composite event prefix could not be dispatched")
			local count, echo, logical, delay = emit_dispatch(m, injection.text)
			return text_utils.utf8_len(event_prefix) + count, event_prefix .. echo, event_prefix .. logical, delay
		end,
		function()
			_state.buffer = active_buffer:sub(1, tstart_byte - 1) .. injection.buffer_suffix
			if _state.llm_context_text ~= nil then
				if m.plain_repl == m.repl then
					LlmContext.replace_tail(_state, over and over_erase + char_len or trig_len, repl_text .. space)
				else LlmContext.reset(_state) end
			end
			forget_buffer_after_keys(m)
		end,
		is_final,
		is_ignored,
		"hotstring",
		m.group or nil,
		is_private
	)
	if not replaced then return false end
	if m.action then return run_entry_action(m) end
	if m.plain_repl == m.repl then
		LongerOver.note(_state, { mapping = m, text = active_buffer, covered = m.tlen, stable = tstart_byte - 1,
			shown = injection.text, boundary = boundary_before, over = over })
	end
	-- The auto path's plan types the replacement alone: no terminator follows it.
	remember_undo(m.plain_repl == m.repl, typed, injection.text, nil, is_private,
		event_prefix == "" and is_ignored ~= true, buffer_before, boundary_before)
	if space ~= "" then MagicKeySpace.note(_state) end

	-- Private mappings carry PII sourced from personal_info.toml (phone, SSN,
	-- IBAN). keystats.log_hotstring writes trigger + replacement verbatim into
	-- today.log, which ingest copies into events_hotstring and the export then
	-- replicates to every other device; the DEBUG line below reaches the same
	-- 14-day log because DEBUG is the driver's default level. Both sinks are
	-- therefore skipped for private mappings — including the trigger, which is
	-- itself a fragment of the secret. Non-private mappings are unaffected.
	if is_private then
		if keystats and type(keystats.log_private_hotstring) == "function" then
			pcall(keystats.log_private_hotstring, trigger, repl_text)
		end
		Logger.debug(LOG, "Auto-expand: private mapping fired (content withheld).")
	else
		if keystats and type(keystats.log_hotstring) == "function" then
			pcall(keystats.log_hotstring, trigger, repl_text, m.group)
		end
		Logger.debug(LOG, "Auto-expand: '%s' → '%s'.", typed, repl_text)
	end
	return true
end

--- Attempts to expand a hotstring when the buffer ends with the trigger followed
--- by an enabled terminator character (e.g., space, comma, ★).
--- @param m table The mapping entry from the registry.
--- @param chars string The latest typed character(s) (potential terminator).
--- @param char_len number UTF-8 length of `chars`.
--- @param is_ignored boolean True when the current window suppresses LLM/tooltip.
--- @param explicit_magic boolean|nil True when the configured magic action owns
---        this event, allowing bare French punctuation on another input source.
--- @param delay_gate function|nil Asked of the mapping once it matched: false
---        refuses it as an expired winner (reason "expired", HCD-1).
--- @return boolean True when the expansion fired.
--- @return string|nil reason "noop_final" or "expired" when the winner stops the scan.
function M.try_terminator_expand(m, chars, char_len, is_ignored, explicit_magic, delay_gate)
	if not require_state("try_terminator_expand") then return false end
	local match = resolve_terminator_match(m, _state.buffer, chars, explicit_magic)
	if not match then return false end

	local trigger        = m.trigger
	local buf_start      = match.buf_start
	local eff_plain      = match.eff_plain
	local typed_trigger  = match.typed_trigger
	local is_noop        = match.is_noop
	local extra_bs_bytes = match.extra_bs_bytes

	-- Precomputed trigger length; avoids a hot-path utf8.len call.
	local trig_len    = m.tlen

	local consume_term = match.consume_term

	if not eff_plain then
		-- No-op guard: when the replacement equals what is on screen, signal
		-- pass-through so the terminating character is NOT consumed. It must stay
		-- on screen — returning true would suppress it with nothing injected (the
		-- dropped-terminator-chars bug).
		if is_noop then
			if not is_ignored then TooltipRenderer.hide({ forced = true }) end
			-- Masks the lower candidates without wiping the buffer (try_auto_expand).
			return false, m.final_result and "noop_final" or "noop"
		end
		return false
	end
	if delay_gate and not delay_gate(m) then return false, "expired" end
	if waits_for_longer(m, eff_plain, match.covers, not consume_term and chars) then return false, "waiting" end

	if m.template then
		return fire_template(m, {
			path = InjectionPlan.PATH_TERMINATOR, trigger_len = trig_len, event_len = char_len, is_ignored = is_ignored,
			nbsp_stripped = extra_bs_bytes > 0, event_text = chars, terminator = chars, consume_term = consume_term,
		})
	end

	-- No "suggestion shown" event is recorded here. llm_bridge.update_preview
	-- already calls log_hotstring_suggested(nil, trigger, replacement, type) at
	-- the moment the tooltip is actually rendered, which is the only point where
	-- a suggestion was genuinely shown; the acceptance side is covered by
	-- log_hotstring below. The call that used to sit here passed ZERO arguments
	-- against a four-parameter signature, so it double-counted hs_suggested,
	-- wrote nil-trigger rows into the per-trigger breakdown, and fired even in
	-- ignored windows and with tooltips disabled — recording suggestions that
	-- were never rendered, at the cost of two synchronous write+flush pairs
	-- inside the HID callback.

	local function do_expansion()
		-- The EFFECTIVE replacement, which in conform mode carries the casing the
		-- user typed. tokens_from_repl() is only called below when we actually need
		-- to emit tokens (replacements with {Token} directives).
		local repl_text   = eff_plain
		local start_byte  = buf_start
		local is_private  = m.is_private
		-- The cascade: one net edit whose trigger is the text the user really
		-- typed. Without a chain these are the first step's own values.
		local cascade_edit = nil
		local plan = plan_cascade(_state.buffer, m, buf_start, eff_plain, chars, consume_term)
		if plan then
			repl_text     = plan.text
			start_byte    = plan.start
			typed_trigger = _state.buffer:sub(start_byte, #_state.buffer - #chars - extra_bs_bytes)
			trig_len      = text_utils.utf8_len(typed_trigger)
			cascade_edit  = {
				replacement = plan.text, trigger_len = trig_len,
				tail = plan.tail, final_result = plan.final_result,
			}
		end
		-- Over a shorter hotstring (try_auto_expand has the same step).
		local over, over_erase = _over, nil
		if over then
			local first
			over_erase, first = LongerOver.reach(over, start_byte, _over_chars)
			if first < start_byte then
				if m.action or m.plain_repl ~= m.repl then return false end
				repl_text     = _state.buffer:sub(first, start_byte - 1) .. repl_text
				start_byte    = first
				typed_trigger = _state.buffer:sub(first, #_state.buffer - #chars - extra_bs_bytes)
				trig_len      = text_utils.utf8_len(typed_trigger)
			end
		end
		-- Erase, type, then replay the terminator once the text has landed. The
		-- terminator is the typed one unless its delimiter is consumed; a cascade
		-- keeps it after the final text and swallows it once when consumed. In an
		-- ignored window the event is on screen and is erased too; a stripped
		-- NNBSP/NBSP (typographic ``:``/`` ; ``) sits between trigger and
		-- terminator and costs one more backspace.
		local injection = InjectionPlan.build({
			path = InjectionPlan.PATH_TERMINATOR, trigger_len = trig_len, event_len = char_len,
			event_on_screen = is_ignored == true, nbsp_stripped = extra_bs_bytes > 0,
			replacement = repl_text, terminator = chars, consume_terminator = consume_term,
			final_result = m.final_result, cascade = cascade_edit,
		})
		if m.action then
			-- An action entry: erase and type the output, or keep the text as typed,
			-- end character included, then run the action (action_entry.lua).
			injection = ActionEntry.plan({
				path = InjectionPlan.PATH_TERMINATOR, trigger_len = trig_len, event_len = char_len,
				event_on_screen = is_ignored == true, nbsp_stripped = extra_bs_bytes > 0, event_text = chars,
				terminator = chars, consume_terminator = consume_term, output = eff_plain,
				erase_trigger = m.erase_trigger,
			})
		end
		if over then injection.erase = over_erase + (is_ignored and char_len or 0) end
		local space = MagicKeySpace.extend(_state, injection, m, chars)
		local to_type, replay_tail, replay_spec = injection.text, injection.tail, injection.replay
		local is_final = injection.final_result
		local matched_buffer = _state.buffer
		local buffer_before = matched_buffer:sub(1, start_byte - 1)
		local boundary_before = _state.start_is_word_boundary

		local replacement_ok = M.perform_text_replacement(
			injection.erase,
			function()
				local c, s, logical, order_delay = emit_dispatch(m, to_type)

				-- The terminator is NOT emitted here. Enter and Tab travel as raw
				-- key events while the replacement travels through the text-input
				-- pipeline (or a clipboard read the target schedules itself), and
				-- posting the two back to back does not order them: the Enter
				-- reached the host first and submitted the pre-expansion content.
				-- It is instead handed to TerminatorReplay below, which releases it
				-- once the replacement has provably landed. order_delay is carried
				-- through as a floor for the paste path, where there is no
				-- per-character echo to wait on.
				if replay_tail then
					-- Keep the logical replacement and keystats record aligned with
					-- the later owned replay.
					s = s .. chars
					logical = logical .. chars
					c = c + text_utils.utf8_len(chars)
				end
				return c, s, logical, order_delay
			end,
			function()
				-- buf_start is a valid byte index into _state.buffer: the buffer
				-- is only mutated by this very closure, which runs after emit.
				_state.buffer = _state.buffer:sub(1, start_byte - 1) .. injection.buffer_suffix
				if _state.llm_context_text ~= nil and m.plain_repl == m.repl then
					local extra_count = extra_bs_bytes > 0 and 1 or 0
					LlmContext.replace_tail(_state, over and over_erase + char_len or trig_len + char_len + extra_count,
						to_type .. (replay_tail and chars or ""))
				elseif _state.llm_context_text ~= nil then LlmContext.reset(_state) end
				forget_buffer_after_keys(m)
			end,
			is_final,
			is_ignored,
			"hotstring",
			m.group or nil,
			is_private,
			replay_spec
		)
		if not replacement_ok then return false end
		if m.action then return run_entry_action(m) end
		if m.plain_repl == m.repl then
			LongerOver.note(_state, { mapping = m, text = matched_buffer, stable = start_byte - 1, over = over,
				covered = match.covers,
				shown = to_type .. (replay_tail and chars or ""), boundary = boundary_before })
		end
		-- A stripped no-break space is not typed back, as on Windows and Linux:
		-- the trigger alone returns, then the replayed colon. A consumed
		-- terminator was never typed after the output and does not come back.
		local replayed = replay_tail and chars or nil
		remember_undo(m.plain_repl == m.repl, typed_trigger, to_type .. (replayed or ""), replayed,
			is_private, is_ignored ~= true, buffer_before, boundary_before)
		if space ~= "" then MagicKeySpace.note(_state) end

		-- Same privacy contract as try_auto_expand: a private mapping's trigger
		-- and replacement are both secrets and must reach neither the keystats
		-- nor the log.
		if is_private then
			if keystats and type(keystats.log_private_hotstring) == "function" then
				pcall(keystats.log_private_hotstring, trigger, repl_text)
			end
			Logger.debug(LOG, "Terminator-expand: private mapping fired (content withheld).")
		else
			if keystats and type(keystats.log_hotstring) == "function" then
				pcall(keystats.log_hotstring, trigger, repl_text, m.group)
			end
			Logger.debug(LOG, "Terminator-expand: '%s' → '%s'.", typed_trigger, repl_text)
		end
		return true
	end

	-- Build synchronously. Inside the keymap eventtap the adapter returns the
	-- tagged batch to Quartz as the callback's second result; it never posts or
	-- sleeps in this HID callback.
	return do_expansion()
end

--- Fires the magic-key "repeat last character" feature when the user types
--- the trigger char twice: the first occurrence of the trigger is replaced by
--- the character that immediately preceded it.
---
--- Example: the user types "a★" → "aa".
---
--- @param chars string The latest typed character(s) (potential magic key).
--- @param is_ignored boolean True when the current window suppresses LLM/tooltip.
--- @return boolean True when the repeat fired.
function M.try_repeat_feature(chars, is_ignored)
	if not require_state("try_repeat_feature") then return false end
	if not _state.is_repeat_feature_enabled() then return false end
	-- The repeat is not the user's own hotstring.
	if not LanguageFilter.runs(false) then return false end
	if not Terminators.matches_magic_event(chars, _state.magic_key) then return false end

	local char_len = text_utils.utf8_len(chars)
	local buf_len  = text_utils.utf8_len(_state.buffer)
	if buf_len <= char_len then return false end

	-- Find the offset of the magic-key in the buffer and isolate the text before it.
	local ok_magic, magic_offset = pcall(utf8.offset, _state.buffer, -char_len)
	if not ok_magic then magic_offset = nil end
	if not magic_offset then
		Logger.warn(LOG, "try_repeat_feature: utf8.offset returned nil — skipping.")
		return false
	end
	local before = _state.buffer:sub(1, magic_offset - 1)

	-- Read the last character before the magic key.
	local ok_last, last_char_offset = pcall(utf8.offset, before, -1)
	if not ok_last then last_char_offset = nil end
	if not last_char_offset then return false end
	local last_char = before:sub(last_char_offset)

	-- Refuse to repeat whitespace — repeating a space or newline is never useful.
	if last_char == "" or last_char:match("^%s$") then return false end
	-- Two magic keys in a row are a second trigger, not a repeat.
	if last_char == _state.magic_key then return false end

	-- Refuse to repeat the first letter of a word: the char before last_char
	-- must itself be a non-whitespace letter. Without this guard "c★" would
	-- fire at the start of a word (buffer = "c★"), where the user most likely
	-- intended a text-expansion, not a repeat.
	local before_last = last_char_offset > 1 and before:sub(1, last_char_offset - 1) or ""
	local pred_offset
	if before_last ~= "" then
		local ok_pred, off_pred = pcall(utf8.offset, before_last, -1)
		-- Malformed UTF-8 before the last char: treat predecessor as absent, block repeat
		pred_offset = ok_pred and off_pred or nil
	end
	local pred_char   = pred_offset and before_last:sub(pred_offset) or ""
	-- The shared word-character rule (Windows HSE_IsWordChar, Linux repeat_key)
	-- on both characters: a digit or "_" counts, "(" or "-" does not.
	if pred_char == "" or not text_utils.is_hotstring_word_char(pred_char)
		or not text_utils.is_hotstring_word_char(last_char) then
		return false
	end
	-- Minus any delimiter the user added: it ends a word, as on Windows.
	if Terminators.is_terminator(pred_char) or Terminators.is_terminator(last_char) then return false end
	-- The predecessor is the buffer's first character and its start is not known
	-- to be a word start: it may be the tail of an older word.
	if before_last == pred_char and _state.start_is_word_boundary == false then return false end

	local next_buffer = _state.buffer:sub(1, magic_offset - 1) .. last_char
	local boundary_before = _state.start_is_word_boundary
	-- The repeated scalar is derived from a secret whenever the text before the
	-- magic key is still inside the span a private expansion marked (nothing
	-- public typed since, or a Backspace inside it): it keeps the private
	-- classification, which also extends the mark so a further repeat stays private.
	local private_mark = _state.llm_private_mark
	local is_private = type(private_mark) == "string" and before ~= ""
		and private_mark:sub(1, #before) == before
	local replaced = M.perform_text_replacement(
		is_ignored and char_len or 0,
		function() return km_utils.emit_text(last_char) end,
		function()
			_state.buffer = next_buffer
			if _state.llm_context_text ~= nil then LlmContext.replace_tail(_state, char_len, last_char) end
		end,
		false, is_ignored, "hotstring", ConfigKeys.COMMAND.REPEAT_KEY, is_private)
	if replaced ~= true then return false end
	-- The repeat is an expansion of the magic key: an immediate Backspace erases
	-- the repeated character and, the magic key being an action, types nothing back.
	remember_undo(true, chars, last_char, nil, is_private, is_ignored ~= true, before, boundary_before)

	-- One typed character says nothing about a fault: it never reaches the log.
	Logger.debug(LOG, "Repeat feature: repeated the last character (content withheld).")
	return true
end

--- The modifiers held with a key, as the key press names them.
local function held_modifiers(flags)
	local held = {}
	for _, name in ipairs({ "cmd", "ctrl", "shift", "alt" }) do
		if flags ~= nil and flags[name] then held[#held + 1] = name end
	end
	return held
end

--- Sends a dictionary correction (dictionary/engine/dictionary_layer.lua) as an
--- autocorrection hotstring on the end-character path: the typed word is
--- erased, the correction typed, then the held-back end character replayed;
--- one Backspace right after it brings the typed word and the end character
--- back (M.undo_on_backspace), as for any literal hotstring.
--- @param correction table { word, output, erase, section } The layer's answer; its
---   section ([ledger] of _shared/dictionary/data/constants.toml) is the keystats variant.
--- @param chars string The end character typed, not on screen yet.
--- @param char_len number Its code points.
--- @param flags table|nil The modifiers held with it, for Return: Shift+Return stays Shift+Return.
--- @return boolean fired
function M.try_dictionary_correction(correction, chars, char_len, flags)
	if not require_state("try_dictionary_correction") then return false end
	local word = correction.word
	local sends = chars == "\r" or chars == "\n"
	-- The shortcut that sends (Cmd or Ctrl and Return) types nothing: the buffer ends with the word alone.
	local chord = sends and flags ~= nil and (flags.cmd or flags.ctrl) and true or false
	local buffer = _state.buffer .. (chord and chars or "")
	local start_byte = #buffer - #chars - #word + 1
	if start_byte < 1 or buffer:sub(start_byte) ~= word .. chars then
		Logger.error(LOG, "Dictionary correction refused: the buffer no longer ends with the corrected word.")
		return false
	end
	local injection = InjectionPlan.build({
		path = InjectionPlan.PATH_TERMINATOR, trigger_len = correction.erase, event_len = char_len,
		event_on_screen = false, nbsp_stripped = false, replacement = correction.output,
		terminator = chars, consume_terminator = false, final_result = false,
	})
	local buffer_before = buffer:sub(1, start_byte - 1)
	local boundary_before = _state.start_is_word_boundary
	local replayed = injection.tail
	if sends then injection.replay.mods = held_modifiers(flags) end
	local replacement_ok = M.perform_text_replacement(
		injection.erase,
		function()
			local c, s, logical, order_delay = km_utils.emit_text(injection.text)
			-- The replayed end character is part of this replacement's record, as
			-- on the hotstring end-character path (try_terminator_expand).
			if replayed then
				s = s .. replayed
				logical = logical .. replayed
				c = c + char_len
			end
			return c, s, logical, order_delay
		end,
		function()
			_state.buffer = buffer_before .. injection.buffer_suffix
			if _state.llm_context_text ~= nil then
				LlmContext.replace_tail(_state, correction.erase + char_len, injection.text .. (replayed or ""))
			end
		end,
		false, false, "hotstring", correction.section, false, injection.replay)
	if not replacement_ok then return false end
	if chord or chars == "\t" then
		-- What a shortcut leaves in the field is unknown, and Tab moves to another one: no Backspace takes it back.
		_state.undoable = nil
		if chars == "\t" then TypedWordOwner.empty(_state, "elsewhere", true) end
	else
		-- Return is not typed again with the word: it may send what the field holds.
		remember_undo(true, word, injection.text .. (replayed or ""), not sends and replayed or nil, false, true,
			buffer_before, boundary_before)
	end
	-- A correction of the word engine shared with the phones taken back keeps the word typed.
	if correction.words and _state.undoable then
		_state.undoable.on_undone = function() require("dictionary.engine.dictionary_layer").undone(word) end
	end
	Logger.debug(LOG, "Dictionary correction: '%s' → '%s'.", word, injection.text)
	return true
end

--- Lets the character typed right after the space of a magic-key expansion decide
--- it (hotstrings/engine/matcher/magic_key_space.lua).
--- @param chars string The character, the end of the buffer.
--- @return boolean consumed
function M.decide_magic_key_space(chars)
	if not require_state("decide_magic_key_space") then return false end
	return MagicKeySpace.typed(_state, M.perform_text_replacement, chars)
end

--- Types the result of the sum the held-back « = » ends, after it
--- (hotstrings/engine/matcher/typed_sums.lua).
--- @param chars string The character, the end of the buffer.
--- @return boolean consumed
function M.type_sum(chars)
	if not require_state("type_sum") then return false end
	return TypedSums.typed(_state, { replace = M.perform_text_replacement, remember_undo = remember_undo }, chars)
end

--- Sends a typographic edit (hotstrings/engine/dynamic/typography/typography_output.lua)
--- as an immediate hotstring; the key typed is held back, not yet on screen.
--- @param edit table { erase, insert, undoable, opens_word }: the layer's answer.
--- @param chars string The character typed, the end of `edit.erase` and of the buffer.
--- @return boolean fired
function M.apply_typography(edit, chars)
	if not require_state("apply_typography") then return false end
	return require("hotstrings.engine.dynamic.typography.typography_output").send(_state,
		{ replace = M.perform_text_replacement, remember_undo = remember_undo }, edit, chars)
end

--- Types an accepted dictionary completion: the missing letters when the
--- typed prefix is kept, else the whole word over the prefix (`evene` →
--- `événements`). Refused when the buffer changed since it was shown.
--- @param completion table { output, erase, suffix, section } The layer's answer.
--- @param shown_buffer string The buffer it was computed for.
--- @return boolean applied
function M.apply_dictionary_completion(completion, shown_buffer)
	if not require_state("apply_dictionary_completion") then return false end
	if _state.buffer ~= shown_buffer then
		Logger.warn(LOG, "Dictionary completion refused: the text changed since it was shown.")
		return false
	end
	local deletes, text = 0, completion.suffix
	if text == nil then deletes, text = completion.erase, completion.output end
	local next_buffer, splice_error = text_utils.replace_utf8_tail(_state.buffer, deletes, text)
	if next_buffer == nil then
		Logger.error(LOG, "Dictionary completion refused: %s.", tostring(splice_error))
		return false
	end
	local applied = M.perform_text_replacement(deletes,
		function() return km_utils.emit_text(text) end,
		function()
			_state.buffer = next_buffer
			if _state.llm_context_text ~= nil then LlmContext.replace_tail(_state, deletes, text) end
		end,
		false, false, "hotstring", completion.section, false)
	if applied ~= true then return false end
	Logger.debug(LOG, "Dictionary completion: typed '%s' (%d deletion(s)).", text, deletes)
	return true
end





-- =============================
-- =============================
-- ======= 4/ Module API =======
-- =============================
-- =============================

--- Whether a try_*_expand reason is a mask: an entry that changes nothing, or
--- that waits for the next key, won with no edit, so no lower candidate of the
--- keystroke may fire.
--- @param reason string|nil The second value of try_auto_expand/try_terminator_expand.
--- @return boolean
function M.is_mask_reason(reason)
	return reason == "noop" or reason == "noop_final" or reason == "waiting"
end

--- Runs the typed character's arbitration over both paths, with the buffer
--- already ending in `chars`: the auto winner (a mask included) is found
--- first, the end-character candidates that outrank it (strictly longer, or of
--- equal length and strictly higher priority, HotstringCore.end_beats_auto)
--- are tried, then the auto path, then every end-character candidate when the
--- auto path declined after all. The same order as Windows `HSE_FindMatchAtEnd`
--- and the shared engine's select_match.
--- @param chars string The typed character(s).
--- @param char_len number Codepoint count of `chars`.
--- @param is_ignored boolean True when the window suppresses LLM/tooltip.
--- @param delay_gate function|nil Asked of a winner; false refuses it as expired.
--- @return boolean fired True when an expansion committed.
--- @return string|nil reason A mask reason, or "expired", when the winner stopped the scan.
--- @param covering number The codepoints up to the caret that a winner must cover.
local function arbitrate(chars, char_len, is_ignored, delay_gate, covering)
	local buffer = _state.buffer
	local chars_is_terminator = _registry.is_terminator(chars)
	local ok_tail, tail_off = pcall(utf8.offset, chars, -1)
	local tail_chars = (ok_tail and tail_off) and chars:sub(tail_off) or chars
	local auto_bucket = _registry.mappings_for_tail(tail_chars, buffer)

	--- Runs the end-char path over the candidates that outrank `auto_winner`.
	--- @param auto_winner table|nil Every candidate is tried when nil.
	--- @return boolean fired
	--- @return string|nil reason
	local function run_end_char_checks(auto_winner)
		if not chars_is_terminator then return false end
		local before_end = #buffer - #chars
		if before_end <= 0 then return false end
		local prev_sub, spacing = buffer:sub(1, before_end), 0
		-- A separately typed French spacing character belongs to the delimiter,
		-- not to the trigger whose final scalar chooses the registry bucket.
		if chars == ":" or chars == ";" then
			if prev_sub:sub(-#NNBSP) == NNBSP then
				prev_sub, spacing = prev_sub:sub(1, -#NNBSP - 1), 1
			elseif prev_sub:sub(-#NBSP) == NBSP then
				prev_sub, spacing = prev_sub:sub(1, -#NBSP - 1), 1
			end
		end
		local ok_poff, poff = pcall(utf8.offset, prev_sub, -1)
		-- Malformed UTF-8 in the buffer tail is non-fatal: skip terminator expansion
		-- for this keystroke rather than propagating a pcall error up the hot path.
		if not (ok_poff and poff) then return false end
		local term_bucket = _registry.mappings_for_tail(prev_sub:sub(poff), prev_sub)
		if not term_bucket then return false end
		for _, m in ipairs(term_bucket) do
			if not m.auto and mapping_group_active(m) and m.tlen + char_len + spacing >= covering
				and (not auto_winner or HotstringCore.end_beats_auto(m, auto_winner)) then
				local fired, reason = M.try_terminator_expand(m, chars, char_len, is_ignored, nil, delay_gate)
				if fired then return true end
				-- A mask or an expired winner stops the lower candidates.
				if M.is_mask_reason(reason) or reason == "expired" then return false, reason end
			end
		end
		return false
	end

	-- The auto winner is needed BEFORE the end-char loop runs, and would_fire is
	-- the pure predicate that answers it without emitting anything. Skipped
	-- unless the typed character is a terminator: with no end-char competition
	-- there is nothing to arbitrate on the hot path.
	local auto_winner = nil
	if chars_is_terminator and auto_bucket then
		for _, m in ipairs(auto_bucket) do
			if m.auto and mapping_group_active(m) and m.tlen >= covering then
				local eff_plain, _, _, is_noop = M.would_fire(m, buffer)
				if eff_plain or is_noop then
					auto_winner = m
					break
				end
			end
		end
	end

	local end_fired, end_reason = run_end_char_checks(auto_winner)
	if end_fired then return true end
	if M.is_mask_reason(end_reason) then return false, end_reason end

	local expired = end_reason == "expired"
	if auto_bucket and not expired then
		for _, m in ipairs(auto_bucket) do
			if m.auto and mapping_group_active(m) and m.tlen >= covering then
				local fired, reason = M.try_auto_expand(m, char_len, is_ignored, nil, delay_gate)
				if fired then return true end
				if M.is_mask_reason(reason) then return false, reason end
				-- An expired winner fires nothing else.
				if reason == "expired" then expired = true; break end
			end
		end
	end

	-- The auto path declined after all (held back by a final end-character
	-- entry, say), so the end-char candidates it out-ranked are back in play.
	if not expired and auto_winner then
		local fired, reason = run_end_char_checks(nil)
		if fired then return true end
		if M.is_mask_reason(reason) then return false, reason end
		if reason == "expired" then expired = true end
	end
	return false, expired and "expired" or nil
end

--- Runs an arbitration on the letters under a shorter hotstring's text.
--- @param record table LongerOver.follow's.
--- @param chars string The typed key.
--- @param run function() → fired, reason, as arbitrate.
--- @return boolean fired
local function on_letters(record, chars, char_len, is_ignored, run)
	local buffer, boundary, claimed = _state.buffer, _state.start_is_word_boundary, _state.final_noop_buffer
	_state.buffer, _state.start_is_word_boundary, _state.final_noop_buffer = record.text, record.boundary, nil
	_over, _over_chars = record, chars
	local ran, fired, reason = pcall(run)
	if ran and not fired and M.is_mask_reason(reason) then
		-- A word to protect: its letters come back as they were typed.
		local first = record.stable + 1
		_state.longer_over = nil
		fired = M.perform_text_replacement(LongerOver.reach(record, first, chars) + (is_ignored and char_len or 0),
			function() return km_utils.emit_text(record.text:sub(first)) end,
			function() LlmContext.reset(_state) end, false, is_ignored, "hotstring", nil, false) == true
	end
	_over, _over_chars = nil, nil
	if ran and fired then return true end
	_state.buffer, _state.start_is_word_boundary, _state.final_noop_buffer = buffer, boundary, claimed
	if not ran then error(fired, 0) end
	return false
end

--- Tries the longer hotstrings that a shorter one had covered, on the letters as
--- they were typed.
--- @return boolean fired
local function expand_over(chars, char_len, is_ignored, delay_gate)
	local record = LongerOver.follow(_state, chars, char_len)
	if not record then return false end
	if on_letters(record, chars, char_len, is_ignored, function()
		return arbitrate(chars, char_len, is_ignored, delay_gate, record.covered)
	end) then return true end
	LongerOver.drop_when_impossible(_state)
	return false
end

--- Fires the hotstring that waited, once the key typed rules every longer one out:
--- all it covers and what was typed since is its trigger, and what is typed back
--- follows its output.
--- @param waiting table LongerOver.follow_waiting's.
--- @param chars string The typed key.
--- @return boolean fired
--- @return string|nil reason
local function fire_waiting(waiting, chars, char_len, is_ignored)
	local m, after = waiting.mapping, waiting.back .. waiting.keys
	if m.template then
		return fire_template(m, {
			path = InjectionPlan.PATH_TERMINATOR, trigger_len = waiting.covered - char_len, event_len = char_len,
			is_ignored = is_ignored, event_text = chars, terminator = after, consume_term = false,
		})
	end
	-- A trigger kept as typed is followed by its keys already.
	if m.action and m.erase_trigger == false then after = "" end
	local typed = _state.buffer:sub(utf8.offset(_state.buffer, -waiting.covered))
	return M.try_auto_expand(setmetatable({
		trigger = typed, trigger_bytes = #typed, tlen = waiting.covered, match_mode = "exact", is_word = false,
		auto = true, plain_repl = waiting.plain .. after, waited = m,
		repl = (m.plain_repl == m.repl and waiting.plain or m.repl) .. after:gsub("[{}]", { ["{"] = "{{}", ["}"] = "{}}" }),
	}, { __index = m }), char_len, is_ignored)
end

--- Decides on a hotstring that waited, once the key typed fired nothing.
--- @param waiting table|nil
--- @return boolean fired
--- @return string|nil reason
local function settle_waiting(waiting, reason, chars, char_len, is_ignored)
	if not waiting or M.is_mask_reason(reason) then return false, reason end
	if LongerOver.waits_on(_state, waiting) then return false, "waiting" end
	return fire_waiting(waiting, chars, char_len, is_ignored)
end

--- Runs the magic key, already at the end of the buffer: the action the preview
--- shows, resolved by the same function.
--- @param chars string The key as typed.
--- @param char_len number Its codepoints.
--- @param allowed function The delay gate of the literal autos.
--- @return boolean fired
--- @return boolean masked An entry that changes nothing won.
function M.expand_magic(chars, char_len, allowed)
	if not require_state("expand_magic") then return false, false end
	local magic = _state.magic_key
	local resolution = M.resolve_magic_action(_state.buffer:sub(1, #_state.buffer - #chars), allowed, chars)
	local record = LongerOver.follow(_state, chars, char_len)
	local waiting = LongerOver.follow_waiting(_state, chars, char_len)
	local function attempt(action)
		if action.kind == "autocorrect" then
			return M.try_terminator_expand(action.mapping, chars, char_len, false, true)
		end
		-- The explicit buffer spells the key as the trigger does; the shared one
		-- keeps the physical character for the fallbacks.
		return M.try_auto_expand(action.mapping, text_utils.utf8_len(magic), false,
			_state.buffer:sub(1, #_state.buffer - #chars) .. magic)
	end
	if record and resolution and resolution.over then
		local action = resolution.attempts[1]
		if on_letters(record, chars, char_len, false, function() return attempt(action) end) then return true, false end
		resolution = nil
	end
	LongerOver.drop_when_impossible(_state)
	for _, action in ipairs(resolution and resolution.attempts or {}) do
		if not waiting or action.covers >= waiting.covered then
			local fired, reason = attempt(action)
			if fired then return true, false end
			-- A mask wins without an edit, and masks the repeat fallback.
			if action.is_noop or M.is_mask_reason(reason) then return false, true end
		end
	end
	local fired, reason = settle_waiting(waiting, nil, chars, char_len, false)
	return fired, M.is_mask_reason(reason)
end

--- Runs the typed character: a longer hotstring over a shorter one first, then
--- arbitrate(), whose parameters and results it has.
function M.expand_typed(chars, char_len, is_ignored, delay_gate)
	if not require_state("expand_typed") then return false end
	local waiting = LongerOver.follow_waiting(_state, chars, char_len)
	if expand_over(chars, char_len, is_ignored, delay_gate) then return true end
	local fired, reason = arbitrate(chars, char_len, is_ignored, delay_gate, waiting and waiting.covered or 0)
	if fired then return true end
	return settle_waiting(waiting, reason, chars, char_len, is_ignored)
end

--- Convenience entry point for testing and simple integration: appends `chars`
--- to the buffer and runs the arbitration the live eventtap runs for a typed
--- character (M.expand_typed), without the delay gate.
---
--- Used by the E2E virtual-keyboard harness (tests/e2e/run_e2e.lua).
---
--- @param chars string The last typed character(s) (potential terminator).
--- @param is_ignored boolean|nil Optional — defaults to false.
--- @return boolean True when any expansion fired.
function M.try_expand(chars, is_ignored)
	if not require_state("try_expand") then return false end
	is_ignored = is_ignored == true

	local char_len = 1  -- ASCII fallback; accurate enough for the E2E corpus
	local ok_len, n = pcall(function()
		local text_u = require("core.text.engine.utils")
		return text_u.utf8_len(chars)
	end)
	if ok_len and type(n) == "number" and n > 0 then char_len = n end

	_state.buffer = _state.buffer .. chars
	return M.expand_typed(chars, char_len, is_ignored) == true
end


--- Injects the shared dependencies from keymap/init.lua.
--- Must be called exactly once before any expansion function.
--- @param core_state table The shared CoreState object.
--- @param registry_mod table The registry module.
--- @param llm_mod table The LLM bridge module.
--- @return boolean committed True only when every dependency is ready.
function M.init(core_state, registry_mod, llm_mod)
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table.")
		return false
	end
	if type(registry_mod) ~= "table" then
		Logger.error(LOG, "M.init(): registry_mod must be a table.")
		return false
	end
	if type(llm_mod) ~= "table" then
		Logger.error(LOG, "M.init(): llm_mod must be a table.")
		return false
	end

	if _state then
		if _state == core_state and _registry == registry_mod and _llm == llm_mod then
			Logger.warn(LOG, "M.init() called more than once with the active dependencies — ignoring duplicate call.")
			return true
		end
		Logger.error(LOG, "M.init(): different dependencies are already active — replacement refused.")
		return false
	end

	Logger.start(LOG, "Initializing expander…")
	-- The replay gate reads the same synthetic-echo counters the expander writes,
	-- so it is handed the identical state object before this module publishes any
	-- of its own dependencies.
	if TerminatorReplay.init(core_state) ~= true then
		Logger.error(LOG, "M.init(): terminator replay dependency initialization refused.")
		return false
	end
	_state    = core_state
	_registry = registry_mod
	_llm      = llm_mod
	_magic    = {
		state = core_state, registry = registry_mod, group_active = mapping_group_active,
		terminator_match = resolve_terminator_match,
		would_fire = function(mapping, buffer) return M.would_fire(mapping, buffer) end,
	}
	Logger.success(LOG, "Expander initialized.")
	return true
end

return M
