<!-- packages/features/touch-keyboard/docs/language-files.md -->

# The files of the languages

The phone keyboards carry the engine and the usual layouts. The rest comes by
itself once the languages are chosen, and stays fresh without a new application:
words, hotstrings of a language, names of the emojis, all the layouts, and
later the models that write.

**State:** the format, the generator, the publication and the shared cases exist, and both
keyboards read them. Nothing is published yet. A prerelease brings its own files; a light application built
without one says that its words are not published until the first stable release publishes them.

## Why the files do not follow the application

The application used to hold the size and the SHA-256 of each file of words. That
is safe, but a new word reached nobody before a new application, which many never
install. Now a signed list says what the files are. A new word needs a publication
and no application; a new **format** still needs one, and says so.

## The catalog

One text file at one address (`node tools/build/build-language-files.cjs address`):

1. A first line: the signature, ECDSA P-256, `r||s` in base64.
2. The rest: JSON. Its `format`, its `sequence` (a number that only grows), the
   moment it was `published`, and its `files`.

Each file has a `kind`, a `language` (`all` when it serves them all), a `format`,
the `date` of its content, the `release` that holds it, its `file`, its size as it
comes and once unpacked (`bytes`, `unpacked`), its `sha256`, and the digest of its
`content`, which only the generator reads.

- **One file and not two.** A signature beside the list could come from another
  publication than the list, and a phone would refuse a sound one.
- **The key is that of the updates of the computers** (`asset_signing.json`), whose
  secret the repository already has. The first line of the signed record is
  another (`ergopti-language-files-v1`), so neither signature can pass for the other.
- **The address of a file is made by the application** from its release and its
  name. The catalog cannot send a phone to another site.
- **What is not known is stepped over.** A kind to come (`model`) or a format to come
  never stops the words of an application already installed. Two formats of the same
  words may stand side by side: each application takes its own.

What a phone answers, in this order: `oversized`, `unsigned`, `malformed`,
`unknown_format`, `older`, `same`, `newer`. Only the last changes anything.

A signature has no end date. Somebody who blocks the network of a phone can keep it on
old words, never give it wrong ones; an end date would instead turn the words off
wherever nothing was published for a year.

## Where they are

Releases of this repository never change once published. So each publication is a
release of its own, `language-files-<sequence>`, that holds only what changed; and the
catalog lies on the branch `language-files`, as the feeds of Sparkle do on theirs.
A file is named by its content, so a name never has two contents.

`publish-language-files.yml` does all of it, by itself with each stable release of `main`
and before it is published, so that no application is ever released without its words
(`phone-files-admission.cjs`), or started on `main` by the owner. Without its two secrets,
`UPDATE_SIGNING_KEY` and `PAT_ERGOPTI`, it is red, publishes nothing and holds the release back. It compares
with the catalog last published, signs, creates the release, reads its files back, and
moves the catalog last. A run cut before that leaves the phones as they are; the next one
takes another number. When nothing changed it publishes nothing.

### A prerelease has its own

The published files are those of the stable releases. A prerelease (`v2.0.0-dev.3`) holds, among its own
files, a whole set made from its source and a list signed with the same key, so its testers have the words it was
made with and try the real downloads. `PHONE_FILES_RELEASE`, the tag, says so to the generator and to both builds:

- **Its applications ask their own release**: the address of the list is compiled in. A build without that
  tag, or with a stable one, asks for the published list.
- **Its list is worth nothing elsewhere.** The first line of the signed record ends with the tag, so a stable
  application refuses the list of a prerelease, and a prerelease that of another.
- **Its number says nothing to the others.** A phone checks the list it holds again at each start. One that goes from a
  prerelease to a stable application, back, or to the next prerelease, so forgets it and takes the one of its application,
  whatever their numbers. The words it has serve meanwhile, and only the files that differ come.
- **Nothing is published without them.** `build-phone-files` makes, signs and checks the files, and
  `read-phone-files` has each phone read them (`android.cjs read`, `ios.cjs read`): the whole way, from the list to what the
  keyboard opens. Without the key, or with one red, « Publish » does not run. The complete applications take the files from the
  run (`PHONE_FILES_FOLDER`), since nobody can download them yet.

An application of a prerelease gets new words with the next prerelease only.

## The kinds

A file is packed with gzip. Once unpacked, its first line gives the length of each of
its parts, then the parts follow. Their order is in
[`language_files.json`](../catalog/common/language_files.json).

| Kind          | One for each language | Parts                                                  | Packed        |
| ------------- | --------------------- | ------------------------------------------------------ | ------------- |
| `words`       | yes, seven            | the list, the words in context, those never offered    | 1.2 to 1.9 MB |
| `hotstrings`  | French and English    | each line after its family                             | 16 to 21 KB   |
| `emoji-names` | no                    | the list they are of, then their names and keywords    | 167 KB        |
| `layouts`     | no                    | every layout, then the list and the scores of the page | 194 KB        |

The words and their context are one file on purpose: they are made together and must
match. Two files could be brought up to date by halves, on a network that drops.

## What a phone does

The rules are in `tools/lib/language-file-keeper.cjs`. No phone runs that file: it is
the reference of [the shared cases](../tests/common/unit/language_files.cases.json),
which each keyboard replays in its own language.

- **When.** Once a week, and only once nobody typed for a minute. After a failure: one
  hour, six hours, then each day. A button looks at once.
- **On which network.** What a language misses comes at once. What only replaces older
  words waits for a network that is not paid by what goes through it. The data saver
  stops both. The button passes all of it.
- **In which order.** The words first, then the hotstrings, the names, the layouts. One
  transfer at a time, the look included, so two updates asked at once are one.
- **How a file is taken.** It is written under another name, counted, its digest checked,
  then renamed; the older one leaves after that. Whatever goes wrong (cut, altered, too
  long, no room, refused), the older words still serve.
- **What is never touched.** Only a file whose name is one of these is ever deleted:
  never the words, the addresses or the settings of the user.
- **What a language turned off keeps.** Its words leave. Its hotstrings stay as long as one of
  their families is on: they have switches of their own, and one may write « bjr★ »
  without the words of French.
- **What is sent.** Two plain requests, for the catalog and for a file. No
  identifier, no version, no list of languages. GitHub sees the IP address and the
  file asked for, so the language.

## First start

The usual layouts, the hotstrings of no language and the engine are in the application:
it types from the first second, without a network. The setup asks for the layout and
the languages, and that is all: the files start to come, with how far they are. Without
a network it says that the words come as soon as there is one, and nothing waits for them.

## Two applications: complete and light

One build option, `PHONE_DATA`, gives two results of the same code, on both systems. The same option on both gives the
same behavior:

| `PHONE_DATA`         | Inside                                                                                    | For whom                      |
| -------------------- | ----------------------------------------------------------------------------------------- | ----------------------------- |
| `complete` (default) | every language file of the current catalog and, on Android, the font of every emoji style | everyone, and the stores      |
| `light`              | the engine and the usual layouts; the rest is downloaded                                  | a phone with little room left |

- **Only the light one looks for files on the network.** The complete one never does, once a week or at a button: its rows
  about it are not shown (`"light": true` in `settings/pages.json`), and new words come with a new version of the
  application.
- **The fonts of the emoji styles** come from `make-emoji-fonts.mjs <folder> --carried`, whose folder is given as
  `PHONE_FONTS_FOLDER`. They are stored in the APK as they are: Android maps the one in use, so eight take no more memory
  than one. A build of the tests puts three squares in place of each.
- **Names.** On a release, `Ergoptia-android.apk` and `Ergoptia-android-light.apk`, `Ergoptia-ios.ipa` and
  `Ergoptia-ios-light.ipa` (the `asset_stem` of `manifest/products.json`): the site finds a file by its end. The identifier, the
  signature and the version are the same, so one installs over the other and keeps the
  settings and the learned words.
- **What is inside** is a folder filled by `build-language-files.cjs carry`: the
  catalog of its release, still signed, and its files, each checked. `PHONE_LANGUAGES` gives a list
  for a smaller one (« fr,en »). It is what is published and not what the build would make, so
  nothing has to be published twice, and a complete build stops until a first publication exists. That of a
  prerelease takes the files of that prerelease.
- **One way in.** A carried file is copied, counted and checked like one from the network, into the
  same place. So the light application installed afterwards still has the words of the languages
  chosen, and the complete one installed over it keeps the files that are the same, then drops the fonts it downloaded.
- **Where it is on iOS.** In the keyboard and not in the application, which can read it there. The
  keyboard so has its words even where no shared folder exists, as with some free accounts.
- **Never backwards.** The carried catalog counts only when its sequence is higher than the one the
  phone knows. When the phone knows newer words but does not have them yet, those of the
  application serve until they come.
- **A model is never inside**: only the kinds of
  `language_files.json` are carried, and a test holds it.

## iOS

The keyboard has no network without full access, and asking for it only for that would be a
bad trade. The application downloads, prepares the words, and puts them in the
folder both share. The keyboard only reads.

- **The application is never opened again.** It asks iOS to wake it about once a week
  (`BGAppRefreshTask`). iOS decides alone, and rarely wakes an application nobody opens; it
  never does once the user closed it by hand, turned background refresh off, or in Low
  Power Mode. So the words can grow old there. They keep working, and
  the settings say of which day they are. Opening the application is enough.
- **There is no shared folder**, as with some ways of signing an application outside of
  the store. The keyboard then cannot see what the application brought: it types with the layouts it
  carries and offers no words, and the application says why. The offline application has its words
  in the keyboard itself, so it is the one to take there.
- **The keyboard never prepares anything.** Preparing the French words takes 63 MB of memory, and the English ones 42 MB
  (measured on a computer), which is more than iOS is known to leave to a keyboard. The application does it once, beside
  the file, and the keyboard maps the result in memory. The offline application carries that result alone, with the signed list: the file as it comes would double its weight, and `check-ipa.mjs` holds the package to a budget. A light application put over it keeps these words; if it prepares them otherwise, they come again from the site.

## Models

A model will be one more kind of the catalog, always a download of its own, which the user asks for. What it needs of the phone will be
fields of its entry, which the applications of today step over. It never comes with
its language nor inside an application. None exists here: AI on the phones comes after 2.0.

## Changing something

| To                            | Do                                                                                                                       |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| Bring new words to the phones | Change the dictionaries: the next stable release publishes them                                                          |
| Change what a file holds      | Raise the `format` of its kind and teach both keyboards; the former format stays listed for the applications before them |
| Change a rule of the phones   | `language-file-keeper.cjs`, then its case in `tools/build/make-language-file-cases.cjs`, then both keyboards             |
| Check it                      | `npm run test:language-files`                                                                                            |
