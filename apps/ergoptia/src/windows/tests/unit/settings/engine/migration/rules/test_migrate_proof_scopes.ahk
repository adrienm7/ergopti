; tests/unit/settings/engine/migration/rules/test_migrate_proof_scopes.ahk

; ==============================================================================
; MODULE: Config Migration Proof Scopes and Source Doors
; DESCRIPTION:
; The memo that spares a registry comparison may live only as long as its
; scope, and the doors other modules use to ask the boot owner must answer a
; plain refusal for anything it does not grant.
; ==============================================================================

#Requires AutoHotkey v2.0

; The counters as the driver file declares them, before any test ran a boot.
global _MPS_AT_LOAD := [ConfigMigrateRegistryChecks, ConfigMigrateRegistryDeepCompares]





; ===============================
; ===============================
; ======= 1/ Proof scopes =======
; ===============================
; ===============================

_MPS_AtRest() {
	global ConfigMigrateRegistryProof, _MPS_AT_LOAD
	AssertFalse(ConfigMigrateRegistryProofOpen(), "no scope is open between two transactions")
	AssertEqual("0 0 0", ConfigMigrateRegistryProof.depth . " " . ConfigMigrateRegistryProof.registry . " "
		. ConfigMigrateRegistryProof.shadow)
	AssertEqual("0 0", _MPS_AT_LOAD[1] . " " . _MPS_AT_LOAD[2], "the comparison counters start from nothing")
}
Test("config migrate proof: nothing is proven at rest (config-migrate-proof-rest)", _MPS_AtRest)

_MPS_ScopeDropsItsMemo() {
	global ConfigMigrateRegistryProof
	Registry := {}, Shadow := {}, Seen := ""
	Critical("Off")
	Inner() {
		Seen .= ConfigMigrateRegistryProof.depth . (ConfigMigrateRegistryProof.registry == Registry ? "k" : "-")
		return "inner"
	}
	Outer() {
		Seen .= ConfigMigrateRegistryProof.depth . (ConfigMigrateRegistryProofOpen() ? "o" : "-")
			. (A_IsCritical ? "c" : "-") . " "
		ConfigMigrateRegistryProof.registry := Registry, ConfigMigrateRegistryProof.shadow := Shadow
		AssertEqual("inner", ConfigMigrateWithRegistryProof(Inner))
		Seen .= " " . ConfigMigrateRegistryProof.depth . (ConfigMigrateRegistryProof.shadow == Shadow ? "k" : "-")
		return "outer"
	}
	AssertEqual("outer", ConfigMigrateWithRegistryProof(Outer), "the scope answers what its body answers")
	AssertEqual("1oc 2k 1k", Seen, "an inner scope keeps the memo of the outer one")
	AssertFalse(A_IsCritical, "the thread is released")
	_MPS_AtRest()
	AssertThrows(() => ConfigMigrateWithRegistryProof(_TXM_Thrower("body failed")))
	_MPS_AtRest()
}
Test("config migrate proof: a memo ends with its outermost scope (config-migrate-proof-scope)", _MPS_ScopeDropsItsMemo)

_MPS_StandingProof() {
	global ConfigMigrateRegistryProof
	First := {}, Second := {}
	Standing := { registry: First, shadow: Second }
	Nested := { registry: 7, shadow: 8 }
	Look() {
		AssertTrue(ConfigMigrateRegistryProof.registry == First && ConfigMigrateRegistryProof.shadow == Second,
			"the transaction's standing proof is resumed")
		ConfigMigrateWithRegistryProof(() => AssertTrue(ConfigMigrateRegistryProof.registry == First,
			"an inner scope never replaces the proof in use"), Nested)
		ConfigMigrateRegistryProof.registry := Second, ConfigMigrateRegistryProof.shadow := First
	}
	ConfigMigrateWithRegistryProof(Look, Standing)
	AssertTrue(Standing.registry == Second && Standing.shadow == First, "what the scope proved is kept by its caller")
	AssertEqual("7 8", Nested.registry . " " . Nested.shadow, "an inner scope hands nothing back")
	_MPS_AtRest()
}
Test("config migrate proof: a standing proof is resumed and handed back (config-migrate-proof-standing)",
	_MPS_StandingProof)

_MPS_BootReads() {
	global ConfigMigrateBootReadProof
	Seams := _TXM_Seams(), Rows := []
	try {
		_RCA_Refuses(() => ConfigMigrateBootReadsClose("C:\x\config.toml"), "The boot read stretch is not open")
		for Answer in [[1, true], [0, false], ["1", false], [Map(), false]] {
			Seams.Stub(ConfigMigrateBoot, _TXM_Spy(Rows, "boot", Answer[1]))
			ConfigMigrateBootReadsOpen()
			_RCA_Refuses(ConfigMigrateBootReadsOpen, "The boot read stretch is already open")
			ConfigMigrateBootReadProof.registry := {}, ConfigMigrateBootReadProof.shadow := {}
			AssertEqual(Answer[2], ConfigMigrateBootReadsClose("C:\x\config.toml"), "close row " . A_Index)
			AssertFalse(ConfigMigrateBootReadProof.open)
			AssertEqual("0 0", ConfigMigrateBootReadProof.registry . " " . ConfigMigrateBootReadProof.shadow,
				"a closed stretch keeps no registry alive")
			AssertEqual("C:\x\config.toml|close_boot_reads", Rows[A_Index].args[1] . "|" . Rows[A_Index].args[2])
		}
	} finally {
		Seams.Restore()
		ConfigMigrateBootReadProof.open := false
		ConfigMigrateBootReadProof.registry := 0, ConfigMigrateBootReadProof.shadow := 0
	}
}
Test("config migrate proof: the boot's read stretch opens and closes once (config-migrate-proof-reads)", _MPS_BootReads)

_MPS_ComparisonOwners() {
	global TOML_DOCUMENT_PARSE_OWNER_LIMIT
	ConfigMigrateDeepCompareOwnersTake()
	loop 3
		_ConfigMigrateDeepCompareOwnerCount("save")
	loop TOML_DOCUMENT_PARSE_OWNER_LIMIT
		_ConfigMigrateDeepCompareOwnerCount("owner" . A_Index)
	_ConfigMigrateDeepCompareOwnerCount("save")
	Owners := ConfigMigrateDeepCompareOwnersTake()
	AssertEqual(4, Owners["save"], "an owner already known is still counted once the list is full")
	AssertEqual(1, Owners["owner1"])
	AssertEqual(0, ConfigMigrateDeepCompareOwnersTake().Count)
}
Test("config migrate proof: each comparison is counted for its owner (config-migrate-proof-owners)",
	_MPS_ComparisonOwners)

_MPS_FlagWithoutItsValue() {
	Broken := TOML_Bool(true)
	Broken.DeleteProp("Value")
	AssertFalse(ConfigMigrateSameRegistry(Broken, TOML_Bool(true)))
	AssertFalse(ConfigMigrateSameRegistry(TOML_Bool(true), Broken))
	Broken.note := 1
	AssertFalse(ConfigMigrateSameRegistry(Broken, TOML_Bool(true)), "another property is no value")
}
Test("config migrate proof: a flag without its value equals nothing (config-migrate-proof-flag)",
	_MPS_FlagWithoutItsValue)





; ===============================
; ===============================
; ======= 2/ Source doors =======
; ===============================
; ===============================

; Runs Ask() with the boot owner answering Answer, and gives what it answered.
_MPS_Boot(Answer, Ask, Rows := []) {
	Seams := _TXM_Seams()
	try {
		Seams.Stub(ConfigMigrateBoot, Answer is String && Answer == "throws" ? _TXM_Thrower("refused")
			: _TXM_Spy(Rows, "boot", Answer))
		return Ask()
	} finally Seams.Restore()
}

_MPS_Status() {
	Ask := () => ConfigSchemaReadOnlyStatus("C:\x\config.toml")
	for Row in [["newer", "newer"], ["", 0], ["", Map()], ["", "throws"]]
		AssertEqual(Row[1], _MPS_Boot(Row[2], Ask), "status row " . A_Index)
}
Test("config schema doors: only a named refusal is a read-only status (config-schema-status)", _MPS_Status)

_MPS_OwnedSource() {
	Bundle := {}, Rows := []
	Ask := () => ConfigSchemaPrepareOwnedSource("C:\x\config.toml", Bundle)
	for Row in [[true, Map("read_only", 0)], [false, Map("read_only", 1)], [false, Map()], [false, 0], [false, "throws"]]
		AssertEqual(Row[1], _MPS_Boot(Row[2], Ask, Rows), "owned row " . A_Index)
	AssertEqual("prepare_owned", Rows[1].args[2])
	AssertTrue(Rows[1].args[4] == Bundle)
}
Test("config schema doors: an owned source is ready only when it may be written (config-schema-owned)",
	_MPS_OwnedSource)

class _MPS_OtherMap extends Map {
}

_MPS_Settles() {
	Bundle := {}
	Ask(Rows, Answer, Bounds*) {
		return _MPS_Boot(Answer, () => ConfigSchemaSettleOwnedSource("C:\x\config.toml", "loc", Bundle, "old", Bounds*), Rows)
	}
	Rows := []
	AssertEqual("settled", Ask(Rows, "settled"))
	AssertEqual("settled", Ask(Rows, "settled", 0))
	for Row in Rows {
		AssertEqual("C:\x\config.toml settle_owned", Row.args[1] . " " . Row.args[2])
		AssertEqual("{locator='loc',side='old'}", _CMM_Text(Row.args[3]), "no bound is invented")
		AssertTrue(Row.args[4] == Bundle)
	}
	AssertEqual("settled", Ask(Rows, "settled", Map("present", 1, "hash", "h")))
	AssertEqual("{expected_hash='h',expected_present=1,locator='loc',side='old'}", _CMM_Text(Rows[3].args[3]))
	AssertFalse(Ask(Rows, "throws"))
	Tagged := Map("present", 1, "hash", "h")
	Tagged.note := 1
	Refused := []
	for Bounds in [1, 5, "", "0", [], _MPS_OtherMap("present", 1, "hash", "h"), Tagged, Map(), Map("present", 1),
		Map("present", 1, "hash", "h", "more", 1), Map("present", 1, "more", 1), Map("hash", "h", "more", 1)]
		AssertFalse(Ask(Refused, "settled", Bounds), "bounds row " . A_Index)
	AssertEqual(0, Refused.Length, "malformed bounds never reach the owner")
}
Test("config schema doors: a settlement carries exact bounds or none (config-schema-settle)", _MPS_Settles)

_MPS_Noop() {
	_CMU_With("[a]`nk = 1`n", Body)
	Body(Path, Dir) {
		Seen := [], Seams := _TXM_Seams()
		Admit := _TXM_Spy(Seen, "source", 1)
		AssertTrue(ConfigSchemaAcknowledgeNoop(Path, Admit))
		AssertEqual("[a]`nk = 1`n|1", Seen[1].args[1] . "|" . Seen[1].args[2])
		AssertTrue(ConfigSchemaAcknowledgeNoop(Dir . "\none.toml", Admit), "an absent file is a source too")
		AssertEqual("|0", Seen[2].args[1] . "|" . Seen[2].args[2])
		AssertFalse(ConfigSchemaAcknowledgeNoop(Path, _TXM_Spy([], "source", 0)))
		AssertFalse(ConfigSchemaAcknowledgeNoop(Path, Admit, () => 0))
		AssertEqual(2, Seen.Length, "a refused save never asks for its source")
		Logical := []
		AssertFalse(ConfigSchemaAcknowledgeNoop(Path, 0, _TXM_Spy(Logical, "logical", 1)))
		AssertEqual(0, Logical.Length, "a save without a source owner is not even considered")
		try {
			for Answer in [2, "1", ""] {
				Seams.Stub(FSStrictExists, _TXM_Spy([], "exists", Answer))
				AssertFalse(ConfigSchemaAcknowledgeNoop(Path, Admit), "presence row " . A_Index)
				Seams.Restore()
			}
			Seams.Stub(FSStrictExists, _TXM_Sequence(0, 1))
			AssertFalse(ConfigSchemaAcknowledgeNoop(Path, Admit), "a file that appears meanwhile is not a noop")
			Seams.Restore()
			Seams.Stub(FSStrictExists, _TXM_Thrower("drive removed"))
			AssertFalse(ConfigSchemaAcknowledgeNoop(Path, Admit))
			Seams.Restore()
			Seams.Stub(FSReadUtf8Exact, _TXM_Spy([], "read", false))
			AssertFalse(ConfigSchemaAcknowledgeNoop(Path, Admit), "an unreadable file is not a noop")
		} finally Seams.Restore()
		AssertEqual(2, Seen.Length)
	}
}
Test("config schema doors: a noop is acknowledged on the exact source only (config-schema-noop)", _MPS_Noop)
