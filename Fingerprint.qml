import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "FingerprintModel.js" as Model

// A fork of Omarchy's own fingerprint panel (omarchy.fingerprint, Omarchy
// 4.6): the big print on a dark scrim with one status line under it, arriving
// as a scratchy transmission and lighting up along its ridges with every
// touch the reader accepts. What it adds is what that panel doesn't do:
// choosing which of the ten fingers to register, testing the prints (the
// print lights up and the finger it recognized is named), and deleting them
// one by one.
//
// The manifest names it a clone of omarchy.fingerprint, so the shell sends it
// every summon of that panel: Setup > Security > Fingerprint and the first-run
// invitation (omarchy-setup-security-fingerprint, omarchy-security-fingerprint
// after Omarchy 4.6.1) open this one. It answers
// to `omarchy-shell shell summon lbssousa.fingerprint '{}'` too, and to
// '{"demo": true}' / '{"demo": "fail"}' to look at the first setup without
// root or a reader.
//
// Two ways to register a finger:
// - The first setup, while fingerprints don't sign anyone in yet (no fprintd,
//   or sudo, polkit and the lock screen not set up for them): Omarchy's own.
//   Before 4.6 that is its terminal setup, `omarchy-setup-security-fingerprint`,
//   which registers the right index finger; from 4.6,
//   `pkexec omarchy-setup-security-fingerprint-enroll enroll <finger>`, which
//   installs the packages, registers and verifies the finger chosen here and
//   sets PAM up, after one administrator prompt. The panel steps aside while
//   that prompt is up, as Omarchy's does.
// - Every other time: fprint-helper (FingerprintClient.qml) talks to fprintd
//   with the user's own rights, so each person manages their own prints with
//   their own password. Testing and deleting always go this way.
//
// Everything works from the keyboard: arrows or 1-9 and 0 pick a finger,
// Enter registers it, Delete removes it (Enter confirms), V or Enter on the
// print tests, Tab walks the print and the fingers, Escape cancels or closes.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  Commons.Translations { id: tr; directory: Qt.resolvedUrl("i18n") }

  // The reader, as the helper last reported it.
  property bool loaded: false
  property bool available: false
  property string unavailableReason: ""
  property var device: ({})
  property var enrolled: []
  // The operation running: "", "enroll", "verify" or "delete" in the helper,
  // or "setup" for Omarchy's first setup.
  property string op: ""
  readonly property bool busy: op !== ""

  // Keyboard cursor: 0-5 the fingers (Model.FINGERS), 6 the print (testing).
  property int cursor: Model.VERIFY_INDEX
  property int lastColumn: 1
  property int pendingDelete: -1

  // An enrollment: "" (none), "scanning", "done" or "failed".
  property string enrollPhase: ""
  property string enrollFinger: ""
  property int enrollStage: 0
  property int enrollTotal: -1
  property string enrollHint: ""
  property string enrollFailure: ""

  // A test: the reader's last complaint while it runs, then how it ended
  // ("match", "no-match" or "failed") and the finger it named.
  property string verifyHint: ""
  property string verifyOutcome: ""
  property string verifyFinger: ""
  property string verifyError: ""

  // A one-off message (a deleted print, an error), until the next move.
  property string statusText: ""
  property string statusTone: "info"

  // Whether fingerprints sign anyone in yet (fprintd, and pam_fprintd in sudo
  // and the lock screen's stack), and whether there is a reader to set up.
  // Read on every open and after every first setup.
  property bool setupChecked: false
  property bool needsSetup: false
  property bool hasReader: false
  // Whether this Omarchy has the setup the panel can follow (4.6 or later);
  // without it the first setup is the terminal one.
  property bool hasSetupHelper: false
  readonly property bool terminalSetup: root.canSetup && !root.hasSetupHelper
  readonly property bool canSetup: root.setupChecked && root.needsSetup && root.hasReader
  // What the panel can work with: the reader through the helper, or a reader
  // the first setup will install fprintd for.
  readonly property bool ready: root.available || root.canSetup

  // The first setup while it runs: "auth" (the administrator prompt is up),
  // then "setup", "enroll", "verify" and "secure", as its steps come.
  property string setupStep: ""
  property string setupScanType: ""
  property bool setupCancelling: false
  // '{"demo": true}' or '{"demo": "fail"}': the setup's events on a timer,
  // touching neither root nor the reader.
  property string demo: ""
  readonly property string setupHelper: "omarchy-setup-security-fingerprint-enroll"
  // What the setup's commands said, where Omarchy's panel keeps it.
  readonly property string setupLog: Quickshell.env("HOME") + "/.local/state/omarchy/fingerprint.log"
  // The first state after opening puts the cursor on the finger to offer.
  property bool cursorPlaced: false

  // The scrim is near-black whatever the theme, so this palette is fixed, as
  // on Omarchy's own fingerprint panel.
  readonly property color onScrimDim: Qt.rgba(1, 1, 1, 0.6)
  readonly property color onScrimUrgent: "#ff6b6b"

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    root.demo = payload.demo === true ? "demo" : payload.demo === "fail" ? "demo-fail" : ""
    cancelSetup()
    resetOperation()
    root.cursorPlaced = false
    root.enrollPhase = ""
    root.statusText = ""
    root.pendingDelete = -1
    root.verifyFinger = ""
    root.cursor = Model.VERIFY_INDEX
    view.settle()
    root.opened = true
    checkSetup()
    Qt.callLater(function() { if (root.opened) view.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    cancelSetup()
    root.enrollPhase = ""
    view.settle()
    resetOperation()
  }

  function dismiss() {
    close()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "lbssousa.fingerprint")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function resetOperation() {
    root.op = ""
    root.verifyHint = ""
    root.verifyOutcome = ""
    root.verifyError = ""
  }

  function fingerName(id) {
    return tr.t("fingerprint.finger." + id)
  }

  function isEnrolled(index) {
    return index >= 0 && index < Model.FINGERS.length && root.enrolled.indexOf(Model.FINGERS[index].id) >= 0
  }

  function setStatus(text, tone) {
    root.statusText = text
    root.statusTone = tone
  }

  function moveCursor(index) {
    root.pendingDelete = -1
    root.statusText = ""
    root.cursor = index
    if (index !== Model.VERIFY_INDEX) root.lastColumn = Model.column(index)
  }

  // -- actions ------------------------------------------------------------

  function refresh() {
    if (root.busy) return
    root.loaded = false
    if (client.running) client.send({ cmd: "refresh" })
    else client.restart()
  }

  function startEnroll(index) {
    if (root.busy || !root.ready || index < 0 || index >= Model.FINGERS.length) return
    if (root.needsSetup || root.demo !== "") {
      startSetup(Model.FINGERS[index].id)
      return
    }
    if (!root.available) return
    view.settle()
    root.pendingDelete = -1
    root.statusText = ""
    resetOperation()
    root.verifyFinger = ""
    root.enrollFinger = Model.FINGERS[index].id
    root.enrollStage = 0
    root.enrollTotal = root.device.stages > 0 ? root.device.stages : -1
    root.enrollHint = ""
    root.enrollFailure = ""
    root.enrollPhase = "scanning"
    root.op = "enroll"
    client.send({ cmd: "enroll", finger: root.enrollFinger })
  }

  function retryEnroll() {
    startEnroll(Model.fingerIndex(root.enrollFinger))
  }

  // Back to the fingers, from an enrollment running or ended.
  function leaveEnroll() {
    if (root.op === "setup") cancelSetup()
    if (root.op === "enroll") client.send({ cmd: "cancel" })
    if (root.op === "enroll") root.op = ""
    root.enrollPhase = ""
    view.settle()
  }

  function startVerify() {
    if (root.busy || !root.available || root.enrolled.length === 0) return
    moveCursor(Model.VERIFY_INDEX)
    resetOperation()
    root.verifyFinger = ""
    root.op = "verify"
    client.send({ cmd: "verify" })
  }

  function cancelVerify() {
    if (root.op !== "verify") return
    client.send({ cmd: "cancel" })
    root.op = ""
  }

  function requestDelete(index) {
    if (root.busy || !isEnrolled(index)) return
    moveCursor(index)
    root.pendingDelete = index
  }

  function confirmDelete() {
    var index = root.pendingDelete
    root.pendingDelete = -1
    if (root.busy || !isEnrolled(index)) return
    resetOperation()
    root.verifyFinger = ""
    root.statusText = ""
    root.op = "delete"
    client.send({ cmd: "delete", finger: Model.FINGERS[index].id })
  }

  function activate(index) {
    if (index === Model.VERIFY_INDEX) {
      if (root.op === "verify") cancelVerify()
      else startVerify()
    } else if (root.pendingDelete === index) {
      confirmDelete()
    } else {
      moveCursor(index)
      startEnroll(index)
    }
  }

  // -- the first setup (Omarchy's) -------------------------------------------

  function checkSetup() {
    if (root.demo !== "") {
      root.setupChecked = true
      root.needsSetup = true
      root.hasReader = true
      root.hasSetupHelper = true
      placeCursor()
      return
    }
    setupCheck.running = false
    setupCheck.running = true
  }

  // On opening: the next free finger when none is registered yet (Omarchy's
  // panel registers the next one straight away), else the print, to test.
  function placeCursor() {
    if (root.cursorPlaced || root.busy || root.enrollPhase !== "") return
    // Wait for the helper's list of fingers (it answers even without fprintd),
    // and, without a reader it can reach, for whether a first setup can run.
    if (!root.loaded) return
    if (!root.available && !root.canSetup) return
    root.cursorPlaced = true
    if (root.enrolled.length === 0) {
      var index = Model.fingerIndex(Model.suggestFinger(root.enrolled))
      if (index >= 0) moveCursor(index)
    }
  }

  function startSetup(finger) {
    if (setupRun.running) return
    if (!root.hasSetupHelper && root.demo === "") {
      openTerminalSetup()
      return
    }
    view.settle()
    root.pendingDelete = -1
    root.statusText = ""
    resetOperation()
    root.verifyFinger = ""
    root.enrollFinger = finger
    root.enrollStage = 0
    root.enrollTotal = -1
    root.enrollHint = ""
    root.enrollFailure = ""
    root.setupScanType = ""
    root.setupCancelling = false
    root.enrollPhase = "scanning"
    root.op = "setup"
    root.setupStep = root.demo !== "" ? "setup" : "auth"
    var command = root.demo !== "" ? [root.setupHelper, root.demo, finger]
                                   : ["pkexec", root.setupHelper, "enroll", finger]
    // As Omarchy's panel runs it: the polkit agent labels the prompt for this
    // exact command line with the reason, and the helper's stderr, and
    // pkexec's own, is the log of the run.
    setupRun.command = ["bash", "-c",
      'mkdir -p "${0%/*}"; [[ -z $1 ]] || omarchy-shell -q omarchy.polkit expect "$1" "$2"; shift 2; exec "$@" 2>"$0"',
      root.setupLog, root.demo !== "" ? "" : root.setupHelper + " enroll " + finger, tr.t("fingerprint.authorize")
    ].concat(command)
    setupRun.running = true
  }

  // Omarchy's setup in a terminal, which asks for what it needs there; the
  // panel gets out of its way. It is omarchy-security-fingerprint after
  // Omarchy 4.6.1, omarchy-setup-security-fingerprint until then.
  function openTerminalSetup() {
    Quickshell.execDetached(["bash", "-c",
      'name=omarchy-security-fingerprint; command -v "$name" >/dev/null || name=omarchy-setup-security-fingerprint; '
      + 'exec omarchy-launch-floating-terminal-with-presentation "$name --terminal"'])
    Qt.callLater(root.dismiss)
  }

  function cancelSetup() {
    setupStopped.stop()
    if (setupRun.running) {
      root.setupCancelling = true
      // The line reaches a helper pkexec has made root; the signal reaches
      // pkexec itself while it still waits for authorization.
      setupRun.write("cancel\n")
      setupRun.running = false
    }
    root.setupStep = ""
    if (root.op === "setup") root.op = ""
  }

  function onSetupLine(line) {
    if (root.setupCancelling || root.op !== "setup") return
    var event = Model.parseSetupEvent(line)
    if (!event) return
    switch (event.kind) {
    case "step":
      root.setupStep = Model.setupPhase(event.value)
      root.enrollHint = ""
      break
    case "scan":
      root.setupScanType = event.value
      break
    case "stages":
      root.enrollTotal = event.value
      break
    case "stage":
      root.enrollStage = event.value
      root.enrollHint = ""
      break
    case "retry":
      root.enrollHint = event.value
      break
    case "enrolled":
    case "matched":
      root.enrollHint = ""
      break
    case "done":
      setupStopped.stop()
      root.op = ""
      root.setupStep = ""
      root.enrollPhase = "done"
      afterSetup()
      break
    case "fail":
      setupFailed(event.value)
      break
    }
  }

  function setupFailed(code) {
    setupStopped.stop()
    // The first reason is the one that counts.
    if (root.op !== "setup") return
    root.op = ""
    root.setupStep = ""
    var kind = Model.setupFailureKind(code)
    if (kind === "line") {
      root.enrollFailure = code
      root.enrollPhase = "failed"
    } else if (kind === "terminal") {
      // A reader its platform keeps off: the terminal setup explains what
      // turning it on means, asks, and carries on from there.
      openTerminalSetup()
    } else {
      // What the commands said, at the end, where the error is.
      Quickshell.execDetached(["setsid"].concat(Model.launchArgv(["xdg-terminal-exec", "--app-id=org.omarchy.terminal",
        "--title=Omarchy", "-e", "less", "+G", root.setupLog])))
      Qt.callLater(root.dismiss)
    }
    afterSetup()
  }

  // fprintd may be new, and PAM set up: look at both again.
  function afterSetup() {
    if (root.demo !== "") return
    checkSetup()
    if (client.running) client.send({ cmd: "refresh" })
    else client.restart()
  }

  // -- helper events --------------------------------------------------------

  function onHelperEvent(m) {
    if (m.type === "state") {
      root.loaded = true
      root.available = m.available === true
      root.unavailableReason = String(m.reason || "")
      root.device = m.device || ({})
      // Through the signal the list arrives as a QVariantList, not a JS array.
      var fingers = []
      var list = m.enrolled || []
      for (var i = 0; i < list.length; i++) fingers.push(String(list[i]))
      root.enrolled = fingers
      placeCursor()
    } else if (m.type === "enroll") {
      if (root.op !== "enroll" || m.finger !== root.enrollFinger) return
      if (m.total > 0) root.enrollTotal = m.total
      if (m.result === "enroll-stage-passed") {
        root.enrollStage = m.stage
        root.enrollHint = ""
      } else if (Model.scanHint(m.result) !== "") {
        root.enrollHint = Model.scanHint(m.result)
      }
      if (m.done) {
        root.op = ""
        if (m.result === "enroll-completed") {
          root.enrollPhase = "done"
        } else {
          root.enrollFailure = Model.enrollFailure(m.result)
          root.enrollPhase = "failed"
        }
      }
    } else if (m.type === "verify") {
      if (root.op !== "verify") return
      root.verifyHint = Model.scanHint(m.result)
      if (m.done) {
        root.op = ""
        root.verifyHint = ""
        root.verifyOutcome = Model.verifyOutcome(m.result)
        root.verifyFinger = root.verifyOutcome === "match" ? String(m.finger || "") : ""
      }
    } else if (m.type === "deleted") {
      root.op = ""
      setStatus(tr.t("fingerprint.deleted").arg(fingerName(m.finger)), "info")
    } else if (m.type === "cancelled") {
      if (root.op === m.op) root.op = ""
    } else if (m.type === "error") {
      if (m.op === "enroll" && root.enrollPhase === "scanning") {
        root.enrollFailure = m.code
        root.enrollPhase = "failed"
      } else if (m.op === "verify") {
        root.verifyError = m.code
        root.verifyOutcome = "failed"
      } else {
        setStatus(tr.t(Model.errorKey(m.code)), "error")
      }
      if (root.op === m.op) root.op = ""
    }
  }

  // -- what the panel shows ---------------------------------------------------

  readonly property bool matchedNamed: root.verifyOutcome === "match" && Model.fingerIndex(root.verifyFinger) >= 0

  // The print: how much of it is lit, and in what colour.
  readonly property var art: {
    if (root.enrollPhase === "scanning" && (root.setupStep === "verify" || root.setupStep === "secure"))
      return { progress: 1, urgent: false }
    if (root.enrollPhase === "scanning")
      return { progress: Model.progress(root.enrollStage, root.enrollTotal, false), urgent: false }
    if (root.enrollPhase === "done") return { progress: 1, urgent: false }
    if (root.enrollPhase === "failed") return { progress: 1, urgent: true }
    if (root.cursor === Model.VERIFY_INDEX && root.verifyOutcome !== "")
      return { progress: 1, urgent: root.verifyOutcome !== "match" }
    return { progress: 0, urgent: false }
  }

  // The one status line.
  readonly property var status: {
    if (!root.loaded && !root.canSetup) return { text: tr.t("fingerprint.preparing"), urgent: false }
    if (!root.ready) return { text: root.unavailableText, urgent: false }
    var scanType = root.setupScanType !== "" ? root.setupScanType : root.device.scanType
    switch (root.enrollPhase) {
    case "scanning":
      var setupKey = Model.setupKey(root.setupStep, scanType, root.enrollHint)
      if (root.setupStep !== "" && root.setupStep !== "enroll" && setupKey !== "")
        return { text: tr.t(setupKey), urgent: false }
      return { text: tr.t(Model.scanKey(scanType, root.enrollStage, root.enrollHint)), urgent: false }
    case "done": return { text: tr.t("fingerprint.done"), urgent: false }
    case "failed": return { text: tr.t(Model.failureKey(root.enrollFailure)), urgent: true }
    }
    if (root.op === "verify") return { text: tr.t(Model.scanKey(scanType, 0, root.verifyHint)), urgent: false }
    if (root.pendingDelete >= 0)
      return { text: fingerName(Model.FINGERS[root.pendingDelete].id) + " · " + tr.t("fingerprint.confirmDelete"), urgent: true }
    if (root.statusText !== "") return { text: root.statusText, urgent: root.statusTone === "error" }
    if (root.cursor === Model.VERIFY_INDEX) {
      if (root.enrolled.length === 0) return { text: tr.t("fingerprint.verify.none"), urgent: false }
      switch (root.verifyOutcome) {
      case "match":
        return { text: root.matchedNamed ? tr.t("fingerprint.verify.matchFinger").arg(fingerName(root.verifyFinger))
                                         : tr.t("fingerprint.verify.match"), urgent: false }
      case "no-match": return { text: tr.t("fingerprint.verify.noMatch"), urgent: true }
      case "failed":
        return { text: tr.t(root.verifyError !== "" ? Model.errorKey(root.verifyError) : "fingerprint.verify.failed"), urgent: true }
      }
      return { text: tr.t("fingerprint.verify.start"), urgent: false }
    }
    var finger = Model.FINGERS[root.cursor]
    return { text: fingerName(finger.id) + " · " + tr.t(isEnrolled(root.cursor) ? "fingerprint.enrolled" : "fingerprint.notEnrolled"), urgent: false }
  }

  readonly property string unavailableText: {
    if (root.unavailableReason === "no-service") return tr.t("fingerprint.noService")
    if (root.unavailableReason === "no-device") return tr.t("fingerprint.failNoReader")
    return tr.t("fingerprint.error.generic")
  }

  FingerprintClient {
    id: client
    active: root.opened
    onEvent: function(message) { root.onHelperEvent(message) }
    onLost: {
      root.loaded = true
      root.available = false
      root.unavailableReason = "helper"
      root.op = ""
      if (root.enrollPhase === "scanning") {
        root.enrollFailure = "generic"
        root.enrollPhase = "failed"
      }
    }
  }

  // Fingerprints sign people in once Omarchy's setup has run: fprintd, and
  // pam_fprintd in sudo and in the lock screen's own stack. Prints "<reader>
  // <configured> <helper>", each 0 or 1.
  Process {
    id: setupCheck
    command: ["bash", "-c",
      'r=0; c=0; h=0; omarchy-hw-fingerprint >/dev/null 2>&1 && r=1; ' +
      'command -v "$0" >/dev/null && h=1; ' +
      'command -v fprintd-enroll >/dev/null && grep -qs pam_fprintd.so /etc/pam.d/sudo && ' +
      '[[ -f /etc/pam.d/omarchy-lock-fingerprint ]] && c=1; echo "$r $c $h"', root.setupHelper]
    stdout: SplitParser {
      onRead: function(line) {
        var check = Model.parseSetupCheck(line)
        if (!check) return
        root.hasReader = check.reader
        root.needsSetup = !check.configured
        root.hasSetupHelper = check.helper
        root.setupChecked = true
        root.placeCursor()
      }
    }
  }

  Process {
    id: setupRun
    stdinEnabled: true
    stdout: SplitParser { onRead: function(line) { root.onSetupLine(line) } }
    onExited: function(exitCode) {
      if (root.setupCancelling) {
        root.setupCancelling = false
        return
      }
      if (root.op !== "setup") return
      // pkexec: 126 is a dismissed prompt, 127 a refused one.
      if (exitCode === 126 && root.setupStep === "auth") {
        root.op = ""
        root.setupStep = ""
        root.enrollPhase = ""
      } else if (exitCode === 127 && root.setupStep === "auth") {
        root.setupFailed("denied")
      } else {
        setupStopped.restart()
      }
    }
  }

  // The exit can beat the helper's last line through the pipe. Give the
  // reason it printed a moment to land before calling the stop unexplained,
  // since that opens the log and closes the panel.
  Timer {
    id: setupStopped
    interval: 400
    onTriggered: root.setupFailed("stopped")
  }

  OverlayWindow {
    id: panel
    // The administrator prompt comes first, on its own: the two never share
    // the screen.
    shown: root.opened && root.setupStep !== "auth"
    WlrLayershell.namespace: "omarchy-fingerprint"

    // Open on the transmission settling, once the surface is on screen.
    onContentRevealedChanged: if (contentRevealed && root.opened) view.transmit()

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.82)

      // A stray click must not throw away a scan in flight.
      MouseArea {
        anchors.fill: parent
        onClicked: if (!root.busy) root.dismiss()
      }
    }

    Item {
      id: view
      anchors.fill: parent

      // The scratchy transmission, as on Omarchy's panel: noise is 1 at its
      // worst and 0 when the picture holds, redrawn on every frame of the
      // timer. The panel opens on it settling; once a finger is enrolled the
      // picture breaks up and comes back on the fingers. Skipped with
      // animations off.
      property real noise: 0
      property int frame: 0
      property bool signingOff: false

      function transmit() {
        forceActiveFocus()
        settle()
        if (Style.duration(1) > 0) noise = 1
      }

      function settle() {
        farewell.stop()
        signingOff = false
        noise = 0
      }

      // The print broke up after an enrollment: back to the fingers.
      function signedOff() {
        root.enrollPhase = ""
        transmit()
      }

      Timer {
        interval: 45
        repeat: true
        running: view.noise > 0 || view.signingOff
        onTriggered: {
          view.frame++
          if (view.signingOff) {
            view.noise = Math.min(1, view.noise + 0.06)
            if (view.noise === 1) {
              view.signingOff = false
              view.signedOff()
            }
          } else {
            view.noise = Math.max(0, view.noise - 0.045)
          }
        }
      }

      // Leaves the result up long enough to read before signing off.
      Timer {
        id: farewell
        interval: 1400
        onTriggered: {
          if (Style.duration(1) <= 0) view.signedOff()
          else view.signingOff = true
        }
      }

      Connections {
        target: root
        function onEnrollPhaseChanged() {
          if (root.enrollPhase === "done") farewell.restart()
          else farewell.stop()
        }
      }

      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        event.accepted = true
        var key = Util.readingKey(event)
        var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space

        if (root.enrollPhase !== "") {
          if (event.key === Qt.Key_Escape) root.leaveEnroll()
          else if (enter && !event.isAutoRepeat && root.enrollPhase === "failed") root.retryEnroll()
          else if (enter && !event.isAutoRepeat && root.enrollPhase === "done") farewell.triggered()
          return
        }

        if (root.pendingDelete >= 0) {
          if (enter && !event.isAutoRepeat) {
            root.confirmDelete()
            return
          }
          root.pendingDelete = -1
          if (event.key === Qt.Key_Escape) return
        }

        if (event.key === Qt.Key_Escape) {
          if (root.op === "verify") root.cancelVerify()
          else root.dismiss()
        } else if (!root.ready) {
          if (enter || event.key === Qt.Key_R || event.key === Qt.Key_F5) {
            root.refresh()
            root.checkSetup()
          }
        } else if (root.busy) {
          // A test or a deletion runs: only Escape (above) stops it.
        } else if (key === Qt.Key_Left) {
          root.moveCursor(Model.move(root.cursor, "left", root.lastColumn))
        } else if (key === Qt.Key_Right) {
          root.moveCursor(Model.move(root.cursor, "right", root.lastColumn))
        } else if (event.key === Qt.Key_Up) {
          root.moveCursor(Model.move(root.cursor, "up", root.lastColumn))
        } else if (event.key === Qt.Key_Down) {
          root.moveCursor(Model.move(root.cursor, "down", root.lastColumn))
        } else if (event.key === Qt.Key_Tab) {
          root.moveCursor(Model.step(root.cursor, 1))
        } else if (event.key === Qt.Key_Backtab) {
          root.moveCursor(Model.step(root.cursor, -1))
        } else if (enter) {
          if (!event.isAutoRepeat) root.activate(root.cursor)
        } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
          root.requestDelete(root.cursor)
        } else if (event.key === Qt.Key_V) {
          root.startVerify()
        } else if (event.key === Qt.Key_R || event.key === Qt.Key_F5) {
          root.refresh()
        } else if (Model.shortcutIndex(event.text) >= 0) {
          root.moveCursor(Model.shortcutIndex(event.text))
        } else {
          event.accepted = false
        }
      }

      // The print at Omarchy's size where the screen has room for it and the
      // ten fingers, smaller where it doesn't: the status line, the fingers
      // and the hints at the bottom keep theirs.
      readonly property real printSize: Math.max(Style.space(120), Math.min(Style.space(264),
        height - fingerGrid.implicitHeight - Style.font.heading * 2 - Style.space(28) * 2 - Style.space(40) * 2
          - Style.space(220)))

      Column {
        anchors.centerIn: parent
        spacing: Style.space(28)

        // The print. Under the cursor it is the test: Enter, V or a click.
        Item {
          anchors.horizontalCenter: parent.horizontalCenter
          width: view.printSize + Style.space(40)
          height: width

          Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: printMouse.containsMouse && root.enrollPhase === "" ? Qt.rgba(1, 1, 1, 0.04) : "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.5)
            visible: root.ready && root.enrollPhase === "" && root.cursor === Model.VERIFY_INDEX && view.noise === 0
          }

          FingerprintArt {
            anchors.centerIn: parent
            width: view.printSize
            height: width
            progress: root.art.progress
            tone: root.art.urgent ? root.onScrimUrgent : Commons.Color.accent
            noise: view.noise
            frame: view.frame
          }

          MouseArea {
            id: printMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.available && root.enrollPhase === ""
            cursorShape: root.enrolled.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
            onContainsMouseChanged: if (containsMouse && !root.busy) root.moveCursor(Model.VERIFY_INDEX)
            onClicked: root.activate(Model.VERIFY_INDEX)
          }
        }

        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(view.width - Style.space(48), Style.space(520))
          // Hold the line's height while it is empty, so the print never shifts.
          text: root.status.text !== "" ? root.status.text : " "
          opacity: { view.frame; return view.noise > 0 && Math.random() < 0.5 ? 0.3 : 1 }
          color: root.status.urgent ? root.onScrimUrgent : root.onScrimDim
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
        }

        // While the reader can't be reached: look for it again.
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.loaded && !root.ready
          textFormat: Text.PlainText
          text: tr.t("fingerprint.refresh")
          color: refreshMouse.containsMouse ? "white" : root.onScrimDim
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.underline: true

          MouseArea {
            id: refreshMouse
            anchors.fill: parent
            anchors.margins: -Style.space(6)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.refresh()
              root.checkSetup()
            }
          }
        }

        FingerGrid {
          id: fingerGrid
          anchors.horizontalCenter: parent.horizontalCenter
          width: implicitWidth
          visible: root.ready
          opacity: root.enrollPhase !== "" ? 0.35 : 1
          strings: tr
          enrolled: root.enrolled
          cursor: root.enrollPhase !== "" ? Model.fingerIndex(root.enrollFinger) : root.cursor
          pendingDelete: root.pendingDelete
          matchedFinger: root.matchedNamed ? root.verifyFinger : ""
          interactive: !root.busy && root.enrollPhase === ""
          onHovered: function(index) { if (!root.busy && root.enrollPhase === "") root.moveCursor(index) }
          onActivated: function(index) { root.activate(index); view.forceActiveFocus() }
          onDeleteRequested: function(index) {
            if (root.pendingDelete === index) root.confirmDelete()
            else root.requestDelete(index)
            view.forceActiveFocus()
          }
        }
      }

      Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.space(40)
        width: Math.min(view.width - Style.space(48), Style.space(640))
        spacing: Style.space(10)

        Text {
          width: parent.width
          visible: root.terminalSetup || (root.available && root.canSetup && root.enrolled.length > 0)
          textFormat: Text.PlainText
          text: tr.t(root.terminalSetup ? "fingerprint.terminalHint" : "fingerprint.pamHint")
          wrapMode: Text.Wrap
          horizontalAlignment: Text.AlignHCenter
          color: root.onScrimDim
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: root.ready
          textFormat: Text.PlainText
          text: tr.t("fingerprint.keys")
          wrapMode: Text.Wrap
          horizontalAlignment: Text.AlignHCenter
          color: root.onScrimDim
          opacity: 0.6
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
