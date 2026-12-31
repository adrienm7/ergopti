# Third-party licenses

The chart libraries, fengari-web, js-yaml and fflate below use the MIT license; smol-toml and the
sprintf-js code embedded in fengari-web use the BSD 3-Clause license, whose
notices follow the MIT text; the Unicode data of the layout editor and of the unit
conversion uses the Unicode License v3, last. Copyright notices are retained below.

- Chart.js 4.4.9: Copyright (c) 2014-2024 Chart.js Contributors.
- chartjs-adapter-date-fns 3.0.0: Copyright (c) 2019 Chart.js Contributors.
- Embedded date-fns code: Copyright (c) 2021 Sasha Koss and Lesha Koss.
- Hammer.js 2.0.8: Copyright (c) 2011-2014 Jorik Tangelder (Eight Media).
- chartjs-plugin-zoom 2.2.0: Copyright (c) 2013-2021 chartjs-plugin-zoom contributors.
- fengari-web 0.1.4 (`fengari-web.js`, the unmodified `dist/fengari-web.js`, the
  Lua VM the layout editor runs the shared XKB converter in), with the fengari
  0.1.4 and fengari-interop 0.1.2 code it bundles: Copyright © 2017 Benoit
  Giannangeli, Copyright © 2017-2018 Daurnimator.
- js-yaml 4.3.3 (`js-yaml.min.js`, the unmodified `dist/js-yaml.min.js`, the
  YAML reader of the hotstring import): Copyright (C) 2011-2015 by Vitaly
  Puzrin.
- fflate 0.8.3 (`fflate.umd.js`, the unmodified `umd/index.js`, the ZIP reader
  of the hotstring import): Copyright (c) 2026 Arjun Barrett.
- Lua 5.3, which fengari implements and whose notice it embeds: Copyright © 1994–2017
  Lua.org, PUC-Rio.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## smol-toml 1.9.1 (BSD-3-Clause)

`smol-toml.js` is the unmodified `dist/index.cjs` of smol-toml 1.9.1, the TOML
codec of the layout editor. Its own header carries the same notice.

Copyright (c) Squirrel Chat et al., All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.
3. Neither the name of the copyright holder nor the names of its contributors
   may be used to endorse or promote products derived from this software without
   specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## sprintf-js 1.1.1 (BSD-3-Clause), embedded in fengari-web.js

Copyright (c) 2007-present, Alexandru Mărășteanu <hello@alexei.ro>
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.
- Neither the name of this software nor the names of its contributors may be
  used to endorse or promote products derived from this software without
  specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Unicode Character Database 17.0.0 (Unicode License v3)

`../layout_editor/_generated/unicode_names.js` holds the character names,
name aliases and block names of the Unicode Character Database 17.0.0, encoded
by `tools/codegen/hotstrings/codegen-unicode-names.cjs` from the files vendored in
`tools/codegen/unicode/`, for the layout editor's name search and character
magnifier.

`hotstrings/data/locales/` holds the names of the units and currencies in 21
languages, taken from Unicode CLDR 49.1 by
`tools/codegen/hotstrings/codegen-quick-units.cjs`, for the conversions
after « = ». The same license applies.

UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2025 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.

## City names (GeoNames)

`hotstrings/data/quick_answers/places.json` and the files of
`hotstrings/data/quick_answers/locales/` hold cities, their countries, their time
zones and their names, chosen and shortened from the data of GeoNames
(https://www.geonames.org) by
`tools/codegen/hotstrings/codegen-quick-places.cjs`. Licensed under Creative
Commons Attribution 4.0 (https://creativecommons.org/licenses/by/4.0/).

## Time zone rules (IANA Time Zone Database)

The zones of `hotstrings/data/quick_answers/places.json` are read from the IANA
Time Zone Database (https://www.iana.org/time-zones), which is in the public
domain.

## Euro foreign exchange reference rates (European Central Bank)

`hotstrings/data/quick_answers/rates.json` holds the euro foreign exchange
reference rates of the day it names. Source: European Central Bank, which lets
them be used free of charge when the source is named. The rates are copied
unchanged by `tools/codegen/hotstrings/fetch-currency-rates.cjs`; an amount
between two currencies other than the euro is computed from both. They are
published for information only.
