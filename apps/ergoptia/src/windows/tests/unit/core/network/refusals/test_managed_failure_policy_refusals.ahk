; tests/unit/core/network/refusals/test_managed_failure_policy_refusals.ahk

; ==============================================================================
; MODULE: Managed Network Policy Refusal Tests
; DESCRIPTION:
; A damaged failure policy is refused when it is loaded, before it can name a
; wrong cause or offer an action the machine cannot run; a receipt is judged by
; exact field names and values only.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




; A small valid policy; each refusal case damages one part of a fresh copy.
_TMFP_Policy() {
	return Map(
		"schema_version", 1,
		"capabilities", ["settings", "retry"],
		"kinds", ["error", "offline"],
		"default_cause", "unknown",
		"fields", Map(
			"status", Map("type", "integer", "values", [407, 502]),
			"stage", Map("type", "string", "values", ["connect", "read"]),
			"note", Map("type", "string"),
			"code", Map("type", "integer")),
		"actions", Map(
			"open", Map("label_key", "a.open", "requires", ["settings"]),
			"again", Map("label_key", "a.again", "requires", ["settings", "retry"])),
		"causes", Map(
			"unknown", Map("message_key", "m.unknown", "actions", ["again"], "kind", "error"),
			"proxy", Map("message_key", "m.proxy", "actions", ["open", "again"], "kind", "offline")),
		"rules", [
			Map("id", "proxy_auth", "cause", "proxy", "when", Map("status", [407], "stage", ["connect"])),
			Map("id", "any_code", "cause", "proxy", "when", Map("code", [5, 12007]))])
}

_TMFP_Ids(Actions) {
	Out := ""
	for Action in Actions
		Out .= (A_Index == 1 ? "" : ",") . Action["id"] . "=" . Action["label_key"]
	return Out
}

_TMFP_Verdict(Contract, Receipt) {
	Result := Contract.Classify(Receipt, Map("settings", true, "retry", true))
	return Result["cause"] . "|" . Result["evidence"]
}

_TMFP_ReceiptsAreJudgedExactly() {
	Contract := ManagedNetworkFailureContract(_TMFP_Policy())
	for Row in [
		["both fields", Map("status", 407, "stage", "connect"), "proxy|proxy_auth"],
		["one field only", Map("status", 407), "unknown|insufficient_evidence"],
		["another stage", Map("status", 407, "stage", "read"), "unknown|insufficient_evidence"],
		["a code of the list", Map("code", 12007), "proxy|any_code"],
		["a whole float", Map("code", 5.0), "proxy|any_code"],
		["extra unknown field", Map("code", 5, "url", "x", 7, "y"), "proxy|any_code"],
		["field name in capitals", Map("Code", 5), "unknown|insufficient_evidence"],
		["empty receipt", Map(), "unknown|insufficient_evidence"],
		["value outside the enum", Map("status", 200, "code", 5), "unknown|invalid_receipt"],
		["enum in capitals", Map("stage", "CONNECT", "code", 5), "unknown|invalid_receipt"],
		["fraction", Map("code", 5.5), "unknown|invalid_receipt"],
		["text for an integer", Map("code", "5"), "unknown|invalid_receipt"],
		["number for a string", Map("note", 5, "code", 5), "unknown|invalid_receipt"],
	]
		AssertEqual(Row[3], _TMFP_Verdict(Contract, Row[2]), Row[1])
	AssertRefused("Error", "Managed network receipt must be a map", () => Contract.Classify("receipt", Map()))
}
Test("managed failure policy: a receipt decides only by exact typed fields", _TMFP_ReceiptsAreJudgedExactly)

_TMFP_NamesAreText() {
	Policy := _TMFP_Policy()
	Policy["fields"]["7"] := Map("type", "string")
	Policy["rules"].Push(Map("id", "empty_note", "cause", "proxy", "when", Map("note", [""])))
	Contract := ManagedNetworkFailureContract(Policy)
	AssertEqual("proxy|any_code", _TMFP_Verdict(Contract, Map(7, 1, "code", 5)), "a number names no field")
	AssertEqual("proxy|empty_note", _TMFP_Verdict(Contract, Map("note", "")))
	AssertEqual("unknown|insufficient_evidence", _TMFP_Verdict(Contract, Map()), "an absent note is no empty note")
	AssertRefused("Error", "Unknown managed network cause", () => Contract.Kind(Map()))
}
Test("managed failure policy: only text names a field or a cause, and absent is not empty", _TMFP_NamesAreText)

_TMFP_ActionsNeedEveryCapability() {
	Contract := ManagedNetworkFailureContract(_TMFP_Policy())
	AssertEqual("open=a.open,again=a.again", _TMFP_Ids(Contract.Actions("proxy", Map("settings", true, "retry", true))))
	AssertEqual("open=a.open", _TMFP_Ids(Contract.Actions("proxy", Map("settings", true))))
	for Value in [false, 2, "1", 1.0]
		AssertEqual("open=a.open", _TMFP_Ids(Contract.Actions("proxy", Map("settings", true, "retry", Value))),
			"only an exact true is a capability: " . String(Value))
	AssertEqual("", _TMFP_Ids(Contract.Actions("proxy", Map("Settings", true, "Retry", true))), "exact names")
	AssertRefused("Error", "Invalid failure action context", () => Contract.Actions("Proxy", Map()))
	AssertRefused("Error", "Invalid failure action context", () => Contract.Actions("proxy", "all"))
	AssertEqual("offline", Contract.Kind("proxy"))
	AssertEqual("error", Contract.Kind("unknown"))
	AssertRefused("Error", "Unknown managed network cause", () => Contract.Kind("Proxy"))
	AssertRefused("Error", "Unknown managed network cause", () => Contract.Kind(5))
	Result := Contract.Classify(Map("code", 5), Map("settings", true))
	AssertEqual("m.proxy", Result["message_key"])
	AssertEqual("offline", Result["kind"])
	AssertEqual("open=a.open", _TMFP_Ids(Result["actions"]))
}
Test("managed failure policy: an action is offered only with all it needs", _TMFP_ActionsNeedEveryCapability)

; Sets (or with no Value deletes) the entry at Path in a fresh policy.
_TMFP_Damaged(Path, Value?) {
	Policy := _TMFP_Policy()
	Node := Policy
	loop Path.Length - 1
		Node := Node[Path[A_Index]]
	Last := Path[Path.Length]
	if IsSet(Value)
		Node[Last] := Value
	else
		Node.Delete(Last)
	return Policy
}

_TMFP_Build(Policy) => ManagedNetworkFailureContract(Policy)

; A helper, so the closure reads a parameter: a for variable is unset inside one,
; and the throw that follows would pass for the refusal.
_TMFP_MissingPartIsRefused(Path, Index) {
	Damaged := _TMFP_Damaged(Path)
	AssertThrows(() => ManagedNetworkFailureContract(Damaged), "missing part " . Index)
}

_TMFP_DamagedPolicyIsRefused() {
	AssertTrue(IsObject(ManagedNetworkFailureContract(_TMFP_Policy())), "the sample itself is accepted")
	Groups := [
		["Unsupported managed network policy", [
			[["schema_version"], 2],
		]],
		["Incomplete managed network policy", [
			[["fields"], "f"],
			[["causes"], []],
			[["actions"], []],
			[["rules"], []],
			[["rules"], "r"],
			[["capabilities"], []],
		]],
		["Invalid default cause", [
			[["default_cause"], "missing"],
			[["default_cause"], 5],
		]],
		["Invalid capability", [
			[["capabilities"], ["settings", "retry", 5]],
			[["capabilities"], ["settings", "retry", ""]],
			[["capabilities"], ["settings", "retry", "retry"]],
		]],
		["Invalid receipt field", [
			[["fields", 5], Map("type", "string")],
			[["fields", "bad"], "string"],
			[["fields", "bad"], Map("type", "boolean")],
			[["fields", "bad"], Map()],
		]],
		["Receipt enum must not be empty", [
			[["fields", "note", "values"], []],
			[["fields", "note", "values"], "x"],
		]],
		["Invalid receipt enum value", [
			[["fields", "note", "values"], ["a", 5]],
			[["fields", "code", "values"], [1, 1.5]],
			[["fields", "code", "values"], ["1"]],
		]],
		["Invalid managed network action", [
			[["actions", 5], Map("label_key", "k", "requires", ["retry"])],
			[["actions", "bad"], "a"],
			[["actions", "open", "label_key"], ""],
			[["actions", "open", "label_key"], 5],
			[["actions", "open", "requires"], []],
			[["actions", "open", "requires"], "retry"],
		]],
		["Action needs an undeclared capability", [
			[["actions", "open", "requires"], ["settings", "other"]],
		]],
		["needs its presentation kinds", [
			[["kinds"], []],
			[["kinds"], "error"],
		]],
		["Invalid failure kind", [
			[["kinds"], ["error", "offline", ""]],
			[["kinds"], ["error", "offline", 5]],
		]],
		["Invalid managed network cause", [
			[["causes", 5], Map("message_key", "m", "actions", ["open"], "kind", "error")],
			[["causes", "bad"], "c"],
			[["causes", "proxy", "message_key"], ""],
			[["causes", "proxy", "message_key"], 5],
			[["causes", "proxy", "actions"], []],
			[["causes", "proxy", "kind"], "fatal"],
			[["causes", "proxy", "kind"], "Error"],
			[["causes", "proxy", "kind"], 5],
		]],
		["Cause has an undeclared action", [
			[["causes", "proxy", "actions"], ["open", "missing"]],
		]],
		["Invalid failure rule", [
			[["rules", 1], "rule"],
			[["rules", 1, "id"], ""],
			[["rules", 1, "id"], 5],
			[["rules", 2, "id"], "proxy_auth"],
			[["rules", 1, "cause"], "missing"],
			[["rules", 1, "when"], "w"],
			[["rules", 1, "when"], Map()],
		]],
		["Rule has an undeclared receipt field", [
			[["rules", 1, "when", "other"], [1]],
			[["rules", 1, "when", "status"], []],
			[["rules", 1, "when", "status"], 407],
		]],
		["Invalid rule receipt value", [
			[["rules", 1, "when", "status"], [999]],
			[["rules", 1, "when", "code"], ["5"]],
		]],
	]
	for Group in Groups {
		for Row in Group[2]
			AssertRefused("Error", Group[1], _TMFP_Build.Bind(_TMFP_Damaged(Row[1], Row[2])))
	}
	for Path in [["schema_version"], ["fields"], ["causes"], ["actions"], ["rules"], ["capabilities"],
		["kinds"], ["default_cause"], ["actions", "open", "label_key"], ["actions", "open", "requires"],
		["causes", "proxy", "message_key"], ["causes", "proxy", "actions"], ["causes", "proxy", "kind"],
		["rules", 1, "id"], ["rules", 1, "cause"], ["rules", 1, "when"]]
		_TMFP_MissingPartIsRefused(Path, A_Index)
	AssertThrows(() => ManagedNetworkFailureContract("policy"), "no policy at all")
}
Test("managed failure policy: a damaged policy is refused at load", _TMFP_DamagedPolicyIsRefused)
