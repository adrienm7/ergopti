<!-- tools/diagnostics/README.md -->

# Diagnostics

Probes that ask a real machine a question a unit test cannot answer: what the
operating system delivers, refuses or keeps after a crash. CI runs them on its
macOS, Windows and Linux runners; each one writes a receipt that says what it
observed. The tests of a probe are beside it, or in its `tests/` folder.

| To…                                                               | Open                                                            |
| ----------------------------------------------------------------- | --------------------------------------------------------------- |
| Observe the real keyboard of a Mac, below Hammerspoon and the app | `hs274/`                                                        |
| Prove that a macOS launch, update or relaunch reaches its end     | `macos/launch/`, `macos/update/`                                |
| Follow the processes the Mac app owns, and prove that they stop   | `macos/processes/`                                              |
| Check the Mac windows, tooltips and dialogs with the real system  | `macos/windows/`                                                |
| Read what a Swift test run really executed                        | `macos/xctest/`                                                 |
| Check the number row, text input or Apple events of macOS         | `macos/number-row/`, `macos/text-input/`, `macos/apple-events/` |
| Check a Hammerspoon behavior the driver relies on                 | `macos/hammerspoon/`, `native_*/`                               |
| Check the managed Ollama of the Mac app, or its typing statistics | `macos/ollama/`, `macos/keystats/`                              |
| Observe the shortcuts and the program actions of a Mac            | `apple_shortcuts_*/`, `program_actions/`                        |
| Look at the Windows driver: slow lines, Notepad, diagnostics      | `windows/`                                                      |
| Prove that a published version updates to the next one            | `updates/`                                                      |

`hs274/native/` holds more files than a folder normally may. The native build
copies them by name into one flat folder beside the upstream source it patches,
and pins the digest of each, so they stay together.
