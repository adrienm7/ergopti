; tests/fixtures/core/crypto_fake_windows_body.ahk

; ==============================================================================
; MODULE: Crypto Over A Fake Windows
; DESCRIPTION:
; The crypto adapter over a stand-in of the Windows calls it makes: each call can
; be made to fail, the handles given are counted until they are given back, and an
; argument Windows documents as reserved, a buffer shorter than its announced size
; or a call on a closed handle is a fault. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include stand_ins\references.ahk

class FakeWindows {
	static Fail := "", Values := Map(), Handles := Map(), Counts := Map(), Next := 100
	static Trace := "", Faults := "", Logs := "", Draws := [], CopiedIv := false, Sealed := Buffer(16, 7), Asked := 0, Copied := 0
	; The values Windows reserves, by their place: they must be 0.
	static Reserved := Map("BCryptOpenAlgorithmProvider", [3], "BCryptGetProperty", [6], "BCryptSetProperty", [5],
		"BCryptCreateHash", [5, 6, 7], "BCryptHashData", [4], "BCryptFinishHash", [4], "BCryptDeriveKeyPBKDF2", [9],
		"BCryptGenerateSymmetricKey", [7], "BCryptCloseAlgorithmProvider", [2], "BCryptImportKeyPair", [2, 7],
		"BCryptEncrypt", [4], "BCryptDecrypt", [4], "BCryptGenRandom", [1], "CryptProtectData", [2, 4, 5],
		"CryptUnprotectData", [2, 4, 5])
	; How many values each function that only frees something takes.
	static Lone := Map("BCryptDestroyKey", 1, "BCryptDestroyHash", 1, "LocalFree", 1)

	static Reset(Fail := "", Values*) {
		this.Fail := Fail, this.Values := Map(Values*), this.Handles := Map(), this.Counts := Map()
		this.Trace := "", this.Faults := "", this.Logs := "", this.Draws := [], this.CopiedIv := false
	}
	static Fault(Text) {
		this.Faults .= " " . Text
	}
	static Give(Ref) {
		this.Next += 1, this.Handles[this.Next] := true
		%Ref% := this.Next
	}
	static Take(Handle, Name) {
		if !this.Handles.Has(Handle)
			return this.Fault(Name . " of a handle nobody holds")
		this.Handles.Delete(Handle)
	}
	static Check(Name, Items) {
		for Place in this.Reserved.Get(Name, [])
			if IsObject(Items[Place]) || Items[Place] != 0
				this.Fault(Name . " reserved " . Place)
		if this.Lone.Has(Name) && Items.Length != this.Lone[Name]
			this.Fault(Name . " takes " . this.Lone[Name])
		for Index, Item in Items
			if (Item is Buffer) && Index < Items.Length && (Items[Index + 1] is Integer) && Items[Index + 1] > Item.Size
				this.Fault(Name . " past the buffer " . Index)
		if RegExMatch(Name, "^BCrypt(?!Open|GenRandom|Close|Destroy)") && !this.Handles.Has(Items[1])
			this.Fault(Name . " without its handle")
	}
	static Property(Items) {
		%Items[3]% := this.Values.Get(Items[2], Items[2] == "HashDigestLength" ? 32 : 64)
		if !(Items[2] == "HashDigestLength" || Items[2] == "ObjectLength") || Items[4] != 4
			this.Fault("property " . Items[2] . " of " . Items[4])
	}
	static Cipher(Name, Items) {
		%Items[9]% := 32
		if Items[7] == 0 {
			if Items[8] != 0
				this.Fault(Name . " sizes into " . Items[8])
		} else if !this.CopiedIv
			this.Fault(Name . " with a used initialisation vector")
		if Items[2] == 0
			this.Fault(Name . " without an input address")
		this.CopiedIv := false
	}
	; An address and its size are both given or both left out.
	static Pair(Name, Address, Size) {
		if (Address == 0) != (Size == 0)
			this.Fault(Name . " an address without a size")
	}
	; The text « é€ » as UTF-8: five bytes, the first of them 0xC3.
	static Utf8(Name, Address, Size) {
		if this.Values.Has("accented") && (Size != 5 || NumGet(Address, "UChar") != 0xC3)
			this.Fault(Name . " another encoding")
	}
	static Seal(Items) {
		this.Utf8("purpose", NumGet(Items[3], A_PtrSize, "Ptr"), NumGet(Items[3], "UInt"))
		NumPut("UInt", this.Values.Get("size", 16), Items[7]), NumPut("Ptr", this.Values.Get("address", this.Sealed.Ptr), Items[7], A_PtrSize)
		if Items[6] != 1
			this.Fault("a prompt is allowed")
	}
	static Run(Name, Items) {
		switch Name {
			case "BCryptOpenAlgorithmProvider": this.Give(Items[1])
			case "BCryptCreateHash":
				this.Pair(Name, Items[3], Items[4]), this.Give(Items[2])
			case "BCryptGenerateSymmetricKey":
				if Items[4] != 64
					this.Fault("a key object of another size")
				this.Give(Items[2])
			case "BCryptSetProperty":
				if Items[4] != 32 || StrGet(Items[3], "UTF-16") != "ChainingModeCBC"
					this.Fault("another chaining mode")
			case "BCryptImportKeyPair":
				if Items[3] == "ECCPUBLICBLOB" && Items[6] != 72
					this.Fault("a point of another size")
				this.Give(Items[4])
			case "BCryptVerifySignature": this.Pair(Name, Items[2], Items[7])
			case "BCryptCloseAlgorithmProvider", "BCryptDestroyKey", "BCryptDestroyHash": this.Take(Items[1], Name)
			case "BCryptGetProperty": this.Property(Items)
			case "BCryptEncrypt", "BCryptDecrypt": this.Cipher(Name, Items)
			case "BCryptSignHash": %Items[7]% := this.Values.Get("written", Items[6])
			case "BCryptGenRandom":
				if Items[4] != 2
					this.Fault("another generator")
				this.Asked := Items[3]
				if this.Draws.Length
					NumPut("Int64", this.Draws.RemoveAt(1), Items[2])
			case "BCryptFinishHash":
				loop Items[3]
					NumPut("UChar", A_Index, Items[2], A_Index - 1)
			case "BCryptHash":
				this.Pair(Name, Items[2], Items[3])
				if Items[2] == 0
					this.Utf8("message", Items[4] is Buffer ? Items[4].Ptr : Items[4], Items[5])
				if IsObject(Items[2]) && Items[2].Size == 0
					this.Fault("an empty key")
				if Items[4] == 0
					this.Fault("no input address")
			case "RtlMoveMemory": this.CopiedIv := true, this.Copied := Items[3]
			case "CryptProtectData", "CryptUnprotectData":
				this.Seal(Items)
				return 1
			case "CryptBinaryToStringW", "CryptStringToBinaryW":
				; The first call only asks for the size.
				if this.Counts[Name] == 1 && Items[4] != 0
					this.Fault(Name . " sizes into an address")
				if (Items[4] is Buffer) && Items[4].Size < 2 * %Items[5]%
					this.Fault(Name . " writes past its buffer")
				if this.Counts[Name] == 1
					%Items[5]% := this.Values.Get("required", 0)
				return 1
		}
		return 0
	}
}

; Stands for the built-in function in the whole script, the adapter included.
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Target, "^.*\\"), Items := []
	; The mutation coverage reports from here as well.
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	loop Parts.Length // 2
		Items.Push(Parts[A_Index * 2])
	FakeWindows.Counts[Name] := FakeWindows.Counts.Get(Name, 0) + 1
	FakeWindows.Trace .= " " . Name
	FakeWindows.Check(Name, Items)
	if FakeWindows.Fail == Name . FakeWindows.Counts[Name]
		return InStr(Name, "Crypt") == 1 ? 0 : 0xC0000001
	return FakeWindows.Run(Name, Items)
}
LoggerError(Source, Text, Args*) => (FakeWindows.Logs .= " [" . Source . "] " . RegExReplace(Format(Text, Args*), "error \d+", "error N"))

FW_Show(Value) => (Value is Buffer) ? "bytes " . Value.Size : (Value is Array) ? Value[1] . "," . Value[2] : "<" . Value . ">"
FW_Tell(Label, Work) {
	try Answer := FW_Show(Work.Call())
	catch as Err
		Answer := Type(Err) . ": " . Err.Message
	FileAppend(Label . ": " . Answer . " open=" . FakeWindows.Handles.Count . " faults=" . FakeWindows.Faults . " log=" . FakeWindows.Logs . "`n",
		A_Args[1], "UTF-8-RAW")
}
; Runs a function as it is, then with each of its Windows calls failing.
FW_Steps(Label, Work, Steps*) {
	for Step in ["", Steps*] {
		FakeWindows.Reset(Step)
		FW_Tell(Label . " " . (Step == "" ? "whole" : Step), Work)
	}
}
FW_With(Label, Work, Values*) {
	FakeWindows.Reset("", Values*)
	FW_Tell(Label, Work)
}

#Include ..\..\..\core\crypto\crypto.ahk

FW_Text := Buffer(5, 65), FW_Key := Buffer(32, 1), FW_Iv := Buffer(16, 2), FW_None := Buffer(0)
Open := "BCryptOpenAlgorithmProvider1", Close := "BCryptCloseAlgorithmProvider"

FW_Steps("text digest", () => CryptoSha256("ab"), Open, "BCryptGetProperty1", "BCryptGetProperty2", "BCryptCreateHash1", "BCryptHashData1", "BCryptFinishHash1")
FW_With("text digest without an object size", () => CryptoSha256("ab"), "ObjectLength", 0)
FW_With("text digest of another size", () => CryptoSha256("ab"), "HashDigestLength", 20)
FW_With("empty text digest", () => CryptoSha256(""))
FW_Steps("bytes digest", () => CryptoSha256Digest(FW_Text), Open, "BCryptHash1")
FW_Steps("file digest", () => CryptoSha256File(A_ScriptFullPath, 0, 100000), Open, "BCryptCreateHash1", "BCryptHashData1", "BCryptFinishHash1")
FW_Steps("password key", () => CryptoPbkdf2Sha256(FW_Text.Ptr, 5, FW_Iv.Ptr, 16, 10, 32), Open, "BCryptDeriveKeyPBKDF21")
FW_Steps("seal", () => CryptoAesCbc(FW_Key, FW_Iv, FW_Text.Ptr, 5, true), Open, "BCryptSetProperty1", "BCryptGetProperty1", "BCryptGenerateSymmetricKey1", "BCryptEncrypt1", "BCryptEncrypt2")
FW_Steps("open", () => CryptoAesCbc(FW_Key, FW_Iv, FW_Iv.Ptr, 16, false), "BCryptDecrypt1", "BCryptDecrypt2")
FW_With("seal nothing", () => CryptoAesCbc(FW_Key, FW_Iv, 0, 0, true))
FW_Steps("keyed digest", () => CryptoHmacSha256(FW_Key, FW_Text.Ptr, 5), Open, "BCryptHash1")
FW_With("keyed digest of nothing with no key", () => CryptoHmacSha256(FW_None, 0, 0))
FW_Steps("signature check", () => CryptoEcdsaP256Verify(Buffer(91), 27, 32, "text", Buffer(64)), Open, "BCryptOpenAlgorithmProvider2",
	"BCryptImportKeyPair1", "BCryptHash1", "BCryptVerifySignature1")
FW_Steps("signature", () => CryptoRsaPkcs1SignSha256(Buffer(100), FW_Key, 256), Open, "BCryptImportKeyPair1", "BCryptSignHash1", "BCryptVerifySignature1")
FW_With("short signature", () => CryptoRsaPkcs1SignSha256(Buffer(100), FW_Key, 256), "written", 255)
FW_Steps("random bytes", () => CryptoRandomBytes(4), "BCryptGenRandom1")
FW_Steps("random number", () => CryptoRandomInteger(1, 1), "BCryptGenRandom1")

; 2^48 leaves 1 when divided by 3: its last value would favour one number, so the
; draw is made again. The one before it is kept.
FakeWindows.Reset(), FakeWindows.Draws := [(1 << 48) - 1, 5]
FW_Tell("draw thrown away", () => [CryptoRandomInteger(10, 12), FakeWindows.Counts["BCryptGenRandom"]])
FakeWindows.Reset(), FakeWindows.Draws := [(1 << 48) - 2, 5]
FW_Tell("last draw kept", () => [CryptoRandomInteger(10, 12), FakeWindows.Counts["BCryptGenRandom"]])

FakeWindows.Reset()
FW_Tell("random number of 48 bits", () => (CryptoRandomInteger(1, 1), FakeWindows.Asked))
FW_With("signature check of an accented text", () => CryptoEcdsaP256Verify(Buffer(91), 27, 32, "é€", Buffer(64)), "accented", true)
FW_With("account seal of an accented purpose", () => CryptoDpapiProtect(FW_Text, "é€"), "accented", true)
FW_With("base64", () => StrLen(CryptoBase64Encode(FW_Text)) >= 0, "required", 5)

FW_Traced(Work) => FW_Show(Work.Call()) . FakeWindows.Trace
FW_With("account seal", () => FW_Traced(() => CryptoDpapiProtect(FW_Text, "purpose")))
FW_With("account open", () => FW_Traced(() => CryptoDpapiUnprotect(FW_Text, "purpose")))
FW_Steps("account seal", () => CryptoDpapiProtect(FW_Text, "purpose"), "CryptProtectData1")
FW_Steps("account open", () => CryptoDpapiUnprotect(FW_Text, "purpose"), "CryptUnprotectData1")
FW_With("account seal of no size", () => CryptoDpapiProtect(FW_Text, "purpose"), "size", 0)
FW_With("account seal of no address", () => CryptoDpapiProtect(FW_Text, "purpose"), "address", 0)
FW_With("wipe nothing", () => FW_Traced(() => CryptoWipe(FW_None)))
FW_With("wipe", () => FW_Traced(() => CryptoWipe(Buffer(1))))
FW_With("base64 of nothing", () => FW_Traced(() => CryptoBase64Encode(FW_None)))
FW_With("bytes of no base64", () => FW_Traced(() => CryptoBase64Decode("?")))
FW_With("bytes of an empty base64", () => FW_Traced(() => CryptoBase64Decode("")))
FW_With("bytes of a base64", () => FW_Traced(() => CryptoBase64Decode("QQ==")), "required", 1)
FakeWindows.Reset("CryptStringToBinaryW2", "required", 1)
FW_Tell("bytes Windows refuses to write", () => FW_Traced(() => CryptoBase64Decode("QQ==")))
FW_With("signature check of its point only", () => (CryptoEcdsaP256Verify(Buffer(91), 27, 32, "text", Buffer(64)), FakeWindows.Copied))
ExitApp(0)
