---
name: product-marketing
description: Use when preparing Sleepless screenshots, Mac app/direct-download copy, launch graphics, product positioning, website assets, or release marketing.
---

# Sleepless product marketing

Market only what the parser and app can actually establish. Do not turn correlations into causal claims about battery drain.

## Read first

- `README.md`, especially the honesty note and current status.
- Parser/verdict tests before changing technical wording.
- Recent commits before preparing release notes.

The core promise is simple: macOS already recorded why the Mac stayed awake; Sleepless turns that log into an understandable report.

## Hard rules

1. **Preserve epistemic honesty.** An assertion held during drain can show that something kept the Mac awake; it does not prove that process consumed every watt lost during that interval.
2. **Real report/UI only.** Use actual app/CLI output from controlled fixture or sanitized real logs. Do not fabricate diagnostic findings.
3. **No fake precision.** Do not invent battery percentages, culprit names, durations, or success rates for marketing.
4. **Privacy is part of the product.** Keep read-only/no-daemon/no-root/local claims aligned with current implementation.
5. **Do not hide platform constraints.** This is macOS-specific.

## Capture strategy

Use a deterministic synthetic fixture where possible so screenshots can be reproduced without exposing private machine activity.

Strong assets:

- the menu-bar report with sleep/awake/dark-wake breakdown;
- culprit explanation with an assertion and duration;
- battery/charge chart when available and visually strong;
- CLI before/after explanation for GitHub/developer-facing marketing;
- a simple diagram explaining "macOS log → Sleepless → readable answer".

## Campaign

Default story:

1. **Hero:** Find out why your Mac stayed awake.
2. **Timeline:** see sleep, wake, and dark-wake time clearly.
3. **Evidence:** show the assertion/process evidence Sleepless found.
4. **Battery context:** connect the event window to observed drain without claiming unsupported causation.
5. **Trust:** read-only, local, no daemon/root if still true.

## Distribution

Before preparing Mac App Store material, verify whether the current implementation/distribution architecture is store-compatible. If it remains direct-download only, optimize GitHub/website assets instead of pretending an App Store launch exists.

## Output contract

Produce:

- concise positioning;
- screenshot/diagram storyboard;
- sanitized deterministic capture plan;
- store/direct-download copy as applicable;
- website/social asset brief;
- release highlights grounded in commits;
- a list of any wording that overstates what the logs prove.
