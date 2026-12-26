; tests/unit/ai/ui_mutation/menu_support.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu fixtures
; DESCRIPTION:
; A scope that overrides a production function's Call for one test, records the
; log lines, and puts back every menu global and override afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Stub scope ==========
; ================================
; ================================

class _MNU_Scope {
	Stubbed := []
	Logs := []
	Calls := []
	Methods := []

	; Impl receives the production arguments, without the function object.
	Stub(Target, Impl) {
		Target.DefineProp("Call", {Call: (This, Args*) => Impl(Args*)})
		this.Stubbed.Push(Target)
	}

	; Impl also receives the function object first, which keeps by-ref parameters.
	StubRaw(Target, Impl) {
		Target.DefineProp("Call", {Call: Impl})
		this.Stubbed.Push(Target)
	}

	; A stub that records [Name, Args*] and returns Result.
	Record(Target, Name, Result := "") {
		this.Stub(Target, (Args*) => (this.Calls.Push([Name, Args*]), Result))
	}

	Names() {
		Out := ""
		for Call in this.Calls
			Out .= (Out == "" ? "" : ",") . Call[1]
		return Out
	}

	Level(Level) {
		Out := []
		for Line in this.Logs {
			if Line[1] == Level
				Out.Push(Line)
		}
		return Out
	}

	; Overrides one method of one object, such as the tray menu's Check.
	StubMethod(Target, Name, Impl) {
		Target.DefineProp(Name, {Call: (This, Args*) => Impl(Args*)})
		this.Methods.Push([Target, Name])
	}

	Restore() {
		while this.Stubbed.Length
			this.Stubbed.Pop().DeleteProp("Call")
		while this.Methods.Length {
			Item := this.Methods.Pop()
			Item[1].DeleteProp(Item[2])
		}
	}
}

; Runs Body(Scope) with the logger recorded and the menu globals restored.
_MNU_Run(Body) {
	global _LLM_Menu, _LLM_Menu_Handle, _LLM_Menu_InTray, _LLM_Menu_Defaults
	global _LLM_MenuBuildCoordinator, _LifecycleLatestTransition, ConfigurationFile, Features
	HadMenu := IsSet(_LLM_Menu), Menu_ := HadMenu ? _LLM_Menu : 0
	HadHandle := IsSet(_LLM_Menu_Handle), Handle := HadHandle ? _LLM_Menu_Handle : 0
	HadInTray := IsSet(_LLM_Menu_InTray), InTray := HadInTray ? _LLM_Menu_InTray : 0
	HadDefaults := IsSet(_LLM_Menu_Defaults), Defaults := HadDefaults ? _LLM_Menu_Defaults : 0
	HadCoord := IsSet(_LLM_MenuBuildCoordinator), Coord := HadCoord ? _LLM_MenuBuildCoordinator : 0
	HadTransition := IsSet(_LifecycleLatestTransition)
	Transition := HadTransition ? _LifecycleLatestTransition : 0
	HadPath := IsSet(ConfigurationFile), Path := HadPath ? ConfigurationFile : 0
	HadFeatures := IsSet(Features), Feat := HadFeatures ? Features : 0
	Suspended := A_IsSuspended, Critical_ := A_IsCritical
	Scope := _MNU_Scope()
	try {
		for Fn, Level in Map(LoggerInfo, "info", LoggerDebug, "debug", LoggerWarn, "warn", LoggerError, "error")
			Scope.Stub(Fn, _MNU_LogSink.Bind(Scope, Level))
		Body.Call(Scope)
	} finally {
		Scope.Restore()
		Critical(Critical_)
		Suspend(Suspended)
		_LLM_Menu := HadMenu ? Menu_ : unset
		_LLM_Menu_Handle := HadHandle ? Handle : unset
		_LLM_Menu_InTray := HadInTray ? InTray : unset
		_LLM_Menu_Defaults := HadDefaults ? Defaults : unset
		_LLM_MenuBuildCoordinator := HadCoord ? Coord : unset
		_LifecycleLatestTransition := HadTransition ? Transition : unset
		ConfigurationFile := HadPath ? Path : unset
		Features := HadFeatures ? Feat : unset
	}
}

_MNU_LogSink(Scope, Level, Args*) {
	Scope.Logs.Push([Level, Args*])
}

_MNU_Count(Target) {
	return DllCall("GetMenuItemCount", "ptr", Target.Handle, "int")
}
