; tests/fixtures/metrics/child_watch.ahk

; ==============================================================================
; MODULE: Child State Watch
; DESCRIPTION:
; Answers whether a child's shared state is only touched while no other thread of
; the script can come between two of its steps.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with Critical off and answers whether every read and write of the
; owner's property happened with Critical on.
; @param Owner {Class} Holds the property.
; @param Prop {String} The property's name.
; @param Body {Func} Must touch the property at least once.
InOneStep(Owner, Prop, Body) {
	Value := Owner.%Prop%, Seen := 0, Open := 0
	Touch() {
		Seen += 1
		Open += A_IsCritical ? 0 : 1
	}
	Read(*) {
		Touch()
		return Value
	}
	Write(This, New) {
		Touch()
		Value := New
	}
	Owner.DefineProp(Prop, {Get: Read, Set: Write})
	try Body.Call()
	finally Owner.DefineProp(Prop, {Value: Value})
	if !Seen
		throw Error(Prop . " was never touched")
	return Open == 0
}
