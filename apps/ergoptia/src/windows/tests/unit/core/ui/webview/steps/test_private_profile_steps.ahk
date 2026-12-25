; tests/unit/core/ui/webview/steps/test_private_profile_steps.ahk

; ==============================================================================
; MODULE: Private Browser Profiles
; DESCRIPTION:
; The private profile of a browser, named, watched, retired and swept, over stand-
; ins of the files and of Windows (webview_profiles_body.ahk): it is deleted once
; its browser has ended, and never before. A line is the answer of each step, the
; owners left and the files left, then the calls after the faulty one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ProfileStepPiece {
	static New := "new=TEMP\ergopti_page_44_ID"
	static Named := " guid(16) encode(78,39) /"
	static Kept := " disk TEMP\ergopti_page_44_ID |"
	static Receipt := " receipt(TEMP\ergopti_page_44_ID.retired,ergopti-profile-retired-v1,UTF-8-RAW)"
	static Read := " read(TEMP\ergopti_page_44_ID.retired,UTF-8)"
	static Removed := " remove(TEMP\ergopti_page_44_ID,1) unlink(TEMP\ergopti_page_44_ID.retired) /"
}

; One profile, from its name to its end.
_ProfileStep_Profiles() {
	P := ProfileStepPiece
	return ["profile", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk |" . P.Named . " subscribe / / later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile without encode1", 'new=raised Cannot encode a private browser profile identity. watch=raised Item has no value. retire=0 exited=raised This value of type "Environment" has no property named "Exited". tick=0 | owners disk | / / / / /',
		"profile without subscribe1", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk | / / later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile without later1", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk | /" . P.Receipt . P.Read . P.Removed,
		"profile without receipt1", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk |" . P.Read . P.Removed,
		"profile without read1", P.New . " watch=seen retire=1 exited=told tick=1 | owners TEMP\ergopti_page_44_ID[900,1110,1,00] disk TEMP\ergopti_page_44_ID TEMP\ergopti_page_44_ID.retired | later(-700) /",
		"profile without remove1", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk | unlink(TEMP\ergopti_page_44_ID.retired) /",
		"profile without unlink1", P.New . " watch=seen retire=1 exited=told tick=1 | owners disk | /",
		"profile without encode1 raising", 'new=raised no encode1 watch=raised Item has no value. retire=0 exited=raised This value of type "Environment" has no property named "Exited". tick=0 | owners disk | / / / / /',
		"profile without subscribe1 raising", P.New . ' watch=raised no subscribe1 retire=1 exited=raised This value of type "Environment" has no property named "Exited". tick=0 | owners TEMP\ergopti_page_44_ID[900,0100,0,01]' . P.Kept . " / / / /",
		"profile without later1 raising", P.New . " watch=seen retire=1 exited=raised no later1 tick=0 | owners TEMP\ergopti_page_44_ID[900,1100,0,11]" . P.Kept . " / /",
		"profile without receipt1 raising", P.New . " watch=seen retire=1 exited=told tick=1 | owners TEMP\ergopti_page_44_ID[900,1110,1,00]" . P.Kept . " later(-700) /",
		"profile without read1 raising", P.New . " watch=seen retire=1 exited=told tick=1 | owners TEMP\ergopti_page_44_ID[900,1110,1,00] disk TEMP\ergopti_page_44_ID TEMP\ergopti_page_44_ID.retired | later(-700) /",
		"profile without remove1 raising", P.New . " watch=seen retire=1 exited=told tick=1 | owners TEMP\ergopti_page_44_ID[900,1110,1,00] disk TEMP\ergopti_page_44_ID TEMP\ergopti_page_44_ID.retired | later(-700) /",
		"profile without unlink1 raising", P.New . " watch=seen retire=1 exited=told tick=1 | owners TEMP\ergopti_page_44_ID[900,1110,1,00] disk TEMP\ergopti_page_44_ID.retired | later(-700) /",
		"profile bad", "bad=raised Invalid private browser profile prefix. | owners disk | /",
		"profile new new", P.New . " new=raised Private browser profile destination already exists. | owners TEMP\ergopti_page_44_ID[0,0000,0,00]" . P.Kept . P.Named . P.Named,
		"profile new watch watch", P.New . " watch=seen watch=raised Private browser profile observation is already initialized. | owners TEMP\ergopti_page_44_ID[900,0000,0,11]" . P.Kept . P.Named . " subscribe / /",
		"profile new nobody", P.New . " nobody=raised Private browser profile requires a valid browser identity. | owners TEMP\ergopti_page_44_ID[0,0000,0,00]" . P.Kept . P.Named . " /",
		"profile new watch other retire", P.New . " watch=seen other=told retire=1 | owners TEMP\ergopti_page_44_ID[900,0100,0,11]" . P.Kept . P.Named . " subscribe / / /",
		"profile new watch exited retire tick", P.New . " watch=seen exited=told retire=1 tick=1 | owners disk |" . P.Named . " subscribe / / later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile new watch exited retire retire", P.New . " watch=seen exited=told retire=1 retire=1 | owners TEMP\ergopti_page_44_ID[900,1110,0,11]" . P.Kept . P.Named . " subscribe / / later(-1) / /",
		"profile new confirm tick", P.New . " confirm=1 tick=1 | owners disk |" . P.Named . " later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile new abandon abandon", P.New . " abandon=1 abandon=0 | owners" . P.Kept . P.Named . " W<Unconfirmed browser profile was retained after failed initialization.> / /",
		"profile new watch abandon exited tick", P.New . " watch=seen abandon=1 exited=told tick=1 | owners disk |" . P.Named . " subscribe / / later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile new watch exited abandon tick", P.New . " watch=seen exited=told abandon=1 tick=1 | owners disk |" . P.Named . " subscribe / / later(-1) /" . P.Receipt . P.Read . P.Removed,
		"profile new retire watch", P.New . " retire=1 watch=raised Private browser profile observation is already initialized. | owners TEMP\ergopti_page_44_ID[0,0100,0,00]" . P.Kept . P.Named . " / /",
		"profile new link confirm tick tick tick tick tick", P.New . " link=linked confirm=1 tick=1 tick=1 tick=1 tick=1 tick=0 | owners disk TEMP\ergopti_page_44_ID TEMP\ergopti_page_44_ID.retired |" . P.Named . " / later(-1) /" . P.Receipt . P.Read . " later(-700) /" . P.Read . " later(-700) /" . P.Read . " later(-700) /" . P.Read . " W<Private browser profile cleanup failed after retries.> / /",
		"profile retire confirm", "retire=0 confirm=0 | owners disk | / /",
		"profile with a stale receipt", P.New . " confirm=1 tick=1 tick=1 | owners disk |" . P.Named . " later(-1) /" . P.Receipt . P.Read . " later(-700) /" . P.Read . P.Removed,
		"profile without an identity", "new=raised Cannot allocate a private browser profile identity. | owners disk | guid(16) /"]
}

; The receipts an earlier run left.
_ProfileStep_Swept() {
	return ["swept", "swept | read(TEMP\ergopti_sweep_9_ID.retired,UTF-8) unlink(TEMP\ergopti_sweep_9_ID.retired)",
		"swept in vain", "swept | read(TEMP\ergopti_sweep_9_ID.retired,UTF-8) W<Retired browser profile cleanup remains pending.>",
		"swept with another prefix", "raised ValueError Invalid private browser profile prefix. |"]
}

_ProfileStep_All() {
	Expected := _ProfileStep_Profiles()
	Expected.Push(_ProfileStep_Swept()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\webview_profiles_body.ahk"))
}
Test("browser profile: only a browser that ended lets its folder go (webview-profile-steps)", _ProfileStep_All)
