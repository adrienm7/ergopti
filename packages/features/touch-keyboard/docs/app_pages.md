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
3. On Android, extend `WebPage` and declare the activity with `android:process=":page"`. On iOS, extend `WebPage` too.
4. Try the page as the applications open it with `tools/test/lib/phone-page-host.cjs`.

## What a page may do

- Nothing goes through a network. The application answers every request, with a file of the page or with nothing; the page
  cannot open another address; and its policy (`policy`) lets it load its own files alone. A script, a style or a handler
  written in the document is refused when the page is built.
- It never writes the settings of the keyboard. It says what the user asked for, and the application checks it before it
  changes anything.
- What it keeps in `localStorage` is only how its screen looks (a panel left open): it goes in no backup, and the system
  may clear it. An unfinished work goes through `keep`.
- It lives in a process of its own on Android, which ends with it: the keyboard never carries a web engine.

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
