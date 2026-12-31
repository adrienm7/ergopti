<!-- packages/services/metrics/README.fr.md -->

# @ergopti/metrics

<!-- translates: 065d969c186b -->

Statistiques de frappe et d’utilisation des applications. Le paquet réunit le moteur partagé, le SQL et les
requêtes de la base keystats, la vie privée et la vitesse en mots par minute (WPM). Il contient aussi les
scripts des tableaux de bord, ainsi que la capture et le stockage de chaque pilote. Installé depuis npm, il mesure la
frappe dans une page : la vitesse en direct, les sessions et les pauses, les appuis par touche et par doigt. Rien n’y
est enregistré ni envoyé.

## Rôle

<!-- translates: 58f38fbdb015 -->

Les applications macOS et Linux enregistrent ce que tape l’utilisateur et les applications dont il se sert dans
une seule base locale, keystats. Les tableaux de bord des statistiques et le widget de vitesse de frappe les
montrent ensuite. Ce paquet réunit ce que les pilotes partagent pour cela :

- le moteur en Lua pur (capture, agrégation, vie privée, parcours des frappes, WPM) ;
- le schéma SQL et les requêtes nommées que tous les pilotes exécutent ;
- les données des marqueurs et des contrats ;
- les petits scripts que chargent les tableaux de bord.

Le dossier `src/<os>/` contient la partie propre à chaque pilote : la capture, le stockage et ce qui touche à son
système. Celle de Windows est un moteur AutoHotkey à part entière, qui lit le SQL, les données et les scripts partagés.
Les menus des statistiques, le widget et les tableaux de bord sont des vues : ils restent dans l’application.

L’application lit encore ces fichiers à leurs anciens chemins dans son arborescence partagée. Ce sont
`common/metrics/engine/`, `common/metrics/data/`, cinq scripts `common/ui/metrics_*.js` et les dossiers
`metrics/engine/` et `metrics/adapters/` de chaque pilote. Tous sont des montages générés à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Les modifications se font ici,
jamais dans le montage, que `npm run gen` et le hook pre-commit réécrivent. Les fichiers Lua gardent leur en-tête
de première ligne et leur nom de module (`metrics.engine.<name>`), car ils s’exécutent depuis le montage. Un
`require` passe comme avant par l’arborescence partagée, et le déplacement n’a donc renommé aucun module. Un nom
relatif au paquet ne deviendra nécessaire que lorsqu’une étape ultérieure supprimera le montage.

## API publique

<!-- translates: 5f1fc3e1b342 -->

Une page importe `src/web/index.js` (la vitesse en direct, les sessions, l’enregistreur) : c’est aussi ce que reçoit
npm. Pour les pilotes, le point d’entrée est `src/common/metrics.lua` (`metrics.engine.metrics`), les fonctions pures de vitesse
de frappe et de n-grammes. Les autres modules de `src/common/` se chargent par leur nom de la même façon
(`metrics.engine.capture.*`, `metrics.engine.privacy.*`, `metrics.engine.wpm.*`…). Aucun n’appelle le système :
c’est le pilote qui leur fournit son lecteur de fichiers, sa résolution des chemins et son fuseau horaire
(`wpm_widget_model.load`, `wpm.typing_keys.native_index`, `local_time`, `maintenance`). La commande
`npm run test:metrics-shared-purity` fait respecter cette règle. Les scripts de `src/web/` définissent les variables globales dont se
servent les tableaux de bord (`metrics_calendar.js`, `metrics_freshness.js`…).

`metrics_hotstrings.js` classe les hotstrings et leurs familles, et mesure l’habitude de s’en servir. Le tableau
de bord de la frappe dessine cette habitude à partir des totaux quotidiens qu’il possède déjà. Les classements,
eux, citent les abréviations, qui sont du texte de l’utilisateur. La page les demande donc à part, avec l’action
`hotstring_usage` et ses champs `request_id`, `start_date`, `end_date` et `apps`, envoyée seulement tant que la
carte est à l’écran. L’hôte répond par `window.receive_hotstring_usage(usage, request_id)`, avec `null` s’il n’a pas
pu lire sa base :

```json
{
	"rows": [{ "trigger": "ct★", "family": "magickey", "uses": 12, "saved_chars": 72 }],
	"unreadable": 0,
	"locked": false,
	"incomplete": false
}
```

`unreadable` compte les utilisations dont le coffre n’a pas pu déchiffrer l’abréviation, `locked` indique que le
coffre est verrouillé sur cet ordinateur, et `incomplete` qu’une requête a échoué. La réponse n’est jamais jointe
aux données de la période, que macOS et Windows enregistrent en clair pour que la fenêtre suivante s’ouvre tout de
suite. Les règles se trouvent dans `src/common/view/hotstring_usage.lua` (déchiffrer chaque ligne, compter, page par
page) et dans `src/common/privacy/hotstring_family.lua`. Comme `events_hotstring.h_type` reste en clair, il ne
contient que le nom d’une famille livrée avec l’application. Un groupe créé par l’utilisateur y devient `personal`,
et celui d’un pack d’extension `extensions`. Windows a son propre équivalent des deux modules et rejoue les mêmes
vecteurs (`corpus/metrics/hotstring_usage_vectors.json`).

Le moteur dépend encore de quelques modules de l’arborescence partagée de l’application. Cette dépendance reste
explicite jusqu’à ce qu’ils aient leur propre place, lors des lots consacrés aux services et au cœur :

- `core.fs.engine.native_path` (texte des chemins)
- `core.fs.engine.sqlite.literal` et `core.fs.engine.sqlite.event_id_policy`
- `core.text.engine.json`, `core.text.engine.toml_codec`, `core.text.engine.table_util` et
  `core.text.engine.unicode_case`
- `settings._generated.keys` et `settings.engine.value_check`

## Données

<!-- translates: 26a73031048b -->

- `catalog/common/db/` : `schema.sql`, `media_schema.sql`, `purge_schema.sql`, `migrations/` et `queries.sql`, les
  requêtes keystats nommées que tous les pilotes exécutent.
- `catalog/common/ledger_rows.json` : la règle des lignes du journal de frappe (quand une ligne se ferme, quelles
  métadonnées elle garde pour chaque frappe). Le script `tools/codegen/metrics/codegen-ledger-rows.cjs` en génère
  `_generated/journal/row_format_data.lua` et le `_generated/ledger_rows.ahk` du pilote Windows, et
  `src/common/journal/row_format.lua` l’applique.
- `catalog/common/vault.json` : les constantes du coffre chiffré, du fichier de transfert des statistiques et de la
  copie des statistiques. `tools/codegen/metrics/codegen-metrics-vault.cjs` en génère `_generated/privacy/vault_data.lua` et
  le `_generated/metrics_vault.ahk` du pilote Windows.
- `catalog/common/hotstring_families.json` : les familles de hotstrings et le texte qui nomme chacune. À partir de ce
  fichier et des packs de langue du catalogue livré, `tools/codegen/hotstrings/codegen-hotstring-families.cjs` génère
  `_generated/privacy/hotstring_family_data.lua`, `_generated/web/metrics_hotstring_families.js` et le
  `_generated/hotstring_families.ahk` du pilote Windows. Une catégorie livrée sans famille arrête la construction.
- `catalog/common/keystats_tokens.json` et `keystats_roi_lowercase.json` : les marqueurs de n-grammes et la règle de
  mise en minuscules des abréviations, que recopient les générateurs de code.
- `catalog/common/wpm_widget/constants.toml` : les constantes de référence du widget de vitesse de frappe (son README
  explique chaque section).
- `schema/metrics_manifest_contract.json` et `schema/studio_ngrams.json` : le contrat du manifeste des tableaux de bord
  et les données « Ma frappe » de l’éditeur de dispositions.
- `_generated/` : `queries.lua`, `privacy/tokens_data.lua`, `privacy/roi_case.lua`, `privacy/roi_policy_core.lua`,
  `view/studio_ngrams_contract.lua` et les alias de catégories d’applications (en JSON, et dans `web/` pour le script
  des tableaux de bord), écrits par `npm run gen`.
- `_generated/web/metrics_typing/keycode_data.js` : le doigt, la main et la rangée de repos de chaque touche, écrits
  par `npm run codegen:keycode-data:js` depuis `azerty.json` du paquet des dispositions. La page et l’agrégateur de
  macOS lisent cette seule table : c’est là qu’une disposition se corrige.

## Tests

<!-- translates: 053450b52a5e -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:metrics-shared-purity
```

Le comportement du moteur est testé par les pilotes qui l’exécutent. Ceux de macOS et de Linux ont chacun leur
suite Lua (`lua tests/run.lua` dans le dossier du pilote), et les trois pilotes rejouent des cas partagés. Ces cas se
trouvent dans `tests/common/unit/` et, pour certains, encore dans le dossier `common/tests/` de l’application
(`lua/metrics/`, `corpus/keystats/`). Il faut Lua 5.4 ou LuaJIT, ainsi que l’outil en ligne de commande de SQLite pour
les tests de la base.

## Comment ajouter…

<!-- translates: 507b80b07741 -->

- Un module de statistiques partagé : l’ajouter dans `src/common/` et le garder pur (l’appelant fournit les fichiers,
  l’horloge et le fuseau horaire), puis lancer `npm run gen`.
- Une requête nommée : l’ajouter à `catalog/common/db/queries.sql`, puis lancer `npm run gen` (qui réécrit
  `_generated/queries.lua` et la table de Windows).
- Une colonne ou une table : modifier `catalog/common/db/schema.sql` et ajouter une migration dans
  `catalog/common/db/migrations/`.
- Un script pour les tableaux de bord : l’ajouter dans `src/web/` et déclarer le montage de ce fichier dans `mounts`,
  dans manifest/paths.json.

## Enregistreur web

<!-- translates: 7ec03928bde7 -->

L’émulation du site enregistre ce que tape un visiteur avec les mêmes mesures que celles d’un pilote. Une session
simulée montre donc la vitesse, les corrections et l’analyse de la disposition que montrerait l’application. Elle repose
sur quatre modules ES de `src/web/`, purs (ni DOM, ni horloge, ni stockage), qui reçoivent des événements horodatés par
l’appelant :

- `recorder.js` : `createRecorder({ wpm, ngramsFromText, timings, geometry })`.
- `page_text.js` : `createPageText(ngramsFromText)`, le texte de la page et ses tables de n-grammes.
- `live_wpm.js` : `createLiveWpm(timings, wpm)`, le portage de `src/common/wpm/live_wpm.lua` (enregistrer, retirer,
  donner la valeur à afficher).
- `session_events.js` : `createSessionTracker(timings)`, le portage de `src/common/system/session_events.lua`.

L’enregistreur réutilise ce qui existe, sans jamais le redéfinir :

- `wpm` : la référence `METRICS_WPM` de `src/web/metrics_wpm.js`, un script classique. Une page le charge avec une
  balise `<script>` avant son module et passe `globalThis.METRICS_WPM` ; les tests le chargent dans un contexte vm,
  comme le fait `test-metrics-wpm-canon.cjs`.
- `ngramsFromText` : le compteur de l’analyseur, `LAYOUT_ANALYSIS.ngramsFromText` (`@ergopti/analyzer`, lui aussi un
  script classique, chargé après son `_generated/analysis_data.js`). L’enregistreur garde le texte de la page et lui
  confie tous les comptages.
- `timings` : `RECORDER_TIMINGS` de `_generated/web/recorder_timings.js`, les durées de la section `[keystats]` de
  `common/core/timing/data/constants.toml`, écrites par `node tools/build/site/gen-metrics-web-recorder-timings.cjs`.
- `geometry` : la géométrie keyviz que dessine la page (`getGeometry('iso')`…) ; les champs `hand` et `finger` de
  chaque touche donnent les totaux par doigt.

```js
import { getGeometry } from '@ergopti/keyviz';
import { createRecorder } from './src/web/recorder.js';
import { RECORDER_TIMINGS } from './_generated/web/recorder_timings.js';

const recorder = createRecorder({
	wpm: globalThis.METRICS_WPM,
	ngramsFromText: globalThis.LAYOUT_ANALYSIS.ngramsFromText,
	timings: RECORDER_TIMINGS,
	geometry: getGeometry('iso')
});
recorder.record({ kind: 'char', code: 'KeyD', text: 'd', at: event.timeStamp });
recorder.record({ kind: 'backspace', code: 'Backspace', at: later });
recorder.record({ kind: 'hotstring', code: null, text: replacement, deletes: 3, at: later });
recorder.record({ kind: 'repeat', code: 'KeyQ', text: 'l', at: later });
recorder.tick(now); // as a driver's idle watcher, for the session events
const report = LAYOUT_ANALYSIS.analyse(layout, recorder.ngrams());
```

Un événement est de la forme `{ kind, at, code, text, deletes }`. Le champ `code` est le `KeyboardEvent.code` physique, et
`at` un temps en millisecondes qui ne recule jamais. Quant à `kind`, il prend l’une de ces valeurs :

- `char` : une touche qui a tapé `text`, vide pour une touche morte en attente ;
- `backspace` : un caractère effacé ;
- `hotstring` : le `text` produit par le pilote après avoir effacé `deletes` caractères, avec `code` à null ;
- `repeat` : la touche de répétition qui tape `text`.

Tout le reste lève une erreur.

Voici ce qu’il renvoie :

- `text()` : le texte de la page, une fois les corrections et les développements appliqués.
- `ngrams()` : `{ chars, bigrams, trigrams, breaks }` pour le texte de la page, sous la forme qu’accepte `analyse()` et
  avec le sens des tables « final » de la base. Une pause d’au moins `max_keystroke_delay_ms` coupe la chaîne, comme dans
  `walker.lua`.
- `liveWpm(at)` : la valeur qu’affiche le widget WPM (le texte produit pendant la fenêtre glissante, 0 après
  `wpm_idle_reset_ms`).
- `summary()` : le résumé de l’essai, avec ces champs :
  - `keystrokes`, `typedChars`, `backspaces`, `erasedChars`, `perKey` et `perFinger` (`"left.index"`…) ;
  - `unplaced`, les codes absents du clavier ;
  - `hotstrings` `{ uses, chars, erased, savedChars }`, où `savedChars` correspond à
    `events_hotstring.net_saved_chars` (le texte produit moins l’abréviation) ;
  - `repeats` `{ uses, chars, savedKeystrokes }` ;
  - `wpm`, la vitesse d’une saisie. Ce sont les touches qui ont tapé ou effacé du texte, rapportées à leurs délais, chacun
    plafonné à `max_keystroke_delay_ms` (`keystats.lua` sur Linux, `log_manager.lua` sur macOS).
- `sessionEvents()` : `session_start`, `idle_start`, `idle_end` et `session_end`, avec leurs champs `at` et
  `duration_ms`, tels que les enregistre `events_session`.

Les tests (`node --test "packages/services/metrics/tests/web/unit/*.test.js"`) rejouent les corpus partagés
`corpus/keystats/wpm_vectors.json`, `corpus/keystats/session_events_vectors.json` et
`corpus/metrics/live_wpm_produced_text_vectors.json`. Ils tapent aussi un corpus français avec des fautes, des
corrections et un hotstring. Son résultat dans `analyse()` doit être exactement celui du texte final compté par
l’analyseur lui-même.

### Ce que le navigateur ne peut pas faire

- Relever l’utilisation des applications : l’application au premier plan, les titres de ses fenêtres, les changements
  d’application et les catégories viennent du système. Une simulation ne montre qu’une application (la page) et aucun
  changement.
- Tenir des statistiques par application : tous les totaux appartiennent à cette seule application.
- Alimenter la base SQLite keystats : ni lignes, ni journaux, ni écritures différées, ni migrations, ni maintenance, ni
  export, ni purge. Le résumé contient les données qu’aurait une ligne de la base ; les vues d’historique des tableaux de
  bord, elles, ont besoin d’une base.
- Conserver les données d’une session à l’autre : l’enregistreur vit aussi longtemps que la page, et la recharger fait
  repartir de zéro. Une simulation ne montre que l’essai en cours, jamais un historique.
- Produire les tables quotidiennes du parcours des frappes : l’enregistreur garde ce que montre un essai en direct. Il
  manque donc l’activité par heure, les rafales, les séries, les erreurs en cascade et les familles de n-grammes au-delà
  des trigrammes. La confidentialité des fenêtres privées et le gain des abréviations n’y sont pas non plus.
- Suivre le pointeur : le suivi de session l’accepte, mais l’émulation ne lui transmet que des appuis sur des touches.
  L’activité du pointeur ne prolonge donc pas une session et ne met pas fin à une période d’inactivité.
- Mesurer le temps comme le système : les horodatages des événements du navigateur remplacent l’horloge monotone du
  pilote. La répétition des touches, la latence de saisie et l’affichage du widget pendant une rafale
  (`wpm/activity.lua`) relèvent du système et du widget.
