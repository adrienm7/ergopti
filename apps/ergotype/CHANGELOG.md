<!-- apps/ergotype/CHANGELOG.md -->

# @ergopti/ergotype

## Unreleased

- Created.
- The typing field takes the keyboard as soon as a text is ready, after a new
  text and when the window comes back, so typing starts at once; the Windows
  window hands its page the keyboard again once the page is ready. Framed in
  another page, the field waits until the visitor enters the frame.
- The keyboard is drawn as on the site: keyviz's classic look (its contrast
  look under high contrast), keycaps with the layout's name on the space bar;
  an AltGr character shows its layer alone and a waiting dead key its outputs.
- The exercise settings (layout, import, drill, language) stand on one line,
  or on clean lines when the window is narrow: the import button beside the
  layout list, every control of a line on the same foot.
- The driver's hotstrings work in the trainer: in the app's window training
  the layout the driver types, the page reads the driver's text, and a
  hotstring's or the repeat key's Backspaces and text (« el★ » gives « ell »)
  that yield the expected text count no error; the system toggle shows why it
  is locked. Text sent without a physical key is typed as it is.
