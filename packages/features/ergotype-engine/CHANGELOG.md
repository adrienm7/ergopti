<!-- packages/features/ergotype-engine/CHANGELOG.md -->

# @ergopti/ergotype-engine

## Unreleased

- Created.
- `board.js` writes the board's options for the next stroke (`drawing`): the
  keycap view, the AltGr layer alone, the waiting dead key, the layout's name.
- The session keeps the field as a driver sees it: a Backspace within
  `REPLACE_MS` of the previous input is a driver's replacement and takes back
  what it erases, so a hotstring that yields the text is no error; `erase`
  takes its time, and `standing` says whether a wrong character still counts.
