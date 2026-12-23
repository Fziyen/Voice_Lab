# Voice Lab Privacy Policy

Effective date: 23 December 2026

Voice Lab ("the app") is made by Lena Fziyen. This policy explains what the app does with your information. The short version: **Voice Lab does not collect, share or sell any personal data. Your voice and recordings stay on your device.**

## What the app uses

### Microphone
The app uses your microphone only after you press Start, to analyse your voice (pitch, estimated resonance and a spectrogram). Analysis happens entirely on your device. The microphone turns off when you press Stop, leave the screen or switch to another app.

### Data stored on your device
Depending on what you use, the app stores the following in its private storage on your device:

- Practice recordings you make, their measurements (pitch, formant estimates, waveform), and how each was recorded: the kind of device, and short fingerprints of the microphone and of the text you read, never their names or the text itself
- Reference vowel recordings you choose to keep
- Recordings you import (History → Import recording) or share to Voice Lab from another app: an encrypted copy of the audio, analysed like a practice recording, with the file's name, its format and quality, and the date stored in the file, if it has one. The original file is never changed or sent anywhere. On phones, the temporary copy the file picker or the other app gives Voice Lab is deleted once the import finishes.
- Your settings (theme, pitch range, practice goals, display options, and the length and steps of your daily routine)
- Your practice reminder times, days and any reminder messages you write
- A practice log of when you practised and for how long (recordings and the daily routine) and of the days you spoke into the microphone, used for your streak, the day you last finished the daily routine, and the week you last answered the listen-back suggestion (no audio)

Recordings, their measurements, and their names and notes are stored encrypted (XChaCha20-Poly1305). The key is created on your device, kept in its secure key store (Android Keystore, Apple Keychain or Windows Credential Manager), and never leaves the device or goes into device backups. A recording is decrypted only while the app uses it; when you listen back, the app keeps a temporary decrypted copy in its private cache and deletes it when you leave. If you export a recording, the exported file is not encrypted, because you chose to take a copy out of the app.

This data never leaves your device through the app, except in a backup or export you choose to make (below). It is removed when you delete it in the app (History, or Settings → Recordings & privacy → Manage practice recordings → Delete all local practice data) or when you uninstall the app.

On Android, the app opts out of Google cloud backup and device-to-device transfer. On iOS, your device's own backups (iCloud or computer), if you have turned them on, may include app data as part of your personal backup; recordings in it stay encrypted and cannot be opened without the key, which is not backed up. Voice Lab itself never sends it anywhere.

### Notifications (practice reminders)
If you turn on practice reminders, the app asks for permission to show notifications and schedules them with your device's own notification system, at the times and on the days you choose. Reminders are created and delivered on your device; no server is involved and nothing is sent anywhere. Reminders are off until you turn them on, and you can change or turn them off at any time in Settings → Practice → Practice reminders, or in your device's settings.

### Exporting
If you choose Export on a saved session, the app creates a zip file (audio and measurements) and opens your system's save dialog. You decide where it goes. Nothing is exported unless you ask.

### Backups
If you choose Settings → Recordings & privacy → Back up & restore, the app creates one file with your saved sessions (audio, measurements, names and notes), your reference recordings and your practice log, encrypted with a passphrase you choose (Argon2id and XChaCha20-Poly1305). It is handed to your system's save dialog or share sheet, and you decide where it goes. The passphrase is never stored or sent anywhere; without it the backup cannot be opened, by anyone. Restoring reads a backup you pick and adds its contents to this device's encrypted storage. The app never makes or uploads backups by itself.

### Updates (Mac and Windows)
On a Mac or PC, Voice Lab can look for new versions. It asks first, and doesn't go online until you agree or choose to check for updates yourself. If you agree, it looks once a day, when you open it, and you can turn this off at any time in Settings → Updates. Phones and tablets get updates from their app store instead.

To look for an update, the app downloads a short list of versions from the Voice Lab website (hosted by Vercel). If you choose to install one, it is downloaded from GitHub. Like any web server, these receive your IP address and basic details of the request, such as the time and the app's name and version, and may keep them in their logs under their own privacy policies. Nothing else is sent: no recordings, measurements, settings or identifiers.

## In a browser
Voice Lab also runs in a web browser. It works as described above, with these differences:

- **Where your data is kept.** Everything listed under "Data stored on your device" is kept in your browser's storage for the Voice Lab site (IndexedDB and local storage), on your own computer or phone. It is not sent to the website or anywhere else. Temporary copies, such as the decrypted audio used when you listen back, stay in memory only and are gone when you close the page.
- **Encryption.** Recordings are encrypted in the same way, but browsers have no secure key store like Android Keystore or Apple Keychain, so the key is kept in your browser's storage for the site. This protects less than a device key store: someone who can use your browser profile could reach the key.
- **Microphone.** Your browser asks before Voice Lab can use the microphone. You can allow or block it at any time in your browser's site settings.
- **Practice reminders.** When you turn them on, your browser asks for permission to show notifications. Browsers can't schedule notifications without a push server, which Voice Lab doesn't have, so reminders appear only while Voice Lab is open in a tab. Nothing is sent anywhere.
- **Importing, exporting and backups.** A file you import is read into the page; the original file is not changed. Exports and backups are saved as downloads, and you decide where they go.
- **Deleting your data.** Besides deleting it in the app, you can remove everything by clearing the Voice Lab site's data in your browser's settings. Clearing your browsing data can remove it too, so make a backup if you want to keep your sessions.
- **The website.** The website and the browser version are delivered by a hosting provider (Vercel). Like any web server, it receives your IP address and basic details of each request, such as your browser and the time, in order to send you the pages, and may keep these in its logs under its own privacy policy. The website and the browser version use no cookies, analytics or third-party scripts, and load all their files and fonts from the site itself.

## What the app does not do

- No accounts or sign-in
- No analytics, advertising or tracking
- No third-party services that collect data
- No internet connection is used to process or store your voice
- No selling or sharing of data

## Children
Voice Lab is not directed at children under 13 and does not knowingly collect data from anyone.

## Health
Voice Lab is a practice and feedback tool. It is not a medical device and does not diagnose or treat any condition. Pitch ranges and resonance estimates describe sound only, not gender or identity.

## Changes
This policy is published at https://github.com/Fziyen/Voice_Lab/blob/main/docs/PRIVACY_POLICY.md. If it changes, the new version will be included in an app update and published there, with a new effective date.

## Contact
Questions or requests: https://voicelab.site/support.html
