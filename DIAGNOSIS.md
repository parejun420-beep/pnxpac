# WaveShield failure diagnosis

Source log: `CitizenFX_log_2026-12-04T074156.log`

## Stage 1 — load order

```text
line 2940  Invalid WaveShield installation, please start WaveShield first in your server.cfg
line 2981  @WaveShield/resource/include.lua:5: No such export IsEventProtected in resource WaveShield
line 2985  Creating script environments for WaveShield
```

WaveShield was mounted 35 of 35. Every other resource loaded
`@WaveShield/resource/include.lua` before WaveShield registered its exports.
`Mounted WaveShield (35 of 35)` confirms the order.

This stage is fixed by starting WaveShield before every other resource.

## Stage 2 — the build crashes

```text
line 2985  Creating script environments for WaveShield
line 2986  Luraph Script:3555: Luraph Script:205: Luraph Script:338:
             @WaveShield/resource/include.lua:5: C stack overflow
line 2997  Disconnected by server
line 2998  You have been banned by WaveShield for cheating.
line 2999  BanId: 84533
```

The overflow happens while the client creates WaveShield's own environment.
It is inside the Luraph VM, not in another resource.

The obfuscated include installs event wrappers before
`resource/client/main.lua` registers the `IsValidExecution` export. An event
that arrives in that window hits a partially initialized wrapper. Starting
WaveShield first removes the other resources from that window, so the order
fix is worth one controlled test.

## Files in this repository

- `WaveShield-VPS-FIX/FIX-WAVESHIELD-ORDER.ps1` — reorder fix.
- `WaveShield-VPS-FIX/FIX-WAVESHIELD-VPS.ps1` — removal fallback.
- `WaveShield-VPS-FIX/RUN-FIX-WAVESHIELD-ORDER.bat` — report then apply.
- `WaveShield-VPS-FIX/RUN-FIX-WAVESHIELD.bat` — removal runner.
- `WaveShield-VPS-FIX/WAVESHIELD-VPS-FIX.zip` — same files zipped.

## What has been tested

Order script on mock server trees:

- WaveShield last in `server.cfg` -> moved first.
- WaveShield last inside an `exec`'d `resources.cfg` -> moved first.
- Auth/permission lines after `ensure WaveShield` -> moved above it.
- Trailing comment on `ensure WaveShield` -> handled.
- Second `-Apply` -> `ALREADY CORRECT`.
- No WaveShield -> `Nothing to reorder`.
- FXServer running -> `-Apply` refuses.

Not tested on the live VPS or a real FiveM client. No claim of a confirmed fix.
