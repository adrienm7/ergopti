; tests/unit/metrics/engine/privacy/test_text_migration_check.ahk

; ==============================================================================
; MODULE: Rewritten Ledger Check Tests (Windows)
; DESCRIPTION:
; data.sql is the only copy of the statistics on Windows. A converted ledger that
; is not whole on disk must never replace it, and a stop at any step of a pass must
; leave the whole old file or the whole new one, from which the next pass ends
; without losing or repeating a row. Uses the fixtures of test_text_migration.ahk.
; ==============================================================================

; Runs a pass until its stage is finished and only its check is left.
_KLMigCheck_FinishStage() {
	loop 1000 {
		if IsObject(KLMigration.check)
			return
		if !KL_Mig_Slice()
			break
	}
	throw Error("the pass ended before its check")
}

; Flips one bit of a finished stage, as a damaged block would. The check is opened
; again: a handle holds the first block of its file from the start.
_KLMigCheck_Damage(Path, Offset) {
	File := FileOpen(Path, "rw", "UTF-8-RAW")
	try {
		File.Pos := Offset
		Byte := File.ReadUChar()
		File.Pos := Offset
		File.WriteUChar(Byte ^ 1)
	} finally File.Close()
	KLMigration.check.Close()
	KLMigration.check := KLMigrationCheck(KLMigration.sourcePath, Path, KLMigration.mode)
}

_KLMigCheck_RefusesDamage() {
	_KLMig_WithVault(_KLMigCheck_RefusesDamageBody)
}
_KLMigCheck_RefusesDamageBody() {
	AssertTrue(KL_Vault_Create(&Reason) != "", Reason)
	Stage := Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX
	Offset := 3, Tried := 0
	loop {
		try FileDelete(Keystats.data_sql_path)
		Original := _KLMig_WriteLedger(["one; text", "two"], "from elsewhere")
		AssertTrue(KL_Mig_Start(KL_MIG_MODE_VAULT, false))
		_KLMigCheck_FinishStage()
		if (Offset >= FileGetSize(Stage))
			break
		_KLMigCheck_Damage(Stage, Offset)
		_KLMig_Drain()
		AssertTrue(Original == FileRead(Keystats.data_sql_path, "UTF-8"),
			"a stage damaged at byte " . Offset . " must not replace data.sql")
		AssertFalse(FileExist(Stage), "the damaged stage is dropped")
		Offset += 61, Tried += 1
	}
	AssertTrue(Tried > 15, "every part of the stage was damaged once")
	_KLMig_Drain()
	AssertEqual("one; text", KL_Enc_Decrypt(_KLMig_FieldOf(FileRead(Keystats.data_sql_path, "UTF-8"), 1, "text")),
		"a whole stage is published")
}
Test("KL_Mig check: a stage damaged on disk never replaces data.sql (ledger-rewrite)", _KLMigCheck_RefusesDamage)

_KLMigCheck_RefusesDamageOfOptionPasses() {
	_KLMig_Reset()
	Stage := Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX
	try {
		for _, Mode in [KL_MIG_MODE_ENCRYPT, KL_MIG_MODE_DECRYPT] {
			KL_Enc_SetEnabled(Mode = KL_MIG_MODE_DECRYPT)
			try FileDelete(Keystats.data_sql_path)
			Original := _KLMig_WriteLedger(["typed text"])
			KL_Enc_SetEnabled(Mode = KL_MIG_MODE_ENCRYPT)
			AssertTrue(KL_Mig_Start(Mode, false))
			_KLMigCheck_FinishStage()
			Text := FileRead(Stage, "UTF-8")
			AssertFalse(Text == Original, Mode . " converts the row")
			_KLMigCheck_Damage(Stage, InStr(Text, _KLMig_FieldOf(Text, 1, "text")) + 60 * (Mode = KL_MIG_MODE_ENCRYPT))
			_KLMig_Drain()
			AssertTrue(Original == FileRead(Keystats.data_sql_path, "UTF-8"), Mode . " keeps data.sql")
		}
	} finally {
		KL_Mig_Cancel()
		KL_Enc_SetEnabled(false)
		_KLMig_Reset()
	}
}
Test("KL_Mig check: the option's two passes read their stage back (ledger-rewrite)",
	_KLMigCheck_RefusesDamageOfOptionPasses)

_KLMigCheck_SurvivesEveryCut() {
	_KLMig_WithVault(_KLMigCheck_SurvivesEveryCutBody)
}
_KLMigCheck_SurvivesEveryCutBody() {
	global KL_MIG_STATEMENTS_PER_SLICE
	KL_Vault_Create(&Reason)
	Saved := KL_MIG_STATEMENTS_PER_SLICE
	Texts := ["one", "two" . Chr(0xE9), "three"]
	try {
		KL_MIG_STATEMENTS_PER_SLICE := 1
		for _, Clean in [true, false] {
			loop {
				Cut := A_Index
				try FileDelete(Keystats.data_sql_path)
				Original := _KLMig_WriteLedger(Texts)
				AssertTrue(KL_Mig_Start(KL_MIG_MODE_VAULT, false))
				loop Cut
					Running := KL_Mig_Slice()
				; A clean stop records its place; a killed process only loses its handles
				if Clean
					KL_Mig_Cancel()
				else
					_KL_Mig_Release()
				Stored := FileRead(Keystats.data_sql_path, "UTF-8")
				if Running
					AssertTrue(Stored == Original, "data.sql is untouched before the move, cut " . Cut)
				FileAppend("BEGIN TRANSACTION;`n" . _KLMig_TypingSql("after") . "`nCOMMIT;`n",
					Keystats.data_sql_path, "UTF-8")
				AssertTrue(KL_Mig_Start(KL_MIG_MODE_VAULT, false))
				_KLMig_Drain()
				Stored := FileRead(Keystats.data_sql_path, "UTF-8")
				for Index, Text in [Texts[1], Texts[2], Texts[3], "after"]
					AssertEqual(Text, KL_Enc_Decrypt(_KLMig_FieldOf(Stored, Index, "text")), "cut " . Cut . ", row " . Index)
				StrReplace(Stored, KL_MIG_INSERT_PREFIX . "events_typing ", , true, &Rows)
				AssertEqual(4, Rows, "no row is lost or repeated, cut " . Cut)
				StrReplace(Stored, "-- === ingest batch", , true, &Batches)
				AssertEqual(1, Batches, "no comment is repeated, cut " . Cut)
				if !Running
					break
			}
			AssertTrue(Cut > 12, "the copy and its check are cut into steps")
		}
	} finally KL_MIG_STATEMENTS_PER_SLICE := Saved
}
Test("KL_Mig check: a stop after any step loses and repeats nothing (ledger-rewrite)", _KLMigCheck_SurvivesEveryCut)
