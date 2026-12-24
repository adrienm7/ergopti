; tests/unit/ai/actions/test_agent_connector_refusals.ahk

; ==============================================================================
; MODULE: AI Agent Connector Outcomes (Windows)
; DESCRIPTION:
; What each connector hands to Outlook, to the default handler and to a tool
; for the optional fields of an action, and the reason given when it refuses.
; Every boundary is the fake one of test_agent_connectors.ahk: nothing opens,
; starts or reaches Outlook.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Asserts that an action is refused for exactly this reason.
_LACN_Refuse(Action, Expected) {
	Result := LLM_AgentConnector_Execute(Action, LLM_Agent_Config())
	AssertEqual("", _LVS_DeepEqual(Map("ok", false, "reason", Expected), Result), Expected)
}

; Asserts that an action is carried out through this path.
_LACN_Run(Action, Path) {
	Result := LLM_AgentConnector_Execute(Action, LLM_Agent_Config())
	AssertEqual("", Result.Get("reason", ""), "refused by nothing")
	AssertEqual("", _LVS_DeepEqual(Map("ok", true, "path", Path), Result), "carried out through " . Path)
}

; Runs Body with every log line at INFO and above kept, and returns the lines.
_LACN_Logged(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := { Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	Lines := []
	try {
		_LOGGER_INFO_ENABLED := true
		; An earlier test may have logged the same line within the dedup window
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
	}
	return Lines
}





; ==========================================
; ==========================================
; ======= 2/ Outlook, field by field =======
; ==========================================
; ==========================================

_LACN_OutlookEvents() {
	_LAG_RunConnectors(_LAG_FakeOutlook(), _Body)
	_Body(Fx) {
		Event := Map("type", "calendar", "title", "T", "start", "2026-10-01T12:00", "end", "2026-10-01T18:00")
		_LACN_Run(Event, "outlook")
		Item := Fx.Outlook.Items[1]
		AssertEqual(1, Item.Kind, "an appointment")
		AssertEqual(46296.5, Item.Start, "2026-10-01 is automation day 46296")
		AssertEqual(46296.75, Item.End, "six hours later")
		for Field in ["Location", "Body", "MeetingStatus"]
			AssertFalse(Item.HasOwnProp(Field), Field . " is left to Outlook")
		AssertEqual(0, Item.Recipients.Added.Length, "nobody is invited")
		Event["attendees"] := []
		_LACN_Run(Event, "outlook")
		AssertFalse(Fx.Outlook.Items[2].HasOwnProp("MeetingStatus"), "an empty list makes no meeting")
		Event["attendees"] := ["a@b.fr", "c@d.fr"]
		_LACN_Run(Event, "outlook")
		AssertEqual(1, Fx.Outlook.Items[3].MeetingStatus, "attendees make a meeting")
		AssertEqual("", _LVS_DeepEqual(["a@b.fr", "c@d.fr"], Fx.Outlook.Items[3].Recipients.Added), "both invited")
	}
}
Test("LLM agent connectors: an Outlook event holds only the fields the action has", _LACN_OutlookEvents)

_LACN_OutlookTasks() {
	_LAG_RunConnectors(_LAG_FakeOutlook(), _Body)
	_Body(Fx) {
		_LACN_Run(Map("type", "reminder", "title", "T"), "outlook")
		Item := Fx.Outlook.Items[1]
		AssertEqual(3, Item.Kind, "a task")
		AssertEqual("T", Item.Subject, "titled")
		for Field in ["Body", "DueDate", "ReminderSet", "ReminderTime"]
			AssertFalse(Item.HasOwnProp(Field), Field . " is left to Outlook")
		AssertEqual("", _LVS_DeepEqual(["Save"], Item.Calls), "saved")
		_LACN_Run(Map("type", "reminder", "title", "T", "notes", "N", "due", "2026-10-01T12:00"), "outlook")
		Item := Fx.Outlook.Items[2]
		AssertEqual("N", Item.Body, "with its notes")
		AssertEqual(46296.5, Item.DueDate, "due at noon")
		AssertTrue(Item.ReminderSet == true, "with a reminder")
	}
}
Test("LLM agent connectors: an Outlook task without a due time sets no reminder", _LACN_OutlookTasks)

_LACN_OutlookMails() {
	_LAG_RunConnectors(_LAG_FakeOutlook(), _Body)
	_Body(Fx) {
		_LACN_Run(Map("type", "mail", "body", "B"), "outlook")
		Item := Fx.Outlook.Items[1]
		AssertEqual(0, Item.Kind, "a mail")
		AssertEqual("B", Item.Body, "with its body")
		AssertFalse(Item.HasOwnProp("Subject"), "without a subject")
		AssertFalse(Item.HasOwnProp("To"), "to nobody yet")
		_LACN_Run(Map("type", "mail", "body", "B", "to", []), "outlook")
		AssertFalse(Fx.Outlook.Items[2].HasOwnProp("To"), "an empty list is nobody")
		_LACN_Run(Map("type", "mail", "body", "B", "to", ["a@b.fr"]), "outlook")
		AssertEqual("a@b.fr", Fx.Outlook.Items[3].To, "a single recipient")
		for Item in Fx.Outlook.Items
			AssertEqual("", _LVS_DeepEqual(["Display"], Item.Calls), "shown for review, never sent")
	}
}
Test("LLM agent connectors: an Outlook draft holds only the fields the action has", _LACN_OutlookMails)

_LACN_OutlookSilence() {
	Mail := Map("type", "mail", "body", "B")
	for Row in [["", 1], [_LAG_FakeOutlook(), 0]] {
		_LAG_RunConnectors(Row[1], _Body.Bind(Row[2]))
		_Body(Expected, Fx) {
			Lines := _LACN_Logged(() => LLM_AgentConnector_Execute(Mail, LLM_Agent_Config()))
			AssertEqual(Expected, _LPP_LinesWith(Lines, "INFO", "Outlook does not answer"),
				"the default handler is told in the log, only when it is used")
		}
	}
}
Test("LLM agent connectors: the log tells when Outlook does not answer", _LACN_OutlookSilence)





; ============================================
; ============================================
; ======= 3/ The private calendar file =======
; ============================================
; ============================================

; A calendar action whose file goes through the default handler.
_LACN_Event() {
	return Map("type", "calendar", "title", "T", "start", "2026-10-01T12:00", "end", "2026-10-01T18:00")
}

; A publisher that answers what it is given to answer.
_LACN_Answer(Answer, Image) {
	return Answer
}

_LACN_UnpublishedFile() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		global _LLM_AgentConnector_PublishFn
		for Answer in ["", 0, Map()] {
			_LLM_AgentConnector_PublishFn := _LACN_Answer.Bind(Answer)
			_LACN_Refuse(_LACN_Event(), "the private calendar file could not be published")
		}
		AssertEqual(0, Fx.Opened.Length, "no handler opens a file that is not there")
	}
}
Test("LLM agent connectors: a calendar file that was not published is never opened", _LACN_UnpublishedFile)

; The owner of private files, whose own tests check its access rules on Windows,
; replaced by a recorder: what it is asked to write, and where.
_LACN_PrivateFolder() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		global _LLM_AgentConnector_PublishFn, _LLM_AgentConnector_ParentFn
		SavedParent := _LLM_AgentConnector_ParentFn
		Asked := []
		try {
			_LLM_AgentConnector_PublishFn := 0
			_LLM_AgentConnector_ParentFn := () => "C:\private"
			_AAG_WithFn(FSWritePrivateRetained, Write, _Publish)
			AssertEqual(3, Asked.Length, "each event is written once, and nothing without an identity")
			for Request in Asked {
				AssertTrue(RegExMatch(Request["folder"], "^ergopti_agent_[0-9a-f]{32}\z") > 0,
					"a folder named by the 128 bits of an identity: " . Request["folder"])
				AssertEqual("invitation.ics", Request["file"], "one named file")
				AssertContains(Request["text"], "UID:abc123@ergopti", "which holds the event")
				AssertEqual("C:\written\" . A_Index, Fx.Opened[A_Index], "the written file is what opens")
			}
			AssertEqual("C:\private", Asked[1]["parent"], "in the parent asked for")
			AssertEqual(A_Temp, Asked[3]["parent"], "in the temporary folder by default")
			AssertTrue(Asked[1]["folder"] != Asked[2]["folder"], "two events never share a folder")
			AssertEqual(3, Fx.Opened.Length, "without an identity nothing is opened")
		} finally {
			_LLM_AgentConnector_ParentFn := SavedParent
		}
		Write(Self, Parent, Folder, File, Text) {
			Asked.Push(Map("parent", Parent, "folder", Folder, "file", File, "text", Text))
			return "C:\written\" . Asked.Length
		}
		_Publish() {
			_LACN_Run(_LACN_Event(), "ics")
			_LACN_Run(_LACN_Event(), "ics")
			_LLM_AgentConnector_ParentFn := 0
			_LACN_Run(_LACN_Event(), "ics")
			_AAG_WithFn(PLC_CreateGuid, (Self, Args*) => 1, () => _LACN_Refuse(_LACN_Event(),
				"the private calendar directory identity could not be allocated"))
		}
	}
}
Test("LLM agent connectors: a calendar file is published in a private folder of its own", _LACN_PrivateFolder)

_LACN_EntryIds() {
	Before := A_NowUTC
	Id := _LLM_AgentConnector_NewId()
	After := A_NowUTC
	AssertTrue(RegExMatch(Id["uid"], "^[0-9a-f]{16}@ergopti\z") > 0, "64 random bits: " . Id["uid"])
	AssertTrue(RegExMatch(Id["stamp"], "^\d{8}T\d{6}Z\z") > 0, "a UTC time: " . Id["stamp"])
	Stamp := StrReplace(StrReplace(Id["stamp"], "T"), "Z")
	AssertTrue(Integer(Stamp) >= Integer(Before) && Integer(Stamp) <= Integer(After), "the current one")
	AssertTrue(_LLM_AgentConnector_NewId()["uid"] != Id["uid"], "another entry gets another id")
	; The lowest and the highest draw stay 8 digits each
	_AAG_WithFn(Random, (Self, Low, High) => Low, () => AssertEqual("0000000000000000@ergopti",
		_LLM_AgentConnector_NewId()["uid"], "the lowest id"))
	_AAG_WithFn(Random, (Self, Low, High) => High, () => AssertEqual("ffffffffffffffff@ergopti",
		_LLM_AgentConnector_NewId()["uid"], "the highest id"))
}
Test("LLM agent connectors: an entry gets 64 random bits and the current UTC time", _LACN_EntryIds)





; ===================================
; ===================================
; ======= 4/ The user's tools =======
; ===================================
; ===================================

_LACN_ToolRefusals() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		_LACN_Refuse(Map("type", "dance"), "unknown action type dance")
		_LACN_Refuse(Map("type", "shortcut", "name", "Disparu"), "the tool is no longer in the tools folder")
		for Input in ['a"b', "100%", "a`rb", "a`nb"]
			_LACN_Refuse(Map("type", "shortcut", "name", "Mode focus", "input", Input),
				"a .cmd tool cannot receive a quote, a percent sign or a line break")
		Fx.Zone := 3
		_LACN_Refuse(Map("type", "shortcut", "name", "Envoyer la facture"),
			"the .ps1 tool came from the internet: unblock it in its file properties to run it")
		AssertEqual(0, Fx.Launched.Length, "no refused tool starts")
	}
}
Test("LLM agent connectors: a refused tool says why and never starts", _LACN_ToolRefusals)

_LACN_ToolArguments() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		global _LLM_AgentConnector_ListFn, _LLM_AgentConnector_Tools
		_LACN_Run(Map("type", "shortcut", "name", "Mode focus"), "tool")
		_LACN_Run(Map("type", "shortcut", "name", "Mode focus", "input", "a & b | c"), "tool")
		_LACN_Run(Map("type", "shortcut", "name", "Ouvrir le CRM", "input", '100% "sûr"'), "tool")
		_LLM_AgentConnector_Tools := ""
		_LLM_AgentConnector_ListFn := (Dir) => ["C:\t\Bruit.CMD", "C:\t\Son.PS1", "C:\t\Vue.AHK"]
		_LACN_Refuse(Map("type", "shortcut", "name", "Bruit", "input", "%PATH%"),
			"a .cmd tool cannot receive a quote, a percent sign or a line break")
		_LACN_Run(Map("type", "shortcut", "name", "Vue"), "tool")
		_LACN_Run(Map("type", "shortcut", "name", "Son"), "tool")
		AssertEqual("", _LVS_DeepEqual([["C:\t\Mode focus.cmd"], ["C:\t\Mode focus.cmd", "a & b | c"],
			[A_AhkPath, "C:\t\Ouvrir le CRM.ahk", '100% "sûr"'], [A_AhkPath, "C:\t\Vue.AHK"],
			[A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", "-NoProfile", "-ExecutionPolicy",
				"RemoteSigned", "-File", "C:\t\Son.PS1"]], Fx.Launched), "the exact command of each tool")
	}
}
Test("LLM agent connectors: a tool runs by its extension, whatever its case, with its input whole",
	_LACN_ToolArguments)
