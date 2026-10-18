# DMG AutoInstaller

Watches `~/Downloads` for new `.dmg` files. When one finishes downloading it mounts it, copies the
single `.app` inside into `/Applications` (replacing and trashing any older copy), then ejects the
image and moves it to the Trash. A small floating panel in the top-right corner shows progress.

```sh
make install          # build, copy to ~/Applications, load the LaunchAgent (prompts before each install)
make install AUTO=1   # install Gatekeeper-approved apps without prompting; others still ask
make logs             # tail ~/Library/Logs/DMGAutoInstaller.log
make uninstall
```

Behaviour:

- DMGs already in Downloads at startup are ignored. A download counts as finished once its size
  stops changing and no `.part`, `.download` or `.crdownload` file sits beside it.
- Each app is checked with `spctl`, and the prompt shows who signed it. Unsigned or
  un-notarized apps always ask first, even with `AUTO=1`.
- If the app being replaced is running, it is asked to quit first.
- Images with no `.app`, or with more than one, are left alone and you're offered the option to open them.
- Quarantine attributes are kept, so Gatekeeper still checks the app on first launch.

Permissions: the first run asks for access to Downloads. Replacing apps from other developers in
`/Applications` may also need *App Management* (System Settings › Privacy & Security). The build
is ad-hoc signed, so rebuilding may trigger those prompts again. Pass
`SIGN_IDENTITY="Apple Development: …"` to sign it with a real certificate.
