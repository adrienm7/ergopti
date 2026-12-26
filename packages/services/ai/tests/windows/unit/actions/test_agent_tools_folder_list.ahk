; tests/unit/ai/actions/test_agent_tools_folder_list.ahk

; ==============================================================================
; MODULE: AI Agent Tools Folder (Windows)
; DESCRIPTION:
; Which files of the user's tools folder become tools, under which name and in
; which order, what a failing folder leaves, and how long the list is reused.
; The folder is the fake one of test_agent_connectors.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Which files =======
; ==============================
; ==============================

; Reads a folder holding Files, afresh, keeping at most Limit tools.
_LAFL_Read(Files, Limit := 40) {
	global _LLM_AgentConnector_ListFn
	_LLM_AgentConnector_ListFn := (Dir) => Files
	return LLM_AgentConnector_Tools(Map("max_tools", Limit), true, 1000)
}

_LAFL_Files() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		Tools := _LAFL_Read(["C:\t\b.PS1", "C:\t\.ps1", "C:\t\readme.txt", "C:\t\a.cmd", "C:\t\a.ps1", "C:\t\ps1",
			"C:\t\c.x.ahk"])
		AssertEqual("", _LVS_DeepEqual(["a", "b", "c.x"], Tools["names"]),
			"tools only, once per name, sorted, a file without a name left out")
		AssertEqual("", _LVS_DeepEqual(Map("a", "C:\t\a.cmd", "b", "C:\t\b.PS1", "c.x", "C:\t\c.x.ahk"),
			Tools["paths"]), "each name keeps the first file that has it")
		AssertEqual(1000, Tools["tick"], "read at the given time")
		Tools := _LAFL_Read(["C:\t\c.cmd", "C:\t\a.cmd", "C:\t\b.cmd"], 2)
		AssertEqual("", _LVS_DeepEqual(["a", "b"], Tools["names"]), "the first names, up to the limit")
		AssertEqual(2, Tools["paths"].Count, "a tool past the limit cannot run")
		Tools := _LAFL_Read([])
		AssertEqual(0, Tools["names"].Length, "an empty folder has no tool")
		AssertEqual(0, Tools["paths"].Count, "and nothing to run")
	}
}
Test("LLM agent tools: the scripts of the folder, one per name, sorted and capped", _LAFL_Files)

_LAFL_Unreadable() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		global _LLM_AgentConnector_ListFn
		_LAFL_Read(["C:\t\old.cmd"])
		Refuse(Dir) {
			throw OSError(5)
		}
		_LLM_AgentConnector_ListFn := Refuse
		Lines := _LACN_Logged(() => LLM_AgentConnector_Tools(LLM_Agent_Config(), true))
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "the tools folder could not be read"), "the failure is logged")
		AssertEqual(0, LLM_AgentConnector_ToolNames(LLM_Agent_Config()).Length, "a folder nobody can read has no tool")
	}
}
Test("LLM agent tools: a folder that cannot be read offers nothing", _LAFL_Unreadable)

_LAFL_Folder() {
	global _ConfigDir
	Saved := _ConfigDir
	try {
		for Dir in ["C:\cfg", "C:\cfg\", "C:\cfg/", "C:\cfg\/"] {
			_ConfigDir := Dir
			AssertEqual("C:\cfg\agent_tools", LLM_AgentConnector_ToolsDir(), Dir)
		}
	} finally {
		_ConfigDir := Saved
	}
}
Test("LLM agent tools: the folder is agent_tools in the configuration folder", _LAFL_Folder)





; ====================================
; ====================================
; ======= 2/ How long it lasts =======
; ====================================
; ====================================

_LAFL_Lifetime() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		global _LLM_AgentConnector_Tools
		Config := LLM_Agent_Config()
		First := LLM_AgentConnector_Tools(Config, false, 5)
		AssertEqual(1, Fx.Dirs.Length, "the first use reads the folder")
		AssertEqual(ObjPtr(First), ObjPtr(LLM_AgentConnector_Tools(Config, false, 0)),
			"a caller whose clock is older, down to 0, takes the newer list")
		AssertEqual(ObjPtr(First), ObjPtr(LLM_AgentConnector_Tools(Config, false, 5)), "as does the same instant")
		AssertEqual(ObjPtr(First), ObjPtr(LLM_AgentConnector_Tools(Config, false, 600004)),
			"ten minutes less a millisecond later it is reused")
		AssertEqual(1, Fx.Dirs.Length, "without reading the folder")
		Second := LLM_AgentConnector_Tools(Config, false, 600005)
		AssertTrue(ObjPtr(First) != ObjPtr(Second), "after ten minutes it is read again")
		AssertEqual(2, Fx.Dirs.Length, "once")
		for Clock in [-1, "600006"] {
			Refused := false
			try LLM_AgentConnector_Tools(Config, false, Clock)
			catch ValueError
				Refused := true
			AssertTrue(Refused, "a clock that is no tick is refused: " . Clock)
		}
		Names := LLM_AgentConnector_ToolNames(Config)
		Names.Push("intrus")
		AssertEqual(3, LLM_AgentConnector_ToolNames(Config).Length, "a caller's list is its own")
	}
}
Test("LLM agent tools: the list is reused for ten minutes", _LAFL_Lifetime)
