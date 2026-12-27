; tests/unit/hotstrings/engine/catalogue/families/test_equals_triggers.ahk

; ==============================================================================
; MODULE: Shipped Triggers That Hold An Equals Sign (Windows)
; DESCRIPTION:
; Types the shared equals_trigger_vectors.json on the shipped files, through the
; real loader and matcher: « <=>★ » gives « ⇔ », and each operator roll its
; operator, after a space or not.
; ==============================================================================

#Requires AutoHotkey v2.0

_EQT_Typed() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\equals_trigger_vectors.json", "UTF-8"))["vectors"]
	AssertTrue(Vectors.Length > 0)
	Body() {
		for Vector in Vectors {
			if Vector["group"] == "rolls"
				_DRT_Load(["rolls." . Vector["section"]], " ")
			else {
				_DRT_Load([], " ")
				LoadHotstringsSection(Vector["group"], Vector["section"], Map("enabled", true))
			}
			AssertExact(Vector["expected"], _DRT_Type(Vector["typed"]), Vector["typed"])
		}
	}
	_DRT_WithShippedExtension(Body)
}
Test("hotstring catalogue: a trigger that holds an equals sign is what the user types (equals-triggers)", _EQT_Typed)
