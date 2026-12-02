# Data safety answers

Play Console → **App content → Data safety**, for 1.1.0 and on: what
AdMob and Firebase (Google Analytics and Crashlytics, see README's
Statistics section) collect. 1.0.0's form said the app collects no data.
The answers must match the [privacy policy](../../PRIVACY.md), which must
be on `main` before the release goes out.

## Data collection and security

| Question | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes (AdMob and Firebase send everything over HTTPS) |
| Which methods of account creation does your app support? | None: the app has no accounts |
| Do you provide a way for users to request that their data is deleted? | No (there is no account to tie it to; Settings → Statistics stops collection, and uninstalling resets the IDs) |

## Data types

Nothing is **shared** by the developer: Google runs AdMob and Firebase as
service providers. Nothing is processed ephemerally. Where AdMob collects
a type whatever the player does, it is **required**; what only Firebase
collects is **optional**, since Settings → Statistics turns it off.

| Data type | Collected by | Required or optional | Purposes |
| --- | --- | --- | --- |
| Location → Approximate location | AdMob (IP address); Analytics (country and region from the IP address) | Required | Advertising or marketing, Analytics, Fraud prevention, security and compliance |
| App activity → App interactions | AdMob (ads seen and tapped); Analytics (levels, moves, hints, screens, reminders opened) | Required | Advertising or marketing, Analytics |
| App info and performance → Crash logs | Crashlytics; AdMob | Required | Analytics |
| App info and performance → Diagnostics | Crashlytics (memory, storage, errors); AdMob (ad performance) | Required | Analytics |
| Device or other IDs | AdMob (advertising ID, app set ID); Analytics (app instance ID, the advertising ID outside the EEA, UK and Switzerland); Crashlytics (installation ID) | Required | Advertising or marketing, Analytics, Fraud prevention, security and compliance |

Leave everything else unticked: no personal info, financial info, health,
messages, photos, audio, files, calendar, contacts, web browsing or
precise location.

## 1.3.0: Google Play Games (saved in Play Console 2026-12-02)

From 1.3.0 a player can sign in to Google Play Games (sign-in,
achievements, a saved game with each level's stars and best moves). Google
publishes no Data safety notes for Play Games Services (checked
2026-12-02: no Play Games page, and the general Data safety article
doesn't mention it). That article says data collected only when a player
signs in can be **optional**, if the game can be played without it. On
**sharing**: the Play Games Services terms
(<https://developer.android.com/games/pgs/terms>) put Google under its
controller-controller data protection terms, so Google is not a service
provider here. "Not shared" rests instead on the article's exception for
data sent to a third party at the user's own request, where they expect it
(signing in to Play Games). This is a judgment, not Google guidance.
Additions, both **optional**, not shared, not processed ephemerally:

| Data type | Collected by | Purposes |
| --- | --- | --- |
| Personal info → User IDs | Play Games (the player's Play Games ID) | App functionality |
| App activity → Other actions | Play Games (achievements unlocked; the saved game's stars and best moves per level) | App functionality |

Not **Account management**: Play Console defines it as setting up or
managing "accounts you provide", and the game provides none. App
functionality covers "authenticate users". Other actions is Play Console's
type for "gameplay information".

The answers above stay: **encrypted in transit** Yes. **Account creation**
None: Play Games is Google's account, not the game's. Google's account
deletion help defines an app account as an identity the developer
provides, so **"Can users login to your app with accounts created outside
of the app?"** is also No (Yes asks how those accounts are made: SIM
binding or a service subscription, employment or enterprise, or Other).
**Deletion** still
No: the developer holds nothing to delete, and the player deletes their
Play Games data in the Play Games app or their Google account (PRIVACY.md
says so). The privacy policy's Google Play Games
section must be on `main` before 1.3.0 goes out.

## Also in Play Console

- **App content → Ads**: still "Yes, my app contains ads".
- **App content → Advertising ID**: still "Yes", with **Analytics**,
  **Advertising or marketing** and **Fraud prevention, security and
  compliance** ticked (already so since 1.0.0).
- **Privacy policy**: unchanged address,
  `https://github.com/manpreetgugga/toolcourier/blob/main/PRIVACY.md`.
