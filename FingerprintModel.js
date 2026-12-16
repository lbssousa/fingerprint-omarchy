// Pure helpers for the fingerprint panel, kept out of QML so node can test
// them (tests/js/).

// The ten fingers, as fprintd names them. The chooser shows the left hand in
// the first column and the right hand in the second, thumb to little finger
// from the top; digits 1-9 and then 0 pick them in this order.
var FINGERS = [
  { id: "left-thumb", hand: "left", kind: "thumb" },
  { id: "left-index-finger", hand: "left", kind: "index" },
  { id: "left-middle-finger", hand: "left", kind: "middle" },
  { id: "left-ring-finger", hand: "left", kind: "ring" },
  { id: "left-little-finger", hand: "left", kind: "little" },
  { id: "right-thumb", hand: "right", kind: "thumb" },
  { id: "right-index-finger", hand: "right", kind: "index" },
  { id: "right-middle-finger", hand: "right", kind: "middle" },
  { id: "right-ring-finger", hand: "right", kind: "ring" },
  { id: "right-little-finger", hand: "right", kind: "little" }
]
var ROWS = 5
// The order Omarchy's panel registers fingers in (EnrollmentModel.js): the
// index fingers, then outward. The first one not yet registered is offered.
var SUGGESTED = ["right-index-finger", "left-index-finger", "right-thumb", "left-thumb", "right-middle-finger",
  "left-middle-finger", "right-ring-finger", "left-ring-finger", "right-little-finger", "left-little-finger"]
// The cursor's stop for the print itself, above the chooser: testing.
var VERIFY_INDEX = FINGERS.length

function column(index) {
  return Math.floor(index / ROWS)
}

function row(index) {
  return index % ROWS
}

function fingerIndex(id) {
  for (var i = 0; i < FINGERS.length; i++) if (FINGERS[i].id === id) return i
  return -1
}

// Where an arrow key takes the cursor. direction is "left", "right", "up" or
// "down" (already mirrored for right-to-left reading); lastColumn is the
// chooser column to come back to from the print.
function move(index, direction, lastColumn) {
  if (index === VERIFY_INDEX) {
    if (direction === "down") return (lastColumn === 1 ? ROWS : 0)
    return index
  }
  var c = column(index)
  var r = row(index)
  if (direction === "left") c = 0
  else if (direction === "right") c = 1
  else if (direction === "up") {
    if (r === 0) return VERIFY_INDEX
    r -= 1
  } else if (direction === "down") r = Math.min(ROWS - 1, r + 1)
  return c * ROWS + r
}

// Tab order: the print, then the ten fingers, then around.
function step(index, delta) {
  var order = [VERIFY_INDEX]
  for (var i = 0; i < FINGERS.length; i++) order.push(i)
  var at = order.indexOf(index)
  if (at < 0) at = 0
  return order[((at + delta) % order.length + order.length) % order.length]
}

// Digits 1-9 and 0 jump straight to a finger, as on the keyboard's top row.
function shortcutIndex(text) {
  var digit = String(text || "")
  if (digit.length !== 1 || digit < "0" || digit > "9") return -1
  return digit === "0" ? 9 : digit.charCodeAt(0) - "1".charCodeAt(0)
}

// The digit that picks a finger: 1-9, then 0 for the tenth.
function shortcutDigit(index) {
  return (index + 1) % 10
}

// The finger to offer first: the next free one in Omarchy's order, or "".
function suggestFinger(enrolled) {
  var list = enrolled || []
  for (var i = 0; i < SUGGESTED.length; i++)
    if (list.indexOf(SUGGESTED[i]) === -1) return SUGGESTED[i]
  return ""
}

// fprintd's scan feedback, shared by enroll and verify ("enroll-retry-scan",
// "verify-swipe-too-short"), as the hint Omarchy's fingerprint panel names it,
// or "" for a result that isn't a retry.
var HINTS = {
  "retry-scan": "again",
  "swipe-too-short": "short",
  "finger-not-centered": "center",
  "remove-and-retry": "lift",
  "too-fast": "fast"
}

function scanHint(result) {
  var text = String(result || "")
  var dash = text.indexOf("-")
  return dash > 0 ? HINTS[text.slice(dash + 1)] || "" : ""
}

var HINT_KEYS = {
  again: "fingerprint.retryAgain",
  nomatch: "fingerprint.retryNoMatch",
  short: "fingerprint.retryShort",
  center: "fingerprint.retryCenter",
  lift: "fingerprint.retryLift",
  fast: "fingerprint.retryFast"
}

function hintKey(hint) {
  return HINT_KEYS[hint] || ""
}

// How an enrollment that ended without a print failed, as Omarchy's panel
// names it: "duplicate", "full", "disconnected" or "enroll".
function enrollFailure(result) {
  switch (result) {
  case "enroll-duplicate": return "duplicate"
  case "enroll-data-full": return "full"
  case "enroll-disconnected": return "disconnected"
  }
  return "enroll"
}

var FAILURE_KEYS = {
  duplicate: "fingerprint.failDuplicate",
  full: "fingerprint.failFull",
  disconnected: "fingerprint.failDisconnected",
  enroll: "fingerprint.failEnroll",
  // The first setup's own (omarchy-setup-security-fingerprint-enroll).
  "no-reader": "fingerprint.failNoReader",
  "no-match": "fingerprint.failNoMatch",
  denied: "fingerprint.failDenied",
  stopped: "fingerprint.failStopped"
}

// A helper error code (see fprint-helper) reads as itself; an enrollment
// failure as Omarchy's panel words it.
function failureKey(code) {
  return FAILURE_KEYS[code] || errorKey(code)
}

// The status line while scanning: the reader's last complaint, or what to do
// next ("Touch the sensor", then "Lift and touch again").
function scanKey(scanType, stage, hint) {
  if (hintKey(hint) !== "") return hintKey(hint)
  var swipe = scanType === "swipe"
  if (stage > 0) return swipe ? "fingerprint.swipeAgain" : "fingerprint.touchAgain"
  return swipe ? "fingerprint.swipe" : "fingerprint.touch"
}

// A finished test: "match", "no-match" or "failed" (timed out, disconnected,
// or a result fprintd ended it on that isn't a verdict).
function verifyOutcome(result) {
  if (result === "verify-match") return "match"
  if (result === "verify-no-match") return "no-match"
  return "failed"
}

var ERROR_KEYS = {
  "permission-denied": "fingerprint.error.permissionDenied",
  "in-use": "fingerprint.error.inUse",
  "no-prints": "fingerprint.error.noPrints",
  "not-deleted": "fingerprint.error.notDeleted",
  "no-device": "fingerprint.error.noDevice",
  "no-service": "fingerprint.noService"
}

function errorKey(code) {
  return ERROR_KEYS[code] || "fingerprint.error.generic"
}

// -- the first setup ------------------------------------------------------
//
// Before fingerprints sign anyone in (no fprintd, or sudo, polkit and the lock
// screen not set up for them), registering a finger runs Omarchy's own setup:
// `pkexec omarchy-setup-security-fingerprint-enroll enroll <finger>`, which
// installs the packages, registers and verifies that finger, and sets PAM up.
// It prints one event per line; this reads them as Omarchy's panel does
// (its EnrollmentModel.js), so nothing a root helper prints reaches the panel
// unchecked.

var SETUP_STEPS = ["packages", "sensor", "enroll", "verify", "secure"]
var SETUP_HINTS = ["short", "center", "lift", "fast", "again", "nomatch"]
var MAX_STAGES = 100

// What the panel found on opening, from the line "<reader> <configured>
// <helper>" (each 0 or 1): a reader to set up, fingerprints already signing
// people in, and the 4.6 setup helper. null for any other line.
function parseSetupCheck(line) {
  var parts = String(line || "").trim().split(" ")
  if (parts.length !== 3) return null
  return { reader: parts[0] === "1", configured: parts[1] === "1", helper: parts[2] === "1" }
}

// One line of the setup's output as { kind, value }, or null for a line the
// panel has no use for.
function parseSetupEvent(line) {
  var parts = String(line || "").trim().split(" ")
  var kind = parts[0]
  var value = parts.length > 1 ? parts[1] : ""
  var count = /^[0-9]+$/.test(value) ? parseInt(value, 10) : 0
  var bare = ["enrolled", "matched", "done", "ready"].indexOf(kind) !== -1
  if (parts.length !== (bare ? 1 : 2)) return null
  switch (kind) {
  case "step":
    return SETUP_STEPS.indexOf(value) !== -1 ? { kind: kind, value: value } : null
  case "scan":
    return { kind: kind, value: value === "press" || value === "swipe" ? value : "" }
  case "stages":
  case "stage":
    return count > 0 && count <= MAX_STAGES ? { kind: kind, value: count } : null
  case "retry":
    return { kind: kind, value: SETUP_HINTS.indexOf(value) !== -1 ? value : "again" }
  case "fail":
    return /^[a-z][a-z-]*$/.test(value) ? { kind: kind, value: value } : null
  case "enrolled":
  case "matched":
  case "done":
  case "ready":
    return { kind: kind, value: "" }
  }
  return null
}

// The panel's phase for a setup step: "setup" while it installs and finds the
// reader, then "enroll", "verify" and "secure".
function setupPhase(step) {
  return step === "packages" || step === "sensor" ? "setup" : step
}

// How a setup failure is shown, as on Omarchy's panel: "line" for one the
// status line explains, "terminal" for a reader its platform keeps off until
// the owner agrees (the terminal setup asks), "log" for the rest, which opens
// what the commands said.
var PLAIN_SETUP_FAILURES = ["no-reader", "duplicate", "full", "disconnected", "enroll", "no-match", "denied"]

function setupFailureKind(code) {
  if (PLAIN_SETUP_FAILURES.indexOf(code) !== -1) return "line"
  if (code === "platform") return "terminal"
  return "log"
}

// The status line during the setup's own steps (between and after the
// touches, which scanKey words).
function setupKey(phase, scanType, hint) {
  if (hintKey(hint) !== "") return hintKey(hint)
  switch (phase) {
  case "setup": return "fingerprint.preparing"
  case "verify": return scanType === "swipe" ? "fingerprint.verifySwipe" : "fingerprint.verifyTouch"
  case "secure": return "fingerprint.secure"
  }
  return ""
}

// The share of the print to light, 0 to 1, as Omarchy's panel lights it:
// every accepted touch lights the same length of ridge, short of full until
// the reader says the print is in; with no stage count, it closes in on full.
function progress(stage, total, completed) {
  if (completed) return 1
  if (!(total > 0)) return 1 - Math.pow(0.85, Math.max(0, stage))
  return Math.max(0, Math.min(0.96, stage / total))
}

// The command line that starts an app in a scope of its own: with
// omarchy-launch-app, which took over from uwsm after Omarchy 4.6.1, or with
// uwsm-app on the releases that still have uwsm.
var LAUNCH_SCRIPT = 'if command -v omarchy-launch-app >/dev/null 2>&1; then exec omarchy-launch-app -- "$@"; fi; exec uwsm-app -- "$@"'

function launchArgv(argv) {
  return ["sh", "-c", LAUNCH_SCRIPT, "launch"].concat(argv)
}

if (typeof module !== "undefined") {
  module.exports = {
    FINGERS: FINGERS,
    launchArgv: launchArgv,
    ROWS: ROWS,
    VERIFY_INDEX: VERIFY_INDEX,
    column: column,
    row: row,
    fingerIndex: fingerIndex,
    move: move,
    step: step,
    shortcutIndex: shortcutIndex,
    shortcutDigit: shortcutDigit,
    suggestFinger: suggestFinger,
    parseSetupCheck: parseSetupCheck,
    parseSetupEvent: parseSetupEvent,
    setupPhase: setupPhase,
    setupFailureKind: setupFailureKind,
    setupKey: setupKey,
    scanHint: scanHint,
    hintKey: hintKey,
    enrollFailure: enrollFailure,
    failureKey: failureKey,
    scanKey: scanKey,
    verifyOutcome: verifyOutcome,
    errorKey: errorKey,
    progress: progress
  }
}
