<!-- docs/howto/describe-a-feature.md -->

# Describe a feature

What the app does is written once, in the `user-features.json` beside the module
that does it. The feature pages of the website, the user documentation, the lists
of the README files and the texts of Google Play and the App Store are generated
from it. A new setting, action heading, hotstring family, phone setting or module
that no feature describes fails `npm run test:user-features`, which names it.

## Steps

1. Open the `user-features.json` of the module, such as
   `packages/features/hotstrings/user-features.json`. Its format is
   `manifest/user-features.schema.json`.
2. If an existing feature already says what the new setting does, add its path to
   the `covers` of that feature: `settings` for a computer, `phone` for a row of the
   phones' pages, `ios` for a row the iOS keyboard alone has. A row that repeats one
   thing for each key, gesture or list is covered by a pattern in `repeats`.
3. Otherwise add a feature: `id`, `category`, `importance` (1, a store text must name
   it; 2, if there is room; 3, on the pages only), `since`, and in English and French
   a name, one plain sentence, more details, an example and keywords. The French
   addresses nobody. The system is called iOS, never iPhone or iPad: only the details may
   name one of these devices, in a sentence about it.
4. Do not write a system the settings already speak for: whether Windows or iOS has
   it, and why not, is read from them. Write in `systems` only what no data says. A
   reason is an id of `manifest/user-features.json`, which also holds the categories,
   the facts of the project and the frame of the store texts.
5. Give a new phone setting its English in
   `packages/features/touch-keyboard/catalog/common/settings/en.json`.
6. Never type a count, a list of languages or a product name: write `{n:shapes}`,
   `{l:word_languages}` or `{@app}`.
7. Run `npm run codegen:user-features`, then `npm run test:user-features`.

## Write its guide

Each feature has a guide: a page of the website that says how to use it. It is
required, so a feature without one fails `npm run test:user-guides`.

1. Open the `user_guides.json` beside the `user-features.json` of the module, or create
   it. Its format is `manifest/user_guides.schema.json`.
2. Write the steps, one gesture each, under `computers` and `phones`. A system whose
   steps differ has its own list, such as `linux` or `ios`, which replaces that of its
   family. Each system that has the feature needs steps.
3. Never type the name of a menu, a setting or a window: write a reference, filled with
   the exact words of the app in the language of the page.

   | Reference        | What it names                                          |
   | ---------------- | ------------------------------------------------------ |
   | `{menu:id}`      | an entry of the menu, `{menu:group/id}` if repeated    |
   | `{setting:path}` | a setting of a computer                                |
   | `{phone:id}`     | a row of the phones' pages, `{phone:slot:name}` a list |
   | `{panel:id}`     | a page of the phones' settings                         |
   | `{window:id}`    | a window of `common/ui`                                |
   | `{text:key}`     | any text of the locales, such as an action             |
   | `{feature:id}`   | another feature                                        |

4. Add `tips`, `limits` by system and `related` features only if they help. What the
   feature is for, its example and why a system lacks it are already in its description.
5. Write for a beginner: a sentence has 30 words at most and ends with a period, and the
   French addresses nobody.
6. Name the windows the feature opens in its `covers.windows`. One that a fixture of
   `tools/test/browser/app-windows-fixtures` fills is photographed for the guide:
   `npm run pictures:windows -- <window>`, never by hand.
7. Run `npm run codegen:user-features`, then `npm run test:user-guides`.

## Use the Internet on a phone

The sentence that tells what the Internet is used for is composed from the source of
the Android keyboard: it counts and names the classes that go through `Web` or
`Downloads`, with the sites the code names. A class that starts to download, a new
site, or a use that is gone fails `npm run test:user-features`. Name the class in
`internet.uses` of `manifest/user-features.json`, with its sites and its words, and
`since` when it comes with a later version. The iOS keyboard says it never uses the
Internet: a Swift source that does fails too.

## Send the texts to the stores

`apps/ergoptia/store/google-play/` and `apps/ergoptia/store/app-store/` are the
metadata folders of fastlane (`supply --metadata_path`, `deliver --metadata_path`).
The note of a version is what its features say of `since`.
