<!-- packages/layout/generator/docs/pypi.md -->

# ergopti

Convert any macOS `.keylayout` keyboard layout to Linux.

- **XKB symbols** for every layer: Shift, Caps Lock, AltGr and their combinations.
- **An XCompose file** for what XKB cannot say: dead keys, chained dead keys, and keys that type several characters.
- **Nothing lost in silence**: a key or a dead key Linux cannot hold is named in the result.

It is the converter of the [Ergopti](https://github.com/adrienm7/ergopti) installers. It needs Python 3.8 and nothing
else.

```sh
pip install "ergopti[xkb]"
ergopti-xkb my-layout.keylayout --name "My layout"
```

From Python:

<!-- example -->

```python
from ergopti.xkb import convert

KEYLAYOUT = """<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-2000" name="Tiny" maxout="1">
  <layouts><layout first="0" last="0" modifiers="mods" mapSet="keys"/></layouts>
  <modifierMap id="mods" defaultIndex="0">
    <keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>
    <keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect>
  </modifierMap>
  <keyMapSet id="keys">
    <keyMap index="0"><key code="12" output="a"/><key code="13" action="circumflex"/></keyMap>
    <keyMap index="1"><key code="12" output="A"/></keyMap>
  </keyMapSet>
  <actions>
    <action id="circumflex"><when state="none" next="circumflex"/></action>
    <action id="a"><when state="none" output="a"/><when state="circumflex" output="â"/></action>
  </actions>
  <terminators><when state="circumflex" output="^"/></terminators>
</keyboard>
"""

result = convert(KEYLAYOUT, "tiny", "Tiny")
print(result.key_symbols["AD01"][0], result.key_symbols["AD02"][0])
print(*[line for line in result.compose_text.splitlines() if "â" in line])
```

It prints:

```text
a dead_circumflex
<dead_circumflex> <a>	: "â"
```

Install the files as XKB and your desktop ask: the symbols file goes in the `xkb/symbols` folder and the XCompose file
in your home folder as `.XCompose`.
