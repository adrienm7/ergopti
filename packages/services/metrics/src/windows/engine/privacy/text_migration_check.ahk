; metrics/engine/privacy/text_migration_check.ahk

; ==============================================================================
; MODULE: Rewritten Ledger Check (AutoHotkey)
; DESCRIPTION:
; Reads the finished stage of a ledger rewrite (text_migration.ahk) back from its
; first byte and compares it with data.sql, statement by statement, before it may
; replace it. data.sql is the only copy of the statistics on this driver: a block
; a failing disk lost, or a resumed stage damaged between two sessions, would be
; lost for good by the move. The counterpart of the shared Lua ledger_check.lua.
;
; WHY NOT A DIGEST OF WHAT WAS WRITTEN:
; A resumed pass did not write the first part of its stage in this process, and a
; digest says nothing about the conversion. Here a statement must be the ledger's
; own text, or differ only in the columns a pass converts, each new value opening
; to exactly the text of the old one.
; ==============================================================================

; One file read forward, one statement at a time, on a handle of its own.
class KLMigrationReader {
	__New(path) {
		this.buffer := "", this.eof := false
		this.handle := FSOpenRead(path)
		if !IsObject(this.handle)
			throw OSError("The ledger cannot be opened for its check.", -1)
	}

	; @return String The next statement, or "" once only `buffer` is left.
	Next() {
		loop {
			endPos := _KL_Mig_StatementEnd(this.buffer)
			if endPos {
				statement := SubStr(this.buffer, 1, endPos)
				this.buffer := SubStr(this.buffer, endPos + 1)
				return statement
			}
			if this.eof
				return ""
			chunk := this.handle.Read(KL_MIG_READ_CHUNK_CHARS)
			if (StrLen(chunk) = 0) {
				if (this.handle.Pos < this.handle.Length)
					throw OSError("The ledger read stopped before its end.", -1)
				this.eof := true
			}
			this.buffer .= chunk
		}
	}

	Close() {
		try this.handle.Close()
	}
}

; The check of one finished stage, which lives in KLMigration.check.
class KLMigrationCheck {
	__New(sourcePath, stagePath, mode) {
		this.mode := mode
		this.source := KLMigrationReader(sourcePath)
		try this.stage := KLMigrationReader(stagePath)
		catch as err {
			this.source.Close()
			throw err
		}
	}

	; Compares up to `count` statements.
	; @return String "more", "done" or "failed".
	Step(count) {
		loop count {
			original := this.source.Next(), staged := this.stage.Next()
			if (StrLen(original) = 0 || StrLen(staged) = 0)
				; Both ended: what follows the last statement is copied as it is
				return StrLen(original) = StrLen(staged)
					&& FSSameText(this.source.buffer, this.stage.buffer) ? "done" : "failed"
			if !FSSameText(original, staged) && !_KL_Mig_Holds(original, staged, this.mode)
				return "failed"
		}
		return "more"
	}

	Close() {
		this.source.Close(), this.stage.Close()
	}
}

; Whether a converted statement holds everything the ledger's one does.
; @param mode String The direction of the pass, one of the KL_MIG_MODE_*.
_KL_Mig_Holds(original, staged, mode) {
	Old := _KL_Mig_ParseRow(original, mode), New := _KL_Mig_ParseRow(staged, mode)
	if (!IsObject(Old) || !IsObject(New) || Old.fields.Length != New.fields.Length
			|| !FSSameText(SubStr(original, 1, Old.valuesOpen), SubStr(staged, 1, New.valuesOpen))
			|| !FSSameText(SubStr(original, Old.valuesClose), SubStr(staged, New.valuesClose)))
		return false
	Converted := Map()
	for _, spec in KL_MIG_TABLES[Old.table]
		Converted[_KL_Mig_IndexOf(Old.columns, spec[1])] := true
	for index, field in Old.fields {
		if !FSSameText(field, New.fields[index])
				&& !(Converted.Has(index) && _KL_Mig_OpensTo(New.fields[index], field, mode))
			return false
	}
	return true
}

; Whether one of two literals is the sealed form a pass gives or removes, and opens
; to the text of the other.
_KL_Mig_OpensTo(staged, original, mode) {
	try after := _KL_Mig_Unquote(Trim(staged)), before := _KL_Mig_Unquote(Trim(original))
	catch
		return false
	Reverse := mode = KL_MIG_MODE_DECRYPT
	sealed := Reverse ? before : after, plain := Reverse ? after : before
	if !(mode = KL_MIG_MODE_VAULT ? KL_Vault_IsEnvelope(sealed) : KL_Enc_IsEncrypted(sealed))
		return false
	; What a reverse pass restored can look like an envelope and is still plain text
	if (!Reverse && KL_Enc_IsVersion1(plain))
		plain := KL_Enc_Decrypt(plain)
	return StrLen(plain) > 0 && FSSameText(plain, KL_Enc_Decrypt(sealed))
}
