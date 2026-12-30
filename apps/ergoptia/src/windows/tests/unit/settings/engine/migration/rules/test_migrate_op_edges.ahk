; tests/unit/settings/engine/migration/rules/test_migrate_op_edges.ahk

; ==============================================================================
; MODULE: Config Migration Op Edges
; DESCRIPTION:
; What a step leaves beside the value it moves: the other keys of its
; destination, no empty section, a named reason for each refusal and a log line
; for each value that had to give way.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Neighbor values =======
; ==================================
; ==================================

_MOE_NeighborsStay() {
	Rebuild := _CMM_Op("rebuild_map", "section", "a", "key", "apps")
	Records := _CMM_Op("rebuild_map", "section", "a", "key", "apps", "member_fields", ["on"])
	Encode := _CMM_Op("encode_value", "section", "s", "key", "k", "to_section", "a", "to_key", "v")
	When := _CMM_Op("set_if_absent_when", "section", "a", "key", "k", "value", 2,
		"when", [Map("section", "a", "key", "j", "value", 1)])
	AssertEqual("{a={apps={x.k=1},j=1}}",
		_CMM_Apply(Map("a", Map("j", 1), "a.apps.x", Map("k", 1)), Rebuild))
	AssertEqual("{a={apps={x={on=1}},j=1}}",
		_CMM_Apply(Map("a", Map("j", 1), "a.apps.x", Map("on", 1)), Records))
	AssertEqual("{a={j=1,v='v1:W3t9XQ=='}}",
		_CMM_Apply(Map("a", Map("j", 1), "s", Map("k", [Map()])), Encode))
	AssertEqual("{a={j=1,k=2}}", _CMM_Apply(Map("a", Map("j", 1)), When))
}
Test("config migrate op edges: a step keeps the other keys of its destination (config-migrate-edge-neighbors)",
	_MOE_NeighborsStay)

_MOE_NoEmptySections() {
	Rename := _CMM_Op("rename", "section", "a", "key", "k", "to_section", "b")
	Move := _CMM_Op("move_section", "section", "a", "to_section", "b")
	Merge := _CMM_Op("merge_into", "section", "a", "to_section", "b")
	When := _CMM_Op("delete_when", "section", "a", "key", "k", "when_key", "k", "when_value", 0)
	AssertEqual("{a={j=1}}", _CMM_Apply(Map("a", Map("j", 1), "b", Map()), Rename))
	AssertEqual("{}", _CMM_Apply(Map("a", Map(), "b", Map()), Move))
	AssertEqual("{}", _CMM_Apply(Map("a", Map(), "b", Map()), Merge))
	AssertEqual("{}", _CMM_Apply(Map("a", Map("k", 0)), When))
}
Test("config migrate op edges: a step leaves no empty section behind (config-migrate-edge-empty)", _MOE_NoEmptySections)

_MOE_DeepNamespace() {
	Copy := _CMM_Op("copy_if_absent", "section", "s", "key", "k", "to_section", "a.b.c")
	AssertEqual("{a.b={c=5},s={k=1}}", _CMM_Apply(Map("s", Map("k", 1), "a.b", Map("c", 5)), Copy),
		"a value three levels up still owns the namespace")
}
Test("config migrate op edges: a deep ancestor value occupies the destination (config-migrate-edge-namespace)",
	_MOE_DeepNamespace)





; ===================================
; ===================================
; ======= 2/ Words and deltas =======
; ===================================
; ===================================

_MOE_Refusals() {
	_RCA_Refuses(() => _ConfigMigrateApplyOp(Map(), _CMM_Op("shuffle", "section", "a")),
		"unknown config migration op 'shuffle'")
	_RCA_Refuses(() => _CMM_Apply(Map("a", Map("old_x", 1, "new_x", 2)),
		_CMM_Op("rename_prefix", "section", "a", "prefix", "old_", "to_prefix", "new_")),
		"Prefix rename refused: [a] old_x would land on the occupied new_x")
	NotHanded := "config_migrate: the migration needs the companion c.toml, which the driver did not hand"
	Unread := "config_migrate: the companion c.toml could not be read"
	Import := _CMM_Op("import_companion", "file", "c.toml", "section", "s", "to_section", "t")
	When := _CMM_Op("set_if_absent_when", "section", "t", "key", "k", "value", 1,
		"when", [Map("file", "c.toml", "section", "s", "key", "k", "value", 1)])
	Handed := (Companion) => Map("companions", Map("c.toml", Companion))
	for Op in [Import, When] {
		for Context in [0, Map(), Map("companions", 5), Map("companions", Map()), Handed("text")]
			_RCA_Refuses(_ConfigMigrateApplyOp.Bind(Map(), Op, Context), NotHanded)
		for Companion in [Map(), Map("status", "error", "content", ""), Map("status", "ok"),
			Map("status", "ok", "content", 5)]
			_RCA_Refuses(_ConfigMigrateApplyOp.Bind(Map(), Op, Handed(Companion)), Unread)
	}
}
Test("config migrate op edges: a refused step says which part it lacks (config-migrate-edge-words)", _MOE_Refusals)

_MOE_DroppedValueIsLogged() {
	Lines := [], Seams := _TXM_Seams()
	try {
		Seams.Logs(Lines)
		_CMM_Apply(Map("a", Map("old", 1), "b", Map("new", 2)),
			_CMM_Op("rename", "section", "a", "key", "old", "to_section", "b", "to_key", "new"))
	} finally Seams.Restore()
	AssertEqual(1, Lines.Length)
	AssertEqual("INFO|ConfigMigrate|[b] new already holds a value; the old [a] old is dropped.", Lines[1])
}
Test("config migrate op edges: a value that gives way is logged (config-migrate-edge-log)", _MOE_DroppedValueIsLogged)

_MOE_Deltas() {
	AssertEqual("[a] ab.i-", _CMX_Deltas(Map("a", Map("k", 1), "ab", Map("j", 1, "i", 2)), Map("ab", Map("j", 1))),
		"a sibling sharing a prefix still loses its own key")
	AssertEqual("[a] ba.c.i-", _CMX_Deltas(Map("a", Map("k", 1), "ba.c", Map("j", 1, "i", 2)), Map("ba.c", Map("j", 1))),
		"so does a table whose path only contains the dropped one")
	Updates := _ConfigMigrateWriterBatch(Map("a", Map("k", 1, "j", 1)), Map("a", Map("j", 1)), &Drops)
	AssertEqual(1, Updates[1].Delete, "a removal is flagged as such to the writer")
}
Test("config migrate op edges: only what vanished leaves the file (config-migrate-edge-delta)", _MOE_Deltas)
