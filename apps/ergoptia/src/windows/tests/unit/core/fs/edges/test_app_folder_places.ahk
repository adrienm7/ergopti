; tests/unit/core/fs/edges/test_app_folder_places.ahk

; ==============================================================================
; MODULE: Places of the Application Folders
; DESCRIPTION:
; Every folder of the application stands below one root, itself below the folder
; the environment names, however that name ends; without a name nothing is
; resolved against the working folder.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAFP_Places() {
	Name := AppDirsWindowsSupportBaseEnv(), Before := EnvGet(Name)
	try {
		for Written in ["C:\Users\x\Local", "C:\Users\x\Local\", "C:\Users\x\Local/"] {
			EnvSet(Name, Written)
			Root := AppFoldersRoot()
			AssertEqual("C:\Users\x\Local\" . AppDirsWindowsSupportRelative() . "\", Root, Written)
			AssertEqual(Root . "paths.toml", AppFoldersPathsFile())
			AssertEqual(Root . "config\", AppFoldersDefaultConfigDir())
			AssertEqual(Root . "cache\", AppFoldersCacheDir())
			AssertEqual(Root . "ollama", AppFoldersManagedOllamaRoot())
		}
		EnvSet(Name, "")
		Said := ""
		try AppFoldersRoot()
		catch as Err
			Said := Err.Message
		AssertContains(Said, "%" . Name . "% is empty")
	} finally EnvSet(Name, Before)
}
Test("application folders: each one stands below the one root (app-folder-places)", _TAFP_Places)
