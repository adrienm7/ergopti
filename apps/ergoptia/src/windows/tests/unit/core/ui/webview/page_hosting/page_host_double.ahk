; tests/unit/core/ui/webview/page_hosting/page_host_double.ahk

; ==============================================================================
; MODULE: Page Host Double
; DESCRIPTION:
; A page window whose browser is replaced and whose window stays hidden: it
; records what the host asks of its page, for the tests of its build and of its
; manifest.
; ==============================================================================

#Requires AutoHotkey v2.0

; A page that records what its host asks of it.
class _HBCT_View {
	Settings := {}
	Source := "https://page.test/"
	__New(Log) {
		this.Log := Log, this.Scripts := [], this.Message := 0, this.Navigated := 0
	}
	WebMessageReceived(Callback) => (this.Message := Callback, {})
	NavigationCompleted(Callback) => (this.Navigated := Callback, {})
	SetVirtualHostNameToFolderMapping(Name, Folder, Kind) => this.Log.Push("map " . Name . "=" . Folder . "/" . Kind)
	AddScriptToExecuteOnDocumentCreated(Script) => this.Log.Push("seed " . Script)
	Navigate(Url) => this.Log.Push("go " . Url)
	ExecuteScriptAsync(Script) {
		this.Scripts.Push(Script)
		return { onSettled: (This, Done, Failed) => Done('"page answer"') }
	}
}

class _HBCT_Controller {
	__New(Parent, Log) {
		this.ParentWindow := Parent, this.Log := Log, this.CoreWebView2 := _HBCT_View(Log)
	}
	Fill() => this.Log.Push("fill")
	MoveFocus(Reason) => this.Log.Push("focus " . Reason)
	Close() => this.Log.Push("controller closed")
}

; A host whose window stays hidden and whose browser is the one above.
class _HBCT_Host extends WebViewHost {
	Log := []
	Available := true
	CreateError := ""
	_RuntimeAvailable(Loader) {
		this.Loader := Loader
		return this.Available
	}
	_NewWindow(MinSize) {
		this.MinSize := MinSize
		return super._NewWindow(MinSize)
	}
	_ShowWindow(Window, Options) {
		this.Log.Push("show " . Options)
		Window.Show("Hide w320 h240")
	}
	_CreateController(PlaceholderHwnd, Loader) {
		this.Log.Push("create")
		if (this.CreateError != "")
			throw Error(this.CreateError)
		return _HBCT_Controller(PlaceholderHwnd, this.Log)
	}
	Has(Text) {
		for Line in this.Log
			if InStr(Line, Text, true) == 1
				return Line
		return ""
	}
}

; Runs Body with one manifest entry for "private" and a host to build.
_HBCT_With(Entry, Opts, Body) {
	global _I18nLocale, _ReadingPrefsValues, _ReadingPrefsViews
	SavedManifest := WebViewHost._ManifestCache, SavedInstances := WebViewHost._Instances
	SavedLocale := _I18nLocale, SavedValues := _ReadingPrefsValues, SavedViews := _ReadingPrefsViews
	WebViewHost._ManifestCache := Map("private", Entry), WebViewHost._Instances := Map()
	_I18nLocale := "de", _ReadingPrefsValues := 0, _ReadingPrefsViews := Map()
	Host := _HBCT_Host()
	Host.AppId := "private", Host.Opts := Opts
	try Body(Host)
	finally {
		Host.Close()
		WebViewHost._ManifestCache := SavedManifest, WebViewHost._Instances := SavedInstances
		_I18nLocale := SavedLocale, _ReadingPrefsValues := SavedValues, _ReadingPrefsViews := SavedViews
	}
}

_HBCT_Entry() => Map("width", 300, "height", 200, "min_width", 220, "min_height", 120, "vhost", "page.custom",
	"title_key", "button.ok")
