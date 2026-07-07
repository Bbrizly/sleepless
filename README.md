# sleepless

Find out why your Mac did not sleep and what drained the battery since last charge.

macOS already logs every sleep, wake, and "app X held a sleep assertion" event.
sleepless parses that log (`pmset -g log`) and tells you what happened. Read-only.
No daemon, no root, nothing installed in the background.

```
sleepless report
window: since last unplug  2026-07-05 21:58 -> 2026-07-06 08:30  (10h 31m)
battery: 100% -> 62%  (drained 38%)

asleep      4h 19m  drained 2%
awake       1h 35m  drained 13%
dark wake   4h 36m  drained 23%  <- should have been asleep

main culprit: sharingd
  held PreventSystemSleep "Handoff advertising"
  2026-07-05 23:05 -> 2026-07-06 03:41  (4h 36m awake while the lid was shut, 22% drained)

wakes:
  23:05 dark wake  RTC.Alarm/Maintenance  awake 4h 36m  -23%
  07:58 wake       EC.LidOpen/HID Activity  awake 31m 40s  -4%
```

## Run

```
swift build -c release
.build/release/sleepless
```

Options:

```
sleepless [--file <path>] [--window <lastcharge|24h|48h|7d|all>]
```

`--window lastcharge` (default) reports since the last time you unplugged.
`--file` runs against a saved log instead of live pmset output.

## Test

```
swift test
```

Tests run against a synthetic fixture in `Tests/SleeplessKitTests/Fixtures/`.
The fixture is hand-built to look like real pmset output. pmset wording drifts
between macOS versions, so if a real log parses badly, save it and file it:

```
pmset -g log > mylog.txt
sleepless --file mylog.txt
```

## Honesty note

An assertion held during drain proves the Mac was kept awake, not what used the
watts. sleepless words its verdicts accordingly.

## Menu bar app

There is also a menu bar version. Build and install it:

```
make app
make install
```

Open Sleepless from Applications. A bolt icon appears in the menu bar. Click it
to see the report, the charge chart, and the culprit. `LSUIElement` is set, so
there is no dock icon.

## Status

M1: command line tool, parser + verdict. Timeline UI is next.
