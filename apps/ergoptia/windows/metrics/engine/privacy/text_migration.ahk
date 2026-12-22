; metrics/engine/privacy/text_migration.ahk

; ==============================================================================
; MODULE: Typed-Text At-Rest Migration (AutoHotkey)
; DESCRIPTION:
; Windows counterpart of {linux,macos}/modules/keystats/text_migration.lua.
; Converts the typed-text columns of rows that were ALREADY stored before the
; at-rest setting changed: ticking the box encrypted only what was written from
; that point on, so a machine with a year of logs enabled a setting that left
; every earlier row in clear. Unticking it had the mirror defect.
;
; WHY THIS ONE REWRITES A FILE AND THE OTHER TWO REWRITE A DATABASE:
; This driver never opens db.sqlite. Its store on disk is data.sql, an
; append-only ledger of INSERT statements, and db.sqlite is a disposable cache
; the launcher rebuilds from it in tmpdir on demand. Rewriting the database
; would therefore protect nothing: the next rebuild would restore the plaintext
; straight out of data.sql. The ledger IS the data at rest, so the ledger is
; what gets converted.
;
; WHY IT IS SAFE TO REWRITE AN APPEND-ONLY FILE:
; The converted ledger is built beside the original and published with a single
; move. Until that move the original is untouched, so an interruption at any
; point - crash, reload, power loss - leaves data.sql exactly as it was, and the
; abandoned staging file is discarded on the next attempt. The ingest tick is
; held off for the duration (KL_Mig_IsActive), so no append can be lost in the
; window between the last read and the move; today.log keeps buffering meanwhile,
; exactly as it already does during a typing burst.
;
; THE VAULT PASS:
; Once a metrics vault exists (vault.ahk) it alone decides: a pass seals every
; clear or version 1 value under its folder key and opens each new envelope
; again before the old form is dropped. A version 1 value this machine's key
; does not open is kept as it is and counted. The marker file then names the
; vault, so another vault or a ledger restored by a sync is sealed again.
;
; WHY IT RESUMES:
; A ledger of several gigabytes takes longer than one session. Every
; KL_MIG_CHECKPOINT_BYTES the stage is flushed and its position recorded beside
; it; the next start goes on from there when the ledger is still the same file,
; and starts over otherwise.
;
; PERFORMANCE:
; The ledger is streamed one statement at a time, never loaded whole, and a
; bounded number of statements is converted per timer slice so the keyboard hook
; keeps running. The key is derived once and cached by keystats_text_cipher.
; ==============================================================================

; ==============================================================================
; ==============================================================================
; ======= 1/ Constants =========================================================
; ==============================================================================
; ==============================================================================

; The statement shape this migration recognises, completed by a table's name.
; Anything else in the ledger - comments, PRAGMA, BEGIN/COMMIT, every other
; events_* INSERT - is copied through byte for byte.
global KL_MIG_INSERT_PREFIX := "INSERT OR IGNORE INTO "

; The table of the typed rows, the one the version 1 option seals.
global KL_MIG_TYPED_TABLE := "events_typing"

; The columns a conversion may rewrite in each table, with the suffix each one's
; IV input carries. A vault seals the four tables, the version 1 option the typed
; rows only. MUST match KL_BuildInsertTyping and the shared Lua plan
; (_shared/metrics/engine/privacy/text_migration_core.lua): the IV is not stored, it is
; recomputed from the row identity, so a suffix that drifts produces rows that
; decrypt to garbage. The aggregates are deliberately absent - the dashboard
; computes over them, and an encrypted blob in one would break every query while
; protecting nothing.
global KL_MIG_TABLES := Map(
		KL_MIG_TYPED_TABLE, [["text", ""], ["events_json", "j"]],
		"events_hotstring", [["trigger", "t"], ["replacement", "p"]],
		"events_roi", [["meta_json", "m"]],
		"events_llm", [["context", "c"], ["predictions_json", "l"], ["prediction", "q"],
				["all_predictions_json", "a"], ["deleted_text", "d"]])

; The directions a pass can run in. A vault pass is the only one once a vault exists.
global KL_MIG_MODE_ENCRYPT := "encrypt"
global KL_MIG_MODE_DECRYPT := "decrypt"
global KL_MIG_MODE_VAULT := "vault"

; Posture written by a vault pass, completed by the vault's folder key id.
global KL_MIG_VAULT_POSTURE := "vault:"

; Suffix of the resume point beside the stage, and the ledger bytes between two.
; KL_MIG_ORIGIN_BYTES of the ledger's start prove it is still the same file.
global KL_MIG_CHECKPOINT_SUFFIX := ".migrating.state"
global KL_MIG_CHECKPOINT_BYTES := 16777216
global KL_MIG_ORIGIN_BYTES := 4096

; Suffix of the staging ledger built beside the original.
global KL_MIG_STAGING_SUFFIX := ".migrating"

; Name of the file recording which posture the ledger has been fully converted
; to. Without it every launch would rewrite the whole ledger to change nothing.
global KL_MIG_MARKER_FILE := "encrypt_migrated.txt"

; Statements converted per timer slice, and the gap between slices. Each value
; costs one AES call, so a slice is short; the gap is what returns the message
; queue to the keyboard hook between them.
global KL_MIG_STATEMENTS_PER_SLICE := 200
global KL_MIG_SLICE_INTERVAL_MS := 25

; A converted ledger is not durably complete until its posture marker commits.
; One delayed retry absorbs a transient AV/indexer lock without spinning forever
; on a permanently unwritable directory; the pending state survives for resume
; or the next posture sync when that retry also fails.
global KL_MIG_MARKER_RETRY_MS := 1000

; Characters pulled from the ledger per read. Large enough that a 100 MB file is
; not read a statement at a time, small enough that memory stays flat.
global KL_MIG_READ_CHUNK_CHARS := 65536

; Delay before the boot-time posture check. Deferred so the comparison - and the
; rewrite it may start - never lands on the boot critical path.
global KL_MIG_BOOT_DELAY_MS := 3000

; A refused migration start keeps the last trustworthy posture in RAM and
; retries without spinning on a permanently unavailable key or locked ledger.
global KL_MIG_POSTURE_RETRY_MS := 30000




; ==============================================================================
; ==============================================================================
; ======= 2/ State =============================================================
; ==============================================================================
; ==============================================================================

class KLMigration {
		; Whether a pass is in flight. Read by KL_IngestOnce, which defers while it
		; is true so no append can be lost between the last read and the move.
		static active := false

		static mode := ""
		; The posture the pass in flight brings the ledger to.
		static posture := ""
		static sourcePath := ""
		static stagePath := ""
		static readFh := ""
		static writeFh := ""
		static stageBytesWritten := 0

		; Re-entrancy guard for KL_Mig_Slice.
		;
		; A slice does blocking file I/O, and AHK PUMPS MESSAGES during it — so the
		; one-shot KL_Mig_Tick this pass schedules can dispatch in the middle of a
		; slice already running. The inner slice can reach the end of the pass,
		; call _KL_Mig_Release (which sets writeFh back to "") and return into the
		; outer one, whose very next line is writeFh.Write(...). That surfaced as an
		; intermittent 'This value of type "String" has no method named "Write"'.
		static inSlice := false

		; Unconsumed input. Holds at most one statement plus the tail of the last
		; read, never the ledger.
		static buffer := ""
		static eof := false

		static scanned := 0
		static converted := 0
		; Values left in version 1 because their key is not this machine's.
		static kept := 0
		; Ledger bytes whose statements are in the stage, and the last recorded ones.
		static sourceBytesDone := 0
		static checkpointBytes := 0

		; Native Suspend does not stop one-shot timers. Keep the open stream and
		; cursor resumable, but let lifecycle ownership disarm every migration timer
		; until the matching resume reactor schedules exactly one continuation.
		static paused := false
		static syncPending := false

		; Publishing data.sql and publishing its posture are one logical commit. If
		; the marker write fails after the ledger move, retain the known posture and
		; completion counters so a cheap marker-only retry can finish the transaction.
		static pendingMarker := ""
		static pendingMarkerScanned := 0
		static pendingMarkerConverted := 0
		static pendingMarkerAnnounceSuccess := false
		; The ledger move itself is resumable too. This Map exists from handle close
		; through publish/marker/log completion, keeping ingest fenced across every
		; yield in what used to be an unowned active=false window.
		static commitPending := 0

		; Deterministic seams for lifecycle/commit regression tests. Production uses
		; SetTimer, the filesystem adapter, and LoggerSuccess directly.
		static timer_fn := 0
		static marker_commit_fn := 0
		static success_fn := 0
		static flush_fn := 0
		static size_fn := 0
}




; ==============================================================================
; ==============================================================================
; ======= 3/ SQL Tokenising ====================================================
; ==============================================================================
; ==============================================================================

; Returns the position of the `;` that ends the first statement in `s`, or 0
; when `s` does not contain a complete one yet.
; Quoting is tracked because the typed text this ledger carries can contain a
; semicolon, a double-dash, or an escaped quote - splitting on a bare `;` would
; cut a statement in half and corrupt the row.
_KL_Mig_StatementEnd(s) {
		i := 1
		while RegExMatch(s, "['/;\-]", &Found, i) {
				i := Found.Pos[0]
				c := Found[0]
				if (c = ";")
						return i
				if (c = "'") {
						i := _KL_Mig_LiteralEnd(s, i)
						if !i
								return 0
						continue
				}
				; A -- comment runs to end of line. It is copied through like everything
				; else, but its content must not be parsed: a comment holding an odd
				; number of quotes would otherwise flip the literal state for the rest of
				; the file.
				if (c = "-" && SubStr(s, i + 1, 1) = "-") {
						nl := InStr(s, "`n", , i)
						if (!nl)
								return 0
						i := nl + 1
						continue
				}
				if (c = "/" && SubStr(s, i + 1, 1) = "*") {
						closed := InStr(s, "*/", , i + 2)
						if !closed
								return 0
						i := closed + 2
						continue
				}
				i += 1
		}
		return 0
}

; Position after the string literal that opens at `start`, or 0 when it is cut.
; '' inside a literal is an escaped quote, not its end.
_KL_Mig_LiteralEnd(s, start) {
		quote := InStr(s, "'", true, start + 1)
		while (quote && SubStr(s, quote + 1, 1) = "'")
				quote := InStr(s, "'", true, quote + 2)
		return quote ? quote + 1 : 0
}

; Locate SQL tokens without allowing comment text to impersonate an INSERT.
; Possessive repetition prevents a long whitespace tail from backtracking.
_KL_Mig_StatementStart(s) {
		RegExMatch(s, "s)\A(?:[\x00\x09-\x0D\x20]++|--[^\n]*+(?:\n|\z)"
				. "|/\*(?:[^*]++|\*(?!/))*+(?:\*/|\z))*+", &Prefix)
		return Prefix.Len[0] + 1
}

; EOF may preserve comments and padding, but never an unconverted SQL fragment.
_KL_Mig_TailIsTrivia(s) {
		return _KL_Mig_StatementStart(s) > StrLen(s)
}

; Returns the position of the `)` closing the `(` at `openPos`, or 0.
_KL_Mig_MatchingParen(s, openPos) {
		i := openPos + 1
		depth := 1
		while RegExMatch(s, "['()]", &Found, i) {
				i := Found.Pos[0]
				if (Found[0] = "'") {
						i := _KL_Mig_LiteralEnd(s, i)
						if !i
								return 0
						continue
				}
				depth += Found[0] = "(" ? 1 : -1
				if (depth = 0)
						return i
				i += 1
		}
		return 0
}

; Splits a VALUES tuple body into its fields, keeping each one's exact text.
; Commas inside a quoted literal are part of the typed text, not separators.
_KL_Mig_SplitTuple(inner) {
		fields := []
		start := 1
		i := 1
		depth := 0
		while RegExMatch(inner, "['(),]", &Found, i) {
				i := Found.Pos[0]
				if (Found[0] = "'") {
						i := _KL_Mig_LiteralEnd(inner, i)
						if !i
								break
						continue
				}
				if (Found[0] = "(")
						depth += 1
				else if (Found[0] = ")")
						depth -= 1
				else if (depth = 0) {
						fields.Push(SubStr(inner, start, i - start))
						start := i + 1
				}
				i += 1
		}
		fields.Push(SubStr(inner, start))
		return fields
}

; 1-based index of `name` in a column-name list, or 0.
_KL_Mig_IndexOf(columns, name) {
		for index, column in columns {
				if (Trim(column) = name)
						return index
		}
		return 0
}

; Decodes only the quoted segments and control-byte joins emitted by SQLite_Q.
; Data resembling SQL stays inside its segment; arbitrary expressions are refused.
_KL_Mig_Unquote(literal) {
		if !(literal is String) || RegExMatch(literal, "[\x00\r]")
				throw ValueError("Migration requires a canonical SQLite text literal.")
		; Derive the two joins from their one production encoder. Each expression
		; is two empty quoted segments around the exact control-byte join.
		static nulExpression := SQLite_Q(Chr(0)), crExpression := SQLite_Q(Chr(13))
		static nulJoin := SubStr(nulExpression, 3, StrLen(nulExpression) - 4)
		static crJoin := SubStr(crExpression, 3, StrLen(crExpression) - 4)
		position := 1, length := StrLen(literal), value := ""
		loop {
				if (SubStr(literal, position, 1) != "'")
						throw ValueError("Migration requires a quoted SQLite text segment.")
				start := position + 1
				finish := InStr(literal, "'", true, start)
				; A doubled quote belongs to this segment, not to a control join.
				while finish && SubStr(literal, finish + 1, 1) = "'"
						finish := InStr(literal, "'", true, finish + 2)
				if !finish
						throw ValueError("Migration cannot decode an unfinished SQLite text segment.")
				value .= StrReplace(SubStr(literal, start, finish - start), "''", "'")
				position := finish + 1
				if position > length
						return value
				if (SubStr(literal, position, StrLen(nulJoin)) == nulJoin) {
						value .= Chr(0)
						position += StrLen(nulJoin)
				} else if (SubStr(literal, position, StrLen(crJoin)) == crJoin) {
						value .= Chr(13)
						position += StrLen(crJoin)
				} else {
						throw ValueError("Migration cannot decode an unsupported SQLite text expression.")
				}
		}
}




; ==============================================================================
; ==============================================================================
; ======= 4/ Statement Conversion ==============================================
; ==============================================================================
; ==============================================================================

; Converts one statement.
; @param sql          String One complete statement, terminator included.
; @param deviceIdLit  String The LOCAL device id, already SQL-quoted.
; @param mode         String One of the KL_MIG_MODE_* directions.
; @return Map ok / sql / changed. ok=false means the crypto failed and the
;   caller must abandon the pass rather than write anything: the original file
;   is still intact at that point, so nothing is lost.
KL_Mig_ConvertStatement(sql, deviceIdLit, mode) {
		unchanged := Map("ok", true, "sql", sql, "changed", false)
		failed    := Map("ok", false, "sql", sql, "changed", false)

		markerPos := _KL_Mig_StatementStart(sql)
		if !RegExMatch(SubStr(sql, markerPos, 64), "\A\Q" . KL_MIG_INSERT_PREFIX . "\E(events_\w+) ", &Head)
				|| !KL_MIG_TABLES.Has(Head[1]) || (mode != KL_MIG_MODE_VAULT && Head[1] != KL_MIG_TYPED_TABLE)
				return unchanged

		columnsOpen := InStr(sql, "(", , markerPos)
		if (!columnsOpen)
				return failed
		columnsClose := _KL_Mig_MatchingParen(sql, columnsOpen)
		if (!columnsClose)
				return failed
		columns := StrSplit(SubStr(sql, columnsOpen + 1, columnsClose - columnsOpen - 1), ",", " `t`r`n")

		valuesPos := InStr(sql, "VALUES", , columnsClose)
		if (!valuesPos)
				return failed
		valuesOpen := InStr(sql, "(", , valuesPos)
		if (!valuesOpen)
				return failed
		valuesClose := _KL_Mig_MatchingParen(sql, valuesOpen)
		if (!valuesClose)
				return failed

		fields := _KL_Mig_SplitTuple(SubStr(sql, valuesOpen + 1, valuesClose - valuesOpen - 1))
		; A tuple that does not line up with the column list is a statement this
		; parser does not understand. Rewriting it blind could put an envelope in the
		; wrong column, so the pass stops instead.
		if (fields.Length != columns.Length)
				return failed

		deviceIndex := _KL_Mig_IndexOf(columns, "device_id")
		idIndex     := _KL_Mig_IndexOf(columns, "id")
		if (!deviceIndex || !idIndex)
				return failed

		; A row imported from another device belongs to that device's key domain:
		; this machine could not decrypt it, and encrypting it would lock its owner
		; out of its own data.
		if (Trim(fields[deviceIndex]) != deviceIdLit)
				return unchanged

		rowId := Trim(fields[idIndex])
		changed := false
		for _, spec in KL_MIG_TABLES[Head[1]] {
				columnIndex := _KL_Mig_IndexOf(columns, spec[1])
				if (!columnIndex)
						continue
				raw := Trim(fields[columnIndex])
				; SQLite_Q carries NUL as a join, never inside the SQL statement.
				if RegExMatch(raw, "\x00")
						return failed
				; NULL and numeric scalars carry no text to encrypt. Every other
				; expression must decode exactly or the original ledger stays intact.
				if (raw = "NULL" || IsNumber(raw))
						continue
				try value := _KL_Mig_Unquote(raw)
				catch
						return failed
				if (StrLen(value) = 0)
						continue

				wrapped := KL_Enc_IsEncrypted(value)
				if (mode = KL_MIG_MODE_VAULT) {
						if KL_Vault_IsEnvelope(value)
								continue
						converted := _KL_Mig_SealValue(rowId . spec[2], value, &keep)
						if keep {
								KLMigration.kept += 1
								continue
						}
						if (converted = "")
								return failed
				} else if (mode = KL_MIG_MODE_ENCRYPT) {
						; Already an envelope: wrapping it again would make it undecryptable
						; in one pass. This is what makes a restarted migration converge.
						if (wrapped)
								continue
						converted := KL_Enc_Encrypt(Keystats.device_id, rowId . spec[2], value)
						; KL_Enc_Encrypt returns the plaintext untouched when the toggle is
						; off, so only the envelope marker proves anything happened.
						if (StrLen(converted) = 0 || !KL_Enc_IsEncrypted(converted))
								return failed
				} else {
						if (!wrapped)
								continue
						converted := KL_Enc_Decrypt(value)
						; An envelope never wraps an empty value, so an empty result means the
						; decryption failed. Writing it would erase the row for good.
						if (StrLen(converted) = 0)
								return failed
				}
				fields[columnIndex] := KL_SqlStr(converted)
				changed := true
		}

		if (!changed)
				return unchanged

		rebuilt := ""
		for index, field in fields
				rebuilt .= (index = 1 ? "" : ",") . field
		return Map("ok", true,
				"sql", SubStr(sql, 1, valuesOpen) . rebuilt . SubStr(sql, valuesClose),
				"changed", true)
}




; Seals a new row's texts before it is written, when a vault exists.
; @param Slots {Map} The row's column values, changed in place.
; @param Table {String} One of KL_MIG_TABLES.
; @throws {Error} When a text cannot be sealed: the ingest keeps its journal
;   checkpoint rather than store it in clear or lose it.
KL_Mig_SealSlots(Slots, Table, id) {
		if !_KL_Enc_VaultPresent()
				return
		for _, spec in KL_MIG_TABLES[Table] {
				value := Slots.Get(spec[1], "")
				if !(value is String) || (value = "")
						continue
				sealed := KL_Enc_Encrypt(Keystats.device_id, id . spec[2], value)
				if !KL_Vault_IsEnvelope(sealed)
						throw Error("At-rest encryption could not seal a " . Table . " row; journal retry required.")
				Slots[spec[1]] := sealed
		}
}

; Seals one clear or version 1 value under the vault, and proves it: the new
; envelope must open to the exact text before the old form may be dropped.
; @param keep VarRef True for a version 1 value this machine's key does not open:
;   rewriting it would lose it, so it stays as it is.
; @return String The envelope, or "" when the value cannot be sealed.
_KL_Mig_SealValue(eventId, value, &keep) {
		keep := false
		plain := value
		if KL_Enc_IsVersion1(value) {
				if (_KL_Enc_EnsureKey() = "")
						return ""
				plain := KL_Enc_Decrypt(value)
				if (StrLen(plain) = 0) {
						keep := true
						return ""
				}
		}
		sealed := KL_Enc_Encrypt(Keystats.device_id, eventId, plain)
		if !KL_Vault_IsEnvelope(sealed)
				return ""
		opened := KL_Enc_Decrypt(sealed)
		return (StrLen(opened) = StrLen(plain) && opened == plain) ? sealed : ""
}




; ==============================================================================
; ==============================================================================
; ======= 5/ Ledger Rewrite ====================================================
; ==============================================================================
; ==============================================================================

; The posture the ledger must be brought to: "on", "off", or "vault:" and the
; folder key id. "" while the vault is locked: no pass can run then.
_KL_Mig_WantedPosture() {
		if (KL_VAULT_State == "unlocked")
				return KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId
		if _KL_Enc_VaultPresent()
				return ""
		return KL_Enc_IsEnabled() ? "on" : "off"
}

; The direction that reaches a posture.
_KL_Mig_ModeFor(posture) {
		if (SubStr(posture, 1, StrLen(KL_MIG_VAULT_POSTURE)) == KL_MIG_VAULT_POSTURE)
				return KL_MIG_MODE_VAULT
		return posture = "on" ? KL_MIG_MODE_ENCRYPT : KL_MIG_MODE_DECRYPT
}

; Path of the file recording the posture the ledger is fully converted to.
KL_Mig_MarkerPath() {
		return Keystats.by_device_dir . KL_MIG_MARKER_FILE
}

; Timer boundary shared by boot sync, slice continuation, marker retry, suspend,
; and tests. A false return never discards the associated pending state.
_KL_Mig_ArmTimer(callback, period) {
		if IsObject(KLMigration.timer_fn)
				return KLMigration.timer_fn.Call(callback, period)
		try {
				; Every migration continuation is a one-shot. -Abs(0) is AHK's
				; documented cancel form, so this site can never become a poller.
				SetTimer(callback, -Abs(period))
				return true
		} catch as err {
				try LoggerError("Keystats", "At-rest migration could not schedule lifecycle work: {1}", err.Message)
				return false
		}
}

; Reads that marker: "on", "off", "vault:<id>", or "" when no pass has ever completed.
KL_Mig_ReadMarker() {
		try {
				if FSExists(KL_Mig_MarkerPath())
						return Trim(FSRead(KL_Mig_MarkerPath()))
		}
		return ""
}

; Records the posture the ledger is now fully converted to.
; Written through the same adapter that reads it, so the two agree on encoding:
; a writer that emits a byte-order mark and a reader that does not strip one
; would compare "﻿on" against "on" and rewrite the whole ledger at every
; single launch.
_KL_Mig_CommitMarker(path, posture) {
		static WriteSeq := 0
		if _KL_Mig_PauseRequested()
				return false
		WriteSeq += 1
		tmp := path . "." . A_ScriptHwnd . "-" . WriteSeq . ".marker.tmp"
		FSDelete(tmp)
		if !FSWrite(tmp, posture)
				return false
		if _KL_Mig_PauseRequested()
				return false
		if !FSMove(tmp, path, true) {
				FSDelete(tmp)
				return false
		}
		if _KL_Mig_PauseRequested()
				return false
		; A successful rename is necessary but the readback is the durable contract:
		; a malformed/empty marker must never suppress the next proof scan.
		written := FSRead(path)
		return (written is String) && (Trim(written) = posture)
}

KL_Mig_WriteMarker(posture) {
		if !RegExMatch(posture, "\A(?:on|off|vault:[0-9a-f]{16})\z")
				return false
		commit := IsObject(KLMigration.marker_commit_fn)
				? KLMigration.marker_commit_fn : _KL_Mig_CommitMarker
		try return commit.Call(KL_Mig_MarkerPath(), posture) ? true : false
		catch as err {
				try LoggerError("Keystats", "At-rest migration marker commit threw: {1}", err.Message)
				return false
		}
}

_KL_Mig_LogSuccess(converted, scanned) {
		if IsObject(KLMigration.success_fn)
				return KLMigration.success_fn.Call(converted, scanned)
		try LoggerSuccess("Keystats",
				"At-rest migration finished: {1} row(s) converted, {2} statement(s) scanned.",
				converted, scanned)
		if (KLMigration.kept > 0)
				try LoggerWarn("Keystats",
						"{1} stored value(s) were sealed on another machine or are damaged; they were kept unchanged.",
						KLMigration.kept)
		return true
}

_KL_Mig_ClearPendingMarker() {
		KLMigration.pendingMarker := ""
		KLMigration.pendingMarkerScanned := 0
		KLMigration.pendingMarkerConverted := 0
		KLMigration.pendingMarkerAnnounceSuccess := false
		_KL_Mig_ArmTimer(KL_Mig_RetryMarker, 0)
}

; Preserve the already-published ledger's known posture after marker failure.
; Retrying this tiny commit is O(1); rescanning the ledger is only the crash
; recovery fallback when process memory can no longer carry this state.
_KL_Mig_RememberMarkerRetry(posture, converted, scanned, announceSuccess) {
		KLMigration.pendingMarker := posture
		KLMigration.pendingMarkerScanned := scanned
		KLMigration.pendingMarkerConverted := converted
		KLMigration.pendingMarkerAnnounceSuccess := announceSuccess
		if A_IsSuspended {
				KLMigration.paused := true
				return false
		}
		return _KL_Mig_ArmTimer(KL_Mig_RetryMarker, -KL_MIG_MARKER_RETRY_MS)
}

KL_Mig_RetryMarker() {
		posture := KLMigration.pendingMarker
		if (posture = "")
				return false
		if A_IsSuspended || KLMigration.paused {
				KL_Mig_OnSuspend()
				return false
		}

		; A setting change invalidates an older marker retry. Do not publish stale
		; posture over a ledger that now needs the reverse conversion.
		want := _KL_Mig_WantedPosture()
		if (posture != want) {
				KLMigration.syncPending := true
				_KL_Mig_ArmTimer(KL_Mig_SyncToPosture, -1)
				return false
		}
		if !KL_Mig_WriteMarker(posture) {
				try LoggerError("Keystats",
						"At-rest migration marker retry failed; durable completion remains pending.")
				return false
		}

		converted := KLMigration.pendingMarkerConverted
		scanned := KLMigration.pendingMarkerScanned
		announceSuccess := KLMigration.pendingMarkerAnnounceSuccess
		_KL_Mig_ClearPendingMarker()
		if announceSuccess
				_KL_Mig_LogSuccess(converted, scanned)
		return true
}

; Called only after bootstrap has created a brand-new ledger. With no legacy
; rows present, the cipher flag is a trustworthy O(1) description of every
; local row that can subsequently be appended. A paused boot (a restored pause,
; or a startup smoke quarantined beside a resident driver) does no marker I/O:
; the retained retry publishes it on resume, and a process that ends paused
; leaves the next boot the ledger proof scan, so the new ledger stays usable.
KL_Mig_RecordNewLedgerPosture() {
		posture := _KL_Mig_WantedPosture()
		; A locked vault stores nothing yet; the pass that follows its opening decides
		if (posture = "")
				return true
		if KL_Mig_WriteMarker(posture)
				return true
		_KL_Mig_RememberMarkerRetry(posture, 0, 0, false)
		if KLMigration.paused {
				try LoggerInfo("Keystats",
						"Created data.sql while paused; its posture marker is committed on resume.")
				return true
		}
		try LoggerError("Keystats",
				"Created data.sql but could not commit its initial posture marker; marker retry remains pending.")
		return false
}

; Releases the handles and drops the staging file. The original ledger has not
; been touched at this point, so this is always a clean abandonment.
_KL_Mig_Release() {
		if IsObject(KLMigration.readFh)
				try KLMigration.readFh.Close()
		if IsObject(KLMigration.writeFh)
				try KLMigration.writeFh.Close()
		KLMigration.readFh := ""
		KLMigration.writeFh := ""
		KLMigration.buffer := ""
		KLMigration.active := false
		_KL_Mig_ArmTimer(KL_Mig_Tick, 0)
}

_KL_Mig_Abort(reason) {
		stage := KLMigration.stagePath
		_KL_Mig_Release()
		_KL_Mig_DiscardStage(stage)
		try LoggerError("Keystats",
				"At-rest migration stopped after {1} row(s): {2}. data.sql is unchanged and still readable.",
				KLMigration.converted, reason)
		return false
}

_KL_Mig_WriteStage(Content, WriteFn := 0) {
		if !IsObject(KLMigration.writeFh) || !(Content is String)
				return false
		ExpectedBytes := StrPut(Content, "UTF-8") - 1
		; Buffered acceptance is not an OS receipt. Reject the first refused
		; block instead of discovering missing bytes after the complete migration.
		try Accepted := _FSWriteUtf8Bytes(KLMigration.writeFh, Content, WriteFn)
		catch
				return false
		if !Accepted
				return false
		KLMigration.stageBytesWritten += ExpectedBytes
		return true
}

_KL_Mig_FlushStage() {
		if !IsObject(KLMigration.writeFh)
				return false
		FlushFn := IsObject(KLMigration.flush_fn)
				? KLMigration.flush_fn : FSFlushFileBuffers
		try return FlushFn.Call(KLMigration.writeFh) == true
		catch
				return false
}

_KL_Mig_StageSize(path) {
		SizeFn := IsObject(KLMigration.size_fn) ? KLMigration.size_fn : FSSize
		try return SizeFn.Call(path)
		catch
				return -1
}

_KL_Mig_CheckpointPath() {
		return Keystats.data_sql_path . KL_MIG_CHECKPOINT_SUFFIX
}

; Fingerprint of the ledger's first bytes: an append keeps it, a ledger another
; device's sync put in place changes it.
_KL_Mig_Origin(path, length) {
		if (length <= 0)
				return ""
		head := FSReadRange(path, 0, Min(length, KL_MIG_ORIGIN_BYTES))
		if !head["ok"]
				throw Error("the ledger's first bytes could not be read")
		return CryptoSha256Bytes(head["buffer"])
}

; Records how far the stage of a vault pass goes, once its bytes are on disk.
; Losing a record only costs the work since the last one, so a refusal never
; stops the pass.
; @param force Boolean Record now, because the pass stops here.
; @return Boolean True when the stage can be resumed from this very point.
_KL_Mig_Checkpoint(force := false) {
		if (KLMigration.mode != KL_MIG_MODE_VAULT || KLMigration.sourceBytesDone <= 0)
				return false
		if (!force && KLMigration.sourceBytesDone - KLMigration.checkpointBytes < KL_MIG_CHECKPOINT_BYTES)
				return false
		if !_KL_Mig_FlushStage()
				return false
		KLMigration.checkpointBytes := KLMigration.sourceBytesDone
		try {
				Text := KLMigration.posture . "|" . KLMigration.sourceBytesDone . "|" . KLMigration.stageBytesWritten
						. "|" . KLMigration.scanned . "|" . KLMigration.converted . "|" . KLMigration.kept
						. "|" . _KL_Mig_Origin(KLMigration.sourcePath, KLMigration.sourceBytesDone)
				if _KL_Vault_Replace(_KL_Mig_CheckpointPath(), Text, &Detail)
						return true
				LoggerWarn("Keystats", "At-rest migration could not record its progress ({1}).", Detail)
		} catch as err {
				try LoggerWarn("Keystats", "At-rest migration could not record its progress ({1}).", err.Message)
		}
		return false
}

; Reads the resume point of an interrupted pass of this posture over this ledger.
; @return Object|0 {source, stage, scanned, converted, kept}, or 0 to start over.
_KL_Mig_ReadCheckpoint(posture) {
		try {
				Text := FSExists(_KL_Mig_CheckpointPath()) ? FSRead(_KL_Mig_CheckpointPath()) : ""
				if !(Text is String) || !RegExMatch(Text, "\A([^|]+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)\|([0-9a-f]{64})\z", &M)
						return 0
				Point := {source: Integer(M[2]), stage: Integer(M[3]), scanned: Integer(M[4]),
						converted: Integer(M[5]), kept: Integer(M[6])}
				if (M[1] !== posture || Point.source <= 0
						|| FSSize(KLMigration.sourcePath) < Point.source || FSSize(KLMigration.stagePath) < Point.stage
						|| _KL_Mig_Origin(KLMigration.sourcePath, Point.source) != M[7])
						return 0
				return Point
		} catch as err {
				try LoggerWarn("Keystats", "At-rest migration starts over: its resume point is unreadable ({1}).", err.Message)
				return 0
		}
}

; Drops an abandoned stage and its resume point.
_KL_Mig_DiscardStage(stage) {
		FSDelete(stage)
		FSDelete(_KL_Mig_CheckpointPath())
}

; Publishes the converted ledger over the original with a single move - the one
; instant at which anything the user relies on changes.
_KL_Mig_Finish() {
		if !_KL_Mig_FlushStage()
				return _KL_Mig_Abort("the staging ledger could not be durably flushed")
		posture := KLMigration.posture
		KLMigration.commitPending := Map(
				"posture", posture,
				"source", KLMigration.sourcePath,
				"stage", KLMigration.stagePath,
				"scanned", KLMigration.scanned,
				"converted", KLMigration.converted,
				"expected_bytes", KLMigration.stageBytesWritten,
				"published", false,
				"marker_committed", false
		)
		_KL_Mig_Release()
		return _KL_Mig_ContinueFinish()
}

_KL_Mig_ContinueFinish() {
		if !(KLMigration.commitPending is Map)
				return false
		if _KL_Mig_PauseRequested()
				return false
		commit := KLMigration.commitPending
		; One move, and it is the only instant at which anything the user relies on
		; changes. Everything before it wrote to the staging file alone.
		if !commit["published"] {
				if (_KL_Mig_StageSize(commit["stage"]) != commit["expected_bytes"]
						|| !FSMove(commit["stage"], commit["source"], true)) {
						FSDelete(commit["stage"])
						KLMigration.commitPending := 0
						try LoggerError("Keystats",
								"At-rest migration could not validate and publish the converted ledger - data.sql is unchanged.")
						return false
				}
		}
		commit["published"] := true
		FSDelete(_KL_Mig_CheckpointPath())
		if _KL_Mig_PauseRequested()
				return false
		if !commit["marker_committed"] && !KL_Mig_WriteMarker(commit["posture"]) {
				KLMigration.commitPending := 0
				_KL_Mig_RememberMarkerRetry(commit["posture"],
						commit["converted"], commit["scanned"], true)
				if !KLMigration.paused
						try LoggerError("Keystats",
								"At-rest migration published data.sql but could not commit its posture marker; success remains pending.")
				return false
		}
		commit["marker_committed"] := true
		if _KL_Mig_PauseRequested()
				return false
		KLMigration.commitPending := 0
		_KL_Mig_LogSuccess(commit["converted"], commit["scanned"])
		return false
}

_KL_Mig_PauseRequested() {
		if KLMigration.paused
				return true
		if A_IsSuspended {
				KL_Mig_OnSuspend()
				return true
		}
		return false
}

; Converts up to KL_MIG_STATEMENTS_PER_SLICE statements.
; @return true when there is more to do, false once the pass has ended.
KL_Mig_Slice() {
		if (!KLMigration.active)
				return false
		if _KL_Mig_PauseRequested()
				return true
		; A tick that lands while a slice is already running must yield, not run a
		; second slice over the same handles. Returning true keeps the pass alive:
		; the slice already in flight will schedule the next tick itself.
		if (KLMigration.inSlice)
				return true
		KLMigration.inSlice := true
		try {
				return _KL_Mig_SliceBody()
		} finally {
				KLMigration.inSlice := false
		}
}

; The body of one slice. Split out so the re-entrancy guard above wraps every
; exit path, including the early returns for end-of-pass and abort.
_KL_Mig_SliceBody() {
		deviceIdLit := Keystats._device_id_lit
		processed := 0
		while (processed < KL_MIG_STATEMENTS_PER_SLICE) {
				if _KL_Mig_PauseRequested()
						return true
				endPos := _KL_Mig_StatementEnd(KLMigration.buffer)
				if (!endPos) {
						if (KLMigration.eof) {
								; An incomplete row may still contain plaintext. Publishing it
								; would claim a completed posture without converting every row.
								if !_KL_Mig_TailIsTrivia(KLMigration.buffer)
										return _KL_Mig_Abort("the source ledger ended inside an incomplete SQL statement")
								if _KL_Mig_PauseRequested()
										return true
				if (KLMigration.buffer != ""
						&& !_KL_Mig_WriteStage(KLMigration.buffer))
						return _KL_Mig_Abort("the staging ledger write was incomplete")
								KLMigration.buffer := ""
								if _KL_Mig_PauseRequested()
										return true
								return _KL_Mig_Finish()
						}
						if _KL_Mig_PauseRequested()
								return true
						chunk := ""
						try chunk := KLMigration.readFh.Read(KL_MIG_READ_CHUNK_CHARS)
						catch
								return _KL_Mig_Abort("the source ledger read failed")
						if (StrLen(chunk) = 0) {
								; File.Read may return empty on native read refusal. Only
								; the observed EOF can authorize replacing the source ledger.
								if KLMigration.readFh.Pos < KLMigration.readFh.Length
										return _KL_Mig_Abort("the source ledger read stopped before EOF")
								KLMigration.eof := true
								continue
						}
						KLMigration.buffer .= chunk
						continue
				}

				statement := SubStr(KLMigration.buffer, 1, endPos)
				KLMigration.buffer := SubStr(KLMigration.buffer, endPos + 1)
				result := KL_Mig_ConvertStatement(statement, deviceIdLit, KLMigration.mode)
				if (!result["ok"])
						return _KL_Mig_Abort("a row could not be converted")
				; Suspend can interrupt the crypto call above. Put the statement back
				; before yielding so resume neither drops nor duplicates it.
				if _KL_Mig_PauseRequested() {
						KLMigration.buffer := statement . KLMigration.buffer
						return true
				}
				if !_KL_Mig_WriteStage(result["sql"])
						return _KL_Mig_Abort("the staging ledger write was incomplete")
				KLMigration.scanned += 1
				KLMigration.sourceBytesDone += StrPut(statement, "UTF-8") - 1
				if (result["changed"])
						KLMigration.converted += 1
				processed += 1
		}
		_KL_Mig_Checkpoint()
		return true
}

KL_Mig_Tick() {
		; Re-armed as a ONE-SHOT rather than left running as a periodic timer: a
		; repeating sub-second timer is a permanent stall inserted into typing, and
		; this one only has work to do while a pass is in flight.
		if _KL_Mig_PauseRequested()
				return false
		if KL_Mig_Slice() && !_KL_Mig_PauseRequested()
		_KL_Mig_ArmTimer(KL_Mig_Tick, -KL_MIG_SLICE_INTERVAL_MS)
		return true
}




; ==============================================================================
; ==============================================================================
; ======= 6/ Public API ========================================================
; ==============================================================================
; ==============================================================================

; Whether a pass is in flight. KL_IngestOnce defers while it is true.
KL_Mig_IsActive() {
		return KLMigration.active || (KLMigration.commitPending is Map)
}

; Native Suspend owns migration timers explicitly. Open handles and the cursor
; stay intact so a 20-minute proof scan resumes instead of restarting, while no
; read/write/marker callback remains armed during the pause.
KL_Mig_OnSuspend() {
		hasWork := KLMigration.active || KLMigration.syncPending
				|| (KLMigration.pendingMarker != "")
				|| (KLMigration.commitPending is Map)
		if !hasWork
				return false
		KLMigration.paused := true
		_KL_Mig_ArmTimer(KL_Mig_Tick, 0)
		_KL_Mig_ArmTimer(KL_Mig_RetryMarker, 0)
		_KL_Mig_ArmTimer(KL_Mig_SyncToPosture, 0)
		return true
}

; Resume exactly one owner. Priority mirrors durability: finish an active scan,
; then its pending marker commit, then a boot/config posture comparison.
KL_Mig_OnResume() {
		if A_IsSuspended || !KLMigration.paused
				return false
		callback := 0
		period := -1
		if (KLMigration.commitPending is Map) {
				callback := _KL_Mig_ContinueFinish
		} else if KLMigration.active {
				callback := KL_Mig_Tick
				period := -KL_MIG_SLICE_INTERVAL_MS
		} else if (KLMigration.pendingMarker != "") {
				callback := KL_Mig_RetryMarker
				period := -KL_MIG_MARKER_RETRY_MS
		} else if KLMigration.syncPending {
				callback := KL_Mig_SyncToPosture
		}
		if !IsObject(callback) {
				KLMigration.paused := false
				return false
		}
		if !_KL_Mig_ArmTimer(callback, period)
				return false
		KLMigration.paused := false
		return true
}

; Stops the pass. The original ledger was never touched, so this reverts
; nothing. A vault pass records where it stops and the next attempt goes on from
; there; any other starts over, and the idempotent conversion makes both converge.
KL_Mig_Cancel() {
		wasActive := KLMigration.active
		stage := KLMigration.stagePath
		if wasActive {
				resumable := _KL_Mig_Checkpoint(true)
				_KL_Mig_Release()
				if !resumable
						_KL_Mig_DiscardStage(stage)
				try LoggerInfo("Keystats", "At-rest migration cancelled after {1} converted row(s).",
						KLMigration.converted)
		}
		if (KLMigration.commitPending is Map) {
				commit := KLMigration.commitPending
				if !commit["published"]
						FSDelete(commit["stage"])
				KLMigration.commitPending := 0
		}
		_KL_Mig_ClearPendingMarker()
		KLMigration.syncPending := false
		KLMigration.paused := false
		_KL_Mig_ArmTimer(KL_Mig_SyncToPosture, 0)
		return wasActive
}

; Starts a pass over the ledger.
; @param mode String One of the KL_MIG_MODE_* directions.
; @param schedule Boolean Arm the slice timer. A test drives KL_Mig_Slice itself.
; @return Boolean True when a pass is now in flight.
KL_Mig_Start(mode, schedule := true) {
		KL_Mig_Cancel()
		if (mode != KL_MIG_MODE_ENCRYPT && mode != KL_MIG_MODE_DECRYPT && mode != KL_MIG_MODE_VAULT) {
				try LoggerError("Keystats", "At-rest migration: unknown mode '{1}'.", mode)
				return false
		}
		if A_IsSuspended {
				KLMigration.syncPending := true
				KLMigration.paused := true
				return false
		}
		if (Keystats.device_id = "" || Keystats.data_sql_path = "")
				return false
		if !FSExists(Keystats.data_sql_path)
				return false
		if (mode != KL_MIG_MODE_DECRYPT && !KL_Enc_IsAvailable()) {
				try LoggerError("Keystats",
						"At-rest migration requested but no key can be derived - data.sql left unchanged.")
				return false
		}

		KLMigration.mode := mode
		KLMigration.posture := mode = KL_MIG_MODE_VAULT ? _KL_Mig_WantedPosture() : mode = KL_MIG_MODE_ENCRYPT ? "on" : "off"
		KLMigration.commitPending := 0
		KLMigration.sourcePath := Keystats.data_sql_path
		KLMigration.stagePath := Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX
		KLMigration.buffer := ""
		KLMigration.eof := false
		KLMigration.scanned := 0
		KLMigration.converted := 0
		KLMigration.stageBytesWritten := 0
		KLMigration.kept := 0
		KLMigration.sourceBytesDone := 0
		KLMigration.checkpointBytes := 0

		KLMigration.readFh := FSOpenRead(KLMigration.sourcePath)
		; Admit the source before creating output that a failed start cannot use.
		if IsObject(KLMigration.readFh) {
				; Only a stage with a resume point over this same ledger goes on.
				if !(mode = KL_MIG_MODE_VAULT && _KL_Mig_Resume()) {
						_KL_Mig_DiscardStage(KLMigration.stagePath)
						KLMigration.writeFh := FSOpenWrite(KLMigration.stagePath)
				}
		}
		if (!IsObject(KLMigration.readFh) || !IsObject(KLMigration.writeFh)) {
				try LoggerError("Keystats", "At-rest migration cannot open the ledger - data.sql is unchanged.")
				_KL_Mig_Release()
				return false
		}

		KLMigration.active := true
		try LoggerStart("Keystats", "At-rest migration ({1}) over data.sql...", mode)
		if schedule && !_KL_Mig_ArmTimer(KL_Mig_Tick, -KL_MIG_SLICE_INTERVAL_MS)
				return _KL_Mig_Abort("the slice timer could not be scheduled")
		return true
}

; Reopens an interrupted vault stage and moves both files to its resume point. The
; bytes a stop left after it are written again: a value sealed twice has the
; same length, so the stage ends at its exact size.
; @return Boolean True when the pass goes on from there.
_KL_Mig_Resume() {
		Point := _KL_Mig_ReadCheckpoint(KLMigration.posture)
		if !IsObject(Point)
				return false
		Stage := ""
		try {
				Stage := FSOpenStrict(KLMigration.stagePath, "rw", "UTF-8-RAW")
				Stage.Pos := Point.stage
				KLMigration.readFh.Pos := Point.source
				if (Stage.Pos != Point.stage || KLMigration.readFh.Pos != Point.source)
						throw Error("the files could not be positioned")
		} catch as err {
				if IsObject(Stage)
						try Stage.Close()
				try KLMigration.readFh.Pos := 0
				try LoggerWarn("Keystats", "At-rest migration starts over: {1}.", err.Message)
				return false
		}
		KLMigration.writeFh := Stage
		KLMigration.stageBytesWritten := Point.stage
		KLMigration.sourceBytesDone := Point.source, KLMigration.checkpointBytes := Point.source
		KLMigration.scanned := Point.scanned, KLMigration.converted := Point.converted, KLMigration.kept := Point.kept
		try LoggerInfo("Keystats", "At-rest migration resumes after byte {1} of data.sql.", Point.source)
		return true
}

; Owns the delayed boot comparison so Suspend can disarm and later replay it.
KL_Mig_RequestPostureSync(delayMs := 1) {
		KLMigration.syncPending := true
		if A_IsSuspended {
				KLMigration.paused := true
				return false
		}
		return _KL_Mig_ArmTimer(KL_Mig_SyncToPosture, -Abs(delayMs))
}

_KL_Mig_PendingMarkerReceipt() {
		return Map(
				"posture", KLMigration.pendingMarker,
				"scanned", KLMigration.pendingMarkerScanned,
				"converted", KLMigration.pendingMarkerConverted,
				"announce_success", KLMigration.pendingMarkerAnnounceSuccess)
}

_KL_Mig_RestorePendingMarkerReceipt(Receipt) {
		if !(Receipt is Map)
				return false
		KLMigration.pendingMarker := Receipt.Get("posture", "")
		KLMigration.pendingMarkerScanned := Receipt.Get("scanned", 0)
		KLMigration.pendingMarkerConverted := Receipt.Get("converted", 0)
		KLMigration.pendingMarkerAnnounceSuccess :=
				Receipt.Get("announce_success", false)
		return true
}

_KL_Mig_RetainPostureSync() {
		global KL_MIG_POSTURE_RETRY_MS
		KLMigration.syncPending := true
		if A_IsSuspended {
				KLMigration.paused := true
				return false
		}
		return _KL_Mig_ArmTimer(KL_Mig_SyncToPosture,
				-KL_MIG_POSTURE_RETRY_MS)
}

_KL_Mig_StartForPosture(Mode) {
		MarkerReceipt := _KL_Mig_PendingMarkerReceipt()
		if KL_Mig_Start(Mode) {
				KLMigration.syncPending := false
				return true
		}
		; KL_Mig_Start begins by cancelling stale work, which also retires a
		; pending marker. Restore that marker only when the replacement pass was
		; refused: it is still the sole trustworthy description of data.sql.
		_KL_Mig_RestorePendingMarkerReceipt(MarkerReceipt)
		_KL_Mig_RetainPostureSync()
		return false
}

; Brings the ledger in line with the posture now in force, and ONLY when they
; disagree: a pass rewrites the whole ledger, so running one at every launch
; would rewrite a year of history to change nothing.
; @return Boolean True when a pass was started.
KL_Mig_SyncToPosture() {
		if A_IsSuspended || KLMigration.paused {
				KLMigration.paused := true
				KLMigration.syncPending := true
				return false
		}
		if (!Keystats.initialized) {
				_KL_Mig_RetainPostureSync()
				return false
		}
		; The cipher's own flag IS the posture in force — the config loader drives it
		; at boot and the menu drives it on a toggle. Reading it here rather than the
		; settings object keeps the ledger aligned with what actually encrypts.
		want := _KL_Mig_WantedPosture()
		if (want = "") {
				KLMigration.syncPending := false
				return false
		}
		if (KLMigration.pendingMarker != "") {
				if (KLMigration.pendingMarker = want) {
						if KL_Mig_RetryMarker()
								KLMigration.syncPending := false
						else
								_KL_Mig_RetainPostureSync()
						return false
				}
				; The pending marker is the only trustworthy description of the ledger
				; after its move succeeded. If the setting flipped, force the reverse
				; pass even when an older on-disk marker happens to equal `want`.
				return _KL_Mig_StartForPosture(_KL_Mig_ModeFor(want))
		}
		if (KL_Mig_ReadMarker() = want) {
				KLMigration.syncPending := false
				return false
		}
		return _KL_Mig_StartForPosture(_KL_Mig_ModeFor(want))
}
