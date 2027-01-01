# Changelog

## 1.0.2 (2027-01-01)

More accurate permissions, a new permission to check, and no more false microphone alerts.

### New

- **Input Monitoring.** See which apps are allowed to watch what you type. This also works on macOS 27.
- **Powerful Apps filter.** One click shows only the apps with a warning.
- **Settings button.** Open Settings from the main window.

### Fixed

- **Contacts.** On macOS 26 and older, Contacts always showed "Not Requested", even for apps that had access.
- **False microphone alerts.** macOS's own media controls no longer count as an app using your microphone.
- **Location.** On a Mac with several users, you now see only your own choices.

### Improved

- **New apps show up by themselves.** The list updates when you install or remove an app, including iPhone and iPad apps.
- **Easier search.** Accents no longer matter: "cafe" finds "Café".
- **VoiceOver.** App rows no longer say "0 permissions granted" when the permission list can't be read.
- **Safer updates.** The part that installs updates, Sparkle, is now version 2.11.2.

## 1.0.1 (2026-12-18)

PrivacyLens now tells you when an app is using your camera or microphone, and it is ready for macOS 27.

### New

- **Camera and microphone watch.** A small eye in the menu bar gets a red mark while an app records. Click it to see which app is using what, now and recently. Notifications are optional and off by default.
- **Automatic updates.** PrivacyLens checks GitHub once a week and offers new versions. You can change this in Settings.
- **Settings.** Keep the Dock icon, the menu bar icon, or both. Launch at login starts PrivacyLens quietly in the menu bar.
- **Limited access.** Apps that can see only some of your photos now show "Limited" and count as allowed.

### Improved

- **macOS 27.** Apple no longer lets any app read Camera, Microphone, Contacts and similar permissions. PrivacyLens now says so and links to the right page in System Settings, instead of showing "Not Requested". The Camera and Microphone filters list the apps the menu bar has seen using them.
- **More apps found.** Apps inside folders in Applications, and Safari, now show up, with the names Finder uses.
- **Clear errors.** If the permission list can't be read, you see a message saying so, not an empty list.
- **Tidier details.** Granted and denied permissions come first, each date belongs to the status shown, and the filters wrap so all of them stay visible.

### Before you update

- From 1.0.0, update by hand this once: download the DMG, or run `brew upgrade --cask privacylens`. Later updates arrive on their own.
- macOS may forget PrivacyLens's Full Disk Access after updating. In System Settings, remove PrivacyLens with − and add it again.

## 1.0.0 (2026-10-15)

First release: every app's privacy permissions in one searchable list, with links into System Settings.
