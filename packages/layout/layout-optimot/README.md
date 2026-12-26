<!-- packages/layout/layout-optimot/README.md -->

# @ergopti/layout-optimot

The [Optimot](https://optimot.fr) keyboard layout as its author's own macOS `.keylayout` file, for a web page, a typing trainer or a converter.

Optimot is a French ergonomic layout by Patrick Jamet. This package holds his version 1.8.1, unmodified, its many
dead keys included. To type with it, use
[`@ergopti/layouts`](https://github.com/adrienm7/ergopti/tree/main/packages/layout/layouts), or any reader of the format.

**License: [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/), so no commercial use** without the
author's written agreement ([his terms](https://optimot.fr/licence.html)). Credit Patrick Jamet, and share what you make
from it under the same license. That is why it is a package of its own: the MIT packages of Ergopti never pull it in.

```sh
npm install @ergopti/layout-optimot @ergopti/layouts
```

<!-- example -->

```js
import { readFile } from 'node:fs/promises';
import { compileLayout, createTypist } from '@ergopti/layouts';
import { KEYCODE_CONVENTION, keylayoutUrl } from '@ergopti/layout-optimot';

const typist = createTypist(
	compileLayout(await readFile(keylayoutUrl, 'utf8'), KEYCODE_CONVENTION)
);

// The keys a QWERTY keyboard marks A, S and D.
for (const code of ['KeyA', 'KeyS', 'KeyD'])
	console.log(code, typist.press(code).text, typist.press(code, { shift: true }).text);
```

It prints:

```text
KeyA a A
KeyS i I
KeyD e E
```

In a page, `fetch(keylayoutUrl)` gives the same file with any bundler that follows `new URL(…, import.meta.url)`.

## Purpose

Published from the [Ergopti](https://github.com/adrienm7/ergopti) repository, whose desktop app offers Optimot as a
download on Windows, macOS and Linux: [ergopti.fr](https://ergopti.fr). The author of Optimot does not endorse Ergopti.

## Public API

- `keylayoutUrl`: the `URL` of `optimot.keylayout`, also exported as `@ergopti/layout-optimot/optimot.keylayout`.
- `KEYCODE_CONVENTION`: `'iso'`, what `compileLayout` asks for: how the file numbers the key left of 1 and the key left of Z.
- `LAYOUT_VERSION`: Optimot's version. The package's own version changes on its own.

## Data

None here. The file, its `LICENSE` and its `NOTICE` belong to the layout registry, in the `catalog/common/optimot` folder of
`@ergopti/layouts`; `publishConfig.include` names them and `tools/ci/publishing/pack-package.cjs` copies them into the package. The
`@ergopti/layouts` package on npm leaves that folder out.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/layout-optimot
```

`tests/common/unit/` holds the entry, the license and the included files to the registry. The repository's tarball gate
installs the package and runs the example above.

## How to add…

- How to take a new version of Optimot: replace `optimot.keylayout`, its `meta.toml` and its `NOTICE` in the registry, run
  `npm run build:layouts-index`, change `LAYOUT_VERSION`, and add a version to this package.
