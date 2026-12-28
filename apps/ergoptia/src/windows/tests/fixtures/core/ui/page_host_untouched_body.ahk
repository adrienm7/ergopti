; tests/fixtures/core/ui/page_host_untouched_body.ahk

; ==============================================================================
; MODULE: Host Of A Page, As Loaded
; DESCRIPTION:
; Uses the shared browser and the declared pages in the state their module loads
; in, which every other test replaces. The lines follow one another: each starts
; from what the one before left. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global _VendorDir := "V:", _SharedDir := "S:"
LoggerTrace(Owner, Text, Values*) => 0
LoggerDone(Owner, Text, Values*) => 0
LoggerDebug(Owner, Text, Values*) => 0
Story.Tidy := (Text) => RegExReplace(Text, "after \d+ ms", "after N ms")
DirCreate(Path) => 0
FSEnsureDirectoryStrict(Path) => 0
FileExist(Path) => "A"
FileRead(Path, Encoding) => '{"apps":{"page":{"width":700,"height":500}}}'
BootClockWallMs() => 0
BootClockCpuMs() => 0
class Pending {
	__New(Name) => (this.Name := Name)
	onSettled(Done, Failed) => (this.Done := Done, this.Failed := Failed)
	await(Delay) => Story.Ask("wait for " . this.Name, "E1", Delay)
}
class WebView2 {
	static CreateEnvironmentAsync(Given*) => (Story.Ask("boot", 1, Given[1] . "," . StrReplace(Given[2], A_Temp, "TEMP") . "," . Given[3] . "," . Given[4]), WebView2.Last := Pending("browser"))
	CallDevToolsProtocolMethodAsync(Name, Values) => Pending("tools")
	MoveFocus(Reason) => Story.Say("focus(" . Reason . ")")
}
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\ui\engine\webview\utils.ahk

Shared() => WebView_SharedEnvironment("L")
Refusal(Work) {
	try return "gave " . Work.Call()
	catch as Err
		return "refused " . Err.Message
}
Size(AppId) => (Answer := WebViewHost.AppGeometry(AppId), Answer.w . "x" . Answer.h)

; The first browser is refused, then too slow while another page asks for it, then given up.
Story.One("first browser, refused", Shared, Map("boot1", Error("no")))
Story.One("next browser, too slow", Shared, Map("wait for browser1", () => (Story.Say(Refusal(Shared)), [][1])))
WebView2.Last.Failed.Call("late")
; The warm-up boots it behind the first page, which then waits for the same one.
Story.One("browser of the warm-up", () => (Type(_WebView_BeginSharedEnvironment("L")) . " " . Shared()))
Story.One("forget documents", () => (WebView_ClearDocumentCache(WebView2()), "forgotten"))
Story.One("take focus", () => WebView_TakeFocus(WebView2()))
Story.One("size of a page", () => Size("page"))
ExitApp(0)
