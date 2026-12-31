<!-- docs/release-highlights.md -->

# Release highlights

What a user should read first in the release notes, one line per note. Add the line in
the commit that makes the change. `tools/build/build_changelog.py` puts the lines the
previous release did not have at the top of the changelog: a dev prerelease shows the
notes since the last prerelease, a stable release every note since the last stable one.

- Write in English, for a user, as a list item on one line.
- Edit or remove a line freely until a release has shown it. Afterwards leave it as it
  is: a changed text is a new note. Its place in the list does not matter.
- Never empty this file and never move it.

## Notes

- Windows: quitting or reloading Ergoptia while one of its windows was opening could crash it.
- Linux: the command and the systemd user service are now called `ergoptia`. Your start-at-login choice is kept, and the former command `ergopti-hotstrings` still works. If you set up the service yourself, use `systemctl --user status ergoptia` from now on.
- Linux, if you go back to a version before 2.0.0 after installing with `install.sh`: Ergoptia keeps starting at login as you chose, but that version's menu always shows "Start at login" as off, and its uninstaller refuses to run. To change the choice or to uninstall, install 2.0.0 or later again first.
- macOS: the titles of private windows, and the titles and the time of the applications you excluded from the statistics, were stored although the keys typed there were not. They no longer are, and the first start after this update empties the ones already stored on this Mac, the time of an application you excluded later included. Three things stay out of its reach: a private window whose title does not say that it is private, the copies you exported yourself, and what another computer sharing your statistics folder already read. The Purge button of the statistics page erases a period completely.
