# What is left of the phones' accessibility

1. Run `AccessUITests.swift` (Apple's audit) in Xcode and the Android emulators: neither ever ran. Fix each finding, or list it with a reason.
2. Join the local branch `phone-fonts-web` (47ecbf468d, in the bundle handed over): `woff2` files, `font.css` and `web` in `fonts.json`, which computer_widgets waits for to offer the same fonts in the windows. « hyperlegible » is read as `atkinson-next`.
3. iOS with big keys: « ignore repeated touches » does not apply there yet (`KeyboardView.swift`, `touchesBegan`).
4. Page « Accessibilité » (phone_settings): it gathers font, sizes and touch, and takes away the section « Toucher plus facile ».
5. A guide for each font and new setting in `user-features.json`, in the shape feature_guides gives.
6. Andika, once the light and the complete applications are apart.
7. The weight of the letters is a switch (« Lettres grasses »), not a slider.
8. `start-under-keys` failed twice on a loaded machine and passed three times alone.
9. Remove this file when the list is empty.
