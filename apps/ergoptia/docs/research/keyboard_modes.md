<!-- apps/ergoptia/docs/research/keyboard_modes.md -->

# The modes of phone keyboards, and how they are resized

What the other keyboards offer, read on 31 December 2026 from their own help pages and sources, then from the press where
the maker says nothing. A touch is counted with the keyboard open; a drag, or a long press that slides to a choice, is one.
These counts are ours, made from the path each page describes. No keyboard was tried on a phone for this page.

## What each one offers

| Keyboard          | Modes                                                             | Touches to a mode                       | Back to the standard one                                | Kept apart for                                               |
| ----------------- | ----------------------------------------------------------------- | --------------------------------------- | ------------------------------------------------------- | ------------------------------------------------------------ |
| Gboard, Android   | split, floating, one hand; no list of them ([split][g1])          | 1 with its icon in the bar, else 2 or 3 | the same icon, or a drag to the bottom ([floating][g2]) | outer and inner screen for the split ([split][g1])           |
| Gboard, iOS       | one hand ([article][g3], old)                                     | 2                                       | 1                                                       | not on its side                                              |
| SwiftKey, Android | full, one hand, float, thumb, tablet ([modes][s1])                | 3                                       | 3; 1 from floating ([float][s2])                        | not said                                                     |
| SwiftKey, iOS     | full, one hand ([modes][s1])                                      | 2                                       | 1                                                       | not said                                                     |
| Samsung Keyboard  | standard, one hand, floating, split on wide screens ([modes][a1]) | 3 ([toolbar][a2])                       | 3                                                       | upright and on its side, on tablets ([tablets][a3])          |
| iOS, iPhone       | one hand; split on an open foldable ([Apple][i1])                 | 2                                       | 1, 2 from the split                                     | one hand only upright and closed                             |
| iOS, iPad         | floating; split on some models ([Apple][i2])                      | 1                                       | 1 by pinching, else 2                                   | not said                                                     |
| Grammarly         | its Android product is now a floating button ([guide][m1])        | none                                    | none                                                    | none                                                         |
| Fleksy            | three sizes ([article][f1]); left the stores in 2024 ([page][f2]) | not found                               | not found                                               | none                                                         |
| HeliBoard         | one hand, floating, split ([source][h1])                          | 1, by a long press on the comma         | 1 from one hand                                         | on its side, split, folded; floating by width                |
| FUTO Keyboard     | standard, one hand, split, float in one row ([source][u1])        | 3, 2 with the bar open                  | 1 from one hand, 2 from floating                        | upright, on its side, inner screen; the last two start split |

## How each one is resized

- **Gboard**: handles at the top and at the bottom, then a check mark, or reset ([height][g4]). They replaced seven named
  heights, and the article regrets that two phones are now hard to set alike.
- **SwiftKey**: boundary boxes, one more in the middle for the halves, and Reset ([resize][s3]).
- **Samsung**: handles at the sides, a button to move, Done and Reset ([modes][a1]).
- **FUTO**: four handles and one to move, Reset and Apply. The outline turns red at a limit. Each step of the drag is
  saved, so nothing cancels ([source][u2]).
- **HeliBoard**: a slider in the settings for the height, 30 to 150 %; a drag for the width of one hand and of the
  floating window ([source][h1]).
- **iOS**: no page of Apple describes a free size.

We found **no button beside the handles** in any help page, and none in the resizing code of FUTO, whose handles tell a
screen reader nothing.

## What their users complain of

- A mode reached by accident, with no visible way out: Gboard floating on its side ([thread][c1]), Samsung floating after
  an update ([thread][c2]), HeliBoard at one side ([thread][c3]). Apple keeps a page for keyboards that became small or
  split unexpectedly ([Apple][i3]).
- A size that cannot be undone: SwiftKey, where the answer is to go back to full first ([thread][c4]).

## What the system of Apple forbids

- A keyboard draws only inside its own view, never above its top edge, and the system alone sets its width; it may ask for
  a height ([guide][p1], archived, and [today's page][p2]).
- iPadOS itself shows a keyboard docked or floating, at a compact width ([today's page][p2]).

So **a window that floats over the application is impossible on an iPhone**. That sentence is our conclusion from these
rules; no page of Apple says it in these words. The nearest thing is a smaller keyboard inside the area iOS gives, at its
left, in its middle or at its right, and less high. The rest of that area stays the keyboard's: the application does not
show through.

## What we take

1. One list of modes in one place, as FUTO, SwiftKey and Samsung have, in **two touches** where they need three.
2. Standard in **one touch** from every other mode, by a button that is always in sight: the first complaint above.
3. A mode for each posture (upright, on its side, unfolded), as FUTO.
4. Handles on the keyboard, with Reset and Done as everywhere, **and Cancel**, which FUTO lacks: nothing is written
   before Done.
5. **Buttons − and + beside the handles**, which no other keyboard documents: they serve those who cannot drag, and give
   back the exact steps that Gboard lost.
6. A mode that cannot work stays in the list with its reason, instead of being missing.

## Not verified

The menus of Gboard in 2026 and its limits, how SwiftKey keeps its modes, whether Samsung separates its two screens, and
how a keyboard that is not Apple's behaves when an iPad or an open iPhone splits the keyboard.

[g1]: https://9to5google.com/2022/06/30/gboard-split-keyboard/
[g2]: https://www.computerworld.com/article/1614211/gboard-android-keyboard-trick.html
[g3]: https://ios.gadgethacks.com/how-to/enable-one-handed-typing-your-iphones-stock-keyboard-0178346/
[g4]: https://9to5google.com/2023/10/05/gboard-keyboard-height-resize/
[s1]: https://support.microsoft.com/topic/e3feab3a-80c7-4a76-8ea7-4249c96ec3b1
[s2]: https://support.microsoft.com/en-us/swiftkey-keyboard/how-do-i-undock-float-my-microsoft-swiftkey-keyboard
[s3]: https://support.microsoft.com/topic/8652b54d-893d-478f-a7a3-3564ff947485
[a1]: https://www.samsung.com/us/support/answer/ANS10001592
[a2]: https://www.samsung.com/ph/support/mobile-devices/how-to-use-keyboard-settings-on-your-galaxy-device/
[a3]: https://www.samsung.com/us/support/answer/ANS10002016/
[i1]: https://support.apple.com/guide/iphone/type-with-the-onscreen-keyboard-iph3c50f96e/ios
[i2]: https://support.apple.com/guide/ipad/move-the-onscreen-keyboard-ipad02663f08/ipados
[i3]: https://support.apple.com/en-us/102513
[m1]: https://support.grammarly.com/hc/en-us/articles/15606282682637-Grammarly-for-Android-user-guide
[f1]: https://nerdschalk.com/how-to-resize-your-android-phones-keyboard/
[f2]: https://en.wikipedia.org/wiki/Fleksy
[h1]: https://github.com/Helium314/HeliBoard/tree/106386356f0ff5b13ab6617bca4d1cea4d9513e6/app/src/main/java/helium314/keyboard
[u1]: https://github.com/futo-org/android-keyboard/blob/0e0389a7959de1de8ab21baf5bd316be4d8c3056/java/src/org/futo/inputmethod/latin/uix/actions/KeyboardSizingActions.kt
[u2]: https://github.com/futo-org/android-keyboard/tree/0e0389a7959de1de8ab21baf5bd316be4d8c3056/java/src/org/futo/inputmethod
[c1]: https://community.samsung.com/us/conversations/galaxy-s24/A-tee-tiny-keyboard-huh/us_2967480
[c2]: https://community.samsung.com/us/conversations/galaxy-note-phones/How-to-remove-floating-keyboard/us_2524988
[c3]: https://discuss.grapheneos.org/d/24603-heliboard-permanently-moved-to-one-side-of-phone
[c4]: https://learn.microsoft.com/en-au/answers/questions/5434972/swiftkey-resizing
[p1]: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html
[p2]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface
