const test = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../../FingerprintModel.js")

test("the check on opening: reader, configured, and the 4.6 setup helper", () => {
  assert.deepEqual(Model.parseSetupCheck("1 0 0"), { reader: true, configured: false, helper: false })
  assert.deepEqual(Model.parseSetupCheck("0 1 1\n"), { reader: false, configured: true, helper: true })
  assert.equal(Model.parseSetupCheck("1 0"), null)
})

test("ten fingers, left hand first, thumb to little finger", () => {
  assert.deepEqual(Model.FINGERS.map(f => f.id), [
    "left-thumb", "left-index-finger", "left-middle-finger", "left-ring-finger", "left-little-finger",
    "right-thumb", "right-index-finger", "right-middle-finger", "right-ring-finger", "right-little-finger",
  ])
  assert.equal(Model.fingerIndex("right-index-finger"), 6)
  assert.equal(Model.fingerIndex("left-little-finger"), 4)
  assert.equal(Model.fingerIndex("left-pinky"), -1)
})

test("arrows move within the 2x5 chooser and up to the print", () => {
  assert.equal(Model.move(0, "right", 0), 5)
  assert.equal(Model.move(5, "right", 1), 5)
  assert.equal(Model.move(6, "left", 1), 1)
  assert.equal(Model.move(1, "up", 0), 0)
  assert.equal(Model.move(1, "down", 0), 2)
  assert.equal(Model.move(4, "down", 0), 4)
  assert.equal(Model.move(9, "down", 1), 9)
  assert.equal(Model.move(0, "up", 0), Model.VERIFY_INDEX)
  assert.equal(Model.move(5, "up", 1), Model.VERIFY_INDEX)
})

test("down from the print returns to the top of the last column", () => {
  assert.equal(Model.move(Model.VERIFY_INDEX, "down", 0), 0)
  assert.equal(Model.move(Model.VERIFY_INDEX, "down", 1), 5)
  assert.equal(Model.move(Model.VERIFY_INDEX, "left", 1), Model.VERIFY_INDEX)
  assert.equal(Model.move(Model.VERIFY_INDEX, "up", 1), Model.VERIFY_INDEX)
})

test("Tab walks the print, then the fingers, and wraps", () => {
  assert.equal(Model.step(Model.VERIFY_INDEX, 1), 0)
  assert.equal(Model.step(4, 1), 5)
  assert.equal(Model.step(9, 1), Model.VERIFY_INDEX)
  assert.equal(Model.step(0, -1), Model.VERIFY_INDEX)
  assert.equal(Model.step(Model.VERIFY_INDEX, -1), 9)
})

test("digits 1-9 and 0 pick a finger, as the top row runs", () => {
  assert.equal(Model.shortcutIndex("1"), 0)
  assert.equal(Model.shortcutIndex("9"), 8)
  assert.equal(Model.shortcutIndex("0"), 9)
  for (const text of ["", "12", "a", undefined]) assert.equal(Model.shortcutIndex(text), -1)
  for (let i = 0; i < Model.FINGERS.length; i++) assert.equal(Model.shortcutIndex(String(Model.shortcutDigit(i))), i)
})

test("the finger offered is the next free one in Omarchy's order", () => {
  assert.equal(Model.suggestFinger([]), "right-index-finger")
  assert.equal(Model.suggestFinger(["right-index-finger"]), "left-index-finger")
  assert.equal(Model.suggestFinger(undefined), "right-index-finger")
  assert.equal(Model.suggestFinger(Model.FINGERS.map(f => f.id)), "")
})

test("scan feedback becomes the hints Omarchy's panel words", () => {
  assert.equal(Model.scanHint("enroll-retry-scan"), "again")
  assert.equal(Model.scanHint("verify-swipe-too-short"), "short")
  assert.equal(Model.scanHint("enroll-finger-not-centered"), "center")
  assert.equal(Model.scanHint("verify-remove-and-retry"), "lift")
  assert.equal(Model.scanHint("enroll-too-fast"), "fast")
  for (const result of ["enroll-stage-passed", "enroll-completed", "verify-match", "", undefined]) assert.equal(Model.scanHint(result), "")
  assert.equal(Model.hintKey("center"), "fingerprint.retryCenter")
  assert.equal(Model.hintKey("nomatch"), "fingerprint.retryNoMatch")
  assert.equal(Model.hintKey(""), "")
})

test("the scanning line: the complaint first, then touch, then touch again", () => {
  assert.equal(Model.scanKey("press", 0, ""), "fingerprint.touch")
  assert.equal(Model.scanKey("press", 3, ""), "fingerprint.touchAgain")
  assert.equal(Model.scanKey("swipe", 0, ""), "fingerprint.swipe")
  assert.equal(Model.scanKey("swipe", 1, ""), "fingerprint.swipeAgain")
  assert.equal(Model.scanKey("press", 3, "lift"), "fingerprint.retryLift")
  assert.equal(Model.scanKey(undefined, 0, ""), "fingerprint.touch")
})

test("enrollment failures read as Omarchy's panel words them", () => {
  assert.equal(Model.enrollFailure("enroll-duplicate"), "duplicate")
  assert.equal(Model.enrollFailure("enroll-data-full"), "full")
  assert.equal(Model.enrollFailure("enroll-disconnected"), "disconnected")
  assert.equal(Model.enrollFailure("enroll-unknown-error"), "enroll")
  assert.equal(Model.failureKey("duplicate"), "fingerprint.failDuplicate")
  assert.equal(Model.failureKey("enroll"), "fingerprint.failEnroll")
  assert.equal(Model.failureKey("permission-denied"), "fingerprint.error.permissionDenied")
  assert.equal(Model.failureKey("whatever"), "fingerprint.error.generic")
  assert.equal(Model.failureKey("no-match"), "fingerprint.failNoMatch")
  assert.equal(Model.failureKey("denied"), "fingerprint.failDenied")
  assert.equal(Model.failureKey("stopped"), "fingerprint.failStopped")
})

test("a finished test is a match, no match, or a failure", () => {
  assert.equal(Model.verifyOutcome("verify-match"), "match")
  assert.equal(Model.verifyOutcome("verify-no-match"), "no-match")
  for (const result of ["verify-timeout", "verify-disconnected", "verify-unknown-error"]) assert.equal(Model.verifyOutcome(result), "failed")
})

test("helper error codes map to messages", () => {
  assert.equal(Model.errorKey("permission-denied"), "fingerprint.error.permissionDenied")
  assert.equal(Model.errorKey("no-service"), "fingerprint.noService")
  assert.equal(Model.errorKey("whatever"), "fingerprint.error.generic")
})

test("progress lights the print as Omarchy's panel does", () => {
  assert.equal(Model.progress(0, 10, false), 0)
  assert.equal(Model.progress(5, 10, false), 0.5)
  // Short of full until the reader says the print is in.
  assert.equal(Model.progress(10, 10, false), 0.96)
  assert.equal(Model.progress(12, 10, false), 0.96)
  assert.equal(Model.progress(3, 10, true), 1)
  // No stage count: closing in on full, never reaching it.
  assert.equal(Model.progress(0, -1, false), 0)
  assert.ok(Math.abs(Model.progress(1, -1, false) - 0.15) < 1e-9)
  assert.ok(Model.progress(20, -1, false) < 1)
  assert.equal(Model.progress(3, -1, true), 1)
})

// The first setup's lines come from a root helper: nothing reaches the panel
// that it doesn't know how to draw (the cases of Omarchy's
// test/shell.d/fingerprint-panel-test.sh).
test("setup events are read as Omarchy's panel reads them", () => {
  assert.deepEqual(Model.parseSetupEvent("stage 4"), { kind: "stage", value: 4 })
  assert.equal(Model.parseSetupEvent("stage 4000"), null)
  assert.equal(Model.parseSetupEvent("stage -1"), null)
  assert.equal(Model.parseSetupEvent("stages 12abc"), null)
  assert.equal(Model.parseSetupEvent("step <img src=x>"), null)
  assert.deepEqual(Model.parseSetupEvent("step secure"), { kind: "step", value: "secure" })
  assert.equal(Model.parseSetupEvent("Using device /net/reactivated/Fprint/Device/0"), null)
  assert.equal(Model.parseSetupEvent("stage 4 5"), null)
  assert.equal(Model.parseSetupEvent("done already"), null)
  assert.deepEqual(Model.parseSetupEvent("done"), { kind: "done", value: "" })
  assert.equal(Model.parseSetupEvent("fail"), null)
  assert.equal(Model.parseSetupEvent("fail <b>"), null)
  assert.deepEqual(Model.parseSetupEvent("fail no-match"), { kind: "fail", value: "no-match" })
  assert.equal(Model.parseSetupEvent("retry sideways").value, "again")
  assert.equal(Model.parseSetupEvent("retry nomatch").value, "nomatch")
  assert.equal(Model.parseSetupEvent("scan sideways").value, "")
  assert.equal(Model.parseSetupEvent("scan swipe").value, "swipe")
})

test("setup steps, failures and status lines", () => {
  assert.equal(Model.setupPhase("packages"), "setup")
  assert.equal(Model.setupPhase("sensor"), "setup")
  assert.equal(Model.setupPhase("verify"), "verify")
  assert.equal(Model.setupFailureKind("no-match"), "line")
  assert.equal(Model.setupFailureKind("denied"), "line")
  assert.equal(Model.setupFailureKind("packages"), "log")
  assert.equal(Model.setupFailureKind("stopped"), "log")
  assert.equal(Model.setupFailureKind("platform"), "terminal")
  assert.equal(Model.setupKey("setup", "press", ""), "fingerprint.preparing")
  assert.equal(Model.setupKey("verify", "press", ""), "fingerprint.verifyTouch")
  assert.equal(Model.setupKey("verify", "swipe", ""), "fingerprint.verifySwipe")
  assert.equal(Model.setupKey("verify", "press", "nomatch"), "fingerprint.retryNoMatch")
  assert.equal(Model.setupKey("secure", "", ""), "fingerprint.secure")
  assert.equal(Model.setupKey("enroll", "press", ""), "")
})

test("apps start with omarchy-launch-app when there is one, else with uwsm-app", () => {
  const fs = require("node:fs")
  const os = require("node:os")
  const path = require("node:path")
  const { execFileSync } = require("node:child_process")
  const argv = Model.launchArgv(["xdg-terminal-exec", "-e", "less", "+G", "/tmp/a log"])
  assert.deepEqual(argv.slice(0, 2), ["sh", "-c"])
  assert.deepEqual(argv.slice(3), ["launch", "xdg-terminal-exec", "-e", "less", "+G", "/tmp/a log"])

  const run = (launchers) => {
    const bin = fs.mkdtempSync(path.join(os.tmpdir(), "launch-"))
    try {
      fs.symlinkSync("/bin/sh", path.join(bin, "sh"))
      for (const name of launchers) {
        fs.writeFileSync(path.join(bin, name), `#!/bin/sh\nprintf '%s\\n' ${name} "$@"\n`, { mode: 0o755 })
      }
      return execFileSync(argv[0], argv.slice(1), { env: { PATH: bin }, encoding: "utf8" }).trimEnd().split("\n")
    } finally {
      fs.rmSync(bin, { recursive: true, force: true })
    }
  }
  const args = ["--", "xdg-terminal-exec", "-e", "less", "+G", "/tmp/a log"]
  assert.deepEqual(run(["omarchy-launch-app", "uwsm-app"]), ["omarchy-launch-app", ...args])
  assert.deepEqual(run(["uwsm-app"]), ["uwsm-app", ...args])
})
