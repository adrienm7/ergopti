; tests/unit/core/lifecycle/engine/test_former_name_moves.ahk

; ==============================================================================
; MODULE: Moves From The Former Name
; DESCRIPTION:
; A copy that runs under the former executable name moves to the current one, and
; the next one removes the former file, over stand-ins of the files, of the
; shortcuts and of the system (former_name_body.ahk). A line is the answer, then
; the calls after the faulty one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class FormerNamePiece {
	; The Send To shortcuts keep their arguments, folder, text and icon.
	static SendTo := " folder(ROAMING\Microsoft\Windows\SendTo) list(ROAMING\Microsoft\Windows\SendTo) shortcut(SendTo\a.lnk=HERE\App.exe,D:\,--app a,A,HERE\App.exe,3) I<The Send To shortcut 'a.lnk' now starts 'HERE\App.exe'.> shortcut(SendTo\b.lnk=HERE\App.exe,D:\,--app b,B,none,none) I<The Send To shortcut 'b.lnk' now starts 'HERE\App.exe'.> shortcut(SendTo\d.lnk=HERE\App.exe,,,,d.ico,1) I<The Send To shortcut 'd.lnk' now starts 'HERE\App.exe'.> I<3 Send To shortcut(s) moved to 'HERE\App.exe'.>"
	; A shortcut the user named keeps its name.
	static Mine := " shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,Ergopti login startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>"
	static Started := ' launch("HERE\App.exe",HERE,HERE\FORMER,1)'
	static Leave := " I<Started 'HERE\App.exe'; this copy exits so that it can remove 'HERE\FORMER'.> note(the move to App.exe) exit(0)"
	static Key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
	static Stop := " E<The move to 'App.exe' stopped: "
	static Again := ". This copy keeps running; its next start tries again.>"
	static Copied := " copy(HERE\FORMER,HERE\App.exe.PID.part) move(HERE\App.exe.PID.part,HERE\App.exe) I<Copied 'HERE\FORMER' to 'HERE\App.exe'.>"
}

; The move, step by step.
_FormerName_Moves() {
	P := FormerNamePiece
	return ["move", "done | I<This copy runs under the former name 'HERE\FORMER'; moving it to 'HERE\App.exe'.> exists(HERE\App.exe) exists(HERE\App.exe.PID.part)" . P.Copied . " list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move without copy1", "done |" . P.Stop . "The copy to 'HERE\App.exe.PID.part' failed or differs from the running file" . P.Again,
		"move without move1", "done | delete(HERE\App.exe.PID.part)" . P.Stop . "'HERE\App.exe.PID.part' could not replace 'HERE\App.exe' (Win32 5)" . P.Again,
		"move without approval1", "done | known(0) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move without login1", "done |" . P.Stop . "The login shortcut 'App.lnk' was not created" . P.Again,
		"move without write1", "done | I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move without delete1", "done |" . P.Stop . "The former login shortcut 'Former.lnk' could not be removed" . P.Again,
		"move without unwrite1", "done | I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move without shortcut1", "done | owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move without owned1", "done |" . P.Stop . "The login shortcut 'mine.lnk' was not retargeted" . P.Again,
		"move without folder1", "done | I<0 Send To shortcut(s) moved to 'HERE\App.exe'.>" . P.Started . " close(7)" . P.Leave,
		"move without shortcut2", "done | I<The Send To shortcut 'a.lnk' now starts 'HERE\App.exe'.> shortcut(SendTo\b.lnk=HERE\App.exe,D:\,--app b,B,none,none) I<The Send To shortcut 'b.lnk' now starts 'HERE\App.exe'.> shortcut(SendTo\d.lnk=HERE\App.exe,,,,d.ico,1) I<The Send To shortcut 'd.lnk' now starts 'HERE\App.exe'.> I<3 Send To shortcut(s) moved to 'HERE\App.exe'.>" . P.Started . " close(7)" . P.Leave,
		"move without shortcut3", "done | I<The Send To shortcut 'b.lnk' now starts 'HERE\App.exe'.> shortcut(SendTo\d.lnk=HERE\App.exe,,,,d.ico,1) I<The Send To shortcut 'd.lnk' now starts 'HERE\App.exe'.> I<3 Send To shortcut(s) moved to 'HERE\App.exe'.>" . P.Started . " close(7)" . P.Leave,
		"move without shortcut4", "done | I<The Send To shortcut 'd.lnk' now starts 'HERE\App.exe'.> I<3 Send To shortcut(s) moved to 'HERE\App.exe'.>" . P.Started . " close(7)" . P.Leave,
		"move without launch1", "done | close(0)" . P.Leave,
		"move without copy1 raising", "done |" . P.Stop . "no copy1" . P.Again,
		"move without move1 raising", "done |" . P.Stop . "no move1" . P.Again,
		"move without approval1 raising", "done |" . P.Stop . "no approval1" . P.Again,
		"move without login1 raising", "done |" . P.Stop . "no login1" . P.Again,
		"move without write1 raising", "done |" . P.Stop . "no write1" . P.Again,
		"move without delete1 raising", "done |" . P.Stop . "no delete1" . P.Again,
		"move without unwrite1 raising", "done |" . P.Stop . "no unwrite1" . P.Again,
		"move without shortcut1 raising", "done |" . P.Stop . "no shortcut1" . P.Again,
		"move without owned1 raising", "done |" . P.Stop . "no owned1" . P.Again,
		"move without folder1 raising", "done |" . P.Stop . "no folder1" . P.Again,
		"move without shortcut2 raising", "done |" . P.Stop . "no shortcut2" . P.Again,
		"move without shortcut3 raising", "done |" . P.Stop . "no shortcut3" . P.Again,
		"move without shortcut4 raising", "done |" . P.Stop . "no shortcut4" . P.Again,
		"move without launch1 raising", "done |" . P.Stop . "no launch1" . P.Again,
		"move over the same", "done | I<'HERE\App.exe' already holds this build.> list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move over a newer", "done | I<'HERE\App.exe' holds a newer build and is kept.> list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move over an older", "done | version(HERE\FORMER) version(HERE\App.exe) exists(HERE\App.exe.PID.part)" . P.Copied . " list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move over an unreadable one", "done | version(HERE\FORMER) version(HERE\App.exe) W<The version of the existing 'HERE\App.exe' cannot be read (no version); it is replaced.> exists(HERE\App.exe.PID.part)" . P.Copied . " list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move with a stale stage", "done | delete(HERE\App.exe.PID.part)" . P.Copied . " list(STARTUP) approval(Former.lnk) known(0300) login(1,Startup\App.lnk,HERE\App.exe,,HERE) write(0300,REG_BINARY," . P.Key . ",App.lnk) I<The Startup Apps approval of 'Former.lnk' moved to 'App.lnk'.> delete(Startup\Former.lnk) unwrite(" . P.Key . ",Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move with a stage kept", "done | delete(HERE\App.exe.PID.part)" . P.Stop . "The stale stage 'HERE\App.exe.PID.part' could not be removed" . P.Again,
		"move without an approval", "done | approval(Former.lnk) known login(1,Startup\App.lnk,HERE\App.exe,,HERE) delete(Startup\Former.lnk) I<The login shortcut 'Former.lnk' is now 'App.lnk' and starts 'HERE\App.exe'.> shortcut(Startup\mine.lnk=HERE\App.exe,HERE,,a startup,none,none) owned(Startup\mine.lnk,HERE\App.exe,,HERE) I<The login shortcut 'mine.lnk' now starts 'HERE\App.exe'.> I<2 login shortcut(s) moved to 'HERE\App.exe'.>" . P.SendTo . P.Started . " close(7)" . P.Leave,
		"move with a handle kept", "done |" . P.Started . " close(7) W<The handle of 'HERE\App.exe' could not be released.>" . P.Leave,
		"move with a shortcut kept", "done | folder(ROAMING\Microsoft\Windows\SendTo) list(ROAMING\Microsoft\Windows\SendTo) shortcut(SendTo\a.lnk=HERE\App.exe,D:\,--app a,A,HERE\App.exe,3)" . P.Stop . "The Send To shortcut 'a.lnk' was not retargeted" . P.Again,
		"move while paused", "done | I<The move to 'App.exe' waits: the driver is paused or downloading an update.> arm(LegacyRename_HandoffTick,5000)",
		"move while downloading", "done | I<The move to 'App.exe' waits: the driver is paused or downloading an update.> arm(LegacyRename_HandoffTick,5000)",
		"move of another", "raised ValueError The move to the current name needs the former executable, not 'C:\x.exe' |"]
}

; What the next copy takes over and removes.
_FormerName_Next() {
	return ["attempts at first", "0",
		"inherited after the launch", "<>",
		"take from this name", " <refused: this executable is not App.exe> left <> |",
		"take nothing", " <> left <> |",
		"take", "HERE\Old.exe <the former copy exited> left <> | process(12,100000) wait(21,700) closed(21)",
		"take without process1", "HERE\Old.exe <the former copy had already exited> left <> |",
		"take without wait1", "HERE\Old.exe <the former copy exited> left <> | closed(21)",
		"take without closed1", "HERE\Old.exe <the former copy exited> left <> |",
		"take without process1 raising", "raised Error no process1 |",
		"take without wait1 raising", "raised Error no wait1 | closed(21)",
		"take without closed1 raising", "raised Error no closed1 |",
		"take, still running", "HERE\Old.exe <the former copy was still running after 700 ms (wait 258)> left <> | process(12,100000) wait(21,700) closed(21)",
		"take another folder", " <refused: 'C:\Old.exe' is not the former executable beside this one> left <> |",
		"take process ", " <refused: the former copy's process id '' is malformed> left <> |",
		"take process 0", " <refused: the former copy's process id '0' is malformed> left <> |",
		"take process x", " <refused: the former copy's process id 'x' is malformed> left <> |",
		"take process 12345678901", " <refused: the former copy's process id '12345678901' is malformed> left <> |",
		"take process 1234567890", "HERE\Old.exe <the former copy exited> left <> | process(1234567890,100000) wait(21,700) closed(21)",
		"removed", "1 | delete(C:\Old.exe) exists(C:\Old.exe) OK<Removed the former executable 'C:\Old.exe'.>",
		"locked", "1 | delete(C:\Old.exe) W<The former executable 'C:\Old.exe' is still locked (attempt 1/3).> arm(again,40)",
		"locked again", "2 | delete(C:\Old.exe) exists(C:\Old.exe) W<The former executable 'C:\Old.exe' is still locked (attempt 2/3).> arm(again,40)",
		"locked for good", "3 | delete(C:\Old.exe) E<The former executable 'C:\Old.exe' could not be removed after 3 attempts; it can be deleted by hand.>",
		"ready", "ready |",
		"ready to remove", "ready | I<Started by the move from the former name: the former copy exited.> arm(again,1)",
		"ready, refused", "ready | E<The inherited removal of the former executable was refused: why.>",
		"ready under the former name", "ready | arm(LegacyRename_HandoffTick,5000)",
		"former 1", "0",
		"former 2", "0",
		"former 3", "1",
		"former 4", "0",
		"former 5", "1"]
}

_FormerName_All() {
	Expected := _FormerName_Moves()
	Expected.Push(_FormerName_Next()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\former_name_body.ahk"))
}
Test("former name: each step that fails stops the move and leaves this copy running (former-name-moves)", _FormerName_All)
