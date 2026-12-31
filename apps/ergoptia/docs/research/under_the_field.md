<!-- apps/ergoptia/docs/research/under_the_field.md -->

# A keyboard under the pane of the text field only

On a tablet or an unfolded phone, an application often shows a list at one side and the text at the other, or two
applications share the screen. This page asks whether the keyboard can stay under the pane where the text is written, and
leave the other one whole. Written on 31 December 2026.

**Nothing on this page was measured yet.** What Android and Apple document is said with its source; what must be seen on a
running system is listed as a question, with the program that answers it.

## Where the field is

| Source                                            | Since      | What it gives                                   | What it does not                                  |
| ------------------------------------------------- | ---------- | ----------------------------------------------- | ------------------------------------------------- |
| [EditorBoundsInfo][a1], asked for by the keyboard | Android 13 | the box of the whole field, on the screen       | nothing when the application does not answer      |
| [CursorAnchorInfo][a2]                            | Android 5  | the cursor and the letters around it            | the edges of the field, and so those of its pane  |
| The width of the window of the application        | none       | a keyboard is told that of the screen, not this | which half of the screen an application stands in |

So before Android 13 only the side is known, from the cursor: enough to choose the left or the right half, not a width.
No source names a pane: a field as wide as the screen means that there is only one.

Our keyboard already asks for the first two when the screen turns (`Clavier.onUpdateCursorAnchorInfo`), to know whether the
field left the screen.

## What Android is told of the height

A keyboard gives Android [one height for its whole window][a3], never a width. Three ways are possible:

| Way          | `contentTopInsets` | `visibleTopInsets` | What should follow                                                       |
| ------------ | ------------------ | ------------------ | ------------------------------------------------------------------------ |
| **Declared** | the keys           | the keys           | the application gives way on its whole width: the list loses height too  |
| **Floating** | the bottom         | the bottom         | nothing moves: a field at the bottom may stay behind the keys            |
| **Mixed**    | the bottom         | the keys           | the list keeps its height, and Android may slide the window to the field |

In the three ways the touchable region holds the keys alone, so the list beside them should still get its touches.

## The questions a running Android answers

`tools/try-panes.cjs` asks them on the screen of a tablet, with a keyboard and an application of the probe that hold nothing
of ours. It writes a table and one picture a row in `out/panes/`, for a field of Android and a text in a web page, for each
way an application may give way, then for two applications side by side:

1. Does the list keep its height, and does it get the touch beside the keys?
2. How much of the field stays behind the keys?
3. Does the application say where its field is?
4. With two applications, does the other one lose height?

Compose and the applications people use are not in this table: they come after it, for the way that wins.

## iOS and iPadOS

A keyboard [never sets its width][p2]: the system gives it that of the screen, and lets it draw nowhere else. It is told
neither where the field is nor that two applications share the screen. What is left is to draw the keys at one side of the
area iOS gives, as the modes for one hand do; the application above still loses the whole height. **Under the field is
therefore not possible on iOS**, and its choice would stand there in gray with that reason.

## What would be decided from the table

- « Automatique » comes first only if one way leaves the list whole **and** never hides the field, in the native field and in
  the web page.
- If only « Floating » leaves the list whole, the choice stays off at first: a field behind the keys is worse than a list
  that is less high.
- Whatever the way, the keys stay at least as wide as on a phone, and a field without an answer gives the usual keyboard.

[a1]: https://developer.android.com/reference/android/view/inputmethod/EditorBoundsInfo
[a2]: https://developer.android.com/reference/android/view/inputmethod/CursorAnchorInfo
[a3]: https://developer.android.com/reference/android/inputmethodservice/InputMethodService.Insets
[p2]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface
