<!-- apps/site/src/web/content/learn/REVIEW.md -->

# Learn content: maintainer review

Claims of the Learn pages that have no source in this repository. Each line
names the file, the claim and the external source the page cites, or
"none". Check them, then delete the lines you accept; delete this file once
it is empty. A page whose claim you reject needs its text corrected.

## Articles on choosing, learning and metrics

- en/articles/how-to-choose-a-keyboard-layout.md: NF Z71-300 (2019) also defines a new French AZERTY, with BÉPO as its annex — https://bepo.fr/wiki/Accueil (says BÉPO is an annex of the norm for AZERTY)
- en/articles/how-to-choose-a-keyboard-layout.md: Colemak keeps Ctrl+Z/X/C/V and moves only 2 keys between hands — https://colemak.com/
- en/articles/how-to-choose-a-keyboard-layout.md: On Dvorak, C, V and Z move to the right hand — none (follows from the standard Dvorak layout; Windows lists United States-Dvorak at https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts)
- en/articles/how-to-choose-a-keyboard-layout.md: Windows built-in layouts include Colemak, French (Standard, BÉPO), United States-Dvorak — https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
- en/articles/how-to-choose-a-keyboard-layout.md: Windows sign-in screen layout may differ from the one used later — https://support.microsoft.com/en-us/windows/manage-the-input-and-display-language-settings-in-windows-12a10cb4-8626-9b77-0ccb-5013e0c7c7a2
- en/articles/how-to-choose-a-keyboard-layout.md: macOS adds layouts as input sources in Keyboard settings — https://support.apple.com/guide/mac-help/use-input-sources-to-type-in-other-languages-mchlp1406/mac
- en/articles/how-to-choose-a-keyboard-layout.md: Colemak-DH ships ISO, ANSI and matrix versions — https://colemakmods.github.io/mod-dh/
- en/articles/how-to-choose-a-keyboard-layout.md: Optimot targets traditional and 6-column ortholinear boards; French and English — https://optimot.fr/
- en/articles/how-to-choose-a-keyboard-layout.md: Ergo-L targets French, English and code, keeps main shortcuts — https://ergol.org/
- en/articles/how-to-choose-a-keyboard-layout.md: Dvorak's 35% speed claim (1943) questioned by later authors; 16 participants 40 s on QWERTY vs 181 s on Dvorak after 5 trials — https://stacks.cdc.gov/view/cdc/216747 (Anderson et al., Human Factors 2009)
- en/articles/how-to-learn-a-new-keyboard-layout.md: 25 recruited, mean QWERTY 63 wpm; 40 s vs 181 s; split fixed-angle within ~5% after 5 trials; learning mostly cognitive, reverting to QWERTY — https://stacks.cdc.gov/view/cdc/216747
- en/articles/how-to-learn-a-new-keyboard-layout.md: Dan Kelch (2 Feb 2019) ~1 month to QWERTY-equal speed on Colemak — https://spin.atomicobject.com/switching-to-colemak/ (anecdote)
- en/articles/how-to-learn-a-new-keyboard-layout.md: Hidde Wieringa (22 Jun 2019) ~2 months after full switch, ~5 months after starting; not a touch typist before — https://dev.to/hiddewie/from-qwerty-to-colemak-1nmo (anecdote)
- en/articles/how-to-learn-a-new-keyboard-layout.md: Colemak advice: 10 min/day for a couple of months, switch at 2/3 speed, 97% accuracy, don't relabel keys, first 10 days hard, 5–10 min QWERTY/day, look at keyboard on QWERTY — https://colemak.com/Learn
- en/articles/how-to-learn-a-new-keyboard-layout.md: Most Colemak learners keep QWERTY; some see a small lasting drop — https://colemak.com/FAQ
- en/articles/how-to-learn-a-new-keyboard-layout.md: Rollover is surprisingly common and can indicate faster typing (168,000 volunteers) — https://userinterfaces.aalto.fi/136Mkeystrokes/
- en/articles/how-to-learn-a-new-keyboard-layout.md: Plateau advice (change material, slow down, weak keys) — none (labelled as untested common advice)
- en/articles/how-to-learn-a-new-keyboard-layout.md: keybr starts with frequent letters, adds letters at target speed, per-key stats, weakest keys — https://github.com/aradzie/keybr.com
- en/articles/how-to-learn-a-new-keyboard-layout.md: Monkeytype test modes, punctuation/number modes, live wpm/accuracy — https://github.com/monkeytypegame/monkeytype
- en/articles/how-to-learn-a-new-keyboard-layout.md: NHS lists typing among repetitive activities linked to RSI; see a GP if symptoms persist or worsen — https://www.nhs.uk/conditions/repetitive-strain-injury-rsi/
- en/articles/typing-metrics-explained.md: Same-finger pairs ~80 ms slower and same-hand pairs 30–60 ms slower than different-hand pairs (older studies summarised) — https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
- en/articles/typing-metrics-explained.md: WPM = length in 5-character words / time first-to-last keypress; mean 51.56 (SD 20.2); uncorrected error rate = edit distance / longer length, mean 1.167% — https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
- en/articles/typing-metrics-explained.md: Typing tests often also count errors fixed with Backspace — none
- en/articles/typing-metrics-explained.md: Ergo-L analyser: no global score, judge by worst criterion, five criteria incl. scissors/LSB, Goodhart quote — https://ergol.org/stats/
- en/articles/typing-metrics-explained.md: Workman and Colemak-DH aim to reduce sideways moves to centre columns — https://workmanlayout.org/ , https://colemakmods.github.io/mod-dh/
- en/articles/typing-metrics-explained.md: Dvorak patent aims at "more evenly distributed labor for the individual fingers and the two hands" — https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/2040248
- en/articles/typing-metrics-explained.md: genkey, Oxeylyzer, keycraft let you adjust weights; KLA combines distance, finger use, same-finger and same-hand — GitHub READMEs and https://patorjk.com/keyboard-layout-analyzer/ (formula detail from docs/design/analyser-scores.md)

## Articles on French, ergonomics, custom layouts and split boards

- how-to-type-french-on-a-keyboard.md: the legacy AZERTY apostrophe key types the straight apostrophe U+0027, not U+2019 — none (Microsoft's kbdfr page is interactive and could not be read as text)
- how-to-type-french-on-a-keyboard.md: Windows treats AltGr like Ctrl + Alt — docs/design/layout-windows-dll.md (AltGr column = Ctrl+Alt), no external page cited
- how-to-type-french-on-a-keyboard.md: classic AZERTY has direct keys for é è ç à ù and one dead key for ^ and ¨ — none (common knowledge; Microsoft kbdfr page not text-readable)
- how-to-type-french-on-a-keyboard.md: Apple's French layout places several symbols on other keys than the PC one — xkeyboard-config symbols/fr has a separate "French (Macintosh)" variant (indirect evidence only)
- how-to-type-french-on-a-keyboard.md: many French references use a normal no-break space before ":" and a narrow one before ; ! ? — https://fr.wikipedia.org/wiki/Espace_fine_ins%C3%A9cable (secondary); Ergopti's keylayout does the same
- how-to-type-french-on-a-keyboard.md: US-International and Canadian Multilingual Standard layouts add accents to a QWERTY base — https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts (lists the layouts; QWERTY base not stated in text)
- how-to-type-french-on-a-keyboard.md: Compose sequences o e -> œ, < < -> «, ' E -> É — https://gitlab.freedesktop.org/xorg/lib/libx11/-/raw/master/nls/en_US.UTF-8/Compose.pre
- typing-ergonomics-and-rsi.md: all medical statements quote NHS, MedlinePlus, NIOSH, HSE, OSHA, Cochrane and PubMed abstracts (sources listed); the 2026 Cochrane review (CD014644.pub2) is cited through Cochrane's news item only, the review page returned 403
- how-to-make-a-custom-keyboard-layout.md: MSKLC builds the DLL with a setup package — none (MSKLC download page only says it creates or modifies layouts)
- how-to-make-a-custom-keyboard-layout.md: Michael Kaplan "wrote at length about MSKLC's internals" (his role on MSKLC not stated on the archived page) — https://archives.miloush.net/michkap/archive/2004/12/17/323257.html
- how-to-make-a-custom-keyboard-layout.md: TN2056's .keylayout format is still what macOS reads — none beyond Ukelele producing .keylayout for macOS 12+ (https://software.sil.org/ukelele/)
- how-to-make-a-custom-keyboard-layout.md: Sway/Hyprland take the layout in their config file; GNOME/KDE pick it in settings — Ergopti Linux installation page (repo), no external page
- how-to-make-a-custom-keyboard-layout.md: keyd works at evdev/uinput level independent of X11 — https://raw.githubusercontent.com/rvaiya/keyd/master/README.md
- how-to-make-a-custom-keyboard-layout.md: firmware still needs a system layout to type é — none (general knowledge; QMK/ZMK can also send Unicode in some setups, hence "usually")
- what-are-ortholinear-and-split-keyboards.md: row stagger exists to let typewriter levers pass — https://en.wikipedia.org/wiki/QWERTY and https://en.wikipedia.org/wiki/Keyboard_layout (secondary); Sholes patent cited for the 1878 date only (scanned PDF not read)
- what-are-ortholinear-and-split-keyboards.md: 60% / 40% size names (60% drops F-keys, arrows, numpad; 40% also drops number row) — none
- what-are-ortholinear-and-split-keyboards.md: Corne has 3x6 + 3 thumb keys per half, 42 keys total — https://raw.githubusercontent.com/foostan/crkbd/main/README.md ("per half" and the total are inferred)
- what-are-ortholinear-and-split-keyboards.md: ortholinear boards cause weeks of misses for new users; trade-off table (price, learning, portability) — none
- what-are-ortholinear-and-split-keyboards.md: no comparable trial of ortholinear or column-staggered boards alone was found — none (our search result, not a source)

## Glossary: layouts, typing and ergonomics

- qwerty.md: Sholes, Glidden and Soule patented a type-writing machine in 1868 (US 79,265) — https://patents.google.com/patent/US79265A/en
- qwerty.md: layout sold on Sholes and Glidden typewriter by E. Remington and Sons from 1874; Remington No. 2 of 1878 first with Shift; 1878 patent layout differs slightly from today's; origin debated (Densmore bigram study vs telegraph operators) — https://en.wikipedia.org/wiki/QWERTY
- qwerty.md: on QWERTY `ed`/`de` both typed by the left middle finger — none (standard finger assignment)
- azerty.md: AZERTY appeared in France at end of 19th century, exact origin unknown; France and Belgium have own versions — https://en.wikipedia.org/wiki/AZERTY
- azerty.md: Windows lists the classic layout as "French (Legacy, AZERTY)" — https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
- azerty.md: classic AZERTY makes accented capitals, œ/æ and guillemets hard to type — https://www.afnor.org/en/news/electrotechnologies/french-keyboard-voluntary-standard/
- qwertz.md: QWERTZ used across German-speaking Europe, Central Europe, Balkans; German version has ü ö ä ß and @ € { } on AltGr; Swiss adds é è à — https://kbdlayout.info/kbdgr , https://en.wikipedia.org/wiki/QWERTZ
- afnor-azerty.md: NF Z71-300 published early April 2019, voluntary, two layouts (optimised AZERTY and BÉPO), letters and digits stay, ~60 extra characters via modes — AFNOR news page and https://norme-azerty.fr/
- afnor-azerty.md: project started late 2015 at request of DGLFLF; researchers optimised placement — https://norme-azerty.fr/
- afnor-azerty.md: Windows 11 lists "French (Standard, AZERTY)" — Microsoft Learn; "few physical keyboards sold with the new labels" — none (remove if unwanted)
- bepo.md: name from first keys B É P O — none (obvious from the layout); created 2003 — AFNOR news page; Ergodis maintains it, normalised 2019 in NF Z71-300, characters list — https://bepo.fr/wiki/Accueil
- bepo.md: Windows 11 ships "French (Standard, BÉPO)" — Microsoft Learn
- dvorak.md: patent filed 21 May 1932, granted 12 May 1936, US 2,040,248, Dvorak and Dealey — https://patents.google.com/patent/US2040248A/en ; Dvorak educational psychologist and professor of education; vowels on left home row; included in all major OSes — https://en.wikipedia.org/wiki/Dvorak_keyboard_layout
- dvorak.md: Workman's author dislikes Dvorak's load on the weak right-hand fingers — https://workmanlayout.org/
- colemak.md: Shai Coleman, released 1 Jan 2006, two keys change hands, Ctrl+Z/X/C/V unchanged, public domain, pre-installed on macOS/Linux — https://colemak.com/ , https://colemak.com/FAQ ; Windows 11 lists Colemak — Microsoft Learn
- colemak.md: "best-known critique is centre-column use" — workmanlayout.org and colemakmods mod-dh page (critique stated there), "best-known" is an editorial judgement
- colemak-dh.md: all facts (D/H moved, G back to QWERTY place, ~half centre-column use, angle mod, SteveP Oct 2014, revision May 2017, ISO/ANSI/matrix, DHm) — https://colemakmods.github.io/mod-dh/ ; "unofficial variant" — https://colemak.com/
- workman.md: OJ Bucao, 6 Sept 2010 (Labor Day), RSI, pros and cons, 21 vs 17 letters, Workman-P — https://workmanlayout.org/
- ergo-l.md: made by QWERTY-Lafayette and Bépo members, FR+EN+code, digits direct, shortcuts kept, French characters without AltGr, optional code symbol layer, 33 to 105 keys, own analyser, 1.0.0 announced 2024-05-23 after 4+ years — https://ergol.org/ (ergo-l.com was unreachable through the proxy)
- optimot.md: Patrick Jamet, CC BY-NC-SA, FR+EN, traditional and 6-column ortholinear, ~2,500 characters — https://optimot.fr/ ; symbols on top row instead of digits — repo apps/site/src/web/routes/ergopti/presentation/chiffres_acces_direct.svelte and informations/genese_sources.svelte
- angle-mod.md: all facts (first developed 2007 by Colemak users, Z/X/C fingers, ISO vs ANSI, "angle cheat", part of Colemak-DH) — https://colemakmods.github.io/ergonomic-mods/angle.html
- wide-mod.md: all facts — https://colemakmods.github.io/ergonomic-mods/wide.html
- home-row.md: bumps on F/J (raised dot or bar on index home keys) — https://en.wikipedia.org/wiki/Touch_typing ; AZERTY home row QSDF JKLM — repo ergopti/presentation/distance_doigts_touches.svelte
- home-position.md: fast typists keep hands in one place — https://userinterfaces.aalto.fi/how-we-type/
- touch-typing.md: Frank E. McGurrin reportedly invented home-row touch typing in 1888 — https://en.wikipedia.org/wiki/Touch_typing ; 2016 Aalto study findings — https://userinterfaces.aalto.fi/how-we-type/
- hunt-and-peck.md: definition, one or two index fingers, may prevent seeing typed text — https://en.wikipedia.org/wiki/Typing ; strategies in between — Aalto how-we-type
- words-per-minute.md: 5-character word since early 1900s typing competitions, 43-char/20 s example giving 25.2 wpm, "wpm" unit vs "entry speed" variable — https://www.yorku.ca/mack/RN-TextEntrySpeed.html
- typing-accuracy.md: speed-accuracy trade-off — MacKenzie note; keystroke classes C/IF/F/INF by Soukoreff and MacKenzie — https://en.wikipedia.org/wiki/Typing ; 168,000 volunteers, faster typists make fewer errors — https://userinterfaces.aalto.fi/136Mkeystrokes/
- typing-accuracy.md: advice "aim for clean typing first" — none (general learning advice)
- learning-plateau.md: Bryan and Harter 1899, Morse receiving curve plateaus and their explanation — https://gwern.net/doc/psychology/spaced-repetition/1899-william.pdf ; application to keyboard layouts — none (analogy, flagged as such in the text)
- typing-test.md: 500-phrase set by MacKenzie and Soukoreff — https://www.yorku.ca/mack/chi03b.html ; 136M keystrokes, 168,000 volunteers, rollover — Aalto 136Mkeystrokes ; Ergotype description — repo docs/glossary.md
- guillemets.md: U+00AB/U+00BB names, "chevrons", usually opening/sometimes closing — https://www.unicode.org/charts/PDF/U0080.pdf ; French spacing ~1/4 em no-break — https://www.debian.org/international/french/typographie ; OQLF no-break space inside — OQLF page
- narrow-no-break-space.md: U+202F = narrow no-break space, width of thin space — https://www.unicode.org/charts/PDF/U2000.pdf ; French spacing values — Debian page ; OQLF prefers no space before ? ! ; — OQLF Types d'espacement ; BÉPO includes espace fine insécable — https://bepo.fr/wiki/Accueil ; Ergopti adds a no-break space before ; : ? ! on Shift — repo ergopti/presentation/espace_insecable_automatique.svelte (which no-break character Ergopti emits was not checked)
- repetitive-strain-injury.md: all symptom/cause/recovery statements — https://www.nhs.uk/conditions/repetitive-strain-injury-rsi/ ; alternative-keyboard evidence caveat — OSHA keyboards eTool
- carpal-tunnel-syndrome.md: anatomy, symptoms, causes, "researchers aren't sure whether long-term typing leads to CTS" — https://medlineplus.gov/carpaltunnelsyndrome.html ; worse at night, diagnosable — NHS ; pressure vs posture and "evidence is mixed" — https://pmc.ncbi.nlm.nih.gov/articles/PMC2649727/
- neutral-wrist-posture.md: OSHA definitions and advice (fetched with WebFetch; curl gets 403) — OSHA eTool pages ; 0°/0° neutral, pressure lowest near neutral — PMC2649727
- ulnar-deviation.md: ulna on little-finger side; standard keyboard narrower than shoulders so hands angle outward — none (basic anatomy/explanation) ; split keyboard height/15° opening angle findings — https://stacks.cdc.gov/view/cdc/216459
- wrist-extension.md: OSHA too-low/tilted keyboard causes extension; extension raises carpal tunnel pressure; 0 to -4° slope least extension — OSHA, PMC2649727, CDC Stacks 216459
- tenting.md: flat keyboard means forearm pronation and tenting rotates hands toward thumbs-up — none (biomechanical explanation; Rempel 2009 measured pronation but this mechanism is not quoted) ; 14° gabled, mixed slope/angle effects — CDC Stacks 216459
- microbreak.md: McLean 2001 results (abstract read via NCBI E-utilities; pubmed.ncbi.nlm.nih.gov returned 203 to curl, doi.org resolves 200 to Elsevier) — https://doi.org/10.1016/s0003-6870(00)00071-5 ; Henning 1989 NIOSH study conclusion — https://stacks.cdc.gov/view/cdc/205111 ; OSHA change position advice — OSHA positions eTool
- ergopti.md: started early 2022, author long-time BÉPO user, Optim7 variants of Optimot, HyperTexte, name meaning — repo ergopti/informations/genese_sources.svelte ; goals, digits on top row, AltGr symbol layer — repo presentation/\*.svelte ; Ctrl shortcuts on left hand — README.md ; E on middle finger trade-off — repo informations/autocritiques.svelte ; MIT — repo informations/licence.svelte

## Glossary: input and text expansion

- en/glossary/one-shot-key.md: one-shot keys are often confused with the operating systems' "Sticky Keys" accessibility setting — none (QMK says such keys are "usually called Sticky keys"; Wikipedia Dead_key lists Sticky keys as an accessibility feature)
- en/glossary/compose-key.md: PC keyboards have no Compose key; users pick right Alt, Menu or Caps Lock in keyboard settings — https://en.wikipedia.org/wiki/Compose_key (secondary; names right Windows key, AltGr, Ctrl as common choices)
- en/glossary/compose-key.md: Compose Character key introduced by DEC on the LK201 in 1983 — https://en.wikipedia.org/wiki/Compose_key (secondary only)
- en/glossary/compose-key.md: Windows and macOS do not offer a Compose key by default; third-party tools add one — https://en.wikipedia.org/wiki/Compose_key (secondary only)
- en/glossary/altgr.md: Windows treats Ctrl+Alt as AltGr — https://en.wikipedia.org/wiki/AltGr_key (secondary; AutoHotkey Hotkeys page supports AltGr = LCtrl+RAlt)
- en/glossary/altgr.md: French AZERTY AltGr+E types € — https://learn.microsoft.com/en-us/globalization/keyboards/kbdfr (interactive drawing, not text)
- en/glossary/symbol-layer.md: French AZERTY AltGr+à gives @ — https://learn.microsoft.com/en-us/globalization/keyboards/kbdfr (interactive drawing, not text)
- en/glossary/dead-key.md: on French AZERTY the key right of P is a circumflex dead key — none (well-known layout fact)
- en/glossary/number-layer.md: common number-layer patterns (numpad on the right hand, 0 on a thumb) — none (illustrative)
- en/glossary/navigation-layer.md: some communities call it the "extend" layer — none
- en/glossary/magic-key.md: Ikcelaks calls it the "magic" key in Magic Sturdy, built on QMK Alternate Repeat Key; L after R, Y after C/P/D/G/W — https://raw.githubusercontent.com/Ikcelaks/keyboard_layouts/main/README.md
- en/glossary/text-expansion.md: Text Replacements on Apple devices; Espanso on Windows, macOS, Linux — https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac, https://espanso.org/docs/

## Glossary: hardware

- qmk.md: QMK keycodes are 2-byte numbers, basic ones match HID codes, AVR atmega32u4 most common platform, split = one controller per half — https://docs.qmk.fm/reference_glossary, https://docs.qmk.fm/understanding_qmk, https://docs.qmk.fm/features/split_keyboard
- qmk.md: users of a layout on a QMK board usually keep the layout installed in the OS and use QMK for layers/thumb keys — none (general practice)
- zmk.md: MIT licence, Zephyr RTOS, BLE multi-device pairing, devicetree .keymap, &kp / &mt behaviours, central/peripheral split, left half central by convention, wired split still in development — https://zmk.dev/docs, https://zmk.dev/docs/keymaps, https://zmk.dev/docs/features/split-keyboards
- zmk.md: Kinesis Advantage360 Professional offers optional ZMK — https://kinesis-ergo.com/keyboards/advantage360/
- keyboard-firmware.md: firmware scans a matrix in an endless loop and sends HID codes, not characters — https://docs.qmk.fm/understanding_qmk, https://docs.qmk.fm/how_keyboards_work
- iso-keyboard.md: ISO Enter spans two rows; short left Shift with extra key; ISO/IEC 9995 position B00 used by US layout to widen Shift — https://en.wikipedia.org/wiki/ISO/IEC_9995, https://en.wikipedia.org/wiki/Keyboard_layout (iso.org pages returned 403, not opened)
- iso-keyboard.md: extra key is HID "Keyboard Non-US \ and |", typically near Left-Shift, French mapping < > — https://www.usb.org/sites/default/files/hut1_5.pdf (footnotes 9, 10)
- iso-keyboard.md: Windows VK_OEM_102 is that key on European ISO keyboards — https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes
- ansi-keyboard.md: standard ANSI-INCITS 154-1988; US boards 104 keys vs 105 elsewhere — https://en.wikipedia.org/wiki/Keyboard_layout, https://en.wikipedia.org/wiki/Computer_keyboard (no primary ANSI/INCITS page opened)
- jis-keyboard.md: JIS X 6002-1980; shorter space bar and Backspace for four extra keys; right Shift shorter — https://en.wikipedia.org/wiki/Keyboard_layout (no primary JIS page opened)
- jis-keyboard.md: HID Katakana/Hiragana/Zenkaku-Hankaku usages; VK IME convert/nonconvert; International keys present on Japanese keyboards — HUT 1.5 PDF, Microsoft virtual-key codes, Microsoft Keyboard Input Overview scancode table
- ortholinear-keyboard.md: "puts the keys on an orthogonal grid" — https://en.wikipedia.org/wiki/Ergonomic_keyboard
- ortholinear-keyboard.md: many ortholinear boards are compact and rely on layers; adjustment period after staggered boards; evidence on comfort limited — none
- columnar-stagger.md: columns shifted to compensate finger length — https://en.wikipedia.org/wiki/Ergonomic_keyboard; "columnar keyboards make it easier to reach above and below the home row" — https://www.zsa.io/moonlander, https://www.zsa.io/voyager
- columnar-stagger.md: column stagger usually comes with split and thumb cluster; scissors feel different; scores do not transfer between geometries — none
- row-stagger.md: row offset designed for typewriter linkages — https://en.wikipedia.org/wiki/Ergonomic_keyboard
- row-stagger.md: same-direction shift means left and right hands get different movements to the bottom row — none (follows from geometry)
- split-keyboard.md: split groups keys into sections to keep wrists straighter; tenting — https://en.wikipedia.org/wiki/Ergonomic_keyboard; QMK two controllers over TRRS/serial/I2C — https://docs.qmk.fm/features/split_keyboard; ZMK central/peripheral — https://zmk.dev/docs/features/split-keyboards
- split-keyboard.md: some splits fix halves in one case; research on comfort is mixed — none
- thumb-cluster.md: Advantage360 "ergonomic thumb clusters", Space/Backspace/Enter on thumbs — https://kinesis-ergo.com/keyboards/advantage360/; Moonlander "articulating thumb cluster" — https://www.zsa.io/moonlander
- thumb-cluster.md: Ergodox version puts Shift/CapsLock/Tab under thumbs, ISO cannot, Ergoptia tap-hold workaround; do not compare ISO and Ergodox scores — repository: apps/site/src/web/routes/ergopti/presentation/utilisation_une_main.svelte, ergopti/benchmarks/comment_comparer.svelte
- compact-keyboard.md: 104 US / 105 elsewhere, TKL, laptops reduced key set — https://en.wikipedia.org/wiki/Computer_keyboard; Voyager 52 keys "minimizes reach" — https://www.zsa.io/voyager; layer definition — https://docs.qmk.fm/reference_glossary
- compact-keyboard.md: compact boards help most when layers are well designed and thumbs carry layer keys — none

## Posts from the history pages

- ergopti-altgr-symbols-and-direct-numbers.md: the AltGr key sits to the right of the space bar — none (general keyboard knowledge; not in the source page)
- ergopti-altgr-symbols-and-direct-numbers.md: a dead key types nothing by itself and changes the next key — none in this post (repository glossary docs/glossary.md covers dead keys)
- what-ergopti-is-not-built-for.md: gloss of 1DFH as "every key at most one key away from the resting position" — none (derived from the expansion "1u Distance From Home" given in autocritiques.svelte)
- what-ergopti-plus-adds.md: Ergopti+ extras run in the Ergoptia app — repository: docs/memory/maintainer-decisions.md « Product names » and routes/ergoptia/ErgoptiExclusives.svelte (no external source)
- how-ergopti-got-its-name.md: "lien hypertexte" glossed as "a hyperlink" — none (translation)
- ergopti-licence-and-contact.md: "you can build your own layout from Ergopti's files as long as the notices come along" — https://opensource.org/license/mit (inference from the MIT terms)
- how-ergopti-began.md: Optim7 versions are documented on the author's BÉPO wiki user page — https://bepo.fr/wiki/Utilisateur:Adrien_Moyaux (the page names Optim7 and says it serves as an archive)

## Research posts 1 to 6

- en/posts/why-ergopti-puts-e-where-it-is.md: Optimot's left home row is A I E U (E on the middle finger) — repository KLA file packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json (third-party layout file; no Optimot version stated)
- en/posts/why-ergopti-puts-e-where-it-is.md: BÉPO 1.1 home row A U I E , / C T S R N — https://bepo.fr/wiki/Version_1.1 and xkeyboard-config symbols/fr bepo_afnor
- en/posts/sfb-versus-effort.md: carpalx model (triads, spaces removed, base = finger travel distance, finger penalties pinky 1 ring 0.5 index/middle 0, bottom row costlier than top, path classes 5 and 7, "very subjective") — https://mk.bcgsc.ca/carpalx/?typing_effort, https://mk.bcgsc.ca/carpalx/?model_parameters
- en/posts/sfb-versus-effort.md: BEAKL theory quotes, 5% column limits, three grid revisions (values transcribed from images in docs/research/layouts/beakl.md), AdNW/Opt — https://deskthority.net/wiki/BEAKL, https://deskthority.net/wiki/File:Keyboard_effort_grid.png
- en/posts/sfb-versus-effort.md: Halmak fitness (EFFORT_LIMIT 3,000,000; same-finger (prev effort+1)x10; same-hand x1; distance not in total), +134% README claim, private corpus — raw.githubusercontent.com kaievns/halmak README and keyboard-genetics README, src/config.js, src/runner.js, src/stats.js
- en/posts/sfb-versus-effort.md: semilin quotes ("somewhat superficial", "absolutely no reason ... above 2% SFB"), genkey weighted finger speed with skipgram decay — https://www.semilin.dev/blog/semimak, https://www.semilin.dev/blog/layout-quality
- en/posts/sfb-versus-effort.md: stevep99 2021 critique of carpalx, Workman and BEAKL effort models — https://forum.colemak.com/post/23833/ (year from docs/research/layouts/beakl.md)
- en/posts/sfb-versus-effort.md: "Around 2021, the AKL community moved the weight" to SFB/SFS — none (editorial summary of semimak.md and metrics.md)
- en/posts/what-french-needs-from-a-layout.md: Tempé corpus é 1.807%, apostrophe 1.359%, 1,616,343 characters — https://bepo.fr/wiki/Fréquence_des_caractères
- en/posts/what-french-needs-from-a-layout.md: AFNOR list of missing characters (accented capitals, Ç/« Ça », œ/æ, « », no-break space before ; : ! ? and in thousands, Ÿ in L'Haÿ-les-Roses) — https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
- en/posts/what-french-needs-from-a-layout.md: French typesetters often use a narrow no-break space before ; ! ? — none
- en/posts/what-french-needs-from-a-layout.md: Semimak you're/you'll/I'll ring-finger SFBs and the JQ variant — https://www.semilin.dev/blog/reflection-on-semimak
- en/posts/what-french-needs-from-a-layout.md: layout table (é, ç, « » per layout) — bépo Version_1.1/xkb bepo_afnor; Optimot KLA file; Ergo-L keymaps/fr/ergol.toml; xkb fr(afnor); ergopti.toml
- en/posts/what-french-needs-from-a-layout.md: Ergo-L and BÉPO 1.1 put the narrow no-break space on Shift+Space — ergol.toml [spacebar] shift = U+202F; xkb bepo_afnor SPCE
- en/posts/what-french-needs-from-a-layout.md: Ergo-L 1DFH and 2.5%–4.0% extra keystrokes — https://ergol.org/presentation/
- en/posts/what-french-needs-from-a-layout.md: "Many popular analysers describe only 30 keys" and cmini keeps missing characters in the denominator — none external (docs/research/layouts/metrics.md and \_tool-survey.md; cmini GitHub returned 403 so not cited)
- en/posts/dead-keys-1dfh-and-direct-accents.md: bépo dead-key counts (1 direct, 17 AltGr, 5 AltGr+Shift, 11 double press) — https://bepo.fr/wiki/Touches_mortes (counts derived by the fetch tool from the page's table, not stated as totals on the page)
- en/posts/dead-keys-1dfh-and-direct-accents.md: bépo's AltGr rationale quote ("a strong, mobile finger", no two presses) — https://bepo.fr/wiki/Pr%C3%A9sentation
- en/posts/dead-keys-1dfh-and-direct-accents.md: Optimot ^ single/double tables, circumflex the only dead key without Alt — https://optimot.fr/touches-mortes.html
- en/posts/dead-keys-1dfh-and-direct-accents.md: Ergo-L ★ rules, ★ opposite hand to E A C — https://ergol.org/presentation/
- en/posts/dead-keys-1dfh-and-direct-accents.md: same-key rate can rise with dead-key use — https://ergol.org/ressources/glossaire/
- en/posts/dead-keys-1dfh-and-direct-accents.md: "Compose is mostly an operating-system feature, not part of a layout" — none
- en/posts/dead-keys-1dfh-and-direct-accents.md: cost table (presses, same-finger risk, learning) and the three-case advice — none (editorial reasoning)
- en/posts/the-afnor-2019-azerty-standard.md: 2 April 2019, >3,000 comments, two opposite demands, 93% of positions kept — https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
- en/posts/the-afnor-2019-azerty-standard.md: "almost impossible to write correct French", paper of 14 January 2016 — culture.gouv.fr page
- en/posts/the-afnor-2019-azerty-standard.md: commission members, 122 characters/129 slots/46 old, five-billion-character corpus categories, 7,560 sequences, >630 CrowdFlower + ~270 volunteers, Gurobi integer programme, four criteria, Annex C musculoskeletal wording — https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf (curl gave 403; opened with WebFetch and read with pdftotext)
- en/posts/the-afnor-2019-azerty-standard.md: "written by HCI researchers who worked with the commission" — docs/research/layouts/azerty-afnor.md (Aalto, Inria, MPI, ETH per the draft)
- en/posts/the-afnor-2019-azerty-standard.md: classic vs AFNOR table (number row, bottom-row punctuation, ç/ù on AltGr, accented capitals AltGr+Shift, @ position) — xkeyboard-config symbols/fr afnor and basic
- en/posts/the-afnor-2019-azerty-standard.md: nearly 60 new characters, AltGr modes F/G/H, ¦ replaced by |, voluntary/no certification, Cherry prototype — next.ink article
- en/posts/the-afnor-2019-azerty-standard.md: LinuxFr commenters' criticisms (fr-oss compatibility, $, combining grave instead of backtick) — linuxfr.org news (comments)
- en/posts/dvorak-claims-and-the-fable-of-the-keys.md: patent filed 21 May 1932, granted 12 May 1936 — https://patents.google.com/patent/US2040248 (curl 503; opened with WebFetch)
- en/posts/dvorak-claims-and-the-fable-of-the-keys.md: TIME 35 million digraphs, ~10.5 million awkward, left hand 47% more work — time.com archive (curl 406; opened with WebFetch)
- en/posts/dvorak-claims-and-the-fable-of-the-keys.md: Navy 1944 figures, Strong study, Western Electric 1973, Oregon State 1978, Dvorak ran the Navy study per Strong's report — https://reason.com/archives/1996/06/01/typing-errors
- en/posts/dvorak-claims-and-the-fable-of-the-keys.md: Noyes 1988 criticism, RSI not verified, Paul David 1985 — https://en.wikipedia.org/wiki/Dvorak_keyboard_layout (secondary)
- en/posts/dvorak-claims-and-the-fable-of-the-keys.md: Colemak FAQ criticisms of Dvorak — https://colemak.com/FAQ

## Research posts 7 to 12

- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: Malt's paper title, date, corpus (1,013,232 words, 5,930,220 keystrokes, 481,200 occurrences of the 100 commonest words), Tables 6-10 values, hurdle definition — https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf and \_007.pdf, \_001.pdf (read as images)
- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: Hobday of PCD built the PCD-Maltron keyboard with Malt — https://www.maltron.com/maltron-history.html
- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: thumb E costs (no modifier/layer on that key, wide space bar must go) — https://precondition.github.io/pressing-e-with-the-thumb
- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: Wikipedia notes the Maltron article relies on sources close to the subject — https://en.wikipedia.org/wiki/Maltron_keyboard (secondary; taken from docs/research/layouts/maltron.md, not re-read)
- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: rates of 4.6 / 1.4 / 0.4 per 100 keystrokes — our arithmetic on Malt's Table 7 counts divided by 5,930,220
- apps/site/src/web/content/learn/en/posts/reproducing-lillian-malts-1977-tables.md: the Brown corpus is not in the repository; a reproduction test belongs in a maintainer tool reading the input at run time — docs/research/layouts/metrics.md (repository)
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: Semimak release 1 July 2021, "somewhat superficial", may example, gap weights 1, 1/2, 1/4 "arbitrary", eded dexterity test, "pioneer of DSFB" — https://www.semilin.dev/blog/semimak
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: "biggest oversight" ring columns; "What matters is not how well the layout fits the metrics..." — https://www.semilin.dev/blog/reflection-on-semimak and https://www.semilin.dev/blog/final-reflection-on-semimak (quotes taken from docs/research/layouts/semimak.md; pages returned 200 but text not re-read)
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: genkey MaxSkipgramSize = 10, DSFB = 0.5, SFB = 1.0, KPS per finger — https://raw.githubusercontent.com/semilin/genkey/master/config.toml
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: Oxeylyzer gaps up to 3, dsfb_ratio 0.11, "66% as important" — https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md (the tool survey says the code no longer uses 0.11)
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: AKL doc burn example, 1/0.5/0.25/0.125 scheme, YU pair / "you" skipgram — https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
- apps/site/src/web/content/learn/en/posts/same-finger-skipgrams-after-sfb.md: Semimak held the lowest SFS of any English layout — https://raw.githubusercontent.com/GalileoBlues/Recurva/main/README.md
- apps/site/src/web/content/learn/en/posts/scissors-four-definitions.md: AKL doc scissor definitions, "intrinsically subjective", left-hand steep angle, keysolve counts all ring-middle pairs — https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
- apps/site/src/web/content/learn/en/posts/scissors-four-definitions.md: Oxeylyzer scissors (2-row neighbours, im/in/ec excluded, qs/pl added) — https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
- apps/site/src/web/content/learn/en/posts/scissors-four-definitions.md: Ergo-L scissor rule (any 2 rows, pinky-ring any row except pinky home/ring top, extended scissor) — https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/code/layout-analyzer.js (main branch today, not the pinned commit 03c6c7c)
- apps/site/src/web/content/learn/en/posts/scissors-four-definitions.md: per-pair table (cr, ex, qs, aw, xr) under each rule — our application of the cited rules, none
- apps/site/src/web/content/learn/en/posts/redirects-and-bad-redirects-sturdy.md: Sturdy aims, quotes, base layer, rnts/stnd rejected, left index "slack" — https://oxey.dev/layouts/sturdy/index.html
- apps/site/src/web/content/learn/en/posts/redirects-and-bad-redirects-sturdy.md: Oxeylyzer generates Sturdy by default; Graphite fork; "ultralow redirect" — https://raw.githubusercontent.com/rdavison/graphite-layout/main/README.md
- apps/site/src/web/content/learn/en/posts/redirects-and-bad-redirects-sturdy.md: dfdfdf trigram argument, "redirects are the result of increasing rolling", H vs R/T with vowels, finger independence — https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
- apps/site/src/web/content/learn/en/posts/redirects-and-bad-redirects-sturdy.md: Semimak "extremely high redirect rate", "I am no alternation lover" — https://www.semilin.dev/blog/semimak
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: TIME 1933 quotes ("equal amounts of work", "no word or syllable") — https://time.com/archive/6752998/science-digraphic-typewriter/ (read with WebFetch; curl gets 406)
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: Dvorak vowels left / consonants right — https://en.wikipedia.org/wiki/Dvorak_keyboard_layout (secondary only, beside TIME)
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: Malt Tables 1, 2, 4 kps values and "all keyed faster" quote — https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_003.pdf and \_004.pdf
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: Dickens trigram speeds 118/107/104/121/110 wpm, "premature" — https://mathematicalmulticore.wordpress.com/2011/11/27/typing-data-preliminary-analysis/
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: inRoll -40, outRoll 5 — https://raw.githubusercontent.com/michaeldickens/Typing/master/values.c
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: Workman SHU quote; Colemak FAQ alternation quote — viralintrospection.wordpress.com Workman post; https://colemak.com/FAQ
- apps/site/src/web/content/learn/en/posts/rolls-or-alternation.md: Ergopti "rolls without sacrificing alternation", SNTR/NT/NTR, W on left index for WO/OW — https://ergopti.fr/ergopti/informations (repository: genese_sources.svelte, autocritiques.svelte)
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: Colemak 2006, Easy to learn rules — https://colemak.com/FAQ, https://colemak.com/Easy_to_learn
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: Bucao "moving too much laterally", HE quote — Workman post (viralintrospection.wordpress.com)
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: Shai "If you're twisting your wrists while typing, you're doing it wrong" (attributed to Shai via docs/research/layouts/colemak.md) — https://forum.colemak.com/post/6772
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: SteveP Nov 2014 "feels especially good" — https://forum.colemak.com/post/15897
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: Mod-DH changes, 8th/10th letters, "by about half" — https://colemakmods.github.io/mod-dh/
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: effort model (index rest 0.32u lower, lateral 2.0, finger factors, Fitts) — https://colemakmods.github.io/mod-dh/model.html
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: "almost home key quality", "estimations...", "A cynic might even argue..." — https://colemakmods.github.io/mod-dh/compare.html
- apps/site/src/web/content/learn/en/posts/why-colemak-dh-moved-d-and-h.md: CurlAngle standard — https://dreymar.colemak.org/ergo-mods.html

## Research posts 13 to 18

- apps/site/src/web/content/learn/en/posts/corpora-decide-layouts.md: the "more z in formal French" effect comes from the -ez verb ending of the polite "vous" forms (our gloss of the site's "vouvoiement") — none
- apps/site/src/web/content/learn/en/posts/generated-or-hand-made-layouts.md: Graphite and Gallium converging is read as both methods heading for the same few good arrangements (labelled as our reading) — none
- apps/site/src/web/content/learn/en/posts/reading-a-layout-readme-critically.md: Halmak's "+134%" read as about 2.34 times the text for the same simulated effort (labelled as our reading, from the code) — https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
- apps/site/src/web/content/learn/en/posts/reading-a-layout-readme-critically.md: Focal's category weights (SFB 25%, DSFB 10%, pinkies off home 20%, rolls in 10%, LSB, centre columns and redirects 0%) read from the designer's spreadsheet image — https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/ULC-Ultimate-Layout-Comparison-xlsx--Excel-13072024-223126.jpg
- apps/site/src/web/content/learn/en/posts/finger-strength-weights.md: genkey's current default dexterity line 1.5, 3.6, 4.8, 5.5 keys per second (pinky to index) — https://raw.githubusercontent.com/semilin/genkey/master/config.toml

## Research posts 19 to 24

- en/posts/magic-keys-adaptive-keys-and-combos.md: Hands Down AU/EO pairings cause around a third of Neu-family SFBs; AH→AU adaptive key; H-digraph combos remove ~80% of right-pinky H; command combos for undo/cut/copy/paste; "do not try to optimize for any single statistical measure" — https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
- en/posts/magic-keys-adaptive-keys-and-combos.md: "The analyzers can't handle advanced features like home row mods, combos, and adaptive keys"; SFBs approximated from the Colemak-DH tool — https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
- en/posts/magic-keys-adaptive-keys-and-combos.md: French Polyglot combos IE=é, EO=è, IO=ê, OA=à, SN=ç — https://sites.google.com/alanreiser.com/handsdown/home/more-variations
- en/posts/magic-keys-adaptive-keys-and-combos.md: smart keyboard features "not strictly a part of Hands Down" — https://sites.google.com/alanreiser.com/handsdown/home
- en/posts/magic-keys-adaptive-keys-and-combos.md: Focal README suggests reversing TH/HT or an HG/MD combo; FY/CY/WY SFBs easy to alt-finger — https://raw.githubusercontent.com/Keyhabit/Focal-keyboard-layout/main/README.md
- en/posts/magic-keys-adaptive-keys-and-combos.md: QMK combo term defaults to 50 ms — https://docs.qmk.fm/features/combo
- en/posts/thumbs-that-type-letters.md: Maltron founded from a Malt–Hobday meeting, PCD in Farnborough — https://www.maltron.com/maltron-history.html
- en/posts/thumbs-that-type-letters.md: Malt's "ten digits" requirement, left thumb "chiefly responsible" for fewer same-finger presses; Table 10 left thumb 10.9 %; Table 7 counts 24,826 / 83,700 / 273,450 — https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf and \_007.pdf (scanned pages, read as images)
- en/posts/thumbs-that-type-letters.md: Maltron home row ANISF/DTHOR and E on a thumb — https://deskthority.net/wiki/Ergonomic_keyboard_layouts (secondary)
- en/posts/thumbs-that-type-letters.md: Hands Down Gold T, Silver N, Bronze H, Titanium/Rhodium/Vibranium R; letter on thumb reduces SFB, "devilishly difficult to learn"; R reduces left pinky — https://sites.google.com/alanreiser.com/handsdown/home
- en/posts/thumbs-that-type-letters.md: why T not E (syllable chunking, "Thumbs are slow", EE speed trap) — https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
- en/posts/thumbs-that-type-letters.md: Arensito thumbs "about 4 keys" each, modifiers/editing keys under thumbs, version 2 moved Ctrl/Alt/Shift from palm — https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard , https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel
- en/posts/thumbs-that-type-letters.md: quoted user "the rolls don't feel as satisfying" with E on thumb — https://precondition.github.io/pressing-e-with-the-thumb
- en/posts/symbol-layers-for-programmers.md: symbols rarely follow each other, prose rarely uses brackets (general statement) — none
- en/posts/symbol-layers-for-programmers.md: Arensito started with LaTeX in autumn 2000; code corpus list; Enter-on-right rule for { } ; :; AltGr layer listing and quote — https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel , https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard
- en/posts/symbol-layers-for-programmers.md: AFNOR letters and digits fixed, 93 % positions kept, Aalto/Inria/MPI/ETH researchers, machines computed positions from ELRA corpora — https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
- en/posts/keeping-shortcuts-on-the-left.md: Colemak released 1 Jan 2006; compatible shortcuts list; FAQ quote on Ctrl-Z/X/C/V with mouse — https://colemak.com/Easy_to_learn , https://colemak.com/FAQ
- en/posts/keeping-shortcuts-on-the-left.md: Halmak "AI designed"; Karabiner mapping C↔V, X on comma key — https://raw.githubusercontent.com/kaievns/halmak/master/README.md
- en/posts/keeping-shortcuts-on-the-left.md: Josh Wulf's report (shortcuts differ Chrome/VS Code, forked, quote about the AI) — https://jwulf.github.io/blog/2019/11/ultimate-keyboard
- en/posts/keeping-shortcuts-on-the-left.md: Ergo-L Ctrl-QASZXCV "indispensable", C moved but Ctrl-C one-handed — https://ergol.org/presentation/
- en/posts/keeping-shortcuts-on-the-left.md: Hands Down command combos XC/XL/CL/LD/XD — https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
- en/posts/engram-measured-preferences.md: Engram 2021 eleven criteria, 0.9-power factors, Norvig Google bigrams, score table 62.48 vs 62.19 — https://raw.githubusercontent.com/binarybottle/engram-2021/master/README.md
- en/posts/engram-measured-preferences.md: forum critiques (Shai GH vs LS/SL; stevep99 L dealbreaker, Halmak, "personal preferences in the model parameters"); Klein's strength-matrix reply — https://forum.colemak.com/topic/2724-engram-layout/
- en/posts/engram-measured-preferences.md: 2025 pipeline (preference study, comfort/Dvorak-7 scorers, experimental distance and speed with QWERTY bias, Pareto MOO objectives) — raw READMEs of typing_preference_study, keyboard_layout_scorers, optimize_layouts
- en/posts/engram-measured-preferences.md: version history and home rows, "language-independent typing preferences", Engram-es same approach, Ian Douglas Spanish corpus, IJHCI article — https://raw.githubusercontent.com/binarybottle/engram/main/README.md , https://engram-layouts.xyz/engram-en
- en/posts/testing-a-layout-analyser.md: the term "metamorphic testing" as testers' name for the method — none (general knowledge; ACM source returned 403)
- en/posts/testing-a-layout-analyser.md: cmini and Oxeylyzer print alternation with a same-finger end apart — repository docs/research/layouts/metrics.md (its sources: cmini 0db088e, Oxeylyzer 5a85ca0)

## Former pages and their new place

The French history page `/ergopti/informations` is split as follows, for
redirects (the version history becomes the generated changelog).

| Old section (component > heading)                                                                                                                                                            | New post slug / destination                                                                                  |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `+page.svelte` <title>/meta « Informations sur la Disposition Ergopti »                                                                                                                      | left out: page chrome; the route as a whole best redirects to `how-ergopti-began`                            |
| `introduction_informations.svelte` > h1 « Informations sur la Disposition Ergopti »                                                                                                          | left out: title only, no fact                                                                                |
| `genese_sources.svelte` > « Genèse et inspirations » §1–2 (early 2022, Optimot, BÉPO user, decision to build own layout, what it takes)                                                      | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §3 (Optim7, Optimot derivatives, digits wish)                                                                                           | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §4–5 (rolls priority, SNTR vs TSRN, NT/NTR, ST/TS, same alternation as BÉPO/Optimot)                                                    | `how-ergopti-began` (the E post now links to it instead of repeating SNTR)                                   |
| `genese_sources.svelte` > « Genèse et inspirations » §6–7 (left-index key Q→P→W→★, É to ring finger, ~90% unchanged)                                                                         | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §8–9 (Optim7 → HyperTexte via Zigmund → Ergopti, name meaning, 7 letters, ergopti.fr domain)                                            | `how-ergopti-got-its-name`                                                                                   |
| `genese_sources.svelte` > h3 « Comment la disposition a été développée » (steps 1–3, vowels left, shortcuts on accented vowels, C vs R reach, step 3 difficulty)                             | `how-the-ergopti-layout-was-built` (the E post's former copy is reduced to a link)                           |
| `genese_sources.svelte` > h3 « Simplification et utilisation de la couche AltGr » (AltGr layer, dead keys dropped, symbols on main rows, digits without Shift, Dvorak/Colemak/Neo/US QWERTY) | `ergopti-altgr-symbols-and-direct-numbers`                                                                   |
| `genese_sources.svelte` > h3 « Atouts d'Ergopti+ » (scores, ★ repeat key, comma key, idea from English layouts, AHK from Boo, CH/WH/OW/WO rolls)                                             | `what-ergopti-plus-adds`                                                                                     |
| `autocritiques.svelte` > « L’importance des compromis » §1 (cannot maximise everything) and §4 (least bad spot)                                                                              | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « L’importance des compromis » §2–3 (E not on index, La Disparition, log scale of the frequency keyboard, six index keys, U, load)                                  | `why-ergopti-puts-e-where-it-is` (La Disparition added there)                                                |
| `autocritiques.svelte` > « Distances non optimales » bullet E                                                                                                                                | `why-ergopti-puts-e-where-it-is`                                                                             |
| `autocritiques.svelte` > « Distances non optimales » bullets K, Q/Z, J/★                                                                                                                     | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Non compatible avec les claviers très compacts » (6/5 columns, 6+7 columns, ◌̂ ◌̈ on 7th column and Shift+AltGr, not 1DFH, Ergo-L)                                  | `what-ergopti-is-not-built-for`                                                                              |
| `autocritiques.svelte` > HTML comment « Note : Une version 1DFH… »                                                                                                                           | left out: commented out in the source, never shown on the site (describes a 1DFH variant the maintainer hid) |
| `autocritiques.svelte` > « Quelques SFBs restants » (CT, NC>CR>CT>SC, PT, EO/OE, note: solved by Ergopti+)                                                                                   | `ergopti-remaining-same-finger-bigrams`                                                                      |
| `autocritiques.svelte` > « Alternance des mains non maximale » (W on left index)                                                                                                             | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Manque de logique pour certains placements de touches » (À/È swap, AltGr \ and `)                                                                                 | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Manque de caractères et non optimisation pour les autres langues »                                                                                                | `what-ergopti-is-not-built-for`                                                                              |
| `changelog.svelte` > « Changelog » (#changelog), all versions 1.1 to 2.2.1                                                                                                                   | generated changelog (C's generator); posts only mention v1.1 = first public release, Oct 2024, as context    |
| `licence.svelte` > « Licence » (#licence), Permissions / Limitations / Conditions                                                                                                            | `ergopti-licence-and-contact`                                                                                |
| `contact.svelte` > « Contact » (creator, GitHub issues, Discord BÉPO / Ergodis)                                                                                                              | `ergopti-licence-and-contact`                                                                                |
