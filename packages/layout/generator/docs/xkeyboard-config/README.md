# Proposing Ergopti to xkeyboard-config

[xkeyboard-config](https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config) is the keyboard database that every
Linux desktop ships. Once Ergopti is in it, a user picks "French (Ergopti)" in the keyboard settings, with nothing to
install.

**Nothing here is submitted.** The maintainer sends it, under their own name.

| File                                           | What it is                                                           |
| ---------------------------------------------- | -------------------------------------------------------------------- |
| `symbols-fr.txt`                               | The two sections for `symbols/fr`, written by `upstream_variant.py`  |
| `0001-fr-Add-Ergopti-layout-and-variant.patch` | The whole change: the sections, the registry and the changelog entry |
| This page                                      | How to send it, and the text of the merge request                    |

## What the variant is

The released layout, derived key by key (`packages/layout/generator/src/linux/xkb_generation/upstream_variant.py`), with
what the database accepts:

- **Typed text:** the same characters on every key, with Shift, AltGr and both. `test_upstream_variant.py` compiles both
  with libxkbcommon and compares every key.
- **Double punctuation:** Shift types `?`, `!`, `:`, `;`, `%` and `€` alone. Our installer adds the no-break space before
  them through a Compose file, which the database does not take.
- **Dead keys:** `^`, `¨`, `¤` and Greek (`µ`) follow the system's Compose table. Our own additions to them (arrows,
  superscripts, mathematics) are not there.
- **Shortcuts:** Ctrl follows the letter shown. Our installer keeps Ctrl+Z, X, C and V on `è`, `ê`, `é` and `à`, through a
  key type of its own. New types are "introduced very conservatively", so the first request does not ask for one.
- **Caps Lock** also capitalizes the letters under AltGr (`œ`, `ù`, `ç`), as in the other French layouts.

So our installer stays the complete version; the database gives a first contact without installing anything.

## Sending it

1. Create an account on <https://gitlab.freedesktop.org>. A new account cannot fork until it is verified: open a
   [User Verification issue](https://gitlab.freedesktop.org/freedesktop/freedesktop/issues/new?issuable_template=User%20verification)
   and wait for the answer.
2. Fork the project, then:

   ```bash
   git clone git@gitlab.freedesktop.org:<you>/xkeyboard-config.git && cd xkeyboard-config
   git switch -c fr-ergopti
   git am <this folder>/0001-fr-Add-Ergopti-layout-and-variant.patch
   meson setup build --prefix="$PWD/inst" && meson install -C build
   XKB_CONFIG_ROOT="$PWD/inst/share/xkeyboard-config-2" python3 -m pytest tests
   git push -u origin fr-ergopti
   ```

3. Open the merge request with the text below.

After a new version of the layout: run `upstream_variant.py`, put the new sections in `symbols/fr` and write the patch
again. The test fails until both agree.

## Text of the merge request

Title: `fr: Add Ergopti layout and variant`

> This adds Ergopti, a French layout, and its variant for ANSI keyboards.
>
> - Accented letters (é, è, ê, à) are in direct access; an AltGr layer holds the symbols used for programming.
> - Digits are in direct access.
> - Project page, with an interactive keyboard and the measurements behind the arrangement: https://ergopti.fr
> - Source: https://github.com/adrienm7/ergopti (MIT)
>
> It uses only the standard types and dead keys. Both sections were compiled with xkbcomp and libxkbcommon, alone and as a
> second layout, and the test suite passes.
>
> I put both in `base.extras.xml`, since I cannot prove a number of users. For information, <!-- the maintainer completes
> this: downloads of the layout, members of the community, press or forum threads -->.
>
> I maintain the layout and will follow its issues here.

## Choices to confirm before sending

- **`base.extras.xml` or `base.xml`.** The rules ask for proof of popularity for the main list, and put a layout without it
  in the extras. GNOME's settings hide the extras until « show all sources » is on, KDE lists them. Recommended: the
  extras now, the main list once there are numbers to show.
- **Two sections, not four.** Ergopti+ is left out: its keys need the program that expands them.
