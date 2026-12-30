---
type: article
slug: what-are-home-row-mods
locale: en
title: What are home row mods?
summary: Home row mods turn the letter keys under your resting fingers into modifier keys. Tap A and you get "a"; hold it and you get Ctrl, Shift, Alt or the OS key. Your hands stay still, but fast typing can trigger a modifier by mistake, so the timing settings matter.
description: 'Home row mods explained: tap-hold keys, mod-tap, GACS and CAGS orders, misfires, and the settings in QMK, ZMK, kanata and Karabiner that fix them.'
category: input
sources:
  - title: Tap-Hold Configuration Options
    url: https://docs.qmk.fm/tap_hold
    publisher: QMK
    accessed: 2026-12-22
  - title: Mod-Tap
    url: https://docs.qmk.fm/mod_tap
    publisher: QMK
    accessed: 2026-12-21
  - title: Hold-Tap Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/hold-tap
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: A guide to home row mods
    url: https://precondition.github.io/home-row-mods
    publisher: precondition
    accessed: 2026-12-22
  - title: Kanata configuration guide
    url: https://raw.githubusercontent.com/jtroo/kanata/main/docs/config.adoc
    publisher: kanata
    accessed: 2026-12-22
  - title: to_if_alone
    url: https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-alone/
    publisher: Karabiner-Elements
    accessed: 2026-12-22
  - title: to_if_held_down
    url: https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-held-down/
    publisher: Karabiner-Elements
    accessed: 2026-12-21
last_reviewed: 2026-12-21
related_terms:
  - home-row-mods
  - tap-hold
  - mod-tap
  - tapping-term
  - permissive-hold
  - hold-on-other-key-press
  - modifier-key
  - home-row
  - qmk
  - zmk
  - kanata
  - karabiner-elements
related:
  - article:what-are-keyboard-layers
  - article:what-are-ortholinear-and-split-keyboards
  - article:typing-ergonomics-and-rsi
keywords:
  - what are home row mods
  - home row mods explained
  - home row mods qmk
  - home row mods zmk
  - home row mods kanata
  - home row mods karabiner
  - tap hold key
  - mod tap
  - tapping term
  - permissive hold
  - GACS vs CAGS
  - home row mods misfires
pages:
  - ergoptia
  - ergoptia-features
  - ergoptia-installation
---

Ctrl, Shift, Alt and the Windows or Command key sit at the edges of a normal
keyboard. To press Ctrl+C you stretch a pinky to a corner or move your whole
hand. Home row mods move those keys under your fingers, onto the letters you
already rest on. This article explains how that works, why it can go wrong,
and which settings make it reliable.

## What is a tap-hold key?

A [tap-hold](term:tap-hold) key does two jobs. A short press, a _tap_, sends
one thing. A long press, a _hold_, sends another. The keyboard or a program
decides which one you meant by watching the time and the other keys around
it.

The most common kind is a [mod-tap](term:mod-tap): a key that types a normal
character when tapped and acts as a [modifier key](term:modifier-key) when
held. The QMK firmware documentation puts it simply: a mod-tap key "acts like
a modifier when held, and a regular keycode when tapped". In QMK you write it
as `MT(MOD_LCTL, KC_A)`, or with a shortcut such as `LCTL_T(KC_A)`. ZMK, another
keyboard firmware, calls the same idea a hold-tap and ships a ready behavior,
`&mt`, written like `&mt LSHIFT A`.

A close cousin is the [layer-tap](term:layer-tap), which switches to another
[layer](term:layer) when held. Layers have their own article:
[What are keyboard layers?](article:what-are-keyboard-layers).

::demo{name="tap-hold-timeline"}

## What are home row mods?

[Home row mods](term:home-row-mods) are mod-taps placed on the eight letter
keys of the [home row](term:home-row), where your fingers rest when you
[touch type](term:touch-typing). Each finger gets one modifier, mirrored on
both hands. On a [QWERTY](term:qwerty) keyboard that means A, S, D and F on the
left and J, K, L and ; on the right.

When you tap those keys, you type letters as usual. When you hold one and press
another key, you get a shortcut. Holding F and tapping C could be Shift+C or
Ctrl+C, depending on the order you chose.

::demo{name="home-row-mods-demo"}

### What do GACS and CAGS mean?

The four letters name the modifier on each finger, from the pinky to the index
finger:

- **GACS**: GUI (the Windows or Command key) on the pinky, Alt on the ring
  finger, Ctrl on the middle finger, Shift on the index finger. On QWERTY that
  is A = GUI, S = Alt, D = Ctrl, F = Shift, mirrored on ; L K J.
- **CAGS**: Ctrl on the pinky, Alt on the ring finger, GUI on the middle
  finger, Shift on the index finger.

The widely read guide to home row mods by precondition recommends GACS for
Windows and Linux and says "CAGS is to MacOS as GACS is to Windows/Linux/BSD".
On a Mac the Command key does the work Ctrl does elsewhere, so it deserves the
strong middle finger. The guide also discusses GASC. It calls the ordinary bottom-row
order read as a line (Shift, Ctrl, GUI, Alt) a poor choice that overloads the
pinky. These are conventions, not rules: pick the order that puts the modifiers
you use most on the fingers you trust most.

## Are home row mods worth it?

They are worth a try if shortcuts fill your day, if your keyboard has few keys, or if you dislike
reaching for its corners. They suit you less if you type fast and mostly prose, or if you want a
setting that works without any tuning. People who keep them give three reasons.

- **Less reaching.** Shortcuts no longer need a pinky stretched to a corner.
  Both hands stay on the home row.
- **Both hands share the work.** Because each modifier exists on both hands,
  you can hold it with one hand and press the letter with the other.
- **Small keyboards.** A [compact keyboard](term:compact-keyboard) or a
  [split keyboard](term:split-keyboard) with few keys may have no room for
  eight separate modifiers. See
  [What are ortholinear and split keyboards?](article:what-are-ortholinear-and-split-keyboards).

Some people choose them for comfort. There is no strong study showing that
home row mods prevent pain or injury, so treat comfort claims as personal
experience, not medical advice. If typing hurts, see a health professional;
[Typing ergonomics and RSI](article:typing-ergonomics-and-rsi) summarizes what
medical sources say.

## Why do home row mods trigger by mistake?

The hard part is timing. A letter key on the home row is pressed thousands of
times a day, and fast typists do not lift one key before pressing the next.
They _roll_: the next key goes down while the previous one is still held for a
few milliseconds. A tap-hold key cannot know, at the moment you press it,
whether you are about to type a word or a shortcut. It has to wait and guess.

That causes three common problems:

1. **Misfires.** You type "as" quickly. S goes down before A comes up, and the
   keyboard reads it as "hold A (a modifier) + S", a shortcut you never meant.
2. **Delayed letters.** While the key waits to decide, nothing appears. If the
   wait is long, letters feel slow or arrive late.
3. **Missed holds.** You meant a shortcut but released too fast, so you get a
   letter instead.

precondition's guide lists more traps. A key tapped and then held again can
auto-repeat its letter (it gives "camelllll" as an example). Some settings
interact badly with mouse clicks. Everyone who uses home row mods tunes them to
their own speed.

## Which settings make home row mods reliable?

Each tool names its settings differently. Here are the main ideas, with the
names used by QMK and ZMK.

### Tapping term

The [tapping term](term:tapping-term) is the time after which a press counts as
a hold. QMK calls it `TAPPING_TERM`; ZMK calls it `tapping-term-ms`. Both
documents give a default of 200 ms. precondition's guide calls it the essential
setting and notes that most people pick a value between 150 and 220 ms. They
lower it slowly rather than starting too low. A longer term means fewer
accidental holds but a slower hold; a shorter term means the opposite. QMK can
also set the term per key (`TAPPING_TERM_PER_KEY`), which helps because a pinky
is slower than an index finger.

### Permissive hold

With [permissive hold](term:permissive-hold), QMK chooses the hold as soon as
another key is pressed _and released_ while the tap-hold key is still down,
even before the tapping term ends. That matches a real shortcut: you hold F,
tap C, then let go of F. A roll usually releases the first key first, so it
stays a tap. ZMK's closest equivalent is the `balanced` flavor, and kanata's
is `tap-hold-release`. The guide says permissive hold helps with a high
tapping term but can cause misfires with a low one.

### Hold on other key press

[Hold on other key press](term:hold-on-other-key-press) chooses the hold the
moment any other key goes down. It makes shortcuts instant, which suits a
thumb key or a dedicated modifier. On letters it turns every roll into a
shortcut, which is why the guide calls it "strongly discouraged" for home row
mods. QMK names it `HOLD_ON_OTHER_KEY_PRESS`; ZMK's `hold-preferred` flavor
and kanata's `tap-hold-press` behave the same way.

### Quick tap

If you tap a key and press it again right away, you probably want to repeat the
letter, not hold a modifier. QMK's `QUICK_TAP_TERM` and ZMK's `quick-tap-ms`
define that window. The guide suggests a low value or zero for home row mods,
which stops a letter from auto-repeating when you meant a hold.

### Ignoring holds while you type fast

During a burst of typing you almost never want a modifier. ZMK's
`require-prior-idle-ms` makes a hold-tap always tap when it is pressed soon
after another key. QMK's newer **Flow Tap** (`FLOW_TAP_TERM`) does the same:
it forces the tap for keys pressed shortly after another one. This single
setting removes many misfires.

### Opposite-hand rules

Most real shortcuts use two hands: hold a modifier with the left hand, press a
letter with the right. Most misfires happen inside one hand, during a roll.
Several tools use that:

- QMK's **Chordal Hold** (`CHORDAL_HOLD`) settles a tap-hold key as a tap when
  the next key is on the same hand.
- ZMK's positional hold-tap, `hold-trigger-key-positions`, lists the keys that
  may trigger the hold; other keys give a tap. Its `hold-trigger-on-release`
  option still lets same-hand modifiers combine.
- kanata's `tap-hold-opposite-hand` resolves to the hold when a key of the
  other hand is pressed, using a `defhands` block that says which keys belong
  to which hand.
- precondition's guide describes "bilateral combinations", a community
  add-on by Manna Harbour built on the same idea.

Kanata has the same prior-idle idea, `require-prior-idle`, described in its
configuration guide as equivalent to ZMK's.

ZMK's own page includes a "timeless home row mods" example that combines the
`balanced` flavor, `require-prior-idle-ms` and positional hold-taps.

## What else can go wrong with home row mods?

Timing is the main problem, not the only one.

- **Mouse clicks.** A mod-tap sends its modifier only once it has decided that
  you are holding it, so Shift+click can lag. QMK's **Speculative Hold** is
  made to remove that delay. precondition's guide adds that keyboard firmware
  cannot see your mouse clicks.
- **Menus that open by themselves.** Tapping Alt or the Windows key alone can
  open a menu. precondition's guide warns about this with QMK's "retro tap"
  setting.
- **Key repeat.** In Karabiner-Elements, a `to_if_alone` key sends its press
  and release together, so it cannot auto-repeat.

QMK's documentation says there is no single perfect configuration for home row
mods. Its suggested starting point uses a 250 ms tapping term with permissive
hold and opposite-hand rules.

## Can you use home row mods on Windows or a Mac without a special keyboard?

Yes, with a program such as kanata or Karabiner-Elements, but a programmable keyboard helps. There are two places where home row mods can live.

### In the keyboard's firmware

[Keyboard firmware](term:keyboard-firmware) is the program inside the
keyboard. [QMK](term:qmk) and [ZMK](term:zmk) run on many custom and
enthusiast boards. The keyboard itself sends "Ctrl" or "a" to the computer, so
it works on every operating system, without any software, and on any
computer you plug it into. The catch: your keyboard must support that
firmware.

### In software on the computer

Software can read your keys and rewrite them before applications see them, so
it works with an ordinary laptop keyboard.

- [kanata](term:kanata) runs on Windows, macOS and Linux and has a whole family
  of tap-hold actions: `tap-hold`, `tap-hold-press`, `tap-hold-release`,
  `tap-hold-release-keys`, `tap-hold-except-keys` and `tap-hold-opposite-hand`.
- [Karabiner-Elements](term:karabiner-elements) on macOS builds tap-hold keys
  from two parts of a rule. The part `to_if_alone` says what to send when the
  key is pressed alone. The part `to_if_held_down` says what to send when it is
  held.
- [AutoHotkey](term:autohotkey) on Windows can script tap-hold behavior, but
  you write the timing logic yourself.

Software runs one step later than firmware, so it has to be careful not to
add delay. It also only works on computers where you installed it.

### What does Ergoptia do?

[Ergoptia](page:ergoptia), the free companion app of the
[Ergopti](term:ergopti) layout, includes its own tap-hold engine on Windows,
macOS and Linux {{data:platforms.ergoptia.linux.badge}}. It is worth being precise about what it does:

- **Home row mods, if you turn them on.** They are off by default, because a letter that waits
  should be your choice. A window sets them: GACS on Windows and Linux and CAGS on macOS to
  begin with, GASC and others ready-made, or your own modifier for each key.
- **Built to avoid misfires.** By default a modifier only acts on keys of the other hand. A letter
  typed right after another one is always a letter, and so is a key you tap and press again.
  Otherwise the letter waits: it becomes a modifier when a key of the other hand is pressed and
  released under it, or when you hold it long enough. You can change each delay, and the window has a field
  where every letter you type says what it became, and why.
- **Callum mods, for those who want no waiting at all.** Your letters stay plain, and the home row
  gives [one-shot modifiers](term:callum-mods) while you hold a layer key.
- **Tap-holds around the letters.** They have their own settings, and sit at the edges of the letter
  block: Caps Lock, Tab, Escape, Shift, Ctrl, Alt,
  AltGr, Space, Enter, Backspace and Delete. Depending on the system, the
  Windows, Command, Option or Fn keys join them. The shipped defaults turn
  Caps Lock into Enter when tapped and Ctrl when held (Command on macOS). They
  make the left Alt key (the left Command key on macOS) Backspace when tapped
  and a navigation layer when held. Every key, action and delay can be changed
  from the menu.
- **One delay for those keys.** They all follow one tap-or-hold threshold,
  {{data:tap_hold.ergoptia.default_activation_ms}} ms by default, until you give
  a key its own.
- **Windows and Linux.** Ergoptia's own engine takes the hold at key-down for
  most keys, so a shortcut or a click works at once. A release counts as a tap
  only if it comes within the threshold with no other key in between. Keys that
  sit inside the flow of text, such as Space, Enter or Backspace, are decided by
  the order of the releases. It is a tap when the key comes up first or when you
  are rolling on to a second key. It is a hold when the key pressed under it
  comes up first. That is the same idea as permissive hold. On Windows the
  engine is built on AutoHotkey; on Linux {{data:platforms.ergoptia.linux.badge}} it reads the keyboard
  through the kernel's evdev interface and writes through uinput.
- **macOS.** Ergoptia generates rules for Karabiner-Elements, which handles the
  keys below the level of applications. For the keys around the letters, these rules do not look at the order of releases, so very fast
  chords on the typing keys become taps instead of holds.

The [Ergoptia features page](page:ergoptia-features) shows the defaults for each system. If your keyboard runs QMK or ZMK, home
row mods in the firmware have one advantage over any program: they follow the keyboard to every computer.

## How do you start with home row mods?

1. **Pick a tool.** Use your keyboard's firmware if it runs QMK or ZMK.
   Otherwise try a program: Ergoptia, kanata, or Karabiner-Elements on a Mac.
2. **Pick an order.** GACS on Windows and Linux, CAGS on macOS, is a common
   start. Mirror it on both hands.
3. **Start safe.** Keep the default tapping term or a little more. Turn on the
   options that favor taps while typing (flow tap or prior-idle, opposite-hand
   rules). Avoid hold on other key press on letters.
4. **Use the other hand.** Hold the modifier on one hand and press the key on
   the other. It is the habit that makes misfires rare.
5. **Change one setting at a time.** Type normally for a few days, note when a
   misfire happens, then adjust only the setting that explains it.
6. **Expect a learning period.** Your fingers need time to release keys
   cleanly. Some people keep one or two ordinary modifiers, often Shift on a
   thumb key, alongside home row mods.

## What should you remember?

- A tap-hold key types one thing on a tap and another on a hold; a mod-tap's
  hold is a modifier.
- Home row mods put Ctrl, Shift, Alt and the OS key on the eight home-row
  letters, in an order such as GACS or CAGS.
- Their weak point is fast typing: rolls can look like shortcuts.
- Tapping term, permissive hold, quick tap, prior-idle or flow tap, and
  opposite-hand rules are the settings that fix most misfires.
- Firmware (QMK, ZMK) works everywhere with a supported keyboard; software
  (kanata, Karabiner-Elements) works with any keyboard on the computer where
  it is installed.
- [Ergoptia](page:ergoptia) offers home row mods on Windows, macOS and Linux
  {{data:platforms.ergoptia.linux.badge}}, off until you turn them on, and [Callum mods](term:callum-mods) as
  an alternative without any waiting.
