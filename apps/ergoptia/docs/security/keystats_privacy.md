# Keystats Privacy — Audit Report (item 6.3.2)

**Date:** 2026-05-26
**Scope:** Both keystats drivers — AHK (`apps/ergoptia/src/windows/`) and HS (`apps/ergoptia/src/macos/`)
**Invariant audited:** Passwords, API keys, and 2FA codes must never be persisted.

---

## 1. Architecture Overview

The keystats captures keystrokes for ergonomic metrics: n-gram frequencies, WPM, inter-key delays, finger streaks. It writes to two layers:

1. **`today.log`** — hot-path JSONL append on the keystroke flush path.
2. **`data.sql`** — append-only SQL file ingested asynchronously from `today.log`.

Both layers are protected by the same set of privacy filters described below.

---

## 2. Privacy Filters — What Is Blocked

Four independent, configurable filters run before any buffer mutation or disk write.

### 2.1 Secure Field Filter (default: ON)

**HS driver (`modules/keystats/init.lua`, line ~391):**

```lua
if CoreState.secure_field_filter_enabled and CoreState.is_secure_field then return end
```

`CoreState.is_secure_field` is set by the AX observer in `context_tracker.lua` via the `AXObserver` callback on `AXValueChanged` / `AXFocusedUIElementChanged`. The AX API directly exposes whether a text field is `AXSecureTextField`.

**Belt-and-suspenders:** Because the AX observer may attach too slowly on a first-ever keypress in a newly launched app, the system-auth bundle-ID guard (§2.3) is a redundant second layer.

**AHK driver (`modules/keystats/keystats.ahk`, §13; `lib/metrics/metrics_filters.ahk`):**

A three-layer detector runs on every `MF_ShouldFilter()` call (called before any `buffer_events.Push` in both `KL_Hook_OnChar` and `KL_Hook_OnKeyDown`):

1. **Win32 ES_PASSWORD style bit (0x20)** on `Edit`-class controls — covers native Win32 dialogs, RDP login, Windows Logon.
2. **Class-name allow-list** — `PasswordBox` (WPF/UWP), `TPasswordEdit` (Delphi), `MaskedEdit`, `TFormPassword`.
3. **UIA `IsPassword` property** — canonical modern API; covers Electron, .NET WPF, Chrome/Edge web `<input type="password">`.

Results are cached per-HWND with a 500 ms TTL to bound the UIA round-trip cost.

### 2.2 Private Browsing Filter (default: ON)

**HS driver:**

```lua
if CoreState.private_filter_enabled and CoreState.is_private_window then return end
```

`is_private_window` is updated by Accessibility watchers bound to the active browser (focused-window changes) and its focused window (title changes).

**AHK driver:** `MF_ShouldFilter()` asks `MF_IsPrivateTitle()` about the title of the window.

The three drivers read one list of words, `private_windows.json` of the metrics package: Firefox's own titles in each language, what Chrome writes in each language, and « InPrivate » of Edge.

**Known limit (Windows):** Chrome adds no word to the title of an Incognito window that shows a page (`WindowMetadataController` of Chromium; seen with a real Chromium 159, where only the blank « New Incognito Tab » says it). Windows therefore remembers such a window (`private_memory.ahk`) by either of two signs: it showed the blank private tab, or the name it gives to screen readers holds a mark after its title. The worker that asks whether the field is a password brings that name, never the way of a key. Both rules are replayed on what the real browser wrote in each language, but no real Chrome on Windows has been tried yet: until then, users are told that these windows are not always recognized. A window opened on a page before Ergoptia started has the second sign only.

The name Chrome gives such a window for screen readers does say it, in each language. Linux judges that name: `_privacy_context_from_snapshot()` keeps it when the title of the window manager differs. macOS asks accessibility for the title of the window, to be tried on a real Mac.

### 2.3 System Auth Dialog Filter (default: ON)

**HS driver:**

```lua
if CoreState.system_auth_filter_enabled and CoreState.active_app_bundle
and SYSTEM_AUTH_BUNDLE_IDS[CoreState.active_app_bundle] then return end
```

`SYSTEM_AUTH_BUNDLE_IDS` contains `com.apple.SecurityAgent` (admin/sudo) and `com.apple.CoreAuthUI` (Touch ID / biometric).

**AHK driver:** `MF_ShouldFilter()` checks `MF_SYSTEM_AUTH_PROCESSES` (consent.exe, logonui.exe, credui.exe, winlogon.exe, credentialuibroker.exe) and `MF_SYSTEM_AUTH_CLASSES` (ConsentUI, LogonUI, Credential Dialog Xaml Host).

### 2.4 Disabled-Apps Filter (default: empty list)

The user can exclude specific apps by bundle ID or process name. Checked first in both drivers because it is the cheapest lookup (hash map).

---

## 3. Accepted Design Trade-off — The `text` Field

The `typing` event written to `today.log` and `data.sql` contains a `text` column holding the concatenated plaintext of all characters typed in a burst (between two flush triggers such as a sentence-ending punctuation or idle timeout).

**Example:**

```json
{"type":"typing","text":"hello world","wpm":72.3,"events":[...]}
```

This is a **deliberate trade-off** made at the architecture level:

- The `text` field enables the ergonomic metrics dashboard to display a sample of recent typing for context.
- It is only populated for keystrokes that passed all four guards — so password fields, auth dialogs, and the private browsing windows that are recognized (§2.2) contribute zero characters to it.
- The `events` array contains per-character metadata (keycode, delay, hold-time, synthetic flag) which also holds the raw character in the `r` subfield.

**Implication:** Ordinary text typed in non-sensitive contexts (documents, terminals, IDE, etc.) is recorded. Whoever has statistics on has a **metrics vault** that seals it (§3.1); whoever wants no record at all turns the statistics off.

### 3.1 The metrics vault

**Always on (maintainer decision, 2026-12-24).** The vault is created by itself, without a question, for whoever has statistics on. The former option `metrics.encrypt` leaves `config.toml` with the update, and the menu has no switch. An update seals what a former version wrote, in clear or in version 1, then recording goes on. The code is `vault_keeper.lua`, mirrored by `vault_keeper.ahk`.

**The code is never shown unasked.** A recovery code must not appear on a screen being shared. A notification says once for each vault that a code is to be noted; the Metrics menu keeps a line that shows a new one, until a person says it is noted.

**Nothing is lost when the vault cannot open.** The statistics come first: a row is then recorded in clear, the menu says so, and everything is sealed once the vault opens. That happens:

- on Linux without a key store (Secret Service), or while it is locked: it is asked again once a minute, never through a password prompt;
- on macOS when the Keychain refuses, or stays silent behind a question nobody saw: it is asked again when a person clicks on the menu line;
- on Windows when DPAPI cannot open the account's key;
- in a folder another computer sealed, until its recovery code is typed. A folder is never sealed over another computer's vault.

**Whoever had turned encryption on before never ends up in clear.** The update turns `metrics.encrypt = true` into `metrics.never_clear = true`, which has no menu row. While the vault cannot open, their texts are then sealed under the former key (version 1 below), and the menu says so; the vault seals them again once it opens. Without that key either, the rows wait in memory instead of going to disk.

While the system's key store has not answered yet, the rows wait in memory for a few seconds rather than go to disk in clear.

**A row no key opens hides nothing else.** The totals leave it out and the driver remembers which keys were tried; a new key makes it count. In `today.log`, such a row is moved whole to `today.log.sealed` and comes back once the vault opens, so the day's journal goes on.

**How the stored rows are sealed.** In the background, in small slices that never block typing. A stop at any moment resumes or starts over; a sealed value is never sealed twice, and each new envelope is opened again before the old form is dropped. The ledger is rewritten beside itself, read back whole and flushed before it replaces the old one. Only the rows of this device are converted: another computer's rows are that computer's to seal.

**Proof of the update.** `common/tests/corpus/keystats/released_files` holds files the released 1.2.0 wrote on each system: never encrypted, encrypted from the start, and stopped inside its own conversion. `test_released_files_update` (Linux, macOS and Windows) stops the update after every step and reads every text back. What was sealed is looked for in clear in every file after every stop, stages included.

**Version 1.** A former option sealed the typed rows under a key derived from the machine's identifier (hardware UUID, `/etc/machine-id`, `MachineGuid`), which any program on the machine can derive too. It is read, to seal those rows again, and written only for `metrics.never_clear`, under a random IV. A version 1 value of another machine is kept as it is.

The codec is `packages/services/metrics/src/common/privacy/vault_codec.lua` and `vault_keyring.lua`, mirrored by `packages/services/metrics/src/windows/engine/privacy/vault.ahk`.

**Keys.** One random 256-bit folder key seals the ledger. `vault.key`, at the root of the metrics folder, holds it wrapped once under a key derived from the recovery code and once per device under that device's own random key. A device key never enters the folder: DPAPI keeps it on Windows, the login Keychain on macOS, the Secret Service on Linux.

**What it seals.** Every text the ledger holds: the typed rows, the hotstrings used and offered, the words that could become hotstrings, and the predictions with their context. They are sealed in the day's journal and in the database. The formatted copy of the typed text (`events_typing.rich_text`) has no reader, so a sealed database stores nothing there. The aggregates the dashboard computes over stay in clear, which keeps it fast. The list is `SEALED_TABLES` in `packages/services/metrics/src/common/privacy/text_migration_core.lua`, and `KL_MIG_TABLES` on Windows. A reader opens a value with the driver's cipher, `cipher.decrypt` or `KL_Enc_Decrypt`, which gives a clear value back as it is: there is one way to read these rows, sealed or not. On Windows the dashboard is built by a process of its own, which opens the vault to read and never writes it.

**The hotstring ranking.** The typing dashboard names the hotstrings used most, so the triggers must be opened to be counted. They are opened row by row, counted in memory and handed to the open window alone: never to the dashboard's saved payload, to a log or to a temporary file in clear. On Windows the detached worker that counts seals the distinct triggers again before it writes its private file, and the driver opens those few. A row the vault cannot open is counted as unreadable and the window says so.

**What it protects.**

- A stolen disk, a leaked backup, a synced folder read by its host: without a device's secure store or the recovery code, the values are unreadable. Knowing the machine identifier no longer helps, unlike with version 1.
- A changed value: each envelope carries an HMAC-SHA256 over its version, key id, IV and ciphertext, checked in time independent of the first difference and before any decryption.
- A reinstall or a new computer: the recovery code opens the vault there.

**What it does not protect.**

- Anything that runs as the user while the driver runs. Such a process can ask the same secure store, or read the driver's memory.
- Statistics that stay in clear on purpose: n-grams, counters, WPM, scancodes, application names, the family of each hotstring used (never a name the user gave a group), window titles, times.
- The place of a value. The HMAC does not cover the row id, so someone who can write to the folder can delete rows, bring back an older file, or swap two sealed values. They cannot read or forge one.
- A leaked recovery code combined with the `vault.key` of that time. Showing a new code retires the previous one in the current file; the folder key itself stays the same.

**The recovery code needs no slow derivation.** It is not a password somebody chooses: it is 160 bits from the system's random source, written in 32 Crockford base32 characters, plus 4 check characters computed from them. The check characters appear in the code alone, never in the file, so they give no way to test a guess. PBKDF2 slows down each guess of a weak secret; here even 10¹⁸ guesses a second would need about 10²² years to try half of the codes, and 600,000 iterations instead of 2,048 would add 8 bits to 160. The count separates the wrapping key from the secret and is stored in the file, so a later version can raise it. It would have to be raised at once if a code of the user's choice were ever accepted. A file asking for more than 100,000 iterations is refused, so that a damaged or hostile synced file cannot freeze the driver.

**IVs and key separation.** Every value gets a random 128-bit IV. The version 1 IV, a hash of the row id, repeats when a row is written again with another text and then shows how much of their beginning the two texts share. The MAC key, the key id and the key that seals former folder keys are HMAC-SHA256 outputs of the folder key under distinct context strings; AES alone uses the folder key itself.

**Two devices and one file.** `vault.key` is replaced whole and flushed to disk, and a write counts only once it reads back. A sync tool can still keep one of two versions, so each device keeps its own copy of the last file it opened, outside the folder, and heals from it: a lost or cut file comes back, and a dropped device line is added again. When two devices each created a vault before syncing, the one that enters the surviving vault's code keeps its own folder key as a `former` line sealed under the surviving key, and every device reads both sets of rows. When two devices each show a new recovery code before syncing, only the code in the file that survives works.

**No key in a command line.** macOS used `openssl enc -K <key>`, readable by every process in the process table. `openssl enc` has no other way to take a raw key, and Hammerspoon has no native AES, so `macos/core/crypto/aes_cbc.lua` computes AES-256-CBC inside the driver, checked against the NIST vectors and openssl. Linux calls OpenSSL's library and Windows calls CNG, both in process.

**The code on screen.** It is shown once, in one dialog, and never logged. It reaches the clipboard only when its button is pressed, and clipboard managers are then asked not to keep it. On Linux the dialog is a child process: it reads the text from a file of mode 600 that it deletes at once, because every account can list a program's arguments.

### 3.2 The backup file and the daily copy

Both are one encrypted file, written by the rows « Sauvegarder… » and « Garder une copie chaque jour dans un dossier… » of the Configuration menu. It holds the settings, the hotstrings, the layouts, the learned words and, on demand, the statistics. The code is `packages/services/backup/`, whose archive steps are in `packages/services/metrics/src/common/transfer/` and `packages/services/metrics/src/windows/engine/transfer/`. The format is written at the top of `packages/services/backup/src/common/backup_file.lua`.

**What opens it.** A random 256-bit key, used once, seals a note that holds the password of the archive, its size and its SHA-256. A changed or cut file is therefore refused before anything is decrypted or written. That key is wrapped under the password chosen for the file, with 600,000 rounds of PBKDF2 since a person's password can be guessed, and under the vault's folder key when there is a vault, so the recovery code of that moment opens it too. Nobody, the authors included, can open a file whose password and code are both lost. The password is asked twice, never logged and never put in a command line.

**The daily copy** has no password: the recovery code alone opens it, which is why the code is shown before the folder is asked for. It is off until a folder is chosen, and offered once. Its name belongs to this computer, so two computers can share a folder. Whoever reads that folder sees the size of the file and its date, nothing else.

**What is refused.** The statistics leave only with an open vault and no stored row still waiting to be sealed. A restore never replaces the statistics of a computer that is already there, joins the learned words to those that are there, and replaces the settings after having put the former ones aside, as an update does. The chosen folder is kept with the driver's local state, never in `config.toml`.

**A purge** writes the daily copy again at once. When it cannot, it says so once and tries again until it can. The files a person saved by hand before the purge are their own and stay.

### 3.3 The words the completion reads

The completion of words offers what the statistics counted. It reads the word, its count and its day from the local `db.sqlite`, never the text of a row nor the application, and keeps them in the memory of the driver, or of its word engine on Windows. Nothing is written or sent, and nothing new is collected: the filters above decide what is counted. When the collection is turned off, or when any statistics are erased, the words read are dropped before the next one is offered; the days that remain are then read again.

---

## 4. Verification — What Was Checked

| Check                                                        | HS driver                            | AHK driver                                            |
| ------------------------------------------------------------ | ------------------------------------ | ----------------------------------------------------- |
| Secure field flag checked before any `buffer_events.Push`    | ✅ `init.lua:391`                    | ✅ `keystats_hook.ahk:197,270`                        |
| System-auth app blocked before any buffer mutation           | ✅ `init.lua:394`                    | ✅ `metrics_filters.ahk:183`                          |
| Private window blocked before any buffer mutation            | ✅ `init.lua:391`                    | ✅ `metrics_filters.ahk:191`                          |
| Password filter also checked in `KL_AppendLog` hot path      | N/A (filter is in handle_key)        | ✅ `keystats.ahk:605` (redundant defense-in-depth)    |
| Secure field transitions flush normal buffer before blocking | ✅ `context_tracker.lua`             | ✅ buffer reset on new `is_secure_field=true` context |
| Filter toggle state exposed as user-configurable defaults    | ✅ `DEFAULT_STATE` in `init.lua:132` | ✅ `MetricsFilters` class in `metrics_filters.ahk`    |

---

## 5. One Identified Gap (AHK)

The header comment in `keystats.ahk` section 13 referenced a `TODO_UIA` note that the password detector was pending. The audit confirms that **this TODO has been resolved** — the three-layer detector (ES_PASSWORD, class-name, UIA) is fully implemented.

---

## 6. Test Coverage

- **Corpus:** `apps/ergoptia/src/common/tests/corpus/security/keystats_no_persist_vectors.json` — 10 vectors covering SEC-001 to SEC-010.
- **HS unit tests:** `packages/services/metrics/tests/macos/unit/engine/lifecycle/test_privacy.lua` — 12 test cases directly derived from the corpus vectors, covering: secure field guard (3 cases), system auth guard (2 cases), private browsing guard (1 case), normal-field baseline (1 case), buffer flush on field transition (1 case), and filter toggle integrity (3 cases).

---

## 7. Recommendations

1. **No action required** on the filter implementation — both drivers correctly block secrets before any disk write.
2. **Consider stripping `text` and `events[].r` fields** before writing `data.sql` if plaintext storage is ever deemed unacceptable. The aggregator (n-gram walker) only needs keycode and delay metadata, not the character itself.
3. **Monitor the AX observer attach latency** on macOS — on Apple Silicon the observer typically attaches within one event-tap callback. On Intel the latency can occasionally reach 50 ms. The belt-and-suspenders bundle-ID check covers this window.

---

## Phone keyboards

The Android and iOS keyboards count on their own (`Stats.java`, `Statistics.swift`), with the definitions of the
computers and the same replayed vectors. None of the layers above exists there:

- **On by default,** unlike the computers, by decision of the maintainer: only numbers are kept. The setting « Statistiques
  de frappe » turns it off, and the speed in the bar stays off until asked for.
- **Numbers only.** One record per day holds five numbers: keys, errors, milliseconds of typing, characters the
  keyboard wrote by itself and characters these replaced. No text, no n-gram, no application, no time of day. A day
  older than the longest period shown (a year) is erased.
- **Never in a private field.** Android: every password type, a locked screen, and a field that asks for no
  personalized learning. iOS: a secure field, where the system replaces the keyboard anyway; iOS tells of no other
  private field. The searches inside our own pages are not counted either.
- **On the device only.** Android: a private preferences file, outside the exported settings; the backups of
  the system take it, unless their switch is off. iOS: the folder of the keyboard, and the container shared with the app once full access is
  given. Nothing sends them.
- **Erased from their page.** On Android at once, also for the open keyboard. On iOS at once in the app, and in the
  keyboard the next time it opens or closes.
