# PrivacyLens

PrivacyLens is a free Mac app that shows what your other apps are allowed to do. It also tells you when an app is using your camera or microphone.

![platform](https://img.shields.io/badge/platform-macOS%2014%2B-black) ![license](https://img.shields.io/badge/license-MIT-green)

[![Watch the PrivacyLens video: every app's privacy permissions in one searchable list](images/privacyLens-demo.jpg)](images/privacyLens-demo.mp4)

## Why I made it

When an app wants your camera, your files or your screen, your Mac asks you once. You click Allow and forget about it.

To check later, you have to open System Settings and go through a separate page for each permission. I wanted one list with every app in it.

## What you can do with it

- See your apps in one list, with the permissions each one has.
- Search for an app, or click a filter such as Screen Recording to see only the apps that have it. Powerful Apps shows the ones with a warning.
- See when a permission was last changed.
- Spot apps with a lot of power. An app that can both record your screen and control your Mac gets a red warning.
- Click a permission to open the right page in System Settings, where you can turn it off.
- Look at the eye in the menu bar. It gets a red "!" while an app is using your camera or microphone. Click it to see which app it is and which apps used them recently.
- Get a notification when an app starts using your camera or microphone. This is off until you turn it on in Settings.

## Install

You need macOS 14 or newer.

1. Go to [Releases](../../releases) and download `PrivacyLens.dmg`.
2. Open the file and drag PrivacyLens onto the Applications folder.
3. Open PrivacyLens from Applications.

The first time, your Mac will probably say it can't check who made the app. That's because I don't have a paid Apple Developer account. If you're happy to trust it, open System Settings > Privacy & Security, scroll down and click Open Anyway. You only do this once for each version you download.

If you use [Homebrew](https://brew.sh), you can install it from Terminal instead:

```bash
brew tap sabuz796/privacylens https://github.com/sabuz796/privacyLens
brew trust --cask sabuz796/privacylens/privacylens
brew install --cask privacylens
```

Homebrew needs the `brew trust` line for any app that isn't in its own collection. Older versions of Homebrew don't have that command, so skip it there.

### Turn on Full Disk Access

PrivacyLens asks for Full Disk Access when you first open it. Your Mac keeps its list of permissions in a protected file, and an app can't read that file without this access.

Click the button in PrivacyLens, then turn on PrivacyLens in the list that opens. If it isn't there, add it with the + button.

When you go from version 1.0.0 to a newer one, your Mac forgets this choice even though the switch still looks on. Remove PrivacyLens from that list with the − button and add it again with +. Later updates keep it.

Full Disk Access is a big permission, so it's fair to ask what happens with it. PrivacyLens uses it to read the permission list. It never changes that list, and nothing from it leaves your Mac. The code that reads the list is in [TCCDatabase.swift](PrivacyLens/Helpers/TCCDatabase.swift) if you want to check.

## How it works

1. PrivacyLens looks in your Applications folders to find your apps.
2. It reads the permission list your Mac already keeps and matches each entry to an app. It checks for changes about every 2 seconds.
3. Every 2 seconds, it also asks your Mac whether the camera or microphone is in use. It finds the name of the camera app in your Mac's system log.

PrivacyLens never turns on your camera or microphone, and it can't see or hear what they pick up. The history of which apps used them stays on your Mac. You can clear it, or choose how long to keep it in Settings.

It only goes online to check GitHub for updates (every 7 days by default; change it or turn it off in Settings), and it sends nothing about your apps or their permissions.

## Limitations

- **macOS 27:** only Full Disk Access, Screen Recording, Accessibility, Input Monitoring and Location can be read. The other 11 link to System Settings.
- **Read-only:** it can't change a permission. Only you can, in System Settings.
- **Coverage:** 16 permissions (no Automation), and only apps in your Applications folders.
- **Camera and mic:** only noticed while PrivacyLens runs, and uses under ~4 s can be missed. It may show "Unknown app", the wrong app (shared helpers like FaceTime's), or keep an app marked after it stops. Naming the camera app needs admin rights, is tested only on macOS 27, and a macOS update could break it.
- **Full Disk Access:** without a paid Apple Developer account, macOS can't check that the updater inside PrivacyLens is the original. A harmful program already on your Mac could try to swap it and use PrivacyLens's Full Disk Access. If that worries you, don't give PrivacyLens this access.
- **App IDs:** apps are matched by the ID they give themselves, which a dishonest app could copy. If it matters, check System Settings.

If something looks wrong, [open an issue](../../issues) and say which macOS version you have.

## For developers

You need Xcode 16 or newer. To build the app yourself:

```bash
git clone https://github.com/sabuz796/privacyLens.git && cd privacyLens
xcodebuild -project PrivacyLens.xcodeproj -scheme PrivacyLens -configuration Release -derivedDataPath build.noindex build
open build.noindex/Build/Products/Release/PrivacyLens.app
```

The project signs the app with a certificate called `PrivacyLens Dev`. Create a self-signed code-signing certificate with that name in Keychain Access, or change `CODE_SIGN_IDENTITY` in the project settings. Setting it to `-` also works, but then macOS forgets Full Disk Access after every build.

To run the tests, then build, install and open the app:

```bash
swift test
./Scripts/install_dev.sh
```

A check can stop common kinds of passwords, email addresses and other private information before a push. It won't catch everything. Turn it on once in each copy of the project:

```bash
git config core.hooksPath .githooks
```

### Releasing

First describe the new version in `CHANGELOG.md`, under a heading like `## 1.0.2 (2027-01-01)`. The update window shows that text, and the release stops without it.

Then start the release on GitHub with Actions > New Release > Run workflow. It needs three secrets, which only the project owner has to set up, once. Build the app first, because that downloads Sparkle's tools.

1. Make the key that signs updates:

   ```bash
   build.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   Copy the public key it prints into both `SPARKLE_PUBLIC_KEY` lines in `PrivacyLens.xcodeproj/project.pbxproj`. The public key isn't secret.

2. Give GitHub the private half:

   ```bash
   build.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/sparkle-private-key
   gh secret set SPARKLE_PRIVATE_KEY < ~/Desktop/sparkle-private-key
   ```

3. In Keychain Access, under My Certificates, export `PrivacyLens Dev` to the Desktop as `signing.p12` and choose a password. Then:

   ```bash
   base64 -i ~/Desktop/signing.p12 | gh secret set SIGNING_CERTIFICATE
   gh secret set SIGNING_CERTIFICATE_PASSWORD
   ```

4. Keep both files and the password in a password manager, then delete the files from the Desktop. Never put them in this project.

If the update key is lost, installed copies may refuse new versions. If the certificate changes, every Mac forgets Full Disk Access once. Never replace both in the same release.

Pull requests are welcome. Please run `swift test` first.

PrivacyLens is released under the [MIT license](LICENSE).
