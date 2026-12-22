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
