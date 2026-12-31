; tests/fixtures/metrics/transfer/chaining_body.ahk

; ==============================================================================
; MODULE: Block Chaining Child
; DESCRIPTION:
; What a transfer hands from one slice of a file to the next: the cipher, the file
; and the copy of memory are doubles, so that a copy one byte too long is seen.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/transfer/transfer.ahk

KL_TransferFiles_Open(Path) => {Length: 2 * KL_TRANSFER_SLICE_BYTES, Pos: 0, RawRead: (File, Slice, Count) => Count, Close: (*) => 0}
CryptoAesCbc(Key, Iv, Data, Count, Encrypt, Last) {
	Child.source := Data
	return Made(Count)
}
Made(Count) {
	Out := Buffer(Count, 0)
	Out.UsedSize := Count, Child.sealed := Out.Ptr
	return Out
}
FSBufferMove(Target, Source, Count) => Called("copy", Source - Child.from.Call(), Count)

Case_Chaining() {
	Target := {RawWrite: (File, Out, Count) => Count}
	for Encrypt in [true, false] {
		Child.from := Encrypt ? () => Child.sealed : () => Child.source
		_KL_Transfer_Cipher("file", 0, Target, ["key", "iv"], Encrypt)
		Same("copy " . (KL_TRANSFER_SLICE_BYTES - 16) . " 16", Calls(), "the last sixteen bytes of the sealed text")
	}
}

Child_RunCases(() => 0, Case_Chaining)
