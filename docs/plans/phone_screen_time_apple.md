<!-- docs/plans/phone_screen_time_apple.md -->

# What to ask Apple for the time in each application

Written on 31 December 2026 (Paris time). **Nothing here was sent**: only the
maintainer, who holds the account, sends a request to Apple. Read each text
again before sending it: it speaks in the maintainer's name.

## 1. Order

1. Ask the question of section 2. An answer that forbids the reading leaves
   only the drawn report, and changes the second request.
2. Ask for the rights of section 3, for the application and for the report
   extension: Apple approves each identifier apart. TestFlight needs them too.
3. Send a build once both are approved, with the review notes of section 4.

## 2. The question about the license

A forum thread says that section 3.3.3(P) of the Developer Program License
Agreement limits where the usage figures may go. The text of the agreement was
not read here (it asks for an account): **check its words before sending.**

> Subject: Screen Time figures in a statistics page and in a backup made by the user
>
> Hello,
>
> Our keyboard application would show adults the time they spend in each
> application of their own device. The figures would be read with
> `DeviceActivityData.activityData(filteredBy:using:)` on iOS 26.4 and later,
> after the user's own individual authorization, and stay on the device. They
> are never sent to us or to anyone else, never used for advertising, and we
> have no server that could receive them.
>
> Two actions of the user would take them elsewhere: a backup file the user
> saves where they choose, and the same statistics on the user's own computer.
>
> 1. Does section 3.3.3(P) of the Developer Program License Agreement allow the
>    application to keep these figures on the device beyond the period the
>    system keeps them?
> 2. Does it allow the user to export them in an encrypted file, or to their own
>    computer, by an action of their own?
> 3. Is the answer the same for a user outside the European Union, where only
>    the report extension may draw them?
>
> Thank you.

Until Apple answers, the figures of iOS stay out of the backup and of the
export.

## 3. The request for the rights

Rights: `com.apple.developer.family-controls` (distribution) and
`com.apple.developer.family-controls.app-and-website-usage`. Identifiers: the
application and its report extension.

> What does your app do?
>
> It is a keyboard with typing statistics. A page shows the user how their time
> goes: how long they typed, how fast, and, with this right, how long they spent
> in each application, at which hours and against a daily goal they chose.
>
> Who authorizes it?
>
> The person who uses the device, for themself (`.individual`). The app has no
> parental control, does not follow another person and blocks no application.
>
> Why does it need the usage figures and not only a report extension?
>
> The page adds the figures of several days, compares them with the typing done
> at the same hours, lets the user hide an application, and keeps the goal. In
> regions where the figures cannot be read, the page only shows the report the
> extension draws.
>
> What happens to the data?
>
> It stays on the device. The developer receives nothing. The user can hide an
> application, erase the figures of an application, or erase everything.

## 4. Review notes

> The page is in the application: Settings, « Mes statistiques », « Temps par
> application ». A button asks for the Screen Time authorization. Without it, or
> once it is withdrawn, the rest of the application works the same way. The
> keyboard extension reads none of these figures.

## 5. What stays open

- Whether a free Apple account may sign an application with these rights. If it
  may not, an installation by AltStore or Sideloadly has no such page: the row
  stays grayed and says so.
- Only one application at a time may hold the reading: a user who already gave
  it to another one must choose.
- The threshold events may come early or late, by the reports of developers:
  nothing exact may rest on them.
