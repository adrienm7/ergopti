<!-- packages/features/hotstrings/README.fr.md -->

# @ergopti/hotstrings

<!-- translates: 4600c14ddca6 -->

Les hotstrings d’Ergopti dans une page web : autocorrection du français et de l’anglais, abréviations, émojis et symboles.

## Licences

<!-- translates: d79a0fa264e2 -->

Le code et les hotstrings sont sous licence MIT, sauf trois familles de données :

- Les accents français oubliés (`french_autocorrection.forgotten_accents` et sa section jumelle en `common`) :
  CC BY-SA 4.0, tirés de [Lexique](https://www.lexique.org).
- Les noms des symboles de Typst : Apache 2.0, tirés de [codex](https://github.com/typst/codex).
- Les codes des émojis : MIT, communs avec [gemoji](https://github.com/wooorm/gemoji).

Le fichier `NOTICE.txt` du paquet contient les textes, et `section_licenses.json` donne la même liste à un programme.

## Rôle

<!-- translates: b3d9da23ca33 -->

Un hotstring remplace une abréviation tapée par son texte développé. Les pilotes macOS et Linux
partagent ce moteur en Lua. Il reconnaît les abréviations et règle leurs conflits, puis gère les
cascades et les variables des modèles. Il s’occupe aussi des sources personnelles, de celles des
extensions, des packs de langue et des niveaux de priorité. Le dossier `src/<os>/` contient ce qui
est propre à chaque pilote : la façon de charger les règles, de surveiller les touches et de taper
le résultat. Windows a son propre moteur, en AutoHotkey, et le navigateur utilise
`@ergopti/hotstrings-web` ; tous deux rejouent les mêmes vecteurs, si bien que les quatre moteurs
respectent un seul contrat. Les dossiers `src/android/engine` et `src/ios/engine` lisent et écrivent
le fichier personnel d’un ordinateur, pour les claviers des téléphones. Leurs cas,
`phone_exchange.cases.json`, sont aussi rejoués par les ordinateurs. Pour reconnaître les
abréviations, chaque téléphone a le moteur de son application. Les menus des hotstrings, l’éditeur et la palette sont des vues et
restent dans l’application.

Les pilotes font toujours `require("hotstrings.engine.…")`, et les tests lisent encore les
vecteurs dans l’arborescence partagée de l’application. Le dossier `common/hotstrings/engine/`
est un montage généré à partir de `src/common/` et `_generated/engine/`, et
`common/tests/corpus/hotstrings/`, un montage de `tests/common/unit/`. Dans chaque pilote,
`hotstrings/engine/` et `hotstrings/adapters/` sont des montages de `src/<os>/` (`mounts` de
manifest/paths.json, section 9.12 du plan de restructuration). Les modifications se font ici,
jamais dans le montage : `npm run gen` et le hook de pre-commit le réécrivent. Le catalogue des
hotstrings est un paquet imbriqué, `@ergopti/hotstrings-catalog`
([catalog/README.md](catalog/README.md)), monté dans `common/hotstrings/data/`.

## API publique

<!-- translates: 674e5c3db4f4 -->

Le point d’entrée public est `src/common/matcher/init.lua`, le module de reconnaissance sur
lequel les pilotes construisent leur moteur. Les pilotes chargent les autres modules de
`src/common/` (modèles, sources personnelles, langues, priorités, extensions) sous les mêmes
noms en `hotstrings.engine.` qu’avant le déplacement.

### Adaptateur web : `@ergopti/hotstrings/web`

`src/web/index.js` transforme le catalogue livré en la liste `Hotstring[]` qu’attend le
`HotstringMatcher` de [`@ergopti/hotstrings-web`](./web/README.md). Il ne fait que
convertir des données. La reconnaissance, l’adaptation de la casse, les débuts de mot, les
priorités, les variables et l’annulation par Retour arrière restent dans ce moteur. Il lit la
projection de `_generated/web/catalogue/` (voir Données), que l’appelant charge : d’abord
`index.json`, puis seulement les fichiers des familles dont une sélection a besoin.

```js
import { HotstringMatcher, ExpansionUndo, expandOutput } from '@ergopti/hotstrings-web';
import { defaultSelection, loadCatalogue, matcherOptions } from '@ergopti/hotstrings/web';

const index = await (await fetch(`${base}/index.json`)).json();
const selection = defaultSelection(index, 'recommended'); // Set of "family.section"
selection.delete('french_autocorrection.typos'); // a visitor switches a section off
const list = await loadCatalogue(index, selection, async (file) =>
	(await fetch(`${base}/${file}`)).json()
);
const matcher = new HotstringMatcher(list, matcherOptions(index));
const undo = new ExpansionUndo(); // the drivers' 500 ms Backspace window
// Then on each key, exactly as the hotstrings-web README shows: match, apply
// expandOutput(e.insert), record the undo, clear it on any other key.
```

- `defaultSelection(index, mode)` : `mode` vaut `'default'` (ce que font les pilotes à
  l’installation : toutes les sections fournies sont désactivées) ou `'recommended'` (ce qu’active
  « Restaurer les valeurs conseillées »). L’interrupteur de la famille et la ligne de la section
  dans le manifeste doivent être activés tous les deux.
- `familySections(index, familyId)` : tous les `"family.section"` d’une famille, pour activer
  ou désactiver la famille entière (une catégorie du menu ou un pack de langue).
- `familiesToLoad(index, selection)` : `[{ id, file, bytes }]`, les fichiers à récupérer ;
  `loadCatalogue(index, selection, loadFamily)` les récupère avec `loadFamily(file)` et
  renvoie les hotstrings.
- `catalogueHotstrings(index, families, selection)` : la même chose, de façon synchrone, à
  partir de fichiers de famille déjà chargés (une `Map` ou un objet dont les clés sont les
  identifiants de famille).
- `matcherOptions(index)` : `{ terminators, consumed, magicKey }`, c’est-à-dire les
  caractères de fin (`Terminators.spec.js`) et la touche magique par défaut des pilotes.
- Chaque hotstring est un `Hotstring` de hotstrings-web, avec en plus `priority` (individuelle >
  section > fichier > niveau de la source), `tags` `[family, "family.section"]` et
  `finalResult: true` pour une entrée `final_result`.
- `parseOutput(output, index.outputVocabulary)` et `toMatcherOutput(...)` : la grammaire des
  sorties des pilotes (`{U+XXXX}`, `{{}`, `{}}`, touches `{name N}`, saut de ligne lu comme
  Entrée), portée de `common/platform/input/send_input.lua`. Une sortie du catalogue qui presse
  une touche est refusée (aucune n’est livrée).
- Chaque fonction lève une erreur si la projection a un autre format, si une section est
  inconnue, si un fichier de famille manque ou s’il contredit l’index.

Construit avec Vite, le site peut importer les sources TypeScript de
`@ergopti/hotstrings-web`. Comme ce paquet ne fait pas partie des workspaces npm, le site a
besoin d’un alias Vite (ou d’une entrée dans les workspaces) pour son nom seul. Un navigateur
ne peut pas importer `src/web/index.ts` sans compilation, car les chemins en `./types.js` y
désignent des fichiers `.ts`.

## Données

<!-- translates: a6e0fe46e8fb -->

`_generated/engine/` contient deux tables générées à partir du catalogue
(`catalogue/personal_files.lua` et `personal_info/defaults.lua`), qui ne se modifient jamais à la
main. Le dossier `tests/common/unit/` contient les vecteurs communs aux pilotes : des tables JSON
d’entrées et de résultats attendus. Les tests de Windows, de macOS, de Linux et du navigateur les
rejouent.

`_generated/web/catalogue/` est la projection destinée au navigateur, écrite par
`node tools/build/gen-hotstrings-web-catalogue.cjs`. Elle part du même assemblage que le catalogue
du Studio (`tools/codegen/hotstrings/codegen-hotstring-catalogue-js.cjs`), qui réunit le catalogue, ses packs
de langue et les fichiers liés de l’extension Ergopti. Les valeurs par défaut du manifeste des
fonctionnalités s’y ajoutent. Cette projection non plus ne se modifie jamais à la main.

Le fichier `index.json` (environ 13 ko, 2 ko avec gzip) énumère toutes les familles et toutes les
sections, avec leur état par défaut et leur état recommandé. Il donne aussi leur priorité, leur
nombre d’entrées, leur clé i18n, leur langue et la taille de leur fichier. S’y trouvent enfin les
bits d’options, les caractères de fin, la touche magique et le vocabulaire des touches de sortie.
Chaque famille est un fichier de lignes `[trigger, output, flag bits]` (de 0,8 ko pour
`english_magickey.json` à 36 ko pour `magic_key.json`, 170 ko en tout). Le fichier `labels.json`
contient les noms de section multilingues du catalogue lui-même, pour les sections sans clé i18n.

## Tests

<!-- translates: ca20a5960cf7 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:linux
```

La suite Linux lance les tests unitaires du moteur et rejoue tous les vecteurs. La suite macOS
(`npm run test:hs`) fait de même avec le Lua de Hammerspoon, et la suite Windows rejoue les
vecteurs avec son propre moteur.

Les tests de l’adaptateur web n’ont besoin que de Node, sur tous les systèmes :

```sh
node --test "packages/features/hotstrings/tests/web/unit/*.test.js"
```

Ils vérifient que la projection versionnée est bien celle qu’écrit le générateur et que chaque
section garde l’état prévu par le manifeste. Ils rejouent aussi `output_token.cases.json` avec
la grammaire de sortie portée. Enfin, ils tapent `catalogue_regression.cases.json` et
`family_samples.json` sur la projection avec le `HotstringMatcher` de hotstrings-web, importé de
ses sources TypeScript (Node en retire les types).

## Ce que le navigateur ne peut pas faire

<!-- translates: 58cdf339dbf2 -->

- **Les hotstrings dynamiques** (`dynamic_hotstrings` : dates, préfixes `@` des informations
  personnelles) sont calculés au moment du développement, à partir de données du système et du
  fichier de l’utilisateur. La projection n’en contient aucun. Une simulation les montre avec des
  valeurs d’exemple fixes que fournit la page (`date` et `values` d’`expandOutput`). Ces valeurs
  sont celles, provisoires, du premier démarrage dans
  `catalog/common/personal_info/defaults.json`, et jamais les données du visiteur.
- **Les règles que les pilotes appliquent dans leur code** (`driverRule: true` dans l’index :
  `distances_reduction.space_around_symbols`, `rolls.chevron_equal`, `rolls.hashtag_quote`)
  n’ont pas d’entrée ; la page dit qu’elles ne sont pas émulées.
- **Les cascades et `final_result`** : hotstrings-web compare le texte qui précède le curseur. Un
  texte développé s’enchaîne donc toujours avec la suite, sans la limite `cascade_max_arrows` des
  pilotes. Le texte d’une entrée `finalResult` peut lui-même déclencher un hotstring. Dans
  `final_result.cases.json`, 6 des 10 vecteurs explicites passent avec hotstrings-web ; les
  quatre qui échouent ont besoin de `final_result`.
- **Les fenêtres de temps et les délais** (`time_activation_seconds`, `delay`) : les pilotes ne
  déclenchent une section que dans sa fenêtre de frappe ; le navigateur la déclenche tout de
  suite.
- **Les touches de sortie** (`{Left}`, `{Enter}`, un saut de ligne) : les pilotes pressent de
  vraies touches, ce qu’un champ de texte ne peut pas faire. Une telle sortie est donc refusée
  (aucune n’est livrée).
- **La sélection, le presse-papiers et les fonctionnalités de LLM** (`{selection}`, prédictions
  et réécritures par IA) dépendent du système. Une page passe une sélection d’exemple à
  `expandOutput` ou montre un résultat enregistré.

## Comment ajouter…

<!-- translates: c6b3e6a4adba -->

- Un cas de conflit ou de développement : l’ajouter à `tests/common/unit/matcher.cases.json`, que
  rejouent tous les moteurs.
- Une variable de modèle : l’ajouter à `src/common/template/registry.lua`, avec un cas dans
  `tests/common/unit/template.cases.json`.
- Une règle de reconnaissance : modifier `src/common/matcher/init.lua` et la fixer par un
  vecteur, car les moteurs de Windows et du navigateur doivent suivre.
- Un hotstring que le navigateur doit taper comme les pilotes : rien à faire côté web. Il suffit
  de lancer `node tools/build/gen-hotstrings-web-catalogue.cjs` (ou `npm run gen`) après avoir
  modifié le catalogue ; le test de dérive échoue tant que la projection n’est pas réécrite.
