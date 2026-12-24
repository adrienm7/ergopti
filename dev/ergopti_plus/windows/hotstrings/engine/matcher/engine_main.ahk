; hotstrings/engine/matcher/engine_main.ahk

; ==============================================================================
; MODULE: Hotstring Engine
; DESCRIPTION:
; Custom hotstring engine that replaces AHK's built-in Hotstring() for
; ErgoptiPlus's hotstrings. The native engine maintains its own opaque buffer
; and resets it on every Backspace / arrow / Home / End / etc., which makes
; it impossible to express the rule the user actually wants:
;
;     « Backspace and navigation keys preserve the current word context.
;       Only true separators (space, punctuation, Enter, Tab) introduce a
;       new word. »
;
; This rewrite owns the buffer end-to-end so the prefix watcher tooltip and
; the trigger matching share one source of truth — they cannot diverge by
; construction.
;
; FEATURES & RATIONALE:
; 1. Single source of truth — HSE_Buffer + HSE_StartIsWordBoundary describe
;    « what is to the left of the cursor, plus whether that left side starts
;    on a word boundary ». The prefix watcher reads the same buffer for its
;    tooltip preview; the dispatch loop reads it to decide whether a trigger
;    fires. Tooltip and behaviour cannot disagree.
; 2. Word-boundary semantics chosen for typing comfort:
;      - Printable char appends to buffer; if it is a word terminator the
;        buffer is reset and the « before-the-cursor was a terminator » flag
;        is set true (because the just-typed terminator now sits there).
;      - Backspace decrements the buffer (one char off the right end).
;        The one that erases its last typed char puts the caret back at a
;        word start. When the buffer is already empty, it instead sets the
;        boundary flag to false because we just deleted into unknown
;        territory, unless the buffer started an empty terminal prompt.
;      - Ctrl+Backspace deletes the previous word: the next char starts one.
;      - Arrows / Home / End / PgUp / PgDn / Insert / Delete / Escape /
;        mouse click / disruptive Ctrl combos (X / V / Z / Y) reset the
;        buffer and set the boundary flag to false (cursor moved or context
;        rewritten — we cannot know whether the new cursor position is at a
;        word boundary).
;      - Ctrl+A is a special case: it replaces the entire selection with the
;        next typed char, so the new context starts at a word boundary, in
;        an empty field (as Ctrl+L in a browser's address bar).
; 3. O(1) match lookup keyed by trigger's last char. Each keystroke only
;    scans the bucket of triggers that end with the just-typed char (or the
;    just-typed end character).
; 4. Pure-function core. HSE_FeedChar / HSE_FeedBackspace / HSE_FeedReset /
;    HSE_FindMatchAtEnd / HSE_ApplyExpansion all operate on the module
;    globals without touching the OS — exhaustively testable from the unit
;    suite. The InputHook + SendEvent wiring lives at the edges and is
;    layered on top in a later phase.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\personal_file_descriptors.ahk
#Include %A_LineFile%\..\..\expander\typed_word.ahk





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

; Maximum buffer length. Anything older than the longest registered trigger
; is irrelevant for matching; we cap so memory and lookup cost stay bounded.
; Mirrors the shared cap _shared/hotstrings/engine/matcher/init.lua BUFFER_MAX_CHARS
; (256) and the prefix watcher's _MAX_BUFFER_LEN; pinned equal by
; tools/test/test-hotstring-buffer-cap-parity.cjs.
global HSE_MAX_BUFFER_LEN := 256

; Word terminators: characters whose typing ends the current word and
; resets the buffer. The newline characters cover SendInput-injected
; replacements that terminate with `r`n (rare but possible).
; This is the starting value only: core/lifecycle/engine/boot.ahk replaces it with
; the user's delimiters. It holds what the shared catalogue ships enabled
; (Terminators.spec.js), minus the magic key, whose character is only known once
; the catalogue is loaded. It listed both apostrophes, which ship disabled, so the
; unit suite, which never runs boot.ahk, tested a set no user starts with. An ASCII
; apostrophe opens a word anyway, being no word character: "l'ia" needs no entry.
; {tools}/test/test-hotstring-quote-word-boundaries-single-source.cjs pins the set.
global HSE_WORD_TERMINATORS := " `t`r`n.,;:?!"

; Characters that OPEN a word without TERMINATING a trigger. Declared HERE,
; next to the terminator set, because the matcher gate needs it at auto-execute
; time — ../catalogue/io.ahk loads later, so a reference to a constant defined
; there would be unassigned at boot and kill the driver outright.
; The double quotes, the French opening guillemet and the two no-break spaces
; French typography puts after it, so "« coeur" is corrected; then the curly single
; quotes, the typographic apostrophe among them ("l’ia" as "l'ia"), and the opening
; quotes of the other languages, » and › among them (Danish and German). The Lua drivers hold the same set
; (HOTSTRING_QUOTE_WORD_BOUNDARIES in utils_core.lua).
global HOTSTRINGS_QUOTE_WORD_BOUNDARIES := Chr(0x22) . Chr(0x201C) . Chr(0x201D) . Chr(0xAB) . Chr(0xA0) . Chr(0x202F) . Chr(0x2018) . Chr(0x2019) . Chr(0x201A) . Chr(0x201E) . Chr(0x2039) . Chr(0x300C) . Chr(0x300E) . Chr(0xBB) . Chr(0x203A)

; Set to true during live registry rebuilds (RebuildHotstringsLive) to prevent
; the OnChar reader from accessing a cleared or partially repopulated index.
; Prevents Map-access crashes and incorrect partial matching (hse-registry-torn-read-vs-onmessage).
global HSE_RebuildInProgress := false

; Subset of HSE_WORD_TERMINATORS whose chars are consumed (not re-injected) after
; an expansion fires. Empty by default — the user opts specific custom delimiters
; into consume mode via the word-delimiter menu. Only characters also present in
; HSE_WORD_TERMINATORS have any effect here.
global HSE_CONSUMED_DELIMITERS := ""

; Default collision priority by hotstring SOURCE (see Spec.Priority). Higher wins,
; even against a longer trigger (_HSE_Beats). The cascade is individual > section >
; file > these source defaults, so a user can always override. Bundled "common"
; hotstrings sit lowest, third-party "package" (extension TOML) in the middle, and
; the user's own "personal" hotstrings highest — so personal beats a package beats
; a common trigger without any manual tuning.
; SINGLE SOURCE OF TRUTH: _shared/hotstrings/data/catalogue/priority.json. These literals are
; held identical to it (and to the macOS PRIORITY_* in registry.lua) by the gate
; tools/test/test-priority-parity.cjs — change the JSON and all three together.
global HSE_PRIORITY_COMMON   := 10
global HSE_PRIORITY_PACKAGE  := 30
global HSE_PRIORITY_PERSONAL := 50

; Source-default priority for a category — the final fallback in the cascade when
; no override is set at the individual, section or file level. Personal beats
; "ext." packages, which beat bundled common categories.
_HSE_SourcePriority(CategoryName) {
		global HSE_PRIORITY_COMMON, HSE_PRIORITY_PACKAGE, HSE_PRIORITY_PERSONAL
		Cat := StrLower(CategoryName)
		if (Cat == "personal")
				return HSE_PRIORITY_PERSONAL
		if PersonalFileComponents(CategoryName)
				return HSE_PRIORITY_PACKAGE
		if (SubStr(Cat, 1, 4) == "ext." || SubStr(Cat, 1, 4) == "ext:")
				return HSE_PRIORITY_PACKAGE
		return HSE_PRIORITY_COMMON
}





; ========================
; ========================
; ======= 2/ State =======
; ========================
; ========================

; The user-typed buffer to the left of the cursor. Mirrors the visible
; screen content as best we can observe — updated by HSE_FeedChar (append),
; HSE_FeedBackspace (chop one char), HSE_FeedReset (clear), and
; HSE_ApplyExpansion (replace trigger suffix by replacement).
global HSE_Buffer := ""
; The buffer text as of the last nonfinal PRIVATE expansion the matcher kept
; (a programmable user-code output is one). A later repeat that derives its
; scalar from a prefix of it inherits the private classification; every buffer
; reset drops it. Never logged, never persisted.
global HSE_PrivateAncestry := ""
global HSE_FinalNoOpPending := false
global HSE_FinalNoOpFound := false

; True when the character immediately to the left of HSE_Buffer is known to
; be a word terminator (or there is no character at all — start of input).
; Flipped to false whenever the cursor moves into an unknown context.
; Used by the word-boundary check when a trigger sits flush at the start of
; the buffer (BeforeLen == 0) — without this flag we could not distinguish
; « fresh document » from « cursor moved mid-word and buffer was reset ».
global HSE_StartIsWordBoundary := true

; True when the left edge of HSE_Buffer is known to be the start of an empty
; input line, so a Backspace that finds the buffer empty deletes nothing and
; the word start stands. Only a bare Enter in a terminal publishes it: the shell
; or TUI prompt that follows is empty and its line editor ignores a Backspace
; at its start. Meaningful only while HSE_StartIsWordBoundary is true; every
; other reset clears it. Without it, one Backspace too many after « c★ » in an
; empty Claude Code prompt made the next « C » a mid-word letter and its
; word-start hotstring stayed silent (typing ledger of 2026-10-21).
global HSE_StartIsLineStart := false

; Map(LastChar -> Array of HSE_Trigger objects). Each entry owns the
; trigger string, the callback, and parsed flags (case-sensitive, in-word
; allowed). Indexed by the trigger's last char so HSE_FindMatchAtEnd only
; scans the relevant subset on every keystroke. Case-insensitive triggers
; are bucketed under their lowercase last char; case-sensitive ones under
; the literal last char.
global HSE_RegistryByLastChar := Map()

; Map(GroupName -> Array of Spec objects). Parallel index by group name
; so HSE_EnableGroup / HSE_DisableGroup can atomically splice their specs
; back into or out of HSE_RegistryByLastChar without re-running HSE_Register.
global HSE_RegistryByGroup := Map()

; Map(GroupName -> true) for disabled groups. Specs whose group appears
; here are absent from HSE_RegistryByLastChar until re-enabled.
global HSE_DisabledGroups := Map()

; Monotonically increasing insertion counter. Stored in each Spec as .Seq
; so that mappings registered later can be distinguished from earlier ones
; when length and group_order are equal (stable sort tiebreaker).
global HSE_SeqCounter := 0

; Blocks of sequence numbers kept at their registration positions for specs
; registered later (HSE_SeqReserve), so a deferred section keeps the collision
; tie-break it would have had inline. The boot keeps one per deferred segment
; (the autocorrection, then the emoji and symbol sections); HSE_RegistryClear
; drops them all.
global HSE_SeqReservations := []

; The one reserved block HSE_Register numbers from, while a deferred slice holds
; Critical (HSE_SeqReservationOpen); 0 otherwise.
global HSE_SeqReservationOpened := 0

; Width of a reserved block. The sequence is only ever compared, so the width
; costs nothing; it bounds the specs one deferred segment may register (the
; bundled emoji and symbol sections register about 1,600 rows), and an overflow
; throws.
global HSE_SEQ_RESERVED_BLOCK := 1 << 20

; The job HSE_DeferRegistration queued, until its last slice or a cancel; 0 otherwise.
global HSE_DeferredRegistration := 0

; Monotonic identity of the active registry projection. Unlike HSE_SeqCounter,
; this value is never reset: a tooltip decision captured before a clear/reload
; must not become current again merely because the rebuilt registry reused the
; same sequence numbers. Every registry writer bumps it at publication time.
global HSE_RegistryGeneration := 0

; Monotonic identity of every non-registry input that can change a canonical
; decision while the registry itself stays untouched (repeat-key enablement,
; live delimiter sets, personal-information values, ...). A visible tooltip
; decision captures this epoch and is rejected as soon as any such publisher
; commits. Keep this separate from HSE_RegistryGeneration: a delimiter toggle
; does not rebuild thousands of specs, but it still changes whether — and what —
; the next completion key will output.
global HSE_RuntimeDecisionGeneration := 0

; Section-scoped live reloads publish several registrations as one logical
; registry transition. The normal full-rebuild coordinator owns
; HSE_RebuildInProgress; this independent depth avoids one owner lowering the
; other's Boolean fence. Matchers decline while either fence is active.
global HSE_RegistryTransitionDepth := 0

; Flat array of all star-trigger Spec objects. Maintained alongside
; HSE_RegistryByLastChar so _HSE_StarTriggerCoversBody can scan only star
; triggers without iterating the full registry — avoids an O(all_triggers)
; walk on every word-terminator keystroke.
global HSE_StarSpecs := []

; Pre-computed prefix map for O(1) star-trigger cover check. For each star
; trigger registered, every strict prefix (length 1 to len-1) is stored as
; a key mapping to the set of characters that immediately follow that prefix
; in the registered star trigger(s). This lets _HSE_StarTriggerCoversBody
; verify that the typed end-char can actually extend toward the star trigger
; — suppression only happens when EndChar ∈ nextChars[prefix], preventing
; false suppression of end-char triggers (e.g. "ia" → "IA") by unrelated
; star triggers (e.g. "ia★") whose next char is the magic key, not space.
; Two maps: CI for case-insensitive triggers (lowercased keys), CS for
; case-sensitive triggers (exact-cased keys). Populated atomically in
; HSE_Register alongside HSE_StarSpecs; reset in HSE_RegistryClear.
global HSE_StarPrefixSetCI := Map()   ; prefix → Map(nextChar → candidate specs), CI
global HSE_StarPrefixSetCS := Map()   ; prefix → Map(nextChar → candidate specs), CS

; Star triggers indexed by FULL trigger string, for an O(buffer-suffix) match
; in HSE_FindMatchAtEnd instead of an O(all-star-triggers) bucket scan. Every
; star trigger ends in the magic key, so they ALL share one last-char bucket —
; ~2100 entries — and the old per-keystroke linear suffix test over that bucket
; cost ~21 ms on every magic-key press. A star trigger matches iff it equals
; some suffix of HSE_Buffer, so we probe the buffer's own suffixes (at most
; HSE_MaxStarTriggerLen of them) against these maps. Two maps mirror the
; case-sensitivity split used everywhere else (CI keys lowercased); values are
; arrays of Specs because the same trigger may be registered in several groups.
; Maintained alongside HSE_StarSpecs: incrementally in HSE_Register /
; HSE_EnableGroup, rebuilt in HSE_DisableGroup, reset in HSE_RegistryClear.
global HSE_StarByTriggerCI := Map()   ; lower(trigger) → [Spec, …], CI triggers
global HSE_StarByTriggerCS := Map()   ; exact trigger  → [Spec, …], CS triggers
; Longest registered star-trigger length — caps how many buffer suffixes we
; probe so the lookup never exceeds the longest trigger that could match.
global HSE_MaxStarTriggerLen := 0

; Non-star triggers use the same full-trigger indexes as star triggers.  End
; character matching probes bounded suffix lengths instead of scanning a dense
; last-character bucket on every word terminator.
global HSE_EndByTriggerCI := Map()
global HSE_EndByTriggerCS := Map()
global HSE_MaxEndTriggerLen := 0

; Suppression flag. When true, FeedChar / FeedBackspace / FeedReset
; short-circuit. The dispatch loop sets it for the duration of the
; SendEvent burst so its own replacement output does not feed back into
; the buffer through the InputHook.
global HSE_Suppressed := 0  ; depth counter (not bool) — multiple concurrent fires each hold their own level

; Surface for tests and higher layers: the most recent match returned by
; HSE_FeedChar. "" when no match. Reset to "" at the start of each FeedChar
; so consecutive « no match » keystrokes do not surface a stale value.
global HSE_LastMatch := ""

; The end character associated with HSE_LastMatch:
;   - "" when the match is a star (immediate) trigger.
;   - the just-typed terminator when the match is a non-star (end-char-gated)
;     trigger.
; Surfaced so the dispatch and the InputHook agree on whether to BackSpace
; an extra char and re-emit it after the replacement.
global HSE_LastEndChar := ""

; When false the engine-level repeat-key fallback (HSE_TryRepeatKey) is
; disabled — typed <x>★ sequences fall through unchanged.
global HSE_RepeatEnabled := true

; hotstrings.idle_reset_seconds and hotstrings.click_resets_word as the loader
; (ReadScriptConfig) and the menu publish them. "" means not loaded yet: the
; readers below then answer the manifest default, the single source of both
; defaults, which this file cannot read at include time.
global HSE_IdleResetSeconds := ""
global HSE_ClickResetsWord := ""

; hotstrings.backspace_restore_enabled and hotstrings.backspace_restore_window_ms,
; published the same way: whether a Backspace right after an expansion undoes
; it, and for how long. "" reads the manifest default.
global HSE_BackspaceRestoreEnabled := ""
global HSE_BackspaceRestoreWindowMs := ""

; hotstrings.reminder_mode, published the same way: what a text typed by hand
; although a hotstring produces it does ("off", "reminder" or "strict"). ""
; reads the manifest default.
global HSE_ReminderMode := ""

; hotstrings.cascade_max_arrows, published the same way: how many expansions
; (arrows) a chain of hotstrings may hold, 1 = a single expansion. "" reads the
; manifest default (HSE_CascadeMaxArrowsCurrent, in cascade.ahk). The
; bounds sit here so they exist before any include runs.
global HSE_CascadeMaxArrows := ""
global HSE_CASCADE_MIN_ARROWS := 1
global HSE_CASCADE_MAX_ARROWS := 10

; hotstrings.arrow_resets_word, hotstrings.shortcut_resets_word and
; hotstrings.tap_hold_resets_word, published the same way: whether an arrow
; key, a shortcut, or a tap-hold key's own output starts a new word. "" reads
; the manifest default (HSE_WordResetFlagCurrent).
global HSE_ArrowResetsWord := ""
global HSE_ShortcutResetsWord := ""
global HSE_TapHoldResetsWord := ""

; When false the engine-level @-combo resolver (HSE_TryPersonalInfoCombo) is
; disabled — typed @<letters>★ sequences fall through unchanged. Mirrors
; HSE_RepeatEnabled: the resolver runs on the keystroke path, so the feature
; toggle is cached in a global rather than re-read out of the nested Features
; Map on every magic-key press. Set from the registration pass, which is also
; what re-runs on a live rebuild.
global HSE_PersonalInfoCombosEnabled := true

; Set to true by HSE_FindMatchAtEnd when a NNBSP/NBSP was stripped from the
; buffer before matching a typographic end-char (``:`` / `` ; ``). The
; dispatcher reads this to add +1 to the BackSpace count so the NNBSP is
; erased together with the trigger and the end-char.
global HSE_TypoNbspStripped := false





; ======================================
; ======================================
; ======= 3/ Public registry API =======
; ======================================
; ======================================

; Fence one multi-registration publication without holding Critical across the
; whole batch. Registration remains interruptible, but the matcher cannot see a
; half-cleared/half-populated group. The generation bump invalidates decisions
; that were computed before the transition began.
HSE_BeginRegistryTransition() {
		global HSE_RegistryTransitionDepth, HSE_RegistryGeneration
		PreviousCritical := Critical("On")
		try {
				HSE_RegistryTransitionDepth += 1
				HSE_RegistryGeneration += 1
		} finally {
				Critical(PreviousCritical)
		}
		; Pixels and queued renders describe the pre-transition registry. Invalidate
		; them after releasing Critical because TooltipHide performs Win32 work.
		if IsSet(HotstringPrefixWatcherInvalidateRegistryProjection)
				try HotstringPrefixWatcherInvalidateRegistryProjection()
}

HSE_EndRegistryTransition() {
		global HSE_RegistryTransitionDepth, HSE_RegistryGeneration
		TransitionFinished := false
		PreviousCritical := Critical("On")
		try {
				if (HSE_RegistryTransitionDepth <= 0)
						throw Error("HSE_EndRegistryTransition called without an owner.")
				HSE_RegistryTransitionDepth -= 1
				HSE_RegistryGeneration += 1
				TransitionFinished := HSE_RegistryTransitionDepth == 0
		} finally {
				Critical(PreviousCritical)
		}
		if TransitionFinished and IsSet(HotstringPrefixWatcherRefreshRegistryProjection)
				try HotstringPrefixWatcherRefreshRegistryProjection()
}

; Invalidate a visible/pending projection after one standalone registry commit.
; A batch owner already invalidated at Begin and refreshes once at End, so its
; individual registrations deliberately do no renderer work.
HSE_InvalidateRegistryProjection(Force := false) {
		global HSE_RegistryTransitionDepth, HSE_RebuildInProgress
		; Full and section-scoped rebuild owners invalidate once at their boundary.
		; Calling TooltipHide + scheduling a render for every one of ~3000 boot/live
		; registrations would turn an in-memory generation bump into thousands of
		; Win32/timer operations. HSE_RegistryClear force-invalidates at the start of
		; a full rebuild; HSE_BeginRegistryTransition does the same for section reload.
		if !Force and (HSE_RegistryTransitionDepth > 0 or HSE_RebuildInProgress)
				return false
		if IsSet(HotstringPrefixWatcherInvalidateRegistryProjection)
				try HotstringPrefixWatcherInvalidateRegistryProjection()
		if IsSet(HotstringPrefixWatcherRefreshRegistryProjection)
				try HotstringPrefixWatcherRefreshRegistryProjection()
		return true
}

; Advance the epoch inside the same short memory-publication transaction as a
; runtime decision source. This helper performs no renderer or OS work, so it is
; safe when a config commit already owns Critical. Call
; HSE_InvalidateRuntimeDecisionProjection only after that outer transaction has
; restored interruptibility.
HSE_AdvanceRuntimeDecisionGeneration() {
		global HSE_RuntimeDecisionGeneration
		PreviousCritical := Critical("On")
		try {
				HSE_RuntimeDecisionGeneration += 1
				return HSE_RuntimeDecisionGeneration
		} finally {
				Critical(PreviousCritical)
		}
}

; Tear down pixels and queued work belonging to a pre-mutation runtime epoch,
; then recompute the current answer. Reuse the registry projection lifecycle:
; its buffer generation/token cancellation is generic even though the historical
; callback name predates non-registry decision sources.
HSE_InvalidateRuntimeDecisionProjection() {
		if IsSet(HotstringPrefixWatcherInvalidateRegistryProjection)
				try HotstringPrefixWatcherInvalidateRegistryProjection()
		if IsSet(HotstringPrefixWatcherRefreshRegistryProjection)
				try HotstringPrefixWatcherRefreshRegistryProjection()
		return true
}

; Register a trigger. The Flags string mirrors the AHK Hotstring() option
; letters so existing callers (CreateHotstring, CreateCaseSensitiveHotstrings,
; LoadHotstringsSection) translate one-for-one once the wire-up commit lands.
;
;   Flags:
;     « * » — trigger fires immediately on its last char (no end-char gate).
;     « ? » — trigger may match in the middle of a word (no word-boundary
;             check on the char preceding the trigger).
;     « C » — case-sensitive match.
;
; Without « * » the trigger only fires when an end character (one of
; HSE_WORD_TERMINATORS) is typed right after — that end character is
; consumed by the dispatch and re-injected by HSE_ApplyExpansion.
; Register a mapping and return the created Spec object. The returned Spec
; has all domain-contract fields populated (Trigger, Repl, PlainRepl, IsWord,
; Auto, Seq, TLen, TriggerBytes, TailChar, HasMagic, StarBase, StarBaseBytes,
; StarBaseTail, Group, GroupOrder, FinalResult, Color) so callers that implement
; the Registry.spec.js contract can forward the return value directly.
;
; The optional Meta map is used by the production hotstring loader to inject
; dispatch metadata (Replacement, OnlyText, FinalResult, TimeActivationSeconds,
; PrevCharKey, IsRepeat, Category, Section). When absent the Spec can still
; be exercised by unit tests that pass a bare Callback.
HSE_Register(Flags, Trigger, Callback, Meta := unset) {
		global HSE_RegistryByLastChar, HSE_StarSpecs, HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
		global HSE_RegistryByGroup, HSE_DisabledGroups, HSE_SeqCounter, HSE_PRIORITY_COMMON
		global HSE_RegistryGeneration
		if (Trigger == "") {
				return
		}
		global HSE_SeqReservationOpened
		; Inside an open reservation (a deferred slice, which holds Critical) the
		; spec takes the next number of the block kept at its boot position.
		if HSE_SeqReservationOpened {
				if (HSE_SeqReservationOpened.Next > HSE_SeqReservationOpened.Last)
						throw Error("The reserved hotstring sequence block is exhausted.")
				RegistrationSeq := HSE_SeqReservationOpened.Next++
		} else {
				RegistrationSeq := ++HSE_SeqCounter
		}
		; Resolve the group used by HSE_EnableGroup / HSE_DisableGroup for live,
		; reload-free section toggling. An explicit Meta "group" always wins; when
		; absent we derive "<category>.<section>" from the dispatch metadata so every
		; hotstring loaded for a TOML section lands in its own toggleable group.
		; Section-less registrations (inline expansions, unit tests) stay "default".
		; Meta may be a Map (legacy / tests) or an object (production _MakeHotstringMeta).
		Group := "default"
		GroupOrder := 0
		if IsSet(Meta) {
				if Meta is Map {
						if Meta.Has("group")
								Group := Meta["group"]
						if Meta.Has("group_order")
								GroupOrder := Meta["group_order"]
						if (!Meta.Has("group") and Meta.Has("Category") and Meta.Has("Section")
								and Meta["Category"] != "" and Meta["Section"] != "")
								Group := Meta["Category"] . "." . Meta["Section"]
				} else {
						if Meta.HasOwnProp("group")
								Group := Meta.group
						if Meta.HasOwnProp("group_order")
								GroupOrder := Meta.group_order
						if (!Meta.HasOwnProp("group") and Meta.HasOwnProp("Category") and Meta.HasOwnProp("Section")
								and Meta.Category != "" and Meta.Section != "")
								Group := Meta.Category . "." . Meta.Section
				}
		}
		IsStar := InStr(Flags, "*") > 0
		; StarBase: trigger without trailing magic key (for magic-key cycling).
		; Computed here once so the Spec is self-contained.
		StarBase := IsStar ? SubStr(Trigger, 1, StrLen(Trigger) - 1) : ""
		TailChar := SubStr(Trigger, -1)
		Spec := {
				Trigger:       Trigger,
				Length:        StrLen(Trigger),
				Callback:      Callback,
				Star:          IsStar,
				InWord:        InStr(Flags, "?") > 0,
				CaseSensitive: InStr(Flags, "C") > 0,
				; Registry.spec.js domain-contract fields
				Repl:          "",
				PlainRepl:     "",
				IsWord:        InStr(Flags, "?") == 0,
				Auto:          IsStar,
				Seq:           RegistrationSeq,
				TLen:          StrLen(Trigger),
				TriggerBytes:  StrLen(Trigger),   ; Matching offsets use UTF-16 units.
				TailChar:      TailChar,
				HasMagic:      IsStar,
				StarBase:      StarBase,
				StarBaseBytes: StrLen(StarBase),
				StarBaseTail:  (StarBase != "") ? SubStr(StarBase, -1) : "",
				Group:         Group,
				GroupOrder:    GroupOrder,
				; Collision precedence, before trigger length. Higher wins. Defaults
				; to the common-source value; the loader overrides it via Meta with the
				; resolved cascade (individual > section > file > source default). When no
				; registration sets distinct priorities every Spec shares this value, so
				; ties fall straight back to Seq — the pre-priority behaviour.
				Priority:      HSE_PRIORITY_COMMON,
				FinalResult:   false,
				Color:         ""
		}
		; Optional dispatch metadata injected by the production loader.
		if IsSet(Meta) {
				if Meta is Map {
						for Key, Val in Meta {
								Spec.%Key% := Val
						}
				} else {
						; Support legacy object-literal Meta (older callers).
						for Key, Val in Meta.OwnProps() {
								Spec.%Key% := Val
						}
				}
		}
		; The registry owns insertion order and group-splice identity. Metadata
		; construction may precede a clear or registration of another spec, so
		; its fields cannot replace this allocation. Keep the captured local even
		; if metadata transport causes a nested registration.
		Spec.Seq := RegistrationSeq
		; Propagate Repl → PlainRepl when the caller set Repl directly.
		if (Spec.PlainRepl == "" and Spec.Repl != "") {
				Spec.PlainRepl := Spec.Repl
		}
		; Propagate Replacement (dispatch key) → Repl / PlainRepl for the
		; contract fields when the loader used the old Replacement key name.
		if Spec.HasOwnProp("Replacement") and (Spec.Repl == "") {
				Spec.Repl := Spec.Replacement
				if (Spec.PlainRepl == "") {
						Spec.PlainRepl := Spec.Replacement
				}
		}

		; Publish the live and group indexes as one in-memory transaction. A preview
		; may retain the returned Spec beyond this call, so the generation is bumped
		; only after every index that owns it is complete.
		_HsCrit := Critical("On")
		try {
				; Only insert into the live index when the group is not disabled.
				if !HSE_DisabledGroups.Has(Group) {
						LastChar := TailChar
						LookupKey := Spec.CaseSensitive ? LastChar : StrLower(LastChar)
						if !HSE_RegistryByLastChar.Has(LookupKey) {
								HSE_RegistryByLastChar[LookupKey] := []
						}
						HSE_RegistryByLastChar[LookupKey].Push(Spec)
						; Maintain the flat star-spec index and the O(1) prefix set so
						; _HSE_StarTriggerCoversBody never has to scan on every terminator keystroke.
						if Spec.Star {
								HSE_StarSpecs.Push(Spec)
								_HSE_IndexStarPrefixes(Spec)
								_HSE_IndexStarTrigger(Spec)
						} else {
								_HSE_IndexEndTrigger(Spec)
						}
				}

				; Always store in the group index regardless of enabled/disabled state
				; so HSE_EnableGroup can restore it without re-registration.
				if !HSE_RegistryByGroup.Has(Group)
						HSE_RegistryByGroup[Group] := []
				HSE_RegistryByGroup[Group].Push(Spec)
				HSE_RegistryGeneration += 1
		} finally {
				Critical(_HsCrit)
		}
		HSE_InvalidateRegistryProjection()

		return Spec
}

; Erase the entire registry. Tests rely on this between cases; the live
; engine never needs it because Reload re-runs the registration code from
; scratch with a fresh module state.
HSE_RegistryClear() {
		global HSE_RegistryByLastChar, HSE_StarSpecs, HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
		global HSE_RegistryByGroup, HSE_DisabledGroups, HSE_SeqCounter
		global HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_MaxStarTriggerLen
		global HSE_EndByTriggerCI, HSE_EndByTriggerCS, HSE_MaxEndTriggerLen
		global HSE_RegistryGeneration, HSE_SeqReservations, HSE_SeqReservationOpened
		PreviousCritical := Critical("On")
		try {
				HSE_RegistryByLastChar := Map()
				HSE_StarSpecs := []
				HSE_StarPrefixSetCI := Map()
				HSE_StarPrefixSetCS := Map()
				HSE_StarByTriggerCI := Map()
				HSE_StarByTriggerCS := Map()
				HSE_MaxStarTriggerLen := 0
				HSE_EndByTriggerCI := Map()
				HSE_EndByTriggerCS := Map()
				HSE_MaxEndTriggerLen := 0
				HSE_RegistryByGroup := Map()
				HSE_DisabledGroups := Map()
				HSE_SeqCounter := 0
				; A block reserved in the cleared registry has no position left in
				; the next one: its pending owner sees it gone and stops.
				HSE_SeqReservations := []
				HSE_SeqReservationOpened := 0
				HSE_RegistryGeneration += 1
		} finally {
				Critical(PreviousCritical)
		}
		HSE_InvalidateRegistryProjection(true)
}

; Keep a block of sequence numbers at the current registration position, for
; specs that will be registered later but must rank as if registered now: the
; collision tie-break falls back to the sequence, so a section registered after
; ready would otherwise lose every tie it wins at boot. Specs registered while
; the block is open (HSE_SeqReservationOpen) take its numbers; every other
; registration continues after it. Several blocks may be reserved, one per
; deferred segment; one is open at a time.
; @return {Object} The reservation, to open, close and release.
HSE_SeqReserve() {
		global HSE_SeqCounter, HSE_SeqReservations, HSE_SEQ_RESERVED_BLOCK
		PreviousCritical := Critical("On")
		try {
				Reservation := { Next: HSE_SeqCounter + 1, Last: HSE_SeqCounter + HSE_SEQ_RESERVED_BLOCK }
				HSE_SeqCounter += HSE_SEQ_RESERVED_BLOCK
				HSE_SeqReservations.Push(Reservation)
		} finally {
				Critical(PreviousCritical)
		}
		return Reservation
}

; Whether Reservation is still one of the registry's reserved blocks: false once
; it was released or a registry clear dropped it.
HSE_SeqReservationCurrent(Reservation) {
		global HSE_SeqReservations
		if !IsObject(Reservation)
				return false
		for Reserved in HSE_SeqReservations {
				if (Reserved == Reservation)
						return true
		}
		return false
}

; Route the next registrations to the block. The caller holds Critical from
; here to HSE_SeqReservationClose, so no other thread registers meanwhile.
HSE_SeqReservationOpen(Reservation) {
		global HSE_SeqReservationOpened
		if !A_IsCritical
				throw Error("A reserved hotstring sequence block opens only under Critical.")
		if !HSE_SeqReservationCurrent(Reservation)
				throw Error("The hotstring sequence block is no longer reserved.")
		if (HSE_SeqReservationOpened and HSE_SeqReservationOpened != Reservation)
				throw Error("Another hotstring sequence block is already open.")
		HSE_SeqReservationOpened := Reservation
}

HSE_SeqReservationClose(Reservation) {
		global HSE_SeqReservationOpened
		if (HSE_SeqReservationOpened == Reservation)
				HSE_SeqReservationOpened := 0
}

; Give the block back once its specs are registered or its job is cancelled.
; A block a registry clear already dropped is left alone.
HSE_SeqRelease(Reservation) {
		global HSE_SeqReservations
		HSE_SeqReservationClose(Reservation)
		for Index, Reserved in HSE_SeqReservations {
				if (Reserved == Reservation) {
						HSE_SeqReservations.RemoveAt(Index)
						return
				}
		}
}

; Queue sections for registration after ready, ranked at the current position:
; their sequence block is reserved now, so every later registration (the text
; expansion after the autocorrection, the dynamic hotstrings, the repeat key,
; personal files) still loses the ties it loses when the sections register
; inline. Each call adds one segment to the boot's single job; the slices walk
; the segments in their call order. Each step is { Rows: Array, Register:
; Func(Rows) }, whose registrar takes any run of the rows. Nothing registers
; before HSE_DeferredRegistrationStart.
; @param {String} Name What the logs call the segment.
; @param {Array} Steps The sections, in their inline registration order.
HSE_DeferRegistration(Name, Steps) {
		global HSE_DeferredRegistration
		if (HSE_DeferredRegistration and HSE_DeferredRegistration.Started)
				throw Error("The deferred hotstring registration has already started.")
		RowCount := 0
		for Step in Steps
				RowCount += Step.Rows.Length
		if !HSE_DeferredRegistration
				HSE_DeferredRegistration := { Segments: [], SegmentIndex: 1, StepIndex: 1, RowIndex: 1,
					Slices: 0, BusyMs: 0.0, LongestSliceMs: 0.0, Longest: "", Started: 0 }
		HSE_DeferredRegistration.Segments.Push({ Name: Name, Steps: Steps, Reservation: HSE_SeqReserve(),
			RowCount: RowCount })
		LoggerInfo("Hotstrings", "{1}: {2} row(s) in {3} section(s) deferred after ready at their boot rank.",
			Name, RowCount, Steps.Length)
}

; Whether a deferred registration is still waiting for its slices.
HSE_DeferredRegistrationPending() {
		global HSE_DeferredRegistration
		return HSE_DeferredRegistration ? true : false
}

; Begin the slices; called once the driver is ready.
HSE_DeferredRegistrationStart() {
		global HSE_DeferredRegistration
		if !HSE_DeferredRegistration
				return false
		if HSE_DeferredRegistration.Started
				throw Error("The deferred hotstring registration has already started.")
		HSE_DeferredRegistration.Started := A_TickCount
		LoggerStart("Hotstrings", "{1}: registering in slices…", _HSE_DeferredJobName(HSE_DeferredRegistration))
		TimerArmOneShotMs(HSE_DeferredRegistrationSlice, 1)
		return true
}

; Drop the pending job: a full rebuild registers those sections inline.
HSE_DeferredRegistrationCancel() {
		global HSE_DeferredRegistration
		TimerSetCallback(HSE_DeferredRegistrationSlice, 0)
		Job := HSE_DeferredRegistration
		if !Job
				return false
		HSE_DeferredRegistration := 0
		_HSE_DeferredReleaseAll(Job)
		if Job.Started
				LoggerWarn("Hotstrings", "{1}: cancelled after {2} of {3} row(s); a full registration replaces it.",
					_HSE_DeferredJobName(Job), _HSE_DeferredRowsDone(Job), _HSE_DeferredRowCount(Job))
		else
				LoggerInfo("Hotstrings", "{1}: cancelled before its first slice; a full registration replaces it.",
					_HSE_DeferredJobName(Job))
		return true
}

; One slice: register rows until the slice budget is spent, under Critical so no
; other thread registers while a reserved block is open; the keyboard waits at
; most one slice. The clock is read after every row, so a slice ends within one
; row of its budget whatever a row costs. The slice is one registry transition:
; the input watcher's projection is invalidated once, not once per spec (after
; ready that is a tooltip hide and a render per spec, several times the
; registration itself). Registration goes on while paused: it changes no output,
; and the pause must not leave the registry short on resume.
; Critical is taken before the job is read: a rebuild on another timer cleared the
; registry between the checks and the first row, and the slice then opened a
; block that no longer existed.
; @param {Number} BudgetMs The slice length; the timing registry's by default.
HSE_DeferredRegistrationSlice(BudgetMs := "") {
		PreviousCritical := Critical("On")
		try return _HSE_DeferredSliceUnderCritical(BudgetMs, PreviousCritical)
		finally Critical(PreviousCritical)
}

_HSE_DeferredSliceUnderCritical(BudgetMs, PreviousCritical) {
		global HSE_DeferredRegistration
		Job := HSE_DeferredRegistration
		; A finished job has no segment left to register: a slice that ran while its
		; last slice was releasing Critical finds nothing to do.
		if !Job || Job.SegmentIndex > Job.Segments.Length
				return false
		loop (Job.Segments.Length - Job.SegmentIndex + 1) {
				if !HSE_SeqReservationCurrent(Job.Segments[Job.SegmentIndex + A_Index - 1].Reservation) {
						; A registry clear dropped the blocks: the rows have no rank left to take.
						HSE_DeferredRegistration := 0
						_HSE_DeferredReleaseAll(Job)
						LoggerWarn("Hotstrings", "{1}: stopped, the registry was cleared after {2} of {3} row(s).",
							_HSE_DeferredJobName(Job), _HSE_DeferredRowsDone(Job), _HSE_DeferredRowCount(Job))
						return false
				}
		}
		Budget := (BudgetMs != "") ? BudgetMs : TimingsGet("hotstrings", "deferred_registration_slice_ms")
		Frequency := PerfClockFrequency()
		Started := PerfClockTicks()
		Deadline := Started + Budget * Frequency / 1000
		Finished := []
		RowsDone := _HSE_DeferredRowsDone(Job)
		FirstSegment := Job.Segments[Job.SegmentIndex].Name
		try {
				HSE_BeginRegistryTransition()
				try {
						while (Job.SegmentIndex <= Job.Segments.Length) {
								Segment := Job.Segments[Job.SegmentIndex]
								HSE_SeqReservationOpen(Segment.Reservation)
								try {
										while (Job.StepIndex <= Segment.Steps.Length) {
												Step := Segment.Steps[Job.StepIndex]
												if (Job.RowIndex <= Step.Rows.Length) {
														Step.Register.Call([Step.Rows[Job.RowIndex]])
														Job.RowIndex += 1
												}
												if (Job.RowIndex > Step.Rows.Length) {
														Job.StepIndex += 1
														Job.RowIndex := 1
												}
												if (PerfClockTicks() >= Deadline)
														break
										}
								} finally {
										HSE_SeqReservationClose(Segment.Reservation)
								}
								if (Job.StepIndex <= Segment.Steps.Length)
										break
								HSE_SeqRelease(Segment.Reservation)
								Finished.Push(Segment)
								Job.SegmentIndex += 1
								Job.StepIndex := 1
								Job.RowIndex := 1
								if (PerfClockTicks() >= Deadline)
										break
						}
				} finally {
						HSE_EndRegistryTransition()
				}
				; The finished job is dropped while Critical still holds: once it is
				; released a queued slice may run, and a job deferred by that thread must
				; not be the one this slice clears afterwards.
				if (Job.SegmentIndex > Job.Segments.Length)
						HSE_DeferredRegistration := 0
		} catch as Err {
				HSE_DeferredRegistration := 0
				_HSE_DeferredReleaseAll(Job)
				LoggerError("Hotstrings", "{1}: registration failed after {2} of {3} row(s): {4}",
					_HSE_DeferredJobName(Job), _HSE_DeferredRowsDone(Job), _HSE_DeferredRowCount(Job), Err.Message)
				return false
		} finally {
				; The hold ends here: once Critical is released, a timer queued during the
				; slice may run before the next line, and its time is not the slice's.
				Ended := PerfClockTicks()
				Critical(PreviousCritical)
		}
		Job.Slices += 1
		SliceMs := (Ended - Started) * 1000 / Frequency
		Job.BusyMs += SliceMs
		if (SliceMs > Job.LongestSliceMs) {
				; Where the longest hold sat, for the summary: a slice past its budget by
				; more than a row names the row run that held it.
				Job.LongestSliceMs := SliceMs
				Job.Longest := Format("slice {1}, {2} row(s) of {3} from row {4}", Job.Slices,
					_HSE_DeferredRowsDone(Job) - RowsDone, FirstSegment, RowsDone + 1)
		}
		; Counted where a deferred menu build's probe reads them: a slice that
		; interrupts the build runs on its thread and bills it its cycles.
		PerfCount("hotstrings.deferred_slices")
		PerfCount("hotstrings.deferred_slice_us", Round(SliceMs * 1000))
		for Segment in Finished
				LoggerDone("Hotstrings", "{1}: {2} row(s) registered, {3} ms after the slices began.",
					Segment.Name, Segment.RowCount, Job.Started ? TickElapsed(Job.Started) : 0)
		if (Job.SegmentIndex <= Job.Segments.Length) {
				TimerArmOneShotMs(HSE_DeferredRegistrationSlice, TimingsGet("hotstrings", "deferred_registration_gap_ms"))
				return true
		}
		LoggerSuccess("Hotstrings", "{1}: {2} row(s) registered in {3} slice(s), {4} ms of work over {5} ms, longest slice {6} ms ({7}).",
			_HSE_DeferredJobName(Job), _HSE_DeferredRowCount(Job), Job.Slices, Round(Job.BusyMs),
			Job.Started ? TickElapsed(Job.Started) : 0, Round(Job.LongestSliceMs, 1), Job.Longest)
		; The registry is complete: one line names its collisions (matcher/collisions.ahk).
		TimerArmOneShotMs(HSE_LogCollisions, 1)
		return true
}

; Give back every block the job still holds.
_HSE_DeferredReleaseAll(Job) {
		for Segment in Job.Segments
				HSE_SeqRelease(Segment.Reservation)
}

; What the logs call a job: its segments' names.
_HSE_DeferredJobName(Job) {
		Name := ""
		for Segment in Job.Segments
				Name .= (Name == "" ? "" : " + ") . Segment.Name
		return Name
}

; The rows a job queued.
_HSE_DeferredRowCount(Job) {
		Count := 0
		for Segment in Job.Segments
				Count += Segment.RowCount
		return Count
}

; The rows a job registered so far.
_HSE_DeferredRowsDone(Job) {
		Done := 0
		for SegmentIndex, Segment in Job.Segments {
				if (SegmentIndex < Job.SegmentIndex) {
						Done += Segment.RowCount
						continue
				}
				if (SegmentIndex > Job.SegmentIndex)
						break
				for Index, Step in Segment.Steps {
						if (Index < Job.StepIndex)
								Done += Step.Rows.Length
						else if (Index == Job.StepIndex)
								Done += Job.RowIndex - 1
				}
		}
		return Done
}

; Return all active mappings whose trigger ends with TailChar, sorted
; highest-priority first, then longest-trigger-first (then GroupOrder
; ascending, then Seq ascending): the _HSE_Beats order.
; Mirrors Registry.spec.js mappingsForTail(tailChar).
;
; CONTRACT ACCESSOR — NOT ON THE MATCH PATH. It has zero production callers; it
; exists so the cross-driver Registry.spec.js contract stays exercised
; (test_domain_registry.ahk, test_personal_toml_editor.ahk). HSE_FindMatchAtEnd
; resolves matches through the by-trigger indexes and never consults
; HSE_RegistryByLastChar, so the O(n^2) sort below is a test-time cost only —
; the "registry size is small and this is called rarely" note used to read as a
; statement about the hot path, which sent a performance reader here by mistake.
; Its sibling _HSE_BucketsFor, which had no callers at all, was deleted.
HSE_MappingsForTail(TailChar) {
		global HSE_RegistryByLastChar, HSE_PRIORITY_COMMON
		; Collect from both the case-sensitive and case-insensitive buckets.
		Out := []
		LowerKey := StrLower(TailChar)
		if HSE_RegistryByLastChar.Has(TailChar) {
				for _, Spec in HSE_RegistryByLastChar[TailChar] {
						Out.Push(Spec)
				}
		}
		; Avoid double-adding when TailChar is already lowercase.
		if (TailChar !== LowerKey) and HSE_RegistryByLastChar.Has(LowerKey) {
				for _, Spec in HSE_RegistryByLastChar[LowerKey] {
						Out.Push(Spec)
				}
		}
		; Sort: Priority desc, then longest trigger first, then GroupOrder asc, then
		; Seq asc, which mirrors the HSE_FindMatchAtEnd order (_HSE_Beats) exactly.
		Len := Out.Length
		loop (Len - 1) {
				i := A_Index
				loop (Len - i) {
						j := A_Index
						A := Out[j]
						B := Out[j + 1]
						; Same source default as _HSE_Beats and the macOS comparator: an entry
						; with no Priority is common, not personal.
						APrio := A.HasOwnProp("Priority") ? A.Priority : HSE_PRIORITY_COMMON
						BPrio := B.HasOwnProp("Priority") ? B.Priority : HSE_PRIORITY_COMMON
						Swap := false
						if (APrio < BPrio) {
								Swap := true
						} else if (APrio == BPrio) {
								if (A.Length < B.Length) {
										Swap := true
								} else if (A.Length == B.Length and A.GroupOrder > B.GroupOrder) {
										Swap := true
								} else if (A.Length == B.Length and A.GroupOrder == B.GroupOrder and A.Seq > B.Seq) {
										Swap := true
								}
						}
						if Swap {
								Out[j]     := B
								Out[j + 1] := A
						}
				}
		}
		return Out
}

; Remove all mappings in Group from the live index. They remain stored in
; HSE_RegistryByGroup so HSE_EnableGroup can restore them later.
HSE_DisableGroup(Group) {
		global HSE_RegistryByLastChar, HSE_StarSpecs, HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
		global HSE_RegistryByGroup, HSE_DisabledGroups, HSE_RegistryGeneration
		if !HSE_RegistryByGroup.Has(Group) {
				PreviousCritical := Critical("On")
				try {
						HSE_DisabledGroups[Group] := true
						HSE_RegistryGeneration += 1
				} finally {
						Critical(PreviousCritical)
				}
				HSE_InvalidateRegistryProjection()
				return
		}
		; ATOMICITY — same contract as HSE_Register: the splice below resets the whole
		; star prefix set / by-trigger index to empty before re-indexing the survivors,
		; opening a wide window where an OnChar reader (HSE_FindMatchAtEnd) would see an
		; empty star index and drop every star expansion for the rebuild duration. This
		; is wrapped in Critical so the reader thread never preempts mid-rebuild and the
		; index is never observed empty. Critical is safe here: every step is in-memory
		; (Map/Array mutation), no Sleep. NOTE for any future re-wiring of group toggling
		; to a live menu path: keep this Critical wrap — without it the dead-path race
		; this guards becomes a live high-severity star-expansion drop.
		_DgCrit := Critical("On")
		try {
				HSE_DisabledGroups[Group] := true
				; Remove each spec from the live index.
				for _, Spec in HSE_RegistryByGroup[Group] {
						LookupKey := Spec.CaseSensitive ? Spec.TailChar : StrLower(Spec.TailChar)
						if HSE_RegistryByLastChar.Has(LookupKey) {
								Bucket := HSE_RegistryByLastChar[LookupKey]
								NewBucket := []
								for _, S in Bucket {
										if (S.Seq !== Spec.Seq) {
												NewBucket.Push(S)
										}
								}
								HSE_RegistryByLastChar[LookupKey] := NewBucket
						}
						; Remove from star index if applicable.
						if Spec.Star {
								NewStarSpecs := []
								for _, S in HSE_StarSpecs {
										if (S.Seq !== Spec.Seq) {
												NewStarSpecs.Push(S)
										}
								}
								HSE_StarSpecs := NewStarSpecs
						}
				}
				; Rebuild the prefix sets and the by-trigger index from the remaining star
				; specs — both derive from HSE_StarSpecs, which was just spliced above.
				HSE_StarPrefixSetCI := Map()
				HSE_StarPrefixSetCS := Map()
				for _, S in HSE_StarSpecs {
						_HSE_IndexStarPrefixes(S)
				}
				_HSE_RebuildStarTriggerIndex()
				_HSE_RebuildEndTriggerIndex()
				HSE_RegistryGeneration += 1
		} finally {
				Critical(_DgCrit)
		}
		HSE_InvalidateRegistryProjection()
}

; Restore all mappings in Group to the live index.
HSE_EnableGroup(Group) {
		global HSE_RegistryByLastChar, HSE_StarSpecs, HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
		global HSE_RegistryByGroup, HSE_DisabledGroups, HSE_RegistryGeneration
		if !HSE_RegistryByGroup.Has(Group) {
				PreviousCritical := Critical("On")
				try {
						if HSE_DisabledGroups.Has(Group) {
								HSE_DisabledGroups.Delete(Group)
								HSE_RegistryGeneration += 1
						}
				} finally {
						Critical(PreviousCritical)
				}
				HSE_InvalidateRegistryProjection()
				return
		}
		; ATOMICITY — same contract as HSE_DisableGroup: re-inserting specs into the live
		; index must not be observed half-done by _OnPrefixChar running on the hook thread.
		; Without Critical, the reader can see a partially re-populated bucket and match
		; against stale (duplicate or missing) specs for the rebuild duration.
		_EgCrit := Critical("On")
		try {
				if HSE_DisabledGroups.Has(Group)
						HSE_DisabledGroups.Delete(Group)
				; Re-insert each spec into the live index.
				for _, Spec in HSE_RegistryByGroup[Group] {
						LookupKey := Spec.CaseSensitive ? Spec.TailChar : StrLower(Spec.TailChar)
						if !HSE_RegistryByLastChar.Has(LookupKey) {
								HSE_RegistryByLastChar[LookupKey] := []
						}
						; Avoid duplicates (idempotent enable).
						AlreadyIn := false
						for _, S in HSE_RegistryByLastChar[LookupKey] {
								if (S.Seq == Spec.Seq) {
										AlreadyIn := true
										break
								}
						}
						if !AlreadyIn {
								HSE_RegistryByLastChar[LookupKey].Push(Spec)
						}
						if Spec.Star {
								AlreadyStar := false
								for _, S in HSE_StarSpecs {
										if (S.Seq == Spec.Seq) {
												AlreadyStar := true
												break
										}
								}
								if !AlreadyStar {
										HSE_StarSpecs.Push(Spec)
										_HSE_IndexStarPrefixes(Spec)
										_HSE_IndexStarTrigger(Spec)
								}
						} else if !AlreadyIn {
								_HSE_IndexEndTrigger(Spec)
						}
				}
				HSE_RegistryGeneration += 1
		} finally {
				Critical(_EgCrit)
		}
		HSE_InvalidateRegistryProjection()
}

; Fully wipe a single HSE group in preparation for a live section-scoped
; reload (as opposed to HSE_DisableGroup, which only STASHES the group's specs
; so a later HSE_EnableGroup can restore them). Reuses HSE_DisableGroup's
; Critical-wrapped live-index splice, then also discards the stash and lifts
; the disabled marker so the caller's fresh HSE_Register calls for this group
; land in a clean, live-eligible index instead of extending stale specs behind
; the newest registration or being silently dropped by the disabled-group gate
; (personal-hotstring-live-reload-stale-group).
; @param Group {String} HSE group string ("<loader_category>.<section>").
HSE_ClearGroupForReload(Group) {
		global HSE_RegistryByGroup, HSE_DisabledGroups, HSE_RegistryGeneration
		HSE_DisableGroup(Group)
		PreviousCritical := Critical("On")
		try {
				HSE_RegistryByGroup[Group] := []
				if HSE_DisabledGroups.Has(Group)
						HSE_DisabledGroups.Delete(Group)
				HSE_RegistryGeneration += 1
		} finally {
				Critical(PreviousCritical)
		}
		HSE_InvalidateRegistryProjection()
}

; Return the total number of active mappings across all groups.
; Mirrors Registry.spec.js size().
HSE_Size() {
		global HSE_RegistryByLastChar
		Total := 0
		for , Bucket in HSE_RegistryByLastChar {
				Total += Bucket.Length
		}
		return Total
}





; ==================================
; ==================================
; ======= 4/ Buffer mutation =======
; ==================================
; ==================================

; Bound trigger context independently from its one- or two-character framing.
_HSE_TrimBufferToCapacity() {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_MAX_BUFFER_LEN, HSE_WORD_TERMINATORS
		BufferLength := StrLen(HSE_Buffer)
		if (BufferLength <= HSE_MAX_BUFFER_LEN)
				return
		; Completion framing is not trigger text. Retain an in-progress nbsp too,
		; because its punctuation arrives in a separate character notification.
		LastChar := _TextCompleteTailScalar(HSE_Buffer)
		FramingLength := (LastChar != "" && (InStr(HSE_WORD_TERMINATORS, LastChar, true)
				or LastChar == Chr(0xA0) or LastChar == Chr(0x202F))) ? StrLen(LastChar) : 0
		LastUnit := NumGet(StrPtr(HSE_Buffer), (BufferLength - 1) * 2, "UShort")
		; Keep the possible completion's high unit outside trigger capacity until
		; the next callback proves its full scalar and delimiter membership.
		if LastUnit >= 0xD800 && LastUnit <= 0xDBFF
				FramingLength := 1
		if (LastChar == ":" or LastChar == ";") {
				PreviousChar := SubStr(HSE_Buffer, -2, 1)
				if (PreviousChar == Chr(0xA0) or PreviousChar == Chr(0x202F))
						FramingLength := 2
		}
		Tail := _TextTailWithinUnits(HSE_Buffer, HSE_MAX_BUFFER_LEN + FramingLength)
		DropCount := BufferLength - StrLen(Tail)
		if (DropCount <= 0)
				return
		; The last discarded character is known: trimming must not turn a real
		; word boundary into unknown context, or invent one after a word character.
		DiscardedStart := _TextCodepointStart(HSE_Buffer, DropCount)
		DiscardedChar := _TextCompleteTailScalar(SubStr(HSE_Buffer, DiscardedStart, DropCount - DiscardedStart + 1))
		HSE_StartIsWordBoundary := _HSE_CharOpensWord(DiscardedChar, _HSE_WordBoundarySet())
		; The buffer now starts after typed text, never at the line start.
		HSE_StartIsLineStart := false
		HSE_Buffer := Tail
}

; Append a printable character to the buffer and report whether a trigger
; just matched. Word terminators are appended to the buffer like any other
; char so triggers that contain or START with a terminator can still match
; (e.g. a personal hotstring « ,a → ja » that turns a comma into the J
; key). The earlier reset-on-terminator design made such triggers
; structurally impossible to fire — typing « , » would erase the comma
; from the buffer before « a » could be read as the second char.
;
; Word boundaries for the « is_word » check are read directly off the
; buffer: a literal terminator sitting one position before the trigger
; matched in the buffer is recognised as a boundary by the existing
; word-boundary logic in HSE_FindMatchAtEnd. The HSE_StartIsWordBoundary
; flag still applies when a trigger sits flush at byte index 1 of the
; buffer.
;
; Returns the matching Spec object or "" when nothing matched. The
; associated end character is exposed via HSE_LastEndChar — empty for
; star triggers, the just-typed terminator for end-char-gated triggers.
;
; The newline of the Enter that published HSE_StartIsLineStart submitted the
; terminal's line: it is not text left of the caret, so it does not enter the
; buffer (nothing could match before it either).
HSE_FeedChar(Char, IsPhysical := false) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_MAX_BUFFER_LEN
		global HSE_LastMatch, HSE_LastEndChar, HSE_Suppressed
		global HSE_FinalNoOpPending, HSE_FinalNoOpFound
		global TypedWordTick, TypedWordField
		HSE_LastMatch := ""
		HSE_LastEndChar := ""
		if ((HSE_Suppressed and !IsPhysical) or (Char == "")) {
				return ""
		}
		if (HSE_Buffer == "" and HSE_StartIsLineStart and (Char == "`n" or Char == "`r"))
				return ""

		HSE_Buffer .= Char
		TypedWordTick := A_TickCount
		if (TypedWordField == "unknown")
				TypedWord_AskField()
		if StrLen(HSE_Buffer) > HSE_MAX_BUFFER_LEN
				_HSE_TrimBufferToCapacity()

		; A final entry that changed nothing claims its text for one key only, so
		; typing on (a longer word, another trigger) is judged afresh.
		TextIsClaimed := HSE_FinalNoOpPending
		Match := HSE_FindMatchAtEnd(Char, TextIsClaimed)
		HSE_FinalNoOpPending := HSE_FinalNoOpFound
		HSE_LastMatch := Match
		return Match
}

; Backspace: chop the last character off the buffer.
;
; A Backspace that erases the last character typed since the buffer started
; (ErasesTypedText) puts the caret back where that typing began, so the next
; character starts a word: « ab », Backspace, Backspace, « c★ » expands even
; when the buffer had started at an unknown position. A correction that
; leaves characters in the buffer keeps the word open. The driver's own
; temporary edits (a probe Space it erases again) pass false and leave the
; word-start state as it was.
;
; When the buffer is already empty the Backspace deleted a character that
; lived to the LEFT of the buffer's start, into territory never observed, so
; the word start becomes unknown, unless that start is the beginning of an
; empty input line (HSE_StartIsLineStart), where there was nothing to delete.
; @param IsPhysical {Boolean} The deletion really happened on screen, so it
;        applies even inside a suppression window.
; @param ErasesTypedText {Boolean} The user's own Backspace (physical, or one a
;        remap or a tap-hold sends for the user), not an internal edit.
HSE_FeedBackspace(IsPhysical := false, ErasesTypedText := false) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_Suppressed
		global HSE_FinalNoOpPending
		if HSE_Suppressed and !IsPhysical {
				return
		}
		HSE_FinalNoOpPending := false
		if (HSE_Buffer != "") {
				HSE_Buffer := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - _TextTailCodeUnits(HSE_Buffer, 1))
				if (HSE_Buffer == "" and ErasesTypedText)
						HSE_StartIsWordBoundary := true
				return
		}
		if (HSE_StartIsLineStart and HSE_StartIsWordBoundary)
				return
		if ErasesTypedText
				TypedWord_Backspace()
		HSE_StartIsWordBoundary := false
		HSE_StartIsLineStart := false
}

; Generic reset. KnownTerminatorBefore declares whether the caller can
; vouch for the new cursor position abutting a word boundary:
;   - true for keystrokes that land at a known fresh context: Tab, Enter
;     (terminator emitted), Ctrl+A (selection replaced), arrows, Escape,
;     mouse click (cursor moved — next run starts fresh).
;   - false for destructive or content-replacing operations where the
;     buffer content to the left is completely unknown: Ctrl+X (cut),
;     Ctrl+V (paste), Ctrl+Z/Y (undo/redo), backspace on empty buffer.
; AtLineStart further declares that the caret sits at the start of an empty
; input line (HSE_StartIsLineStart); it holds only with a known boundary.
; WordCaret says what the reset means for the last word typed (TypedWord_Leave).
HSE_FeedReset(KnownTerminatorBefore := false, IsPhysical := false, AtLineStart := false, WordCaret := "unsure") {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_Suppressed
		global HSE_FinalNoOpPending, HSE_PrivateAncestry
		if HSE_Suppressed and !IsPhysical {
				return
		}
		TypedWord_Leave(WordCaret)
		HSE_FinalNoOpPending := false
		HSE_Buffer := ""
		HSE_PrivateAncestry := ""
		HSE_StartIsWordBoundary := !!KnownTerminatorBefore
		HSE_StartIsLineStart := HSE_StartIsWordBoundary and !!AtLineStart
}

; Suppress / un-suppress feeds for the duration of an internal SendEvent
; burst. The release no longer wipes the buffer because HSE_DispatchMatch
; now calls HSE_ApplyExpansion immediately after its send burst — that
; mirrors the post-expansion screen state exactly, and a wipe here would
; throw it away and turn « config★ » into a buffer of "" with a default
; word-boundary flag of false (the next char would then refuse to fire
; because it would not know the cursor sits at a word boundary).
;
; Callers that genuinely want to wipe the buffer (e.g. on focus change to
; an unknown context) should call HSE_HardReset() explicitly.
HSE_Suppress(YesNo) {
		global HSE_Suppressed
		if YesNo {
				HSE_Suppressed += 1
		} else {
				HSE_Suppressed := Max(0, HSE_Suppressed - 1)
		}
}

; Force the buffer back to a known-empty state with no word-boundary
; assumption. Use sparingly — a hard reset means subsequent triggers that
; sit flush at the start of the new buffer will refuse to fire until a
; word terminator has been observed.
HSE_HardReset() {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_FinalNoOpPending
		global HSE_PrivateAncestry
		TypedWord_Leave("unsure")
		HSE_Buffer := ""
		HSE_PrivateAncestry := ""
		HSE_StartIsWordBoundary := false
		HSE_StartIsLineStart := false
		HSE_FinalNoOpPending := false
}

; Forgets a final expansion's output from the matcher: nothing may complete a
; trigger through it, on any later key. Only what the output says about the word
; start survives. A caller holds the buffer transaction open (Critical). macOS
; (commit_suppress_rescan) and Linux (engine:reset) do the same.
; @param Effect {Object} The committed effect, for KnownBoundaryAfter.
_HSE_ForgetFinalOutput(Effect) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_FinalNoOpPending
		global HSE_PrivateAncestry
		; The caret has not moved: a quotation around the output stays open.
		if (!Effect.IsPrivate and IsSet(TypographyLayer_Hold))
				TypographyLayer_Hold(HSE_Buffer)
		TypedWord_Leave("here")
		HSE_Buffer := ""
		HSE_PrivateAncestry := ""
		HSE_StartIsWordBoundary := Effect.KnownBoundaryAfter
		HSE_StartIsLineStart := false
		HSE_FinalNoOpPending := false
}

; Whether a value is a valid hotstrings.idle_reset_seconds: a finite
; non-negative number of seconds, 0 meaning the reset is disabled. Same rule as
; the shared Lua engine's valid_idle_reset_seconds.
; @param Value {Any} Candidate read from config.toml or a menu prompt.
; @returns {Boolean}
HSE_ValidIdleResetSeconds(Value) {
		if !((Value is Integer) or (Value is Float))
				return false
		; NaN compares unequal to itself; an infinity survives no subtraction.
		return Value == Value and Value >= 0 and (Value - Value) == 0
}

; Whether the pause before the current keystroke starts a new word.
;
; Without it the buffer kept the last word for as long as the user stayed
; away, so the first key typed after a pause was read as the middle of that
; word and every word-start hotstring stayed silent until a delimiter. Mirrors
; the shared Lua engine's idle_resets_word; A_TickCount is millisecond-exact
; for this purpose, so no clock resolution is subtracted.
; @param LastTick {Integer|String} Tick of the previous keystroke, "" before any.
; @param NowTick {Integer} Tick of the current keystroke.
; @param IdleSeconds {Number} hotstrings.idle_reset_seconds; 0 disables the reset.
; @returns {Boolean}
HSE_IdleResetsWord(LastTick, NowTick, IdleSeconds) {
		if !HSE_ValidIdleResetSeconds(IdleSeconds)
				throw ValueError("HSE_IdleResetsWord: the idle delay must be a non-negative number of seconds.")
		if (IdleSeconds == 0 or LastTick == "")
				return false
		; Keep exact reachable integer deadlines; only wider seconds need a
		; floating product so native multiplication cannot wrap into immediate reset.
		Milliseconds := (IdleSeconds is Integer) && IdleSeconds <= (0x7FFFFFFFFFFFFFFF // 1000)
				? IdleSeconds * 1000 : IdleSeconds * 1000.0
		return NowTick - LastTick >= Milliseconds
}

; The idle delay in force: the published value, or the manifest default before
; the loader ran (unit harness, early boot).
; @returns {Number}
HSE_IdleResetSecondsCurrent() {
		global HSE_IdleResetSeconds
		return HSE_IdleResetSeconds == ""
				? ManifestDefaultFor(ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS)
				: HSE_IdleResetSeconds
}

; Whether a mouse click starts a new word: the published value, or the
; manifest default before the loader ran.
; @returns {Boolean}
HSE_ClickResetsWordCurrent() {
		global HSE_ClickResetsWord
		Value := HSE_ClickResetsWord == ""
				? ManifestDefaultFor(ConfigKey.HOTSTRINGS_CLICK_RESETS_WORD)
				: HSE_ClickResetsWord
		return Value ? true : false
}

; What a text typed by hand although a hotstring produces it does: the published
; value, or the manifest default before the loader ran.
; @returns {String} "off", "reminder" or "strict".
HSE_ReminderModeCurrent() {
		global HSE_ReminderMode
		return HSE_ReminderMode == "" ? ManifestDefaultFor(ConfigKey.HOTSTRINGS_REMINDER_MODE) : HSE_ReminderMode
}

; Whether a value is one hotstrings.reminder_mode accepts (the shared
; reminder.is_mode).
; @param Value {Any}
; @returns {Boolean}
HSE_ValidReminderMode(Value) {
		return Value is String && (Value == "off" || Value == "reminder" || Value == "strict")
}

; Whether a Backspace right after an expansion undoes it: the published value,
; or the manifest default before the loader ran.
; @returns {Boolean}
HSE_BackspaceRestoreEnabledCurrent() {
		global HSE_BackspaceRestoreEnabled
		Value := HSE_BackspaceRestoreEnabled == ""
				? ManifestDefaultFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_ENABLED)
				: HSE_BackspaceRestoreEnabled
		return Value ? true : false
}

; How long after an expansion a Backspace still undoes it, in milliseconds:
; the published value, or the manifest default before the loader ran.
; @returns {Integer}
HSE_BackspaceRestoreWindowMsCurrent() {
		global HSE_BackspaceRestoreWindowMs
		return HSE_BackspaceRestoreWindowMs == ""
				? ManifestDefaultFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS)
				: HSE_BackspaceRestoreWindowMs
}

; Whether a value is a valid hotstrings.backspace_restore_window_ms: a whole
; positive number of milliseconds. Same rule as the shared Lua
; backspace_restore.valid_window_ms; the value schema bounds its range.
; @param Value {Any} Candidate read from config.toml or a menu prompt.
; @returns {Boolean}
HSE_ValidBackspaceRestoreWindowMs(Value) {
		return (Value is Integer) and Value >= 1
}

; Whether a Backspace at NowTick still undoes an expansion committed at
; CommittedTick: the window is inclusive, as the shared Lua
; backspace_restore.within_window.
; @param CommittedTick {Integer} A_TickCount of the expansion's commit.
; @param NowTick {Integer} A_TickCount of the Backspace.
; @param WindowMs {Integer} hotstrings.backspace_restore_window_ms.
; @returns {Boolean}
HSE_BackspaceRestoreWithinWindow(CommittedTick, NowTick, WindowMs) {
		if !HSE_ValidBackspaceRestoreWindowMs(WindowMs)
				throw ValueError("HSE_BackspaceRestoreWithinWindow: the window must be a whole positive number of milliseconds.")
		Elapsed := NowTick - CommittedTick
		return Elapsed >= 0 and Elapsed <= WindowMs
}

; The text a restore types back (shared Lua backspace_restore.restored_text):
; the trigger without a final magic key, which is an action and not text, then
; the terminator typed after the output, so « adn » and Space come back whole.
; @param Trigger {String} What the user typed for the expansion, as on screen.
; @param MagicKey {String} The magic key in effect, "" when none.
; @param Replayed {String} The terminator typed back after the output, "" when none.
; @returns {String}
HSE_BackspaceRestoredText(Trigger, MagicKey, Replayed) {
		Text := Trigger
		if (MagicKey != "" and StrLen(Text) >= StrLen(MagicKey)
				and SubStr(Text, -StrLen(MagicKey)) == MagicKey)
				Text := SubStr(Text, 1, StrLen(Text) - StrLen(MagicKey))
		return Text . Replayed
}

; Whether one of the event word-reset settings is on: the published value, or
; the manifest default before the loader ran.
; @param Key {String} "arrow_resets_word", "shortcut_resets_word" or
;        "tap_hold_resets_word".
; @returns {Boolean}
HSE_WordResetFlagCurrent(Key) {
		global HSE_ArrowResetsWord, HSE_ShortcutResetsWord, HSE_TapHoldResetsWord
		switch Key {
				case ConfigLeaf.ARROW_RESETS_WORD: Value := HSE_ArrowResetsWord
				case ConfigLeaf.SHORTCUT_RESETS_WORD: Value := HSE_ShortcutResetsWord
				case ConfigLeaf.TAP_HOLD_RESETS_WORD: Value := HSE_TapHoldResetsWord
				default: throw ValueError("Unknown word-reset setting: " . Key)
		}
		if (Value == "")
				Value := ManifestDefaultFor("hotstrings." . Key)
		return Value ? true : false
}

; Apply an expansion to the buffer to mirror the screen change a hotstring
; fire produces. The trigger suffix is stripped off the right end together
; with the end character (when one is involved — the dispatcher BackSpaces
; both off the screen) and the replacement is appended, followed by the
; end character re-emitted. The buffer therefore matches « what the cursor
; sits behind » exactly, regardless of whether the end char was a word
; terminator (the new HSE_FeedChar keeps terminators in the buffer too,
; so triggers that span them — e.g. « ,a → ja » — can still match).
;
; A final entry (Spec.FinalResult, or the final last link of a chain: ChainIsFinal)
; is the end of it: its output leaves the matcher (_HSE_ForgetFinalOutput).
HSE_ApplyExpansion(Spec, Replacement, EndChar := "", ForceConsumeEndChar := false, ExtraStrip := 0, ChainIsFinal := false) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_MAX_BUFFER_LEN, HSE_TypoNbspStripped
		global HSE_PrivateAncestry

		StripLen := _HSE_ExpansionStripUnits(Spec.Length + ExtraStrip, EndChar, HSE_TypoNbspStripped)
		EmittedEndChar := HSE_PlanTail(_HSE_ExpansionPath(EndChar),
				_HSE_EndCharConsumed(EndChar, ForceConsumeEndChar), EndChar)
		ClearAll := Spec.HasOwnProp("OnlyText") and !Spec.OnlyText
		InsertedText := ClearAll ? "" : Replacement . EmittedEndChar
		Effect := {
				IsPrivate: Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate,
				ClearAll: ClearAll,
				DeleteFromEnd: StripLen,
				InsertedText: InsertedText,
				EndCharEmitted: EmittedEndChar != "",
				; The terminator typed after the output: a Backspace undo types it back.
				EndCharText: ClearAll ? "" : EmittedEndChar,
				; A consumed end character is absent from the screen and cannot
				; terminate the replacement context merely because it selected the match.
				; The replacement itself may nevertheless end at a real boundary, so
				; publish the actual final inserted character rather than the selector.
				KnownBoundaryAfter: !ClearAll and InsertedText != ""
						and ((Spec.HasOwnProp("OpensWord") and Spec.OpensWord)
						or _HSE_CharOpensWord(SubStr(InsertedText, -_TextTailCodeUnits(InsertedText, 1)), _HSE_WordBoundarySet()))
		}
		; Send-key syntax can move the caret, change focus, or emit text that is
		; intentionally different from the payload (for example '""{Left}'). The
		; exact left-of-caret text is therefore unknowable without duplicating AHK's
		; parser. Clear the model rather than publishing a confidently false buffer.
		if Effect.ClearAll {
				TypedWord_Leave("gone")
				HSE_Buffer := ""
				HSE_PrivateAncestry := ""
				HSE_StartIsWordBoundary := false
				return Effect
		}
		BufLen := StrLen(HSE_Buffer)

		; Strip the trigger suffix (and the end char when present). Be
		; defensive: if the buffer drifted out of sync we still strip
		; StripLen chars off the right end since that reflects the BackSpace
		; count the dispatcher will send.
		if (BufLen >= StripLen) {
				HSE_Buffer := SubStr(HSE_Buffer, 1, BufLen - StripLen)
		} else {
				HSE_Buffer := ""
		}

		; Append the replacement, then the end character if any.
		; Consumed delimiters are swallowed by the dispatcher and never re-injected
		; into the app — appending them to the buffer here would desync it with the
		; actual screen state and make the next trigger match against a ghost char.
		HSE_Buffer .= Effect.InsertedText

		_HSE_TrimBufferToCapacity()
		HSE_PrivateAncestry := Effect.IsPrivate ? HSE_Buffer : ""
		if (ChainIsFinal or (Spec.HasOwnProp("FinalResult") and Spec.FinalResult))
				_HSE_ForgetFinalOutput(Effect)
		return Effect
}


; Whether one character is part of a word, the rule macOS and Linux share
; (text_utils.is_hotstring_word_char in _shared/core/text/engine/utils_core.lua): every
; non-ASCII character, "@", letters, digits and "_". The shared repeat_key
; corpus pins the three drivers to it.
; @param Ch {String} One character (a surrogate pair counts as one).
; @returns {Boolean}
HSE_IsWordChar(Ch) {
		if (Ch == "")
				return false
		if (Ord(Ch) > 127)
				return true
		return Ch == "@" or RegExMatch(Ch, "^[A-Za-z0-9_]$") > 0
}

; A word character for the repeat: the shared rule, minus any delimiter the user
; added to the word delimiters (a custom delimiter ends a word on Windows).
_HSE_RepeatWordChar(Ch) {
		return Ch != "" and !_HSE_CharOpensWord(Ch, _HSE_WordBoundarySet())
}

; Attempt the magic-key repeat: when the user types <x><MagicKey> and x is
; preceded by at least one non-terminator letter (i.e. x is not the first
; letter of the word), emit <x><x> instead. This is the engine-level fallback
; that replaced the now-removed [[repeat]] TOML entries — it fires only when no
; registered hotstring already claimed the <x><MagicKey> sequence.
;
; HSE_PreviewNextDecision still reports it, so the oracle stays the truth about
; what the magic key fires, but the bubble never offers it: IsRepeat is what
; _PrefixDecisionIsDoubling reads to withhold the row (no-repeat-preview).
;
; Returns a minimal Spec-like object compatible with HSE_DispatchMatch (star
; trigger, no end char) or "" when the repeat condition is not met.
; The repeat's activation window in seconds: the delay the override cascade
; resolves for the magic key category, the window macOS applies (STAR_TRIGGER).
; @returns {Number|String} Seconds (0 = always), or "" when it cannot be resolved.
HSE_RepeatWindowSeconds() {
		try Resolved := HotstringsResolve("magickey", "repeat_corrections")
		catch as Err {
				LoggerError("HSE", "The repeat window could not be resolved ({1}): the repeat is refused.", Err.Message)
				return ""
		}
		Delay := Resolved.HasOwnProp("Delay") ? Resolved.Delay : ""
		return Delay == "" ? 0 : Delay
}

HSE_TryRepeatKey(MagicKey) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_WORD_TERMINATORS, HSE_RepeatEnabled, HSE_Suppressed
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_PrivateAncestry, HSE_PersonalOnly
		; The live-rebuild fence belongs here as much as in HSE_FindMatchAtEnd. While
		; the registry is being rewritten the matcher answers "" for EVERY sequence —
		; that means "the registry cannot answer right now", not "no trigger claims
		; this". _OnPrefixChar cannot tell the two apart, so it falls through to this
		; fallback and the doubling replaces the expansion the user asked for with
		; different text for the ~1.3 s a live toggle takes. Passing the keystroke
		; through unexpanded is the contract RebuildHotstringsLive advertises.
		if (HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0
				or !HSE_RepeatEnabled or HSE_Suppressed) {
				return ""
		}
		; The repeat is not the user's own hotstring (hotstrings.personal_only_apps).
		if HSE_PersonalOnly
				return ""
		MkLen := StrLen(MagicKey)
		BufLen := StrLen(HSE_Buffer)
		; Buffer must contain at least <x><RepeatChar><MagicKey> = MkLen+2 chars.
		if (BufLen <= MkLen) {
				return ""
		}
		; Verify the buffer ends with MagicKey.
		if (SubStr(HSE_Buffer, -MkLen) !== MagicKey) {
				return ""
		}
		; The char being repeated is immediately before the magic key.
		RepeatCharEnd := BufLen - MkLen
		RepeatCharPos := _TextCodepointStart(HSE_Buffer, RepeatCharEnd)
		RepeatChar := _TextCompleteTailScalar(SubStr(HSE_Buffer, RepeatCharPos, RepeatCharEnd - RepeatCharPos + 1))
		; Only a word character repeats (HSE_IsWordChar, the shared rule), and never
		; the magic key itself: two keys in a row are a second trigger, not a repeat.
		if (RepeatChar == "" or RepeatChar == MagicKey or !_HSE_RepeatWordChar(RepeatChar)) {
				return ""
		}
		; The char before RepeatChar must exist and be a non-terminator — this ensures
		; RepeatChar is at least the 2nd letter of the current word.
		PredPos := RepeatCharPos - 1
		if (PredPos < 1) {
				; RepeatChar is flush at the start of the buffer — refuse to repeat because
				; we cannot confirm it is mid-word.
				return ""
		}
		PredStart := _TextCodepointStart(HSE_Buffer, PredPos)
		PredChar := _TextCompleteTailScalar(SubStr(HSE_Buffer, PredStart, PredPos - PredStart + 1))
		; Word character, not "not a terminator": after an opening quote, a
		; parenthesis or a hyphen the char is the FIRST letter of its word, so
		; doubling it is meaningless and the real expansion must win instead.
		if (PredChar == "" or !_HSE_RepeatWordChar(PredChar)) {
				return ""
		}
		; When PredChar starts at position 1 of the buffer (PredStart == 1) and the buffer
		; start context is unknown (HSE_StartIsWordBoundary = false), we cannot confirm
		; RepeatChar is truly the 2nd+ letter of a word — refuse to avoid false-positive
		; doubling when a registered text-expansion with the same suffix happens to fail
		; its own word-boundary check.
		if (PredStart == 1 and !HSE_StartIsWordBoundary) {
				return ""
		}
		; All checks passed — build a transient Spec and fire.
		TriggerStr := RepeatChar . MagicKey
		; The scalar is derived from a secret while the text before the magic key is
		; still a prefix of the private expansion the matcher kept: the repeat keeps
		; the classification (metrics, AI context, queued events), and its own
		; application re-marks the ancestry so a further repeat stays private.
		Before := SubStr(HSE_Buffer, 1, BufLen - MkLen)
		DerivedPrivate := HSE_PrivateAncestry != ""
				and SubStr(HSE_PrivateAncestry, 1, StrLen(Before)) == Before
		; The repeat answers the magic key within its category's window, as on
		; macOS (decision of 2026-11-06): the dispatcher's time gate measures it
		; from the repeated letter, complex-key widening included; 0 is always.
		WindowSeconds := HSE_RepeatWindowSeconds()
		if (WindowSeconds == "")
				return ""
		return {
				TimeActivationSeconds: WindowSeconds,
				PrevCharKey: HSE_TimeGateReferenceChar(TriggerStr, true),
				Trigger:     TriggerStr,
				Length:      StrLen(TriggerStr),
				Star:        true,
				InWord:      true,
				IsRepeat:    true,
				TransientKind: "repeat",
				Replacement: RepeatChar . RepeatChar,
				OnlyText:    true,
				FinalResult: false,
				IsPrivate:   DerivedPrivate,
				Category:    "magickey",
				Section:     "repeat_corrections"
		}
}


; Resolve @<letters>★ to the concatenation of the personal_info fields those
; letters alias, at FIRE time rather than at registration time.
;
; WHY THIS EXISTS: the combos used to be pre-registered, and a pre-registered
; combo is an enumeration. Registration stops at one letter (the retired
; pattern_max_length setting grew it exponentially), and with thirteen alias
; letters each further letter multiplies it: 169 registrations
; at length two, 2 197 at three, 28 561 at four. So every multi-letter combo came
; from a hand-written list of thirty-one calls, and that list was missing @npdt,
; @nt, and most of the other 28 000. The user typed @npdt, nothing happened, and
; nothing anywhere said why: the tag resolved letter by letter, the value existed,
; and the only thing absent was a line in a list.
;
; Resolving instead of enumerating costs ONE registration-free code path, makes
; every combination work — including orders nobody thought to list — and keeps
; the memory flat. Order is significant for free: @npd and @dpn walk the same
; letters in different sequence and concatenate their fields in that sequence.
;
; PRIORITY: this is a fallback, reached only when no registered trigger claimed
; the sequence, so the literal tags (@iban★, @tel★) and the dates (dt★) still
; win — dt is the short-date trigger while "d" and "t" are also alias letters, and
; the registration is what decides. It runs BEFORE HSE_TryRepeatKey because it is the
; more specific of the two: @nn★ must expand two fields, not double an "n".
;
; SINGLE SOURCE: the engine owns the tag walk and letters-to-fields resolution;
; the tooltip receives this transient Spec through HSE_PreviewNextDecision and
; only masks its immutable field/value snapshot for display.
;
; @param MagicKey {String} The user's magic key, i.e. the trigger's last character.
; @return A transient Spec compatible with HSE_DispatchMatch, or "" when the
;   buffer does not end with a resolvable @-combo.
HSE_TryPersonalInfoCombo(MagicKey) {
		global HSE_Buffer, HSE_Suppressed, HSE_RebuildInProgress, HSE_RegistryTransitionDepth
		global HSE_PersonalInfoCombosEnabled, PersonalInformation, PI_PREVIEW_CATEGORY, PERSONAL_INFO_TAGS
		; Same live-rebuild fence as HSE_TryRepeatKey: while the registry is being
		; rewritten the matcher answers "" for every sequence, which means "cannot
		; answer now", not "nothing claims this". Expanding here during that window
		; would beat a registered tag that is about to come back.
		if (HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0
				or HSE_Suppressed or !HSE_PersonalInfoCombosEnabled) {
				return ""
		}
		MkLen := StrLen(MagicKey)
		BufLen := StrLen(HSE_Buffer)
		if (MkLen == 0 or BufLen <= MkLen) {
				return ""
		}
		if (SubStr(HSE_Buffer, -MkLen) !== MagicKey) {
				return ""
		}
		; The tag walker reads a buffer that ENDS at the tag, so hand it the buffer
		; with the magic key removed.
		Body := SubStr(HSE_Buffer, 1, BufLen - MkLen)
		Tag := _PIPreviewTrailingTag(Body)
		if (Tag == "") {
				return ""
		}
		Fields := _PIPreviewFieldsForTag(Tag)
		if (Fields.Length == 0) {
				return ""
		}
		; A Tab between fields: the values land in consecutive form fields, which is
		; what a multi-field combo is for. Each letter of a letter tag sets the case
		; of its own field (HCD-5); a named tag types its value as stored.
		IsNamedTag := IsSet(PERSONAL_INFO_TAGS) and PERSONAL_INFO_TAGS.Has(StrLower(Tag))
		Replacement := ""
		PreviewValues := []
		for Index, Field in Fields {
				; An alias pointing at a field the user has not filled in must decline
				; the whole combo rather than expand a shorter one — a partial expansion
				; is silently wrong in a form, where the remaining fields shift up.
				if (!IsSet(PersonalInformation) or !PersonalInformation.Has(Field)) {
						return ""
				}
				Value := PersonalInformation[Field]
				if (Value == "") {
						return ""
				}
				if !IsNamedTag
						Value := PersonalInfoTagCasedValue(SubStr(Tag, Index, 1), Value)
				PreviewValues.Push(Value)
				if (Index > 1) {
						Replacement .= "{Tab}"
				}
				Replacement .= SendEscapeLiteral(Value)
		}
		TriggerStr := "@" . Tag . MagicKey
		; IsPrivate is not optional here: every field this resolver can reach comes
		; from personal_info.toml, so the replacement is by construction the user's
		; own data and must not reach the metrics row or the fire trace.
		; FinalResult routes the send through SendFinalResult (SendInput), which is
		; what every other @ registration uses — measured, it is the path the
		; keystats's InputHook does not observe.
		; The dynamic category's expansion delay, as for the registered @-tags and
		; on macOS and Linux (maintainer decision HCD-4, 2026-11-21).
		return {
				TimeActivationSeconds: _DynamicHotstringDelay(),
				PrevCharKey: HSE_TimeGateReferenceChar(TriggerStr, true),
				Trigger:     TriggerStr,
				Length:      StrLen(TriggerStr),
				Star:        true,
				InWord:      true,
				Replacement: Replacement,
				OnlyText:    false,
				FinalResult: true,
				IsPrivate:   true,
				TransientKind: "personal_combo",
				PreviewFields:  Fields.Clone(),
				PreviewValues:  PreviewValues,
				Category:    IsSet(PI_PREVIEW_CATEGORY) ? PI_PREVIEW_CATEGORY : "personal"
		}
}

; Ask the real engine for the complete decision the next physical character
; would produce, without changing live state. Candidate selection is simulated
; under a short Critical snapshot; callable resolution and case/time gates then
; run through the SAME preflight HSE_DispatchMatch uses, outside Critical.
; Raw callbacks deliberately fail closed: calling one to preview it would execute
; its side effects, while guessing its verdict would recreate a second engine.
; @return A canonical decision object, or "" when the actual dispatch would decline.
HSE_PreviewNextDecision(Buffer, NextChar) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_LastMatch, HSE_LastEndChar
		global HSE_TypoNbspStripped, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
		global HSE_RegistryTransitionDepth
		global HSE_RebuildInProgress, ScriptInformation, HSE_FinalNoOpPending
		if !(Buffer is String) or !(NextChar is String) or NextChar == ""
				return ""

		PreviousCritical := Critical("On")
		; A transition is an unavailable answer, not an empty registry. Decline the
		; whole preview transaction before touching the simulation globals so a
		; mid-reload bubble can never advertise an old/fallback decision.
		if (HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0) {
				Critical(PreviousCritical)
				return ""
		}
		SavedBuffer := HSE_Buffer
		SavedStartBoundary := HSE_StartIsWordBoundary
		SavedStartLineStart := HSE_StartIsLineStart
		SavedLastMatch := HSE_LastMatch
		SavedLastEndChar := HSE_LastEndChar
		SavedTypoNbsp := HSE_TypoNbspStripped
		SavedFinalNoOpPending := HSE_FinalNoOpPending
		RegistryGeneration := HSE_RegistryGeneration
		RuntimeDecisionGeneration := HSE_RuntimeDecisionGeneration
		Match := ""
		SimulatedBuffer := ""
		SimulatedEndChar := ""
		SimulatedTypoNbsp := false
		try {
				HSE_Buffer := Buffer
				Match := HSE_FeedChar(NextChar, true)
				MagicKey := (IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey"))
						? ScriptInformation["MagicKey"] : ""
				; These are MAGIC-KEY fallbacks, not generic completion fallbacks. Passing
				; Space here used to invent a repeat such as "b " that can never fire.
				if (Match == "" and NextChar == MagicKey)
						Match := HSE_TryPersonalInfoCombo(MagicKey)
				if (Match == "" and NextChar == MagicKey and IsSet(UserHotstringsPreviewSpec))
						Match := UserHotstringsPreviewSpec(Buffer, NextChar)
				if (Match == "" and NextChar == MagicKey)
						Match := HSE_TryRepeatKey(MagicKey)
				SimulatedBuffer := HSE_Buffer
				SimulatedEndChar := HSE_LastEndChar
				SimulatedTypoNbsp := HSE_TypoNbspStripped
		} finally {
				HSE_Buffer := SavedBuffer
				HSE_StartIsWordBoundary := SavedStartBoundary
				HSE_StartIsLineStart := SavedStartLineStart
				HSE_LastMatch := SavedLastMatch
				HSE_LastEndChar := SavedLastEndChar
				HSE_TypoNbspStripped := SavedTypoNbsp
				HSE_FinalNoOpPending := SavedFinalNoOpPending
				Critical(PreviousCritical)
		}
		if !IsObject(Match)
				return ""
		if (Match.HasOwnProp("RawCallback") and Match.RawCallback)
				return ""

		Decision := ""
		try Decision := _HSE_PrepareDispatchDecision(
				Match, SimulatedBuffer, SimulatedEndChar, SimulatedTypoNbsp)
		catch as Err {
				try LoggerError("HSEPreview", "Preparing the canonical decision failed: {1}.", Err.Message)
				return ""
		}
		if !IsObject(Decision)
				return ""

		; A callable may yield. Refuse to publish the answer if any registry writer
		; committed while it ran, even when the new registry reused the same trigger.
		PreviousCritical := Critical("On")
		try {
				if (RegistryGeneration != HSE_RegistryGeneration
						or RuntimeDecisionGeneration != HSE_RuntimeDecisionGeneration)
						return ""
				if Match.HasOwnProp("UserCodeGeneration")
						Decision.UserCodeGeneration := Match.UserCodeGeneration
				Decision.RegistryGeneration := RegistryGeneration
				Decision.RuntimeDecisionGeneration := RuntimeDecisionGeneration
				Decision.BufferBefore := Buffer
				Decision.BufferAfterCompletion := SimulatedBuffer
				Decision.Completion := NextChar
				Decision.EndChar := SimulatedEndChar
				Decision.TypoNbspStripped := SimulatedTypoNbsp
				Decision.SpecIdentity := Match.HasOwnProp("TransientKind") ? 0 : ObjPtr(Match)
				Decision.TransientKind := Match.HasOwnProp("TransientKind") ? Match.TransientKind : ""
		} finally {
				Critical(PreviousCritical)
		}
		return Decision
}

; Compatibility accessor for tests and callers interested only in selection.
; It still routes through the complete decision, so a timed/case/dynamic mapping
; that dispatch would decline is never reported as a match.
HSE_PreviewNextMatch(Buffer, NextChar) {
		Decision := HSE_PreviewNextDecision(Buffer, NextChar)
		return IsObject(Decision) ? Decision.Spec : ""
}

; match.ahk filters candidates by the typed languages and dispatch.ahk notes the
; entry each fire produced, so the matcher owns that dependency instead of
; relying on the catalogue loader having been included first.
#Include %A_LineFile%\..\..\catalogue\language_conflicts.ahk
#Include %A_LineFile%\..\..\catalogue\app_scope.ahk
#Include match.ahk
#Include injection_plan.ahk
#Include backspace_steps.ahk
#Include inline_completion.ahk
#Include %A_LineFile%\..\..\expander\insertion_output.ahk
#Include dispatch.ahk
#Include cascade.ahk
