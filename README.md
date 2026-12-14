# DMG AutoInstaller

Watches `~/Downloads` for new `.dmg` files. When one finishes downloading it mounts it, copies the
single `.app` inside into `/Applications` (replacing and trashing any older copy), then ejects the
image and moves it to the Trash. A small floating panel in the top-right corner shows progress.

## Install

Open `DMGAutoInstaller.app`. On first launch it offers to move itself into `/Applications`,
then installs a LaunchAgent (`~/Library/LaunchAgents/com.alxhill.DMGAutoInstaller.plist`) that
keeps it running in the background and starts it at login. macOS will ask for access to Downloads.

Opening the app again shows its status, a setting to install signed apps without asking, and a
button to turn it off (which removes the LaunchAgent).

## Build

```sh
make            # build/DMGAutoInstaller.app
make dist       # build/DMGAutoInstaller.zip, a single app to distribute
make install    # copy to /Applications and open it, or restart the agent if it's already set up
make uninstall  # remove the LaunchAgent and the app
make logs       # tail ~/Library/Logs/DMGAutoInstaller.log
```

To try it without the agent: `build/DMGAutoInstaller.app/Contents/MacOS/DMGAutoInstaller --foreground -WatchDirectory /tmp/in -Destination /tmp/out`.

## Behaviour

- DMGs already in Downloads at startup are ignored. A download counts as finished once its size
  stops changing and no `.part`, `.download` or `.crdownload` file sits beside it.
- Each app is checked with `spctl`, and the prompt shows who signed it. Unsigned or
  un-notarized apps always ask first, even when installing without asking is on.
- If the app being replaced is running, it is asked to quit first.
- Images with no `.app`, or with more than one, are left alone and you're offered the option to open them.
- Quarantine attributes are kept, so Gatekeeper still checks the app on first launch. The app is also
  marked as moved by the user, as Finder does, so macOS runs it from its installed location rather
  than a temporary read-only copy (App Translocation).

Settings are user defaults (`defaults write com.alxhill.DMGAutoInstaller <key> <value>`):
`AutoInstall` (bool), `WatchDirectory` and `Destination` (paths).

## Signing

The default build is ad-hoc signed, so macOS asks for Downloads access again after every rebuild, and
Gatekeeper blocks a downloaded copy until it's allowed under Privacy & Security. Signing with a
stable identity keeps the permission across rebuilds:

```sh
make install SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)"
```

Replacing apps from other developers in `/Applications` may also need *App Management*
(System Settings › Privacy & Security).
