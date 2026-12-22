<!-- docs/guides/import/autocorrect.md -->

# Import from AutoCorrect lists (LibreOffice, Microsoft Office)

## Export

- **LibreOffice (all OS):** drop the `acor_<language>.dat` file of your
  profile's `autocorr` folder (Tools > Options > LibreOffice > Paths shows it):
  Windows `%APPDATA%\LibreOffice\4\user\autocorr`, macOS
  `~/Library/Application Support/LibreOffice/4/user/autocorr`, Linux
  `~/.config/libreoffice/4/user/autocorr`.
- **Microsoft Office:** its `.acl` file is an undocumented binary format.
  Export the list with this Word macro (Tools > Macro > Visual Basic, Insert >
  Module, paste, run), then drop the text file it writes:

  ```vba
  Sub ExportAutoCorrect()
      Dim f As Integer, e As AutoCorrectEntry
      f = FreeFile
      Open Environ("USERPROFILE") & "\Desktop\office_autocorrect.txt" For Output As #f
      Print #f, "# Office AutoCorrect export"
      For Each e In Application.AutoCorrect.Entries
          If Not e.RichText Then Print #f, e.Name & vbTab & e.Value
      Next e
      Close #f
  End Sub
  ```

  In Word for Mac, replace the path after `Open` with a file of your home
  folder (for example `"/Users/<you>/Desktop/office_autocorrect.txt"`).

## What is imported

- Every plain-text entry, in an « AutoCorrect <language> » category; they fire at a word boundary.

## What is not imported

- Formatted entries (they keep their text in separate documents).

Everything not imported is listed in the preview with its reason; nothing is
dropped silently.

## Import

- **In Ergoptia:** tray menu > Hotstrings > Personal > **Importer depuis une
  autre application…** (or the « Importer… » button of the hotstring
  editor). Drop the files or folders, check the preview, confirm. « Annuler
  l'import » takes the whole import back.
- **Without the application:** from a checkout of the repository,
  `npm run migrate -- <file or folder>` previews, add `--write` to import and
  `npm run migrate -- --undo` to undo (see [the overview](README.md)).
