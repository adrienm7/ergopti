# RESUME: widgets of the iOS keyboard (branch `phone_widgets_ios`)

1. Done: 33 of the 36 shared widgets, their lock screen sizes, three Control Center buttons, the « Widgets » page, the privacy text.
2. Not proven: no Mac has compiled the branch since five errors were repaired; the UI test `testShowsTheWidgets` never ran.
3. First: ask the orchestrator for a Mac run (simulator with the UI tests, then `what: ipa`), and repair what it says.
4. Then note the size of the .ipa: it was 9.03 MB before the drawings.
5. Join Android's composed widget, commit `f13fd34ef4`, once `phone_widgets_android` holds it (merge, never a rebase).
6. Build « Mon widget » from `composed_widget.json` and replay `composed_widget_vectors.json`; buttons need iOS 17.
7. After that merge: `npm run merge:check-scans`, then `npm run test:social-preview`.
8. Guide: its iOS steps were sent to the orchestrator; they join `user_guides.json` once `feature_guides` is on dev.
9. Joining `privacy_texts`: keep the iOS section of `privacy.md`, which that branch lacks.
10. On a real iPhone: reloads asked by the keyboard, memory of the widgets, StandBy, tinted look. Delete this file at the end.
