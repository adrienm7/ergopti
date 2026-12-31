<!-- docs/howto/publish-on-google-play.md -->

# Publish the Android keyboard on Google Play

What Google asks, what is ready, and what only the maintainer can do. The rules were
read on Google's and F-Droid's own pages on 26 December 2026.

## Decide first

1. **The photos permission can get the app refused.** The keyboard asks for
   `READ_MEDIA_IMAGES` to offer the last screenshot. Google
   [allows it](https://support.google.com/googleplay/android-developer/answer/14115180)
   only to applications whose core purpose is photos, such as a gallery, and asks for a
   declaration. A keyboard is not named there. Recommended: a Google Play version
   without the two photo permissions, whose screenshot option is hidden; the APK of our
   releases keeps it.
2. **Give Google our own signing key, before the first open test or production release.**
   Otherwise Google makes another key, and a phone that has our APK cannot
   update from Google Play without removing it, which loses its settings unless they were exported.
   After that release the choice is closed.

## What only you can do

1. Open a [Play Console](https://play.google.com/console) account and prove your identity.
2. Create the app. Its identifier, `fr.ergopti.clavier`, can never change.
3. In « Protected with Play », open the Play app signing page and « Change key », and
   follow « Provide a copy of your app signing key ». Google gives the program that
   encrypts it. Do this on your own computer: neither the key nor its password goes in
   the repository, an issue or a chat.
4. Take the bundle: open the run of the release on GitHub, « Artifacts »,
   `android-app-bundle`. It is kept 90 days.
5. Upload it to a closed test. A personal account opened since 13 November 2023 needs
   [12 testers who stay for 14 days in a row](https://support.google.com/googleplay/android-developer/answer/14151465)
   before it may ask for production.
6. Fill in the forms below, then send for review. Each later version needs a larger
   `code` in `apps/ergoptia/src/android/data/release.json`.

**The APK outside Google Play is concerned too.** Since 30 September 2026
[Google asks developers to prove who they are](https://developer.android.com/developer-verification),
first in Brazil, Indonesia, Singapore and Thailand, and everywhere from 2027. The Play
Console account also covers the APK of our releases: register the identifier there with our key.

## Data safety answers

A [privacy policy](https://support.google.com/googleplay/android-developer/answer/10787469)
is asked of every application. Ours is <https://ergopti.fr/legal/privacy>, whose part on the
keyboard the maintainer approved on 28 December 2026; [network connections](../network-connections.md)
holds the facts. A change in what the keyboard keeps, sends or asks for changes that page too.

| Question                             | Answer                                                                                                                                                                                                                     |
| ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Does the app collect or share data?  | Yes: the words of a GIF search leave the phone. Google calls that « collect », even if we never receive them.                                                                                                              |
| Which type?                          | App activity, « In-app search history ». Our reading: Google's page does not name this case.                                                                                                                               |
| Collected, shared, or both?          | Collected. Not shared: the user starts the search and expects the site to receive it, which Google exempts.                                                                                                                |
| Processed for the request alone?     | No: we cannot promise it for Klipy or GIPHY.                                                                                                                                                                               |
| Required or optional?                | Optional: the search is off until the user turns it on.                                                                                                                                                                    |
| Why?                                 | App functionality.                                                                                                                                                                                                         |
| Encrypted on the way?                | Yes: the app refuses any address that is not HTTPS.                                                                                                                                                                        |
| Can users ask for deletion?          | No: we hold nothing. What the phone keeps is erased from the settings.                                                                                                                                                     |
| Typed text, contacts, photos, sound? | Not collected: they stay on the phone, also what the spell checker of the app reads for other applications. Dictation gives the sound to the engine the user chose, which is another application and may use the Internet. |

Read in the code: a search sends its words, the user's own key for the site, the language
and the country. Before that, the page proposes the last words written, four at most, and sends
them only when the user starts the search. Imgflip receives no word: its list is searched on the phone.
The words of a language and the font of a style of emojis chosen in the settings are files downloaded from our
releases on GitHub, which learns the address of the phone as any site does, and nothing of what is typed. There is no advertising and no statistics.

## Permissions

| Permission                                             | Why                                                                                      | When it is asked                  |
| ------------------------------------------------------ | ---------------------------------------------------------------------------------------- | --------------------------------- |
| `INTERNET`                                             | GIF search, and the words of the languages chosen                                        | Never: Android grants it          |
| `ACCESS_NETWORK_STATE`                                 | Waits for a network without a limit of data before it downloads the words                | Never: Android grants it          |
| `VIBRATE`                                              | The strength and the length the user gives to the vibration of the keys                  | Never: Android grants it          |
| `READ_CONTACTS`                                        | The names of the contacts are known words, read on the phone and never written elsewhere | When the user turns the option on |
| `RECORD_AUDIO`                                         | Dictation                                                                                | When the user turns dictation on  |
| `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED` | Offer the last screenshot                                                                | When the user turns the option on |
| `READ_EXTERNAL_STORAGE`, up to Android 12              | The same on older phones                                                                 | When the user turns the option on |
| `POST_NOTIFICATIONS`                                   | The speed at the top of the screen, the summaries and the reminders, made on the phone   | When the user turns one on        |
| `POST_PROMOTED_NOTIFICATIONS`                          | The same speed as a chip, from Android 16 on                                             | Never: Android grants it          |

## The store page

The texts are in `apps/ergoptia/store/google-play/`, French and English, ready to paste, with
what is new in each version. `npm run codegen:user-features` writes them from the features
([describe a feature](describe-a-feature.md)), and `npm run test:android-store` holds them to the
lengths Google takes: title 30 signs, short description 80, full description 4,000.

`node tools/build/android.cjs store` draws, in the folder `out/store` of the Android app, the icon of
512 × 512, the banner of 1024 × 500 and eight pictures of the phone, light and dark, for each
language, from the pictures of the website:
`npm run pictures:android` draws those again when the look changes.

## And F-Droid?

**Worth it, after Google Play.** The app is free software with no closed library, and its
tools come from Ubuntu's packages and Maven Central, both of which
[F-Droid accepts](https://f-droid.org/en/docs/Inclusion_Policy/). Its users care about a
keyboard that keeps what they type. It costs nothing and asks for no tester. What it needs:

- a build recipe in F-Droid's own repository, with Node 22;
- a build that gives the same bytes twice, so that F-Droid keeps
  [our signature](https://f-droid.org/en/docs/Reproducible_Builds/). Otherwise its version and ours
  cannot update each other. This has not been tried;
- probably the label « NonFreeNet » for the GIF sites, which are closed services even though they are off at first.
