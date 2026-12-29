---
type: article
slug: what-is-a-hotstring
locale: en
title: What is a hotstring, and what does a text expander do?
summary: A hotstring is a short abbreviation that a program replaces with longer text as you type. Type "brb" and a space, and "be right back" appears. Hotstrings save keystrokes, fix typos and insert snippets, but the program that runs them reads everything you type.
description: 'Hotstrings and text expansion explained: abbreviations, trigger characters, case, autocorrection, snippets, OS text replacement, tools and privacy.'
category: text-expansion
sources:
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-22
  - title: Matches basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-22
  - title: Variables
    url: https://espanso.org/docs/matches/variables/
    publisher: Espanso
    accessed: 2026-12-21
  - title: Get started
    url: https://espanso.org/docs/get-started/
    publisher: Espanso
    accessed: 2026-12-21
  - title: Secure Input
    url: https://espanso.org/docs/troubleshooting/secure-input/
    publisher: Espanso
    accessed: 2026-12-22
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mh35735/mac
    publisher: Apple
    accessed: 2026-12-21
  - title: Add or remove AutoCorrect entries in Word
    url: https://support.microsoft.com/en-us/word/add-or-remove-autocorrect-entries-in-word
    publisher: Microsoft
    accessed: 2026-12-21
  - title: TextExpander
    url: https://textexpander.com/
    publisher: TextExpander
    accessed: 2026-12-21
  - title: Preventing Snippet expansion
    url: https://textexpander.com/learn/using/snippets/expanding-snippets/preventing-expansion
    publisher: TextExpander
    accessed: 2026-12-22
  - title: Configuration options
    url: https://espanso.org/docs/configuration/options/
    publisher: Espanso
    accessed: 2026-12-22
last_reviewed: 2026-12-21
related_terms:
  - hotstring
  - text-expansion
  - abbreviation
  - trigger-character
  - autocorrection
  - snippet
  - magic-key
  - repeat-key
  - autohotkey
  - hammerspoon
related:
  - article:how-to-import-snippets
  - article:what-are-home-row-mods
  - article:what-are-keyboard-layers
  - article:how-to-type-french-on-a-keyboard
keywords:
  - what is a text expander
  - text replacement windows
  - text replacement mac
  - what is a hotstring
  - hotstring meaning
  - text expansion
  - text expander
  - autohotkey hotstrings
  - espanso
  - macos text replacement
  - windows text replacement
  - textexpander alternative
  - snippets with placeholders
  - autocorrect while typing
pages:
  - ergoptia
  - ergoptia-hotstrings
  - ergoptia-installation
---

You type the same things every day: your email address, a greeting, a
signature, a word you always misspell. A hotstring lets you type a few letters
and get the whole text. This article explains how hotstrings work, how they
differ from the text replacement built into your system, which tools offer
them, and what to watch for.

## What is a hotstring?

A [hotstring](term:hotstring) is a rule that says: when these characters are
typed, replace them with that text. The short part is the
[abbreviation](term:abbreviation) (some tools call it the trigger). The long
part is the expansion. The name comes from [AutoHotkey](term:autohotkey), where
a hotkey reacts to a key and a hotstring reacts to a typed string.

A program runs in the background and watches what you type. When the last
characters you typed match an abbreviation, it erases them (by sending
Backspace) and types the expansion in their place. To the application you are
typing in, it looks as if you typed the expansion yourself.

The general idea is called [text expansion](term:text-expansion), and the
tools that do it are called text expanders.

::demo{name="hotstring-demo"}

## How is a hotstring triggered?

There are two main ways.

### Triggered expansion

Most hotstrings wait for a [trigger character](term:trigger-character), also
called an ending character: a space, a punctuation mark or Enter that shows
the word is finished. You type `brb`, then a space, and the expansion
appears. AutoHotkey's default ending characters are
`-()[]{}':;"/\,.?!` plus Enter, Space and Tab.

Waiting for the end of the word avoids accidents. Without it, a hotstring for
`ty` ("thank you") would fire inside "type" or "pretty".

### Immediate expansion

An immediate hotstring fires the moment the last character of its
abbreviation is typed, with no ending character. In AutoHotkey this is the `*`
option: "An ending character (e.g. Space, ., or Enter) is not required to
trigger the hotstring." Immediate expansion is fast, but the abbreviation must
be something you never type by accident. People often start these
abbreviations with a rare character, such as `;sig` or `:date`.

### Inside words or only whole words?

A tool can also decide whether a hotstring may fire in the middle of a word.
AutoHotkey's `?` option lets it fire "even when it is inside another word".
Espanso's `word: true` option does the opposite: it expands only standalone
words, so a correction of `ther` to "there" does not change "other".

## How do hotstrings handle capital letters?

Good tools follow the way you typed the abbreviation. In AutoHotkey,
case-conforming hotstrings are the default: if you type the abbreviation in
all caps, the replacement comes out in all caps. Espanso has a
`propagate_case: true` option: typing `Alh` gives "Although" and `ALH` gives
"ALTHOUGH". When the case must match exactly, AutoHotkey offers the `C`
option. That is useful for an abbreviation that only makes sense in one form.

## Is autocorrection a kind of hotstring?

Often, yes. [Autocorrection](term:autocorrection) replaces a typing mistake
with the right word: `teh` becomes "the". A list of common typos is just a list
of hotstrings whose expansions are the correct spellings. They usually wait
for the end of the word, so a correction does not fire on a word that only
starts like the typo.

Spell checkers in phones and word processors do more: they guess from a
dictionary and context. A hotstring list is simpler and predictable. It only
fixes what is on the list, the same way every time.

## What is a snippet?

A [snippet](term:snippet) is a stored piece of text, often long, that you
insert by an abbreviation or by searching for it. Many tools add
**placeholders** that are filled in when the snippet is typed:

- the current date or time;
- the content of the clipboard;
- where the cursor lands after the expansion (espanso uses `$|$` for that);
- a small form that asks for a name or a choice before typing.

Espanso's documentation lists variable types such as `date`, `shell`,
`script`, `echo` and `form`. TextExpander describes snippets with
"fill-in-the-blank fields". Placeholders turn a fixed text into a template.

## Do Windows and macOS have text replacement built in?

**macOS** has a built-in feature called Text Replacements. Apple's guide
places it in System Settings, under Keyboard, then Text Replacements: you type
the text to replace (Apple's example is `teh`) and its replacement. Apple notes
that text replacements "aren't available in all apps", and in apps that
support them you can switch them on with Edit, Substitutions, Text
Replacement. They can be kept up to date across your Apple devices.

**Windows** has no system-wide setting of that kind. Some applications have
their own list. Microsoft Word's AutoCorrect, for example, has a "Replace" box
and a "With" box, and Microsoft says the list applies across the Office
programs that support AutoCorrect. Outside those programs, Windows users
install a text expander.

**Linux** desktops generally do not include one either; users install a tool
such as espanso.

Built-in replacement is simple and safe, but it only expands fixed text, only
in the apps that support it, and offers few options for triggers and case.

## Which text expanders work on Windows, Mac and Linux?

- [AutoHotkey](term:autohotkey) (Windows, free, open source) is a scripting
  language where a hotstring is one line, such as `::brb::be right back`. Its
  options cover immediate expansion (`*`), inside words (`?`), case (`C`), not
  erasing the abbreviation (`B0`), omitting the ending character (`O`), and
  running code instead of typing text (`X`).
- [Espanso](https://espanso.org/docs/get-started/) is free and open source,
  with setup instructions for Windows, macOS and Linux. Rules live in plain
  text files.
- [TextExpander](https://textexpander.com/) is a commercial app for Mac,
  Windows, Chrome, iPhone and iPad, with a free tier and paid plans, aimed at
  sharing snippet libraries in teams.
- [Hammerspoon](term:hammerspoon) is a macOS automation tool scripted in Lua;
  programs built on it, Ergoptia among them, can watch keys and expand text.
- macOS Text Replacements and Word's AutoCorrect, described above, cover the
  simple cases without installing anything.

Choose by what you need: a few fixed phrases (built-in tools are enough),
corrections and snippets across every app (a text expander), or full scripts
(AutoHotkey or Hammerspoon).

## Is a text expander safe for privacy?

A text expander has to see every key you press, or it could not notice an
abbreviation. That is the same access a keylogger has. Before you install
one, ask:

- **Does it stay on your computer?** A tool that keeps rules and keystrokes
  local exposes less than one that syncs them to a server.
- **Does it skip password fields?** On macOS, the system's Secure Input mode
  protects password fields. Espanso's documentation explains that this is why
  it does not expand text inside password fields.
- **Is the code open?** With an open-source tool, anyone can check what it
  does with your keystrokes.
- **Where are your snippets stored?** Do not put passwords or bank details in a
  snippet file that is synced or shared.

## Why does a hotstring sometimes not fire?

A text expander only knows what it has seen you type, so it can lose track.

- **You clicked or moved the cursor.** AutoHotkey resets its recognizer on a
  mouse click, and when the active window changes. TextExpander says that a
  click or the arrow keys stop an abbreviation from expanding.
- **Secure Input is stuck (macOS).** Espanso's documentation says this mode can
  stay on when it should not, most often because of a password manager in the
  background. Closing and reopening the password manager is one workaround.

## Why does an expansion come out wrong?

A program can put the text in two ways: by simulating key presses, or through
the clipboard. Espanso has both and picks one automatically, by default using
the clipboard for long replacements. Each has trade-offs, so if text arrives
garbled or incomplete in one application, try the other backend. Espanso can
also undo an expansion when you press Backspace right after it, though not on
every platform.

## What are Ergoptia's hotstrings?

[Ergoptia](page:ergoptia), the free companion app of the
[Ergopti](term:ergopti) layout, has a hotstring engine on Windows (built on
AutoHotkey), macOS (built on Hammerspoon) and Linux {{data:platforms.ergoptia.linux.badge}}. It works on any
keyboard layout, not only Ergopti. It ships
{{data:hotstrings.ergoptia.count}} ready-made hotstrings, grouped in families
that you switch on or off from the menu:

- **Autocorrection**: typographic apostrophes, brand names with the right
  capitals, forgotten accents, and language packs for French and English.
- **The magic key ★**: abbreviations that end with the ★ character, such as
  `gh★` for "GitHub". Because ★ never appears in normal text, these hotstrings
  cannot fire by accident. If no abbreviation matches, ★ types the previous
  letter again, a [repeat key](term:repeat-key). The Ergopti layout has a key
  for ★; on other layouts you choose the character in the settings. The
  [magic key](term:magic-key) has its own glossary entry.
- **Ergopti hotstrings**: rules written for Ergopti's key positions that turn
  awkward finger moves into comfortable ones.

Each rule can be limited to whole words, made case-sensitive, set to fire
without an ending character, and the engine generates lowercase, Title Case
and ALL CAPS versions of each abbreviation so the expansion follows your
typing. You choose which keys count as ending characters.

You can add your own hotstrings in an editor, stored in a plain TOML file.
Beyond fixed text:

- **Templates** can insert the clipboard, the selected text, the date with an
  offset (`{date:+7d}` is a week from now), the page address, a counter or a
  random choice. An entry opts in with `template = true`; others are typed
  exactly as written.
- **Dynamic hotstrings** compute a value when they fire, such as today's date,
  or a phone number or address taken from a personal information window.
- **Programmable hotstrings** run your own AutoHotkey or Lua code. They are
  off by default, because running code is a bigger step than typing text.

Ergoptia computes and stores everything on your machine, and it excludes
secure input fields from capture. The
[Ergoptia hotstrings page](page:ergoptia-hotstrings) lists the families and
shows the editor.

## How do you write good abbreviations?

- **Make them impossible to type by accident.** Drop vowels (`thx`), add a
  rare character (`;addr`), or use a suffix such as ★.
- **Keep a pattern.** If `;em` is your email, `;ph` can be your phone. Patterns
  are easier to remember than random codes.
- **Start small.** Add hotstrings for the texts you really type often. A long
  list you never remember saves nothing.
- **Check collisions.** Make sure no abbreviation is the start of another one
  you use, unless the tool waits for an ending character.
- **Look at what you type.** Some tools, Ergoptia among them, count your most
  typed words and phrases, which shows where a hotstring would help most.

## What should you remember?

- A hotstring replaces a short abbreviation with longer text as you type.
- It fires on an ending character such as a space, or immediately when the
  abbreviation is unambiguous.
- Good tools follow your capital letters and can stay out of the middle of
  words.
- Autocorrection is a list of hotstrings for typos; snippets add placeholders
  such as the date or the clipboard.
- macOS has Text Replacements built in; Windows relies on per-app lists such
  as Word's AutoCorrect, or a text expander.
- A text expander sees every key you press: prefer a local, open tool that
  skips password fields.
