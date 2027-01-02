; tests/fixtures/menu/tray_rebuild_body.ahk

; ==============================================================================
; MODULE: Tray Rebuild Child
; DESCRIPTION:
; Runs menu/ui/builder/rebuild.ahk in a process where the menus, the hotstring
; registry and the settings file are recorded doubles: the full root worker, the
; live hotstring pass, the retry rules and the state the module starts in.
; Writes one line per case to the file named on the command line.
;
; FEATURES & RATIONALE:
; 1. The first case meets the module as the boot does: the suite's own process
;    has already rebuilt the tray by then, so it cannot see that state.
; 2. A worker or a pass asked too often ends the process: an owner that never
;    lets go must fail at once, not hold the suite.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../_generated/config_keys.ahk
#Include ../../../menu/ui/builder/rebuild.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	; More calls than any case makes on purpose.
	static CALL_LIMIT => 60
	static calls := []
	static answers := Map()
}

; Records a call as "name argument argument" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	if Child.calls.Length > Child.CALL_LIMIT
		ExitApp(4)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

class MenuPopulation {
	Pending := Map("leaf", 1)
}

global _MenuPopulationBuilding := false, _MenuPopulationPublished := unset
global _LLM_Menu := unset, _LLM_Menu_Handle := unset
global HSE_RebuildInProgress := false, HSE_Suppressed := 0
global HotstringPrefixWatcherRebuildIndex := () => Called("index")
global Features := Map(), LOGGER_SEVERITY := Map("DEBUG", 1, "ERROR", 4), LOGGER_MIN_LEVEL := "ERROR"
global ConfigurationFile := "C:\Config\config.toml"

LoggerDebug(Area, Message, Args*) => Called("debug", Area, Format(Message, Args*))
LoggerInfo(Area, Message, Args*) => 1
LoggerStart(Area, Message, Args*) => Called("start", Area, Format(Message, Args*))
LoggerSuccess(Area, Message, Args*) => Called("success", Area, Format(Message, Args*))
LoggerWarn(Area, Message, Args*) => Called("warn", Area, Format(Message, Args*))
LoggerError(Area, Message, Args*) => Called("error", Area, Format(Message, Args*))
_LoggerRefreshFastFlags() => Called("flags")
ErrorNet_Describe(Err) => Err.Message
PerfCount(Name) => 1
TimingsGet(Section, Key) => Child.answers.Get("budget", 100000)
TrayMenuItemCount(MenuObj) => 7
_HS_InvalidatePersonalCache() => Called("personal-cache")
InitSubMenus() => Called("submenus")
initMenu(AuthorizeFn, GlobalsOnly, Prebuilt := unset) => Called("root", GlobalsOnly, IsSet(Prebuilt) ? "lent" : "own")
MenuDispatcher_BeginReplacement() => Called("begin")
MenuPopulation_Publish(Root) => Called("populate", TrayRows())
MenuDispatcher_PruneMenu(Root) => Called("prune", TrayRows())
RegisterMenuItem(MenuObj, Label, Callback) => MenuObj.Add(Label, Callback)
HotstringsCommonAdmissionRefusal(FeatureMap) => Child.answers.Get("refusal", "")
HSE_DeferredRegistrationCancel() => Called("cancel-deferred")
HSE_RegistryClear() => Called("clear")
RegisterAllHotstrings() => Called("register", HSE_RebuildInProgress ? "fenced" : "open", A_IsCritical ? "critical" : "free")
_PrefixInvalidateInputContext(Reason, Keep) => Called("input", Reason, Keep)
ConfigCommitUpdates(Path, Updates, Context, WriterFn, NotifyFn, PublishFn) {
	Answer := Called("commit", Context, Updates[1].Value, A_IsCritical ? "critical" : "free")
	if Answer
		PublishFn.Call()
	return Answer
}

Expect(Wanted, Got, What) {
	if Wanted !== Got
		throw Error(What . ": expected <" . Wanted . ">, got <" . Got . ">")
}

Calls() {
	Text := ""
	for Call in Child.calls
		Text .= (A_Index > 1 ? " | " : "") . Call
	return Text
}

TrayRows() => DllCall("GetMenuItemCount", "ptr", A_TrayMenu.Handle, "int")
RowState(Position) => DllCall("GetMenuState", "ptr", A_TrayMenu.Handle, "uint", Position, "uint", 0x400, "uint")

; What a call threw, as "type: message", or "nothing".
Thrown(Body) {
	try Body.Call()
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return "nothing"
}

Raise(Failure, *) {
	throw Failure
}

; A worker or a pass that records its call and answers Verdict.
Answering(Name, Verdict, *) {
	Called(Name)
	return Verdict
}

; The state of a published root nobody is rebuilding, whatever a case before left.
Settle(Requested := 1, Published := 1) {
	global
	_TrayMenuStage := false, _TrayRootActive := false, _TrayRootBootDetailsPending := false
	_TrayRootRequestedGeneration := Requested, _TrayRootPublishedGeneration := Published
	_TrayRootLatestAuthorizeFn := 0, _TrayRootLatestWorkerFn := 0, _TrayRootLatestCallerLlm := 0
	_TrayRootRetryGeneration := 0, _TrayRootAutomaticRetryCount := 0
	_HSLR_RequestedGeneration := 1, _HSLR_PublishedGeneration := 1, _HSLR_Active := false
	HSE_RebuildInProgress := false, HSE_Suppressed := 0
	_MenuPopulationBuilding := false, _MenuPopulationPublished := unset
	_LLM_Menu_Handle := unset
	HotstringPrefixWatcherRebuildIndex := () => Called("index")
	LOGGER_MIN_LEVEL := "ERROR"
	Child.calls := [], Child.answers := Map()
}

FULL_ROOT := "personal-cache | submenus | root 0 own"
LIVE_PASS := "start Menu Rebuilding hotstrings in-process (live toggle)… | cancel-deferred | clear"
	. " | register fenced free | input 0 0 | index | " . FULL_ROOT . " | success Menu Hotstrings rebuilt in-process."





; =============================
; =============================
; ======= 2/ Boot state =======
; =============================
; =============================

Case_AsLoaded() {
	Expect(3, _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT, "a failing root is retried three times")
	Expect(0, _TrayRootFirstPublicationPending(), "nothing is owed before a request")
	Expect(0, TrayMenu_RebuildForPauseState(), "a pause before the first root rebuilds nothing")
	Expect(true, _HSLR_IsDrained(), "no hotstring pass is owed")
	Expect(1, RebuildTrayMenu(0, (*) => 1), "the first request is served at once")
	Expect(0, _TrayRootFirstPublicationPending(), "and its root is the published one, with nothing left of the boot")
	Expect(true, RebuildHotstringsLive(), "the first live pass runs")
	Expect(LIVE_PASS, Calls(), "whole")
}

Case_BeforeItsGlobals() {
	global _TrayRootRequestedGeneration, _TrayRootPublishedGeneration
	_TrayRootRequestedGeneration := unset
	Expect(false, _TrayRootFirstPublicationPending(), "a watchdog tick before the request counter exists owes nothing")
	_TrayRootRequestedGeneration := 1, _TrayRootPublishedGeneration := unset
	Expect(false, _TrayRootFirstPublicationPending(), "nor before the publication counter does")
}





; ==============================
; ==============================
; ======= 3/ Full worker =======
; ==============================
; ==============================

Case_FullRootOwnsItsPopulation() {
	global _TrayRootBootDetailsPending, _MenuPopulationPublished
	Seen := []
	Child.answers["submenus"] := (*) => Seen.Push(_MenuPopulationBuilding)
	Child.answers["root"] := Publish
	Publish(*) {
		global _MenuPopulationPublished := _MenuPopulationBuilding
		return 1
	}
	_TrayRootBootDetailsPending := true
	Expect(1, RebuildTrayMenu(), "the full root is published")
	Expect(FULL_ROOT, Calls(), "from a fresh personal list, then the submenus, then the root")
	Expect("MenuPopulation", Type(Seen[1]), "its leaves have a build owner while they are staged")
	Expect(true, Seen[1] == _MenuPopulationPublished, "the same one until the publication")
	Expect(1, _MenuPopulationPublished.Pending.Count, "a published owner keeps the leaves it has to fill")
	Expect(0, _MenuPopulationBuilding, "no build owner is left")
	Expect(false, _TrayRootBootDetailsPending, "the boot owes nothing more")
}

; A root that is not published leaves the boot's details owed and forgets its leaves.
Case_FullRootRefused() {
	global _TrayRootBootDetailsPending, _MenuPopulationPublished
	for Answer in [0, "1", 2] {
		Settle(), _TrayRootBootDetailsPending := true
		Older := MenuPopulation()
		if A_Index > 1
			_MenuPopulationPublished := Older
		Owner := 0
		Child.answers["submenus"] := (*) => Owner := _MenuPopulationBuilding
		Child.answers["root"] := Answer
		Expect(false, RebuildTrayMenu(), "answer " . A_Index . " publishes nothing")
		Expect(true, _TrayRootBootDetailsPending, "answer " . A_Index . " leaves the details owed")
		Expect(0, Owner.Pending.Count, "answer " . A_Index . " fills no abandoned leaf")
		Expect(1, Older.Pending.Count, "answer " . A_Index . " leaves the live root's leaves alone")
		Expect(0, _MenuPopulationBuilding, "answer " . A_Index . " leaves no build owner")
	}
}

Case_OneBuildOwner() {
	global _MenuPopulationBuilding := MenuPopulation()
	Expect("Error: Native menu population already has a build owner", Thrown(() => _TrayRootBuildOnce(0)),
		"a second build says why it stops")
	Expect("personal-cache", Calls(), "before it stages anything")
	Expect(1, _MenuPopulationBuilding.Pending.Count, "and leaves the first one its leaves")
}

Case_LentAiMenu() {
	global _LLM_Menu_Handle
	Lent := Menu(), Newer := Menu()
	_LLM_Menu_Handle := Lent
	Expect(1, RebuildTrayMenu(0, 0, true, false, Lent), "the root is published")
	Expect("personal-cache | submenus | root 0 lent", Calls(), "a live AI menu lent by the request is attached")
	Replaced := "personal-cache | submenus | debug Menu Full tray root: the AI submenu lent by its request was replaced;"
		. " staging the current one. | root 0 own"
	Settle(), _LLM_Menu_Handle := Newer
	RebuildTrayMenu(0, 0, true, false, Lent)
	Expect(Replaced, Calls(), "one a newer AI menu replaced is not")
	Settle()
	RebuildTrayMenu(0, 0, true, false, Lent)
	Expect(Replaced, Calls(), "nor one whose AI menu is gone")
	Settle(), _LLM_Menu_Handle := 0
	RebuildTrayMenu()
	Expect(FULL_ROOT, Calls(), "nothing lent, nothing attached and nothing said")
}





; ==============================
; ==============================
; ======= 4/ Root owner ========
; ==============================
; ==============================

Case_InvalidVerdicts() {
	for Verdict in ["x", "0", 2] {
		Settle()
		Expect(false, RebuildTrayMenu(0, Answering.Bind("worker", Verdict)), "verdict " . A_Index . " publishes nothing")
		Expect("worker | error Menu Tray-root reconstruction failed and remains pending: worker returned an invalid publication verdict",
			Calls(), "verdict " . A_Index . " is reported once")
		Expect(0, _TrayRootAutomaticRetryCount, "a request of the user is no automatic retry")
		Expect(false, _TrayRootActive, "verdict " . A_Index . " releases the owner")
	}
	Settle()
	Expect(false, RebuildTrayMenu(0, Answering.Bind("worker", 0)), "a plain refusal publishes nothing")
	Expect("worker", Calls(), "and is no error")
	Expect("2 1", _TrayRootRequestedGeneration . " " . _TrayRootPublishedGeneration, "its request stays owed")
}

Case_BusyOwner() {
	global _TrayRootActive := true
	Narrow := (*) => 1
	Expect(true, RebuildTrayMenu(0, Narrow), "a request behind a busy owner is accepted")
	Expect(true, _TrayRootLatestWorkerFn == Narrow, "and keeps its own worker, unless it asks for the full one")
	Expect(false, _TrayRootRequestAndTryAcquire(0, Narrow), "the owner is not taken")
	Expect(true, _TrayRootLatestWorkerFn == Narrow, "nor is a direct request widened")
	Expect("", Calls(), "nothing is built twice")
	Expect(true, _TrayRootServiceRetained(), "a watchdog tick leaves a busy owner alone")
	Expect("3 1", _TrayRootRequestedGeneration . " " . _TrayRootPublishedGeneration, "what is owed stays owed")
}

Case_RetainedRoot() {
	global _TrayRootLatestWorkerFn, _TrayRootLatestAuthorizeFn, _TrayRootActive
	Settle(2, 1)
	_TrayRootLatestWorkerFn := Nested
	Queued := ""
	Nested(Ticket) {
		Called("worker")
		if Queued == ""
			Queued := RebuildTrayMenu(0, Nested, "queued")
		return Ticket.Call()
	}
	Expect(true, _TrayRootServiceRetained(), "the watchdog builds the root still owed")
	Expect("queued", Queued, "a request during that build waits for its owner")
	Expect("worker | worker", Calls(), "which serves it next")
	Settle(2, 1)
	_TrayRootLatestWorkerFn := (*) => Called("worker"), _TrayRootLatestAuthorizeFn := () => 1
	Expect(false, _TrayRootServiceRetained(), "a root with a caller's ticket is left to that caller")
	Expect("", Calls(), "without a build")
	Ticket := () => 1
	_TrayRootLatestAuthorizeFn := Ticket
	Expect(true, _TrayRootAcquireRetained(&Target, &Authorize, &Worker), "a root still owed has a taker")
	Expect(true, Target == 2 && Authorize == Ticket && Worker == _TrayRootLatestWorkerFn && _TrayRootActive,
		"who is told what to build")
}

Case_CallerTicket() {
	Expect(false, RebuildTrayMenu(() => 0, (Ticket) => Ticket.Call()), "a caller that no longer wants its root refuses it")
	Expect(1, _TrayRootPublishedGeneration, "and nothing is published")
	Expect(1, RebuildTrayMenu(() => 1, (Ticket) => Ticket.Call()), "one that still does has it")
}

; The verdicts the owner's steps answer, and the generations they move.
Case_OwnerSteps() {
	global _TrayRootActive
	Settle(1, 0), _TrayRootActive := true
	Expect(false, _TrayRootRelease(), "an owner with a root still owed stays")
	Expect("0 1", _TrayRootPublishedGeneration . " " . _TrayRootActive, "and acknowledges nothing by itself")
	Expect(true, _TrayRootRelease(1), "the first generation is acknowledged")
	Expect("1 0", _TrayRootPublishedGeneration . " " . _TrayRootActive, "and its owner let go")
	Settle(3, 1), _TrayRootActive := true
	Expect(false, _TrayRootTryReleaseFailed(2), "a newer request keeps a failed owner")
	Expect(true, _TrayRootTryReleaseFailed(3), "none does not")
	Expect(true, _TrayRootRetireFatal(3), "a fatal root is retired")
	Expect(1, _TrayRootFinishOrdinaryFailure(3, false), "a failure of the newest request is final")
	Expect(true, _TrayRootClaimLatest(&Target, &Authorize, &Worker, &Epoch), "the newest request is claimed")
	Expect(true, _TrayRootReportTerminalFailure(3, "why", (Args*) => 1), "a report is made through its port")
	Expect(true, _TrayRootReportTerminalFailure(3, "why"), "or in the log")
	Expect(true, _TrayRootOnSuspendEnter(), "a pause is noted")
}

Case_RebuildIsTimed() {
	Before := PhaseStats().Figures("menu.rebuild")
	Child.answers["budget"] := 1
	RebuildTrayMenu(0, (*) => (Sleep(30), 1))
	After := PhaseStats().Figures("menu.rebuild")
	Expect((Before ? Before.N : 0) + 1, After ? After.N : 0, "each rebuild is one timed phase")
	Expect("warn Menu Over budget: menu.rebuild took ", SubStr(Calls(), 1, 41), "a slow one is reported as the menu's")
}





; ================================
; ================================
; ======= 5/ Publication =========
; ================================
; ================================

Case_Publication() {
	A_TrayMenu.Delete()
	A_TrayMenu.Add("Retired", (*) => 0)
	TrayMenuStage_Begin()
	TrayMenuStage_AddAction("First", (*) => 0)
	TrayMenuStage_Add()
	TrayMenuStage_Add("Parent", Menu())
	TrayMenuStage_Check("First")
	TrayMenuStage_Disable("Parent")
	Expect(1, TrayRows(), "a stage changes nothing yet")
	Expect(true, TrayMenuStage_Publish(), "it is published")
	Expect("begin | populate 3 | prune 3", Calls(),
		"old clicks are retired first, then the new tree is filled and the dispatcher pruned from it")
	; Windows grays a separator (0x803) where Wine does not (0x800): only its kind is judged.
	Expect("8 800 13", Format("{:x} {:x} {:x}", RowState(0) & 0x80B, RowState(1) & 0x808, RowState(2) & 0x1B),
		"with its ticked row, its separator and its grayed submenu")
	A_TrayMenu.Delete()
	TrayMenuStage_Add()
	Expect(0x800, RowState(0) & 0x800, "outside a stage an empty row is a separator")
	A_TrayMenu.Delete()
}





; ====================================
; ====================================
; ======= 6/ Live hotstrings =========
; ====================================
; ====================================

Case_LivePass() {
	global HSE_Suppressed, HotstringPrefixWatcherRebuildIndex
	Expect(true, RebuildHotstringsLive(), "a live pass succeeds")
	Expect(LIVE_PASS, Calls(), "each step runs once, in order")
	Expect("0 0", _HSLR_Active . " " . HSE_RebuildInProgress, "the owner and its fence are released")
	Settle(), HSE_Suppressed := 1, HotstringPrefixWatcherRebuildIndex := unset
	Expect(true, RebuildHotstringsLive(), "so does one during an expansion, without the preview")
	Expect(StrReplace(LIVE_PASS, " | input 0 0 | index"), Calls(), "the expansion keeps its buffer")
}

Case_LiveRefusalAndFailure() {
	Child.answers["refusal"] := "not yet"
	Expect(false, RebuildHotstringsLive(), "a refused pass is no success")
	Expect("error Menu not yet", Calls(), "it says why and clears nothing")
	Settle()
	Child.answers["register"] := (*) => Raise(Error("broken file"))
	Expect("Error: broken file", Thrown(RebuildHotstringsLive), "a failed pass reaches its caller")
	Expect("start Menu Rebuilding hotstrings in-process (live toggle)… | cancel-deferred | clear | register fenced free"
		. " | error Menu Hotstring live rebuild failed: broken file", Calls(), "and the log")
	Expect("0 0", _HSLR_Active . " " . HSE_RebuildInProgress, "the owner and its fence are released")
}

; A pass that asks for another one the first time, then answers Verdict.
AskingOnce(Name, Verdict, *) {
	Called(Name)
	if Child.calls.Length == 1
		Expect(true, RebuildHotstringsLive(), "a request during a pass is accepted")
	return HasMethod(Verdict, "Call") && Child.calls.Length == 1 ? Verdict.Call() : 1
}

Case_LiveVerdicts() {
	for Verdict in [0, "1", 2] {
		Settle()
		Expect(false, RebuildHotstringsLive(Answering.Bind("pass", Verdict)), "verdict " . A_Index . " is no success")
		Expect("pass", Calls(), "verdict " . A_Index . " is not tried again")
		Expect("0 0", _HSLR_Active . " " . HSE_RebuildInProgress, "verdict " . A_Index . " releases the owner")
	}
	Settle()
	Expect("Error: broken", Thrown(() => RebuildHotstringsLive((*) => Called("pass") ? Raise(Error("broken")) : 0)),
		"a pass that throws reaches its caller")
	Expect("pass", Calls(), "after one try")
}

Case_LiveRequestDuringAPass() {
	for Verdict in [1, () => 0, () => Raise(Error("broken"))] {
		Settle()
		Expect(true, RebuildHotstringsLive(AskingOnce.Bind("pass", Verdict), (*) => Called("idle"), (*) => Called("released")),
			"pass " . A_Index . " serves the newer request")
		Expect("pass | pass | idle | released", Calls(), "pass " . A_Index . " runs once more, then lets go once")
		Expect("3 3", _HSLR_RequestedGeneration . " " . _HSLR_PublishedGeneration, "pass " . A_Index . " serves both")
	}
}

; Requests another pass at the last look before the owner lets go, which then fails or not.
LateRequest(Fails, Look) {
	Idle := 0
	LastLook(*) {
		Idle += 1
		Called("idle")
		if Idle > 1
			return
		RebuildHotstringsLive()
		if Fails
			throw Error("broken")
	}
	Settle()
	Expect(true, RebuildHotstringsLive((*) => Called("pass"), LastLook), "look " . Look . " serves the late request")
	Expect("pass | idle | pass | idle", Calls(), "look " . Look . " runs one more pass")
}

Case_LiveRequestAtTheLastLook() {
	for Fails in [false, true]
		LateRequest(Fails, A_Index)
	Settle()
	Expect("Error: broken", Thrown(() => RebuildHotstringsLive((*) => Called("pass"), (*) => Raise(Error("broken")))),
		"a failure there without a request reaches the caller")
	Expect("pass", Calls(), "after one pass")
	Expect("0 0", _HSLR_Active . " " . HSE_RebuildInProgress, "and releases the owner")
}





; ============================
; ============================
; ======= 7/ Log level =======
; ============================
; ============================

Case_LogLevel() {
	Expect(true, LoggerSetLevel("DEBUG"), "a level is set")
	Expect("commit the runtime log level DEBUG free | flags | " . FULL_ROOT, Calls(),
		"it is stored, applied, then shown in the rebuilt tray")
	Expect("DEBUG", LOGGER_MIN_LEVEL, "and is the live one")
	Settle()
	Previous := Critical(20)
	try {
		Expect(true, LoggerSetLevel("DEBUG", , , () => Called("shown")), "so is one set by an uninterruptible caller")
		Expect("commit the runtime log level DEBUG free | flags | shown", Calls(), "whose file is written interruptibly")
		Expect(20, A_IsCritical, "and who stays as it was")
	} finally Critical(Previous)
	Settle()
	Child.answers["commit"] := false
	Expect(false, LoggerSetLevel("DEBUG"), "a level the file refuses is not set")
	Expect("commit the runtime log level DEBUG free | error Menu Log level DEBUG was refused because config.toml could not"
		. " accept the transaction; the live level was left unchanged.", Calls(), "and the log says so")
	Expect("ERROR", LOGGER_MIN_LEVEL, "the live level stays")
}





; ======================
; ======================
; ======= 8/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_AsLoaded, Case_BeforeItsGlobals, Case_FullRootOwnsItsPopulation, Case_FullRootRefused,
		Case_OneBuildOwner, Case_LentAiMenu, Case_InvalidVerdicts, Case_BusyOwner, Case_RetainedRoot,
		Case_CallerTicket, Case_OwnerSteps, Case_RebuildIsTimed, Case_Publication, Case_LivePass,
		Case_LiveRefusalAndFailure, Case_LiveVerdicts, Case_LiveRequestDuringAPass,
		Case_LiveRequestAtTheLastLook, Case_LogLevel] {
		if A_Index > 1
			Settle()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
Child_Main()
ExitApp(0)
