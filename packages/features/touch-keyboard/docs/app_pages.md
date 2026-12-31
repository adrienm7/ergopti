# Pages of the computers in the phone applications

Some windows of the computers are worth having on a phone too, and writing them again in Java and in Swift would give
three versions to keep alike. The phone applications open them as they are, in the web view of the system. The numbers are
in `catalog/common/app_pages.json`, the page's side in `src/web/app_page.js`, and
`tests/android/unit/app_pages_vectors.json` holds the cases both applications replay.

## Adding a page

1. Write the page in the module it belongs to: an `index.html` that names its scripts and stylesheets. A phone screen
   often asks for another layout than a window; the models and the readers stay those of the computers.
2. Name it in `PAGES` of `tools/build/phone-pages.cjs`. The build makes one script and one stylesheet of it, and keeps the
   texts it uses in the 21 languages.
3. On Android, extend `WebPage` and declare the activity with `android:process=":page"`. On iOS, extend `WebPage` too, and
   present it: its bar carries the button « Retour », since iPhones have no back gesture over a sheet.
4. Try the page as the applications open it with `tools/test/lib/phone-page-host.cjs`.

## What a page may do

- Nothing goes through a network. The application answers every request, with a file of the page or with nothing; the page
  cannot open another address; and its policy (`policy`) lets it load its own files alone. A script, a style or a handler
  written in the document is refused when the page is built.
- It never writes the settings of the keyboard. It says what the user asked for, and the application checks it before it
  changes anything.
- What it keeps in `localStorage` is only how its screen looks (a panel left open): it goes in no backup, and the system
  may clear it. An unfinished work goes through `keep`.
- It lives in a process of its own, which ends with it: the keyboard never carries a web engine. On Android the application
  declares that process; on iOS the system gives one to every web view, and `kept` serves when it stops it.

## Messages

One JSON text each, with `v` (the version) and `do` (the name). A text of another version, or without a name, is not heard.

| Who         | `do`     | With                   | What it does                                                          |
| ----------- | -------- | ---------------------- | --------------------------------------------------------------------- |
| page        | `ready`  |                        | It can be opened. Not said in time, the application tells why         |
| application | `open`   | what the page needs    | Opens it. `kept` is there when the system had closed the application  |
| page        | `keep`   | `state`                | What to find in `kept`                                                |
| application | `back`   |                        | The back gesture: the page closes what it has open, or says `close`   |
| page        | `close`  |                        | Closes the page                                                       |
| page        | `pick`   |                        | Asks for a file, which comes as `picked` with its `name` and `base64` |
| application | `picked` | `name`, `base64`       | A file, asked for or opened with the application                      |
| page        | `save`   | `name`, `mime`, `text` | Saves a file where the user says, then says `saved`                   |
| either      | `post`   | `payload`              | What a page of a window says to its host, and the answer              |

A page adds its own names to these. In a page made for a window, `host_bridge.js` finds the application where it finds
WebView2: what it posts arrives as a text in `payload`.

## The page of the layouts

`apps/lab/src/web/layout_phone` brings a layout of any format the Lab reads, or changes one, with the readers and the models of
the Lab. The application gives it what it needs in `open`: `view` (`import` or `edit`), the `language` of a new layout and
the `languages` there are, the `names` already taken with their identifiers, `least` (the fewest keys, `least_keys`), and
then a `file` (`name`, `base64`), a `text`, or a `layout` with its `held` signs and its `id` (none: it becomes a new one).
`export` asks for its file at once.

| Who         | `do`      | With                          | What it does                                                       |
| ----------- | --------- | ----------------------------- | ------------------------------------------------------------------ |
| page        | `add`     | `layout`, `held`, `id`, `use` | Keeps the layout, in place of `id` if there is one, and may use it |
| application | `refused` | `why`                         | It was not kept, and why; the page stays                           |
| page        | `try`     | `layout`, `held`              | Lends it to the keyboard, in the fields of this application alone  |
| application | `trying`  | `ours`                        | Whether the keyboard in use is this one, null when unknown         |
| page        | `tried`   |                               | Ends the trial                                                     |

On Android the page runs in a process of its own, where the settings must not be written: `Asked` receives what it says in
the process of the keyboard, and answers. On iOS the keyboard is another process: the application writes what is tried in
the folder both share, good for `trial_ms` and renewed while the page is open, so a page that ends badly leaves nothing
behind. iOS tells no application which keyboard is shown, so `ours` is null there and the page names the globe key.
`layout_page_vectors.json` holds what the page gives for one file of each
format; both applications keep each of them, read it again and find every key.
