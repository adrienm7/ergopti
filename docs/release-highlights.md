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
