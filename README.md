# fingerprint-omarchy

A fork of [Omarchy](https://omarchy.org)'s own fingerprint panel
(`omarchy.fingerprint`, new in Omarchy 4.6; this runs on 4.5 too): the same big print on a dark scrim with
one status line, and the same first setup (packages, a verified finger, then
sudo, polkit and the lock screen), plus what that panel doesn't do: choosing
which of your ten fingers to register, testing your prints, and deleting them
one by one. Once installed it takes the place of Omarchy's panel, so
*Setup › Security › Fingerprint* and the first-run invitation open it.

![The panel after a test: the print lit, the finger it recognized named under it, and the six fingers with the enrolled ones dotted](preview.png)

- **The print**: it arrives as a scratchy transmission, as Omarchy's does, and
  lights up along its ridges from the core outward with every scan the reader
  accepts, with Omarchy's own words under it (touch the sensor, lift and touch
  again, not centered, …). Once a finger is in, the picture breaks up and
  comes back on your fingers.
- **Ten fingers** under it, thumb to little finger, a dot marking those
  registered. Left hand in the first column, right hand in the second
  (mirrored in right-to-left languages). With none registered yet the cursor
  starts on the finger Omarchy would register first (right index finger, then
  left, then outward).
- **Testing**: with the cursor on the print, touch the reader with any
  enrolled finger; the print lights up and the status line names the finger it
  recognized, which also lights up below. With a single finger enrolled any
  fprintd tells which one; with several, on a reader that identifies (matches
  against all prints at once), stock fprintd only says a print matched, and
  naming the finger needs an fprintd that emits `VerifyMatchedFinger` (see
  *Requirements*).
- **All from the keyboard**:

  | Key | Does |
  |-----|------|
  | Arrows, Tab / Shift+Tab | Move between the print and the fingers |
  | 1–9, 0 | Jump to a finger (left thumb … left little finger, right thumb … right little finger) |
  | Enter / Space | Register (or re-register) the finger; on the print, test; after a failed scan, try again |
  | Delete / Backspace | Ask to delete the finger; Enter confirms |
  | V | Test |
  | R / F5 | Look for the reader again |
  | Escape | Cancel the scan or test running, or close |

- In every language Omarchy offers under *Setup › Language*. The lines the
  two panels share are Omarchy's, with its translations
  (`dev/sync-upstream-strings` copies them from an installed Omarchy).

## How it works

The panel is a shell plugin, `lbssousa.fingerprint` (`kind: overlay`), whose
manifest names it a clone of `omarchy.fingerprint` (`"omarchy": {"clonedFrom":
"omarchy.fingerprint"}`). While it is enabled the shell sends it every summon
of Omarchy's panel, which is how Omarchy's fingerprint setup (the menu entry,
the first-run invitation; `omarchy-setup-security-fingerprint`, renamed
`omarchy-security-fingerprint` after Omarchy 4.6.1) opens it, with no menu
override; turn it off and Omarchy's panel is back. The print and its transmission are drawn as
in Omarchy's panel (MIT), whose ridges come from the Material Design
fingerprint icon (Apache 2.0).

A finger is registered one of these ways:

- **The first setup before Omarchy 4.6**, which has no setup the panel can
  follow: registering any finger closes the panel and opens Omarchy's own
  `omarchy-setup-security-fingerprint` in a terminal, as its menu does. That
  registers and verifies the *right index finger*, installs the packages and
  sets PAM up; open the panel again to register the others. The panel says so
  while this is what Enter will do.
- **The first setup from Omarchy 4.6**, while fingerprints don't sign anyone
  in yet (no fprintd, or no `pam_fprintd` in `/etc/pam.d/sudo`, or no
  `/etc/pam.d/omarchy-lock-fingerprint`): Omarchy's own, exactly as its panel
  runs it, `pkexec omarchy-setup-security-fingerprint-enroll enroll <finger>`
  with the finger you chose. One administrator prompt (the panel steps aside
  while it is up), then it installs the packages, registers and verifies the
  finger and sets PAM up for sudo, polkit and the lock screen. Its log is
  Omarchy's, `~/.local/state/omarchy/fingerprint.log`, opened in a terminal
  when a failure takes more than a line to explain.
- **Every other time**, and for testing and deleting always: the panel's own
  helper, with your own rights.

While it's open it runs `fprint-helper`, a small Python program that talks to
fprintd on the system bus (Quickshell has no D-Bus of its own in QML, and the
`fprintd-*` tools neither say how many scans an enrollment takes nor stop
cleanly). They speak one JSON object per line over the helper's stdin and
stdout; the protocol is described at the top of `fprint-helper`.
Closing the panel stops the helper, which stops any scan and releases the
reader. If fprintd restarts under a scan (Omarchy restarts it after resume,
and Goodix 53XD setups run a watchdog that restarts it when the goodix538d
driver loses sync, usually on the first scan after a cancelled one), the
helper claims the reader again and starts the scan over, up to twice.

Only the default reader is used. fprintd asks for your password (through the
shell's polkit agent) the first time you register or delete a print, and keeps
the answer for a few minutes. Past the first setup nothing needs root, so on a
machine with several accounts each person manages their own prints with their
own password.

To look at the first setup of Omarchy 4.6 without root or a reader:
`omarchy-shell shell summon lbssousa.fingerprint '{"demo": true}'` (or
`'{"demo": "fail"}'`, which fails at the package install and opens the log,
as Omarchy's panel does).

## Requirements

- Omarchy 4.5 or later. Choosing the finger in the first setup needs 4.6
  (`omarchy-setup-security-fingerprint-enroll`).
- A reader libfprint supports. The first setup installs fprintd. Optional: an fprintd patched to
  emit the `VerifyMatchedFinger` signal, so the test names the finger that
  matched when several are enrolled: the `verify-matched-finger` branch of
  [lbssousa/fprintd](https://github.com/lbssousa/fprintd/tree/verify-matched-finger),
  whose `packaging/PKGBUILD` replaces Arch's fprintd (`makepkg -si`).
- `python` and `python-gobject`, both part of every Omarchy install.

## Install

```sh
omarchy plugin add https://github.com/lbssousa/fingerprint-omarchy.git --enable
```

On Omarchy 4.6, *Setup › Security › Fingerprint* opens it from then on. Or:

```sh
omarchy-shell shell summon lbssousa.fingerprint '{}'
```

On Omarchy 4.5 that menu entry still runs the terminal setup. To have it open
the panel, add to `~/.config/omarchy/extensions/omarchy-menu.jsonc` (and drop
it once on 4.6):

```jsonc
"setup.security.fingerprint": {"action":"omarchy-shell shell summon lbssousa.fingerprint '{}'"},
```

Update with `omarchy plugin update lbssousa.fingerprint`.

### As an Arch package

`packaging/` builds `fingerprint-omarchy`, which installs the plugin to
`/usr/share/fingerprint-omarchy/plugin` and an `omarchy-fingerprint` command
that opens it (or Omarchy's setup, when the plugin is off):

```sh
cd packaging && makepkg -si
ln -sfn /usr/share/fingerprint-omarchy/plugin ~/.config/omarchy/plugins/lbssousa.fingerprint
omarchy-shell shell rescanPlugins
omarchy-shell shell enablePlugin lbssousa.fingerprint '{}'
```

The running shell only looks for plugins when it starts or is asked to
rescan; until then `enablePlugin` answers `unknown`.

## Remove

```sh
omarchy plugin remove lbssousa.fingerprint
```

(`sudo pacman -R fingerprint-omarchy` and
`rm ~/.config/omarchy/plugins/lbssousa.fingerprint` for the package.)
Omarchy's own panel takes its place again. Removing the plugin leaves your
prints in fprintd and the PAM setup as they are: delete prints in the panel
first, or later with `fprintd-delete $USER`.

## Development

```sh
just test      # node tests (model, catalogs), python tests (helper), lint, validation
just dev       # the panel in its own Quickshell instance, on the real reader
just dev ar    # ... in Arabic (right to left)
just link      # this checkout's plugin in the real shell
just pkg       # the Arch package
```

`just dev` runs `dev/shell.qml` from a temporary folder that links the
plugin's files and the shell's `Commons` and `Ui` from
`/usr/share/omarchy/shell`; the checkout itself carries no symlinks, which
`omarchy plugin add` refuses.

## License

MIT
