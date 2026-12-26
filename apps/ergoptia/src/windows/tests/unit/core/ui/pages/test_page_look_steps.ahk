; tests/unit/core/ui/pages/test_page_look_steps.ahk

; ==============================================================================
; MODULE: How the Pages and the Bubble Look
; DESCRIPTION:
; The size of a text measured with borrowed Windows objects, the light and dark dress of
; the page windows, the browser component they need, the doors of the prediction bubble,
; the folders of the driver and the reads that own a file (page_look_body.ahk). A line is
; what is given, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class lookPiece {
	static Theme := "registry(HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize,AppsUseLightTheme)"
	static Client := "\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5},pv)"
	static TitleBar := "DwmSetWindowAttribute(ptr,5,uint,20,ptr,"
	static LightButton := "SetWindowTheme(ptr,hButton,ptr,0,ptr,0,int)"
	static DarkButton := "SetWindowTheme(ptr,hButton,ptr,DarkMode_Explorer,ptr,0,int)"
	static LightVariable := "environment(WEBVIEW2_DEFAULT_BACKGROUND_COLOR=0xFFffffff)"
	static Plain := "UInt,0,UInt,0,UInt,0,UInt,1,UInt,0,UInt,0,UInt,0,UInt,0,WStr,painted F,Ptr)"
	static Loader := "exists(V:\64bit\WebView2Loader.dll)"
	static TooOld := "the WebView2 Runtime is below 87.0.664.8"
	static Bound := "An exact reader handle can only be bound once."
}

; A text measured, its objects given back.
_look_Measured() {
	P := lookPiece
	return ["screen", "screen | GetDC(Ptr,0,Ptr)",
		"screen without GetDC1", "0 |",
		"screen without GetDC1 raising", "raised Error no GetDC1 |",
		"screen given back", "1 | ReleaseDC(Ptr,0,Ptr,d,Int)",
		"screen given back without ReleaseDC1", "0 |",
		"screen given back without ReleaseDC1 raising", "raised Error no ReleaseDC1 |",
		"scale", "96 | GetDeviceCaps(Ptr,d,Int,90,Int)",
		"scale without GetDeviceCaps1", "0 |",
		"scale without GetDeviceCaps1 raising", "raised Error no GetDeviceCaps1 |",
		"font", "font | CreateFontW(Int,-13,Int,0,Int,0,Int,0,Int,400," . P.Plain,
		"font without CreateFontW1", "0 |",
		"font without CreateFontW1 raising", "raised Error no CreateFontW1 |",
		"font bold", "font | CreateFontW(Int,-13,Int,0,Int,0,Int,0,Int,700," . P.Plain,
		"font deleted", "1 | DeleteObject(Ptr,f,Int)",
		"font deleted without DeleteObject1", "0 |",
		"font deleted without DeleteObject1 raising", "raised Error no DeleteObject1 |",
		"font chosen", "old | SelectObject(Ptr,d,Ptr,f,Ptr)",
		"font chosen without SelectObject1", "0 |",
		"font chosen without SelectObject1 raising", "raised Error no SelectObject1 |",
		"text", "1 39x18 | DrawTextW(Ptr,d,WStr,abc,Int,3,Ptr,<16 0>,UInt,3104,Int)",
		"text without DrawTextW1", "0 0x0 |",
		"text without DrawTextW1 raising", "raised Error no DrawTextW1 |",
		"text of nothing", "1 39x18 | DrawTextW(Ptr,d,WStr,,Int,0,Ptr,<16 0>,UInt,3104,Int)",
		"receipt", "{font_selected=0 old_font=0 screen_dc=0 uncached_font=0} |",
		"let go", "1 {font_selected=0 old_font=o screen_dc=0 uncached_font=0} | SelectObject(Ptr,d,Ptr,o,Ptr) ReleaseDC(Ptr,0,Ptr,d,Int) DeleteObject(Ptr,f,Int)",
		"let go without SelectObject1", "1 {font_selected=0 old_font=o screen_dc=0 uncached_font=0} | ReleaseDC(Ptr,0,Ptr,d,Int) DeleteObject(Ptr,f,Int)",
		"let go without ReleaseDC1", "0 {font_selected=0 old_font=o screen_dc=d uncached_font=0} | DeleteObject(Ptr,f,Int)",
		"let go without DeleteObject1", "0 {font_selected=0 old_font=o screen_dc=0 uncached_font=f} |",
		"let go without SelectObject1 raising", "0 {font_selected=1 old_font=o screen_dc=d uncached_font=f} |",
		"let go without ReleaseDC1 raising", "0 {font_selected=0 old_font=o screen_dc=d uncached_font=f} |",
		"let go without DeleteObject1 raising", "0 {font_selected=0 old_font=o screen_dc=0 uncached_font=f} |",
		"let go without SelectObject1 answering Integer -1", "1 {font_selected=0 old_font=o screen_dc=0 uncached_font=0} | ReleaseDC(Ptr,0,Ptr,d,Int) DeleteObject(Ptr,f,Int)",
		"let go without ReleaseDC1 answering Integer -1", "1 {font_selected=0 old_font=o screen_dc=0 uncached_font=0} | DeleteObject(Ptr,f,Int)",
		"let go without DeleteObject1 answering Integer -1", "1 {font_selected=0 old_font=o screen_dc=0 uncached_font=0} |",
		"let go of nothing", "1 |",
		"let go of a bare receipt", "1 {} |",
		"let go of a font alone", "1 {uncached_font=0} | DeleteObject(Ptr,f,Int)",
		"let go of a font alone without DeleteObject1", "0 {uncached_font=f} |",
		"let go of a font alone without DeleteObject1 raising", "0 {uncached_font=f} |",
		"let go of a screen alone", "1 {font_selected=0 screen_dc=0} | ReleaseDC(Ptr,0,Ptr,d,Int)",
		"let go of a screen alone without ReleaseDC1", "0 {screen_dc=d} |",
		"let go of a screen alone without ReleaseDC1 raising", "0 {screen_dc=d} |",
		"settle", "1 | SelectObject(Ptr,d,Ptr,o,Ptr)! ReleaseDC(Ptr,0,Ptr,d,Int)! DeleteObject(Ptr,f,Int)!",
		"settle without SelectObject1", "1 | ReleaseDC(Ptr,0,Ptr,d,Int)! DeleteObject(Ptr,f,Int)!",
		"settle without ReleaseDC1", "0 owes 1 | DeleteObject(Ptr,f,Int)!",
		"settle without DeleteObject1", "0 owes 1 |",
		"settle without SelectObject1 raising", "0 owes 1 |",
		"settle without ReleaseDC1 raising", "0 owes 1 |",
		"settle without DeleteObject1 raising", "0 owes 1 |",
		"settle nothing", "1 |",
		"debts", "1 | ReleaseDC(Ptr,0,Ptr,d1,Int)! ReleaseDC(Ptr,0,Ptr,d2,Int)!",
		"debts without ReleaseDC1", "0 owes 1 | ReleaseDC(Ptr,0,Ptr,d2,Int)!",
		"debts without ReleaseDC2", "0 owes 1 |",
		"debts without ReleaseDC1 raising", "0 owes 1 | ReleaseDC(Ptr,0,Ptr,d2,Int)!",
		"debts without ReleaseDC2 raising", "0 owes 1 |",
		"no debt", "1 |",
		"cached font", "font {-13|regular|F=font} | CreateFontW(Int,-13,Int,0,Int,0,Int,0,Int,400," . P.Plain . "!",
		"cached font without CreateFontW1", "0 {} |",
		"cached font without CreateFontW1 raising", "raised Error no CreateFontW1 |",
		"cached font bold", "font {-13|bold|F=font} | CreateFontW(Int,-13,Int,0,Int,0,Int,0,Int,700," . P.Plain . "!",
		"cached font there", "kept {-13|regular|F=kept} |",
		"cached font there bold", "kept {-13|bold|F=kept} |",
		"cached font there of another kind", "font {-13|bold|F=kept -13|regular|F=font} | CreateFontW(Int,-13,Int,0,Int,0,Int,0,Int,400," . P.Plain . "!",
		"cached font without cache", "raised TypeError Tooltip measurement font cache must be a Map |"]
}

; The dress of the page windows.
_look_Dressed() {
	P := lookPiece
	return ["apps are dark", "1 | " . P.Theme,
		"apps are light", "0 | " . P.Theme,
		"apps, asked otherwise", "1 | mine(HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize,AppsUseLightTheme,1)",
		"dress", "1 | " . P.Theme . " back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without registry1", "1 | back(5=0x1c1e21) ink(Text,ceff2f6) " . P.DarkButton . " " . P.TitleBar . "<4 1>,uint,4,int)",
		"dress without back1", "1 | ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without ink1", "1 | " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without SetWindowTheme1", "1 | " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without DwmSetWindowAttribute1", "1 |",
		"dress without registry1 raising", "raised Error no registry1 |",
		"dress without back1 raising", "raised Error no back1 |",
		"dress without ink1 raising", "raised Error no ink1 |",
		"dress without SetWindowTheme1 raising", "raised Error no SetWindowTheme1 |",
		"dress without DwmSetWindowAttribute1 raising", "raised Error no DwmSetWindowAttribute1 |",
		"dress without registry1 answering Integer 5", "1 | back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without back1 answering Integer 5", "1 | ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without ink1 answering Integer 5", "1 | " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without SetWindowTheme1 answering Integer 5", "1 | W<Windows refused a button's appearance (0x00000005).> " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without DwmSetWindowAttribute1 answering Integer 5", "1 | W<Windows refused the title bar's appearance (0x00000005).>",
		"dress without registry1 answering Integer -1", "1 | back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without back1 answering Integer -1", "1 | ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without ink1 answering Integer -1", "1 | " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without SetWindowTheme1 answering Integer -1", "1 | W<Windows refused a button's appearance (0xFFFFFFFF).> " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress without DwmSetWindowAttribute1 answering Integer -1", "1 | W<Windows refused the title bar's appearance (0xFFFFFFFF).>",
		"dress dark", "1 | back(5=0x1c1e21) ink(Text,ceff2f6) " . P.DarkButton . " " . P.TitleBar . "<4 1>,uint,4,int)",
		"dress in the dark", "1 | " . P.Theme . " back(5=0x1c1e21) ink(Text,ceff2f6) " . P.DarkButton . " " . P.TitleBar . "<4 1>,uint,4,int)",
		"dress an older Windows", "1 | " . P.Theme . " back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton,
		"dress this very Windows", "1 | " . P.Theme . " back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"watch", "watched | " . P.Theme . " " . P.LightVariable . " listen(26,_WebView_OnSettingChange,) I<The page windows follow the system's appearance.>",
		"watch without registry1", "watched | environment(WEBVIEW2_DEFAULT_BACKGROUND_COLOR=0xFF1c1e21) listen(26,_WebView_OnSettingChange,) I<The page windows follow the system's appearance.>",
		"watch without environment1", "watched | listen(26,_WebView_OnSettingChange,) I<The page windows follow the system's appearance.>",
		"watch without listen1", "watched | I<The page windows follow the system's appearance.>",
		"watch without registry1 raising", "raised Error no registry1 |",
		"watch without environment1 raising", "raised Error no environment1 |",
		"watch without listen1 raising", "raised Error no listen1 |",
		"watch no more", "told | listen(26,_WebView_OnSettingChange,0)",
		"watch no more without listen1", "told |",
		"watch no more without listen1 raising", "raised Error no listen1 |",
		"dress again", "1 1 | " . P.Theme . " " . P.LightVariable . " window of(5) window of(6) back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int)",
		"dress again dark", "1 1 | environment(WEBVIEW2_DEFAULT_BACKGROUND_COLOR=0xFF1c1e21) window of(5) window of(6) back(5=0x1c1e21) ink(Text,ceff2f6) " . P.DarkButton . " " . P.TitleBar . "<4 1>,uint,4,int)",
		"dress none again", "0 | " . P.Theme . " " . P.LightVariable,
		"changed", "- | timer(_WebView_FollowSystemChange,-1)",
		"changed without timer1", "- |",
		"changed without timer1 raising", "raised Error no timer1 |",
		"changed otherwise", "- |",
		"changed by nothing", "- |",
		"changed, then followed", "- | " . P.Theme . " " . P.LightVariable . " window of(5) back(5=0xffffff) ink(Text,c1b2025) " . P.LightButton . " " . P.TitleBar . "<4 0>,uint,4,int) I<The appearance changed: 1 page window(s) follow it.>",
		"changed, followed badly", "- | " . P.Theme . " " . P.LightVariable . " E<The page windows could not follow the appearance: no variable.>"]
}

; The browser component.
_look_Browser() {
	P := lookPiece
	return ["browser version", "88.0 | registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " registry(HKLM\SOFTWARE" . P.Client . " registry(HKCU\Software" . P.Client,
		"browser version without registry1", "0 |",
		"browser version without registry2", "0 |",
		"browser version without registry3", "0 |",
		"browser version without registry1 raising", "raised Error no registry1 |",
		"browser version without registry2 raising", "raised Error no registry2 |",
		"browser version without registry3 raising", "raised Error no registry3 |",
		"browser of nowhere", "- | registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " registry(HKLM\SOFTWARE" . P.Client . " registry(HKCU\Software" . P.Client,
		"browser of an unknown version", "0  webview.required 1 | " . P.Loader . " " . P.Loader,
		"browser 87.0.664.8", "0  webview.required 1 | " . P.Loader . " " . P.Loader,
		"browser 87.0.664.7", "1 " . P.TooOld . " webview.runtime_too_old 0 | " . P.Loader . " " . P.Loader . " E<The page cannot open: WebView2 is required (" . P.TooOld . ").> box(webview.runtime_too_old,common.error_title,Iconx)",
		"browser 88.0", "0  webview.required 1 | " . P.Loader . " " . P.Loader,
		"browser 9.0", "1 " . P.TooOld . " webview.runtime_too_old 0 | " . P.Loader . " " . P.Loader . " E<The page cannot open: WebView2 is required (" . P.TooOld . ").> box(webview.runtime_too_old,common.error_title,Iconx)",
		"browser of Windows", "1" . P.TooOld . "webview.runtime_too_old | registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " " . P.Loader . " registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " registry(HKLM\SOFTWARE\WOW6432Node" . P.Client,
		"browser without its loader", "0 | " . P.Loader . " E<The page cannot open: WebView2 is required (WebView2Loader.dll is missing).> registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " registry(HKLM\SOFTWARE" . P.Client . " registry(HKCU\Software" . P.Client . " box(webview.required,common.error_title,Iconx)",
		"browser refused", "0 | E<The page cannot open: WebView2 is required (why).> registry(HKLM\SOFTWARE\WOW6432Node" . P.Client . " registry(HKLM\SOFTWARE" . P.Client . " registry(HKCU\Software" . P.Client . " box(webview.required,common.error_title,Iconx)",
		"browser refused without registry1", "0 | box(webview.runtime_too_old,common.error_title,Iconx)",
		"browser refused without registry2", "0 | box(webview.runtime_too_old,common.error_title,Iconx)",
		"browser refused without registry3", "0 | box(webview.runtime_too_old,common.error_title,Iconx)",
		"browser refused without box1", "0 |",
		"browser refused without registry1 raising", "raised Error no registry1 |",
		"browser refused without registry2 raising", "raised Error no registry2 |",
		"browser refused without registry3 raising", "raised Error no registry3 |",
		"browser refused without box1 raising", "raised Error no box1 |",
		"browser without folder", "WebView2Loader.dll is missing |"]
}

; The doors of the prediction bubble.
_look_Doors() {
	return ["prediction, chain", "- | SetChainStart",
		"prediction, chain timing", "- | MarkChainTimingOnly(5)",
		"prediction, choose", "of SetActiveIdx | SetActiveIdx(3)",
		"prediction, chosen", "of GetActiveIdx | GetActiveIdx",
		"prediction, claim", "of ClaimAcceptance | ClaimAcceptance(r,0,0)",
		"prediction, claim exact", "of ClaimAcceptance | ClaimAcceptance(r,s,2)",
		"prediction, current", "of RenderGenerationIsCurrent | RenderGenerationIsCurrent(4)",
		"prediction, finalize", "of FinalizeAcceptance | FinalizeAcceptance(l,1)",
		"prediction, grace", "of InGracePeriod | InGracePeriod",
		"prediction, hide", "of Hide | Hide(0)",
		"prediction, hide exact", "of Hide | Hide(0,unset,unset,r)",
		"prediction, hide exact taken", "of Hide | Hide(1,unset,unset,r)",
		"prediction, hide taken", "of Hide | Hide(1)",
		"prediction, is loading", "of IsLoading | IsLoading",
		"prediction, loading", "- | ShowLoading(0)",
		"prediction, loading of", "- | ShowLoading(m)",
		"prediction, options", "- | SetDisplayOpts(o)",
		"prediction, show", "of Show | Show(p,1,0,0)",
		"prediction, show in full", "of Show | Show(p,2,1,m)",
		"prediction, slots", "of GetSlots | GetSlots",
		"prediction, snapshot", "of GetAcceptSnapshot | GetAcceptSnapshot",
		"prediction, text", "of GetText | GetText",
		"prediction, token", "of GetPresentedToken | GetPresentedToken",
		"prediction, visible", "of IsVisible | IsVisible",
		"prediction, withdraw", "of WithdrawExact | WithdrawExact(r,0)",
		"prediction, withdraw taken", "of WithdrawExact | WithdrawExact(r,1)",
		"prediction words", "||| then > |... |"]
}

; The folders, and the reads that own a file.
_look_Files() {
	P := lookPiece
	return ["folder, cache", "C:\LOCALAPPDATA\CACH\ | variable(LOCALAPPDATA)",
		"folder, models", "C:\LOCALAPPDATA\SUP\MODELS | variable(LOCALAPPDATA)",
		"folder, paths", "C:\LOCALAPPDATA\PATHS | variable(LOCALAPPDATA)",
		"folder, root", "C:\LOCALAPPDATA\SUP\ | variable(LOCALAPPDATA)",
		"folder, settings", "C:\LOCALAPPDATA\CONF\ | variable(LOCALAPPDATA)",
		"folder on no variable", "raised Error %V% is empty: the Ergopti folders cannot be resolved. | variable(V)",
		"folder with more ends", "C:\d | variable(V)",
		"folder without end", "C:\d | variable(V)",
		"read", "101100 owners 0 paths 0 |",
		"read twice", "1 owners 1 paths 1 then 0 owners 0 paths 0 |",
		"read nothing", "raised ValueError An exact reader requires a nonempty path. |",
		"read a number", "1 |",
		"read, left twice", "10 |",
		"read, left by nobody", "00 |",
		"bind", "7 |",
		"bind twice", "raised ValueError " . P.Bound . " |",
		"bind nothing", "raised ValueError " . P.Bound . " |",
		"bind for nobody", "raised ValueError The exact reader no longer owns its activity. |",
		"bind once left", "raised ValueError The exact reader no longer owns its activity. |",
		"bind for another at its address", "0" . P.Bound . " |",
		"row", "c:\d\f C:/D/f -1 |"]
}

_look_All() {
	Expected := _look_Measured()
	Expected.Push(_look_Dressed()*)
	Expected.Push(_look_Browser()*)
	Expected.Push(_look_Doors()*)
	Expected.Push(_look_Files()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\page_look_body.ahk"))
}
Test("page look: a text, a page and a file are measured, dressed and read with everything given back, whatever is refused (page-look)", _look_All)
