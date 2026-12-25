; tests/unit/layouts/test_layout_install_ports_behaviour.ahk

; ==============================================================================
; MODULE: Layout Install Port Behaviour
; DESCRIPTION:
; The machine ports the elevated registration runs on, over a temporary folder
; and a private registry key. The one port which installs an input profile is
; left alone: it changes the user's languages.
; ==============================================================================

#Requires AutoHotkey v2.0





_LIPB_Files(Ports, Dir) {
	Image := Buffer(4, 0x41)
	Path := Dir . "image.dll"
	for RedirectOff in [true, false] {
		Ports["write_file"].Call(Path, Image, RedirectOff)
		AssertEqual(4, FileGetSize(Path), "the image is written whole")
		AssertEqual(4, Ports["read_file"].Call(Path).Size, "and read back whole")
		AssertEqual("deleted", Ports["delete_file"].Call(Path, RedirectOff))
		AssertEqual("absent", Ports["delete_file"].Call(Path, RedirectOff))
	}
	Ports["write_file"].Call(Path, Image, false)
	for Size in [0, 9] {
		FileDelete(Path)
		FileAppend(SubStr("AAAAAAAAA", 1, Size), Path, "UTF-8-RAW")
		Refusal := ""
		try Ports["read_file"].Call(Path)
		catch Error as Failure
			Refusal := Failure.Message
		AssertContains(Refusal, "keyboard layout image", Size . " bytes are refused")
	}
	Ports["write_file"].Call(Path, Buffer(8, 0x41), false)
	AssertEqual(8, Ports["read_file"].Call(Path).Size, "the bound itself is accepted")
	Text := Dir . "record.txt"
	Ports["write_text"].Call(Text, "an earlier and longer record")
	Ports["write_text"].Call(Text, "é")
	AssertEqual("é", Ports["read_text"].Call(Text), "the record is replaced")
	AssertEqual(2, FileGetSize(Text), "as UTF-8 without a mark")
}

_LIPB_Registry(Ports, Key) {
	Ports["reg_write"].Call("REG_SZ", Key, "Layout Text", "Mine")
	Ports["reg_write"].Call("REG_SZ", Key . "\child", "x", "1")
	AssertEqual("Mine", Ports["reg_read"].Call(Key, "Layout Text"))
	AssertEqual("", Ports["reg_read"].Call(Key, "absent"))
	Values := Ports["reg_values"].Call(Key)
	AssertEqual(1, Values.Length)
	AssertEqual("Layout Text", Values[1]["name"])
	AssertEqual("Mine", Values[1]["data"])
	Names := Ports["reg_subkeys"].Call(Key)
	AssertEqual(1, Names.Length)
	AssertEqual("child", Names[1])
	Ports["reg_delete_key"].Call(Key . "\child")
	AssertEqual(0, Ports["reg_subkeys"].Call(Key).Length)
	Ports["reg_delete_value"].Call(Key, "Layout Text")
	AssertEqual(0, Ports["reg_values"].Call(Key).Length)
}

_LIPB_Ports() {
	Previous := A_RegView
	Dir := _LAB_TempDir()
	Key := "HKCU\Software\LayoutInstallPortsTest_" . A_TickCount . "_" . Random(1000, 9999)
	Command := (Dll) => "remove " . Dll
	try {
		Ports := LayoutInstallSystemPorts(8, Command)
		AssertEqual(64, A_RegView, "the elevated side reads the 64-bit view")
		AssertEqual(EnvGet("WINDIR"), Ports["windir"])
		AssertTrue(Ports["uninstall_command"] == Command)
		AssertEqual(A_Is64bitOS ? 0x8664 : 0x014C, Ports["native_machine"].Call())
		AssertEqual(CryptoSha256("abc"), Ports["sha256"].Call(_LIPB_Bytes("abc")))
		_LIPB_Files(Ports, Dir)
		_LIPB_Registry(Ports, Key)
	} finally {
		SetRegView(Previous)
		DirDelete(Dir, true)
		try RegDeleteKey(Key)
	}
}
_LIPB_Bytes(Text) {
	Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
	StrPut(Text, Bytes, "UTF-8")
	return Bytes
}
Test("layout install ports: files and registry behave as the registration expects", _LIPB_Ports)
