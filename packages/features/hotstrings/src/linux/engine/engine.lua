--- hotstrings/engine/engine.lua

--- ==============================================================================
--- MODULE: Hotstring Engine (Linux — thin re-export)
--- DESCRIPTION:
--- Re-exports the canonical pure-Lua hotstring engine from the shared library
--- at common/hotstrings/engine/matcher/. Placing the canonical implementation in
--- common/ lets every Lua-based driver (Hammerspoon, Linux, future drivers)
--- share a single source of truth for the matching algorithm.
---
--- All matching logic, tail-char bucketing, longest-match-first sorting, word
--- boundary enforcement, and the Logger shim live in the shared module. This
--- file is intentionally minimal — it adjusts the Lua search path, counts and
--- times each on_char call (infra/perf_counters), and
--- delegates to the canonical implementation.
--- ==============================================================================

-- Resolve the path to common/ relative to this file's location so the
-- engine can be required without the caller needing to configure LUA_PATH.
-- __FILE__ is not available in standard Lua; we use a debug trick that works
-- in both LuaJIT and Lua 5.4 (which both support debug.getinfo).
local _this_file = debug.getinfo(1, "S").source:gsub("^@", "")
-- Navigate: …/linux/hotstrings/engine/ → …/linux/ → …/common/
--
-- _linux_root already IS the driver root — the pattern above strips
-- hotstrings/engine/ — so common is ONE level up, not two. This read "../../"
-- and resolved outside the tree entirely, so the shared engine was never added
-- to package.path from here; whatever else had already put it there was
-- carrying this module. It runs before package.path is set, which is why it
-- resolves by hand rather than through lib.paths: requiring the resolver here
-- would need the very path it is computing. {tools.test}/
-- test-linux-shared-path-resolver.cjs asserts this depth instead.
-- A backslash is a Linux filename byte, and the shared path owner is not yet
-- reachable: split at slashes alone.
local _linux_root = _this_file:match("^(.*/)hotstrings/engine/")
-- The sibling tree under its checkout name, else under its package name when
-- only that one exists (core/fs/engine/common_folder.lua: the driver tree that
-- holds this file is on package.path already, the shared tree not yet).
local _shared_lua = nil
if _linux_root then
	local CommonFolder = require("core.fs.engine.common_folder")
	local function holds_tree(tree)
		local probe = io.open(tree .. "/core/lifecycle/engine/entry_guard.lua", "rb")
		if probe then probe:close() end
		return probe ~= nil
	end
	local checkout = _linux_root .. "../" .. CommonFolder.CHECKOUT
	local packaged = _linux_root .. "../" .. CommonFolder.PACKAGE
	_shared_lua = (holds_tree(checkout) or not holds_tree(packaged)) and checkout or packaged
end

if _shared_lua then
	-- Prepend to package.path only when the entry is not already present.
	local entry = _shared_lua .. "/?.lua"
	if not package.loaded["core.lifecycle.engine.literal_module_loader"] and not package.path:find(entry, 1, true) then
		package.path = entry .. ";" .. package.path
	end
end

-- Delegate to the shared implementation; the only addition is the permanent
-- match counter and (at DEBUG) timing span, kept here so the shared engine,
-- which the other drivers load, carries no Linux-only instrumentation.
local Shared = require("hotstrings.engine.matcher")
local Perf = require("core.logger.engine.perf_counters")
local TypedWord = require("hotstrings.engine.catalogue.typed_word")
local TypographyLayer = require("hotstrings.engine.dynamic.typography.layer")

local M = setmetatable({}, { __index = Shared })

--- Creates a shared engine whose on_char is counted and timed, and whose edits
--- an attached AI typing context mirrors.
--- @return table engine
function M.new(...)
	local engine = Shared.new(...)
	local shared_on_char = engine.on_char
	local shared_backspace = engine.backspace
	local shared_apply_expansion = engine.apply_expansion
	local shared_reset = engine.reset
	local shared_restore = engine.restore
	local shared_reset_after_pause = engine.reset_after_pause
	-- The AI typing context (ai/engine/api/context.lua), nil on an engine whose
	-- owner has none: the hotstring matcher itself never depends on it.
	local ai_context = nil
	-- The buffer text, as of the last private expansion the matcher kept, that
	-- descends from a secret. Nothing here is ever logged; nil once the buffer is
	-- dropped. Typing after it leaves it a prefix of nothing newer.
	local private_ancestry = nil

	-- The last word typed, kept when the buffer empties (typed_word.lua), nil on
	-- an engine whose owner proposes none; and whether the buffer holds text of
	-- a field nobody could classify, or of an application whose typing is not kept.
	local typed_word = nil
	local withheld = false
	-- When the buffer's last character was typed.
	local last_typed_ms = nil
	-- What reset_after_pause() tells the reset it runs: the caret has not moved.
	local pausing = false

	--- What the last word may be read from: the buffer without its private part.
	--- @return string text
	--- @return boolean cut Whether something left out touches its start.
	local function public_text()
		if withheld then return "", true end
		return TypedWord.public_part(engine:current_buffer(), private_ancestry, false)
	end

	--- Whether text derived from the buffer once `erased` trailing codepoints are
	--- removed descends from a private expansion the matcher kept: a character
	--- repeated out of it is a secret-derived scalar and keeps that classification.
	--- @param erased integer Trailing codepoints the caller is about to erase.
	--- @return boolean
	function engine:derives_from_private(erased)
		if private_ancestry == nil then return false end
		local cps = {}
		for cp in self:current_buffer():gmatch("[%z\1-\127\194-\244][\128-\191]*") do cps[#cps + 1] = cp end
		local keep = #cps - (tonumber(erased) or 0)
		if keep < 1 then return false end
		local before = table.concat(cps, "", 1, keep)
		return private_ancestry:sub(1, #before) == before
	end

	--- Attaches the observer that mirrors this engine's edits for the AI.
	--- @param context table typed(), backspaced(), replaced(), reset(), navigated(), text().
	function engine:attach_ai_context(context)
		if ai_context ~= nil then error("an AI context is already attached to this engine", 2) end
		if type(context) ~= "table" then error("the AI context must be a table", 2) end
		ai_context = context
	end

	--- The attached AI typing context.
	--- @return table|nil context
	function engine:ai_context() return ai_context end

	function engine:on_char(ch, opts)
		local started = Perf.clock()
		local result = shared_on_char(self, ch, opts)
		last_typed_ms = opts and opts.typed_at_ms
		Perf.span("hotstring.match", started)
		if result then Perf.count("hotstring.matches") end
		-- Every character is typed text, a match included: the expansion that
		-- replaces it is reported once the driver commits it (apply_expansion).
		if ai_context and type(ch) == "string" and ch ~= "" then ai_context:typed(ch) end
		return result
	end

	function engine:backspace()
		if typed_word and self:buffer_length() == 0 then typed_word:backspace() end
		shared_backspace(self)
		if ai_context then ai_context:backspaced() end
	end

	function engine:apply_expansion(result)
		shared_apply_expansion(self, result)
		if type(result) == "table" and result.is_private then private_ancestry = self:current_buffer() end
		if ai_context and type(result) == "table" then
			-- The text the application now holds in place of the erased trigger,
			-- the replayed terminator included (the shared engine's own rule).
			local produced = (result.replacement or "")
				.. ((result.end_char and not result.consume_terminator) and (result.terminator or "") or "")
			ai_context:replaced(tonumber(result.backspace_count) or 0, produced, result.is_private)
		end
	end

	--- Clears the word buffer. The AI context follows it (the field is no longer
	--- described) unless the caller says what the reset means for the AI.
	--- @param at_boundary boolean|nil As for the shared engine.
	--- @param at_line_start boolean|nil As for the shared engine.
	--- @param ai_effect string|nil "keep" when the AI context is not affected (an
	---   expansion already mirrored by apply_expansion or replaced(), an accepted
	---   prediction), "navigation" when the reset is a caret move the AI context
	---   treats by `llm.generation.reset_on_nav`; omitted forgets it.
	--- @param caret string|nil What the reset means for the last word typed: "here",
	---   "elsewhere" or "unsure" (the default) as for typed_word.lua, "word_deleted"
	---   for Ctrl+Backspace, "gone" when the buffer no longer reads what is on screen.
	---   Only "here" leaves the typography rules the text that precedes the caret.
	function engine:reset(at_boundary, at_line_start, ai_effect, caret)
		caret = caret or (pausing and "here") or "unsure"
		if caret ~= "here" then TypographyLayer.forget() end
		if typed_word then
			if caret == "gone" then
				typed_word:leave("", true, "unsure", nil)
			else
				local text, cut = public_text()
				if caret == "word_deleted" then typed_word:delete_word(text, cut, last_typed_ms)
				else typed_word:leave(text, cut, caret, last_typed_ms) end
			end
		end
		shared_reset(self, at_boundary, at_line_start)
		private_ancestry, withheld = nil, false
		if not ai_context then return end
		if ai_effect == "navigation" then
			ai_context:navigated()
		elseif ai_effect ~= "keep" then
			ai_context:reset()
		end
	end

	-- The shared reset_after_pause() resets through engine.reset, so a pause
	-- forgets the AI context too, as it does on macOS.
	function engine:reset_after_pause()
		pausing = true
		local reset = shared_reset_after_pause(self)
		pausing = false
		return reset
	end

	--- Empties the buffer after text the driver typed outside the matcher (a
	--- dynamic hotstring, an accepted prediction): the last word is read from it.
	--- The AI context is told apart (replaced()).
	--- @param deletes integer Codepoints erased.
	--- @param text string What the application received instead.
	--- @param is_private boolean|nil True when the text is a secret.
	function engine:reset_after_text(deletes, text, is_private)
		shared_apply_expansion(self, { backspace_count = deletes, replacement = text })
		if is_private then private_ancestry = self:current_buffer() end
		self:reset(nil, nil, "keep", "here")
	end

	--- Attaches the memory of the last word typed.
	--- @param memory table typed_word.lua's.
	function engine:attach_typed_word(memory)
		if typed_word ~= nil then error("a typed-word memory is already attached to this engine", 2) end
		if type(memory) ~= "table" then error("the typed-word memory must be a table", 2) end
		typed_word = memory
	end

	--- The last word typed, as it reads on screen.
	--- @return string|nil word
	function engine:typed_word()
		if not typed_word then return nil end
		local text, cut = public_text()
		return typed_word:find(text, cut, last_typed_ms)
	end

	--- Leaves the text of the buffer out of the last word typed, until it empties.
	function engine:withhold_typed_word() withheld = true end

	--- Forgets the last word typed: the session locks or sleeps.
	function engine.forget_typed_word()
		if typed_word then typed_word:forget() end
	end

	--- Gives the word buffer the text a Backspace undo typed back (the shared
	--- engine's restore). The AI context no longer describes the field, as after
	--- a reset; nothing restored descends from a private expansion the matcher kept.
	--- @param text string What the buffer holds from its start to the caret.
	--- @param at_boundary boolean As for the shared engine.
	--- @param typed_at_ms number|false As for the shared engine.
	function engine:restore(text, at_boundary, typed_at_ms)
		shared_restore(self, text, at_boundary, typed_at_ms)
		last_typed_ms = typed_at_ms
		if typed_word then typed_word:restored() end
		private_ancestry = nil
		if ai_context then ai_context:reset() end
	end

	--- Reports text the driver produced outside the matcher's own expansions (a
	--- dynamic hotstring) to the AI context: `deletes` codepoints of the field
	--- became `text`.
	--- @param deletes integer Codepoints erased.
	--- @param text string What the application received instead.
	--- @param is_private boolean|nil True when the text is a secret.
	function engine:replaced(deletes, text, is_private)
		if ai_context then ai_context:replaced(deletes, text, is_private) end
	end

	--- Forgets the AI context alone, for an edit the word buffer already handles
	--- on its own terms (a paste, a cut, an undo).
	function engine:forget_ai_context()
		if ai_context then ai_context:reset() end
	end

	--- Reports a navigation key, a click or a shortcut that leaves the word buffer
	--- alone to the AI context, whatever the hotstring word-reset options decide.
	function engine:navigated()
		self:forget_hand_typed()
		TypographyLayer.forget()
		if ai_context then ai_context:navigated() end
	end

	return engine
end

return M
