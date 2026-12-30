<!-- packages/features/touch-keyboard/docs/stickers.md -->

# Stickers with any background

A study, nothing built. The maintainer's choice of 2026 stands: a sticker is cut
out of a plain background only (`Sticker.java`). This page says what cutting a
subject out of any picture would cost, so that the choice can be looked at again
with figures. Sources read on 2026-12-30.

## The conditions

- Nothing on the network and no paid service: the picture never leaves the phone.
- The Android application is about 1 MB, with a budget that only falls
  (`tests/budgets.json`), no dependency and no Google library.
- A bad cut is worse than none: today a background that is not plain stays whole.

## The ways

| Way                                       | Added to the application       | Quality                     | Network                       | Verdict                            |
| ----------------------------------------- | ------------------------------ | --------------------------- | ----------------------------- | ---------------------------------- |
| Subject segmentation of ML Kit            | about 200 KB and Google's code | good, several subjects      | Google fetches the model once | no: library, Google Play, beta     |
| A small model of ours, such as U²-Netp    | 4.6 MB and the code to run it  | fair, hair and fur are lost | none                          | no today: five times the size      |
| The full U²-Net                           | about 176 MB                   | good                        | none                          | no                                 |
| A rule without a model, from a drawn loop | a few KB                       | depends on the hand         | none                          | the only one within the conditions |
| The cut of the phone's own gallery        | nothing                        | good, where there is one    | that of the gallery           | already works: copy, then paste    |
| Vision of iOS 17 and later                | nothing                        | good                        | none                          | worth a trial on iOS               |

- **ML Kit** gives the picture to a model kept by Google Play services. The
  [documentation](https://developers.google.com/ml-kit/vision/subject-segmentation/android)
  gives 200 KB, asks for the model to be fetched before the first use, and still
  names a beta version. A phone without Google services has none.
- **U²-Netp** is the light form of
  [U²-Net](https://arxiv.org/abs/2005.09007): 4.7 MB against 176.3 MB in the
  paper. Android has no public way to run such a file without a library, so the
  code that runs it would be ours, in Java, or a native library of more weight
  still. Numbers on one byte would divide the file by about four, an estimate
  that was not tried; its speed on a phone was not measured either. A copy of the
  model says Apache 2.0: to be read at its source before any use.
- **A loop drawn around the subject** gives the rule what a model would guess:
  what is outside is background for sure. The colors of both sides then decide
  the pixels between (the idea of GrabCut). It costs a gesture, needs sight and
  steady fingers, and fails when both sides have the same colors.
- **Vision on iOS** has
  [a request for the subjects of a picture](https://developer.apple.com/documentation/vision/vngenerateforegroundinstancemaskrequest),
  on the phone and without a file of ours. Whether it fits in the memory iOS
  leaves a keyboard is not known: only a real iPhone can tell.

## Advice

1. Android: keep the plain background. No way keeps the size, the quality and the
   absence of network at once.
2. iOS: try Vision on a real iPhone when stickers come there; it costs nothing in
   size.
3. Look again when Android itself, not Google Play, offers the cut, or when a
   model under 300 KB does it well. That figure is an advice, not a measure.
