<!-- docs/plans/phone_screen_time.md -->

# Time in each application, on the phones

Studied and begun on 31 December 2026 (Paris time) from `batch-5`. The phone
must tell what the computers tell in `metrics_apps`: time in each application,
hours, categories, switches, screen off. The page stays the one of the
computers; a phone only gives it the same days.

## 1. What each system lets be read

| Fact                          | Android                                     | iOS                                                                                        |
| ----------------------------- | ------------------------------------------- | ------------------------------------------------------------------------------------------ |
| Source                        | `UsageStatsManager.queryEvents`             | Device Activity framework                                                                  |
| Permission                    | Usage access, given in Android's settings   | Family Controls, asked by the system; Apple must approve the entitlement first             |
| Figures outside the extension | yes                                         | `DeviceActivityData`, iOS 26.4, customers in the EU only; elsewhere only drawn, never read |
| Order of the applications     | yes, to the millisecond                     | no                                                                                         |
| Unlocks, screen on and off    | yes                                         | pickups, drawn by the extension                                                            |
| How far back                  | « a few days » (documentation), ten in AOSP | kept by the system                                                                         |

Not verified: whether a free Apple account may use Family Controls, and
whether the EU reading works in TestFlight before the entitlement.

## 2. Android

- `ScreenTime.java` (package `metrics`) is pure: Android's events of one day
  in, rows and marks out. It knows nothing of storage and is tested alone.
- `ScreenLog.java` holds the tables `events_app_switch` and `events_system` of
  the computers, created from the same `schema.sql`, in `screen_time.db`.
- Rules in `catalog/common/phone_screen_time.json`; categories are Android's
  own, in the ids of the page.
- `ScreenLog.manifest` gives the days as `common/ui/metrics_apps` reads them.
  The web frame that shows that page belongs to `phone_layout_lab`; until it is
  here, the settings show today and the last seven days.

### Nothing depends on staying alive

Android writes the events by itself. The application only remembers the day
under way, where it began and what was in front then. Each reading erases the
rows of that day and writes them again from the events, in one transaction, so
that reading once or ten times gives the same rows. A day that ended is never
touched again. Readings happen when the settings open, when the keyboard shows
(once in 15 minutes) and by a job (every 6 hours, battery not low).

| Event                        | What happens                                                                    |
| ---------------------------- | ------------------------------------------------------------------------------- |
| Keyboard killed, forced stop | the next reading takes what was missed                                          |
| Phone restarted, power cut   | the last application stops at its last known event                              |
| More than 7 days unread      | what remains is taken, and the page says before which day it is missing         |
| Midnight, another time zone  | the day is cut where the clock of the moment says midnight                      |
| Clock put back               | nothing counts twice; the time goes on from the new hour                        |
| Phone not unlocked yet       | Android answers nothing; nothing is lost, the next reading takes it             |
| Another phone, from a backup | the days stay, under the identity of the phone before; the new one adds its own |

### Privacy

Nothing is read before the user gives usage access. The rows hold the
application, the moment and the duration, never a title. They follow a backup
only when it is encrypted or goes straight to another phone. Hiding an
application erases its rows and its name in the rows of others. Erasing
everything moves the beginning to now: otherwise Android's own days would come
back at the next reading. Rows stay until the
user erases them, whatever their age.

### Battery screen

Google allows the direct request (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) only
for the uses it lists, and a keyboard that counts time is none of them. The page
« Fonctionnement en arrière-plan » therefore opens Android's list. The steps of
the makers are data (`background.json`), each with the page it was written from;
a maker without a page that was read is absent rather than guessed.

## 3. The computers

- Each hour of an application is its measured time (`manifest.app_hours`), no
  longer a share of the day by the characters typed.
- The time stops after `metrics.idle_minutes` without keyboard or mouse (5, or
  never), unless a program keeps the screen on: one rule, `presence.lua`. On the
  phones the screen turns itself off, which already stops the time.
- `metrics.goal_minutes` keeps the daily goal of the page.
- A Linux desktop that answers neither GNOME's nor freedesktop's question does
  not say that a video plays.

## 4. Still to do

- iOS: the grayed row, then the report extension and the EU reading, once the
  entitlement is decided (`phone_screen_time_apple.md`, not sent).
- Show `metrics_apps` in the web frame, with its goals and categories.
- Shared core: `android` and `ios` accepted by `devices.os`, one list from
  application to category for all systems.
- To try on a real phone: the usage access page of each maker, the job after a
  night, the cost in battery (`dumpsys batterystats`), and the steps of each
  maker on a current version.
