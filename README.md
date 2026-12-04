# pnxpac

This repository currently contains the **WaveShield VPS repair kit** only.

## What is here

`WaveShield-VPS-FIX/` has two scripts:

- `FIX-WAVESHIELD-ORDER.ps1` — moves WaveShield above every other resource so its exports exist before other resources load `@WaveShield/resource/include.lua`.
- `FIX-WAVESHIELD-VPS.ps1` — removes WaveShield and its injected lines if the build still crashes after the order fix.

Both scripts default to report-only. They change files only with `-Apply` and back up every file first.

## Read this first

Start with [`WaveShield-VPS-FIX/README-FIRST.txt`](WaveShield-VPS-FIX/README-FIRST.txt).

Short version:

1. Stop FXServer.
2. Run `RUN-FIX-WAVESHIELD-ORDER.bat` as administrator.
3. Read the report, type `APPLY`.
4. Start FXServer.
5. Join once.
6. If the client still logs `C stack overflow` in Luraph Script, run `RUN-FIX-WAVESHIELD.bat` to remove WaveShield.

## Why the order fix comes first

The newest client log shows two failures:

- WaveShield mounts last (`35 of 35`), so other resources call `IsEventProtected`, `checkConvar`, and `checkHttpRequest` before they exist.
- WaveShield's own obfuscated `include.lua` then hits `C stack overflow`, followed by a WaveShield ban.

The order fix removes the missing-export half. It cannot repair the obfuscated Luraph blob. If the overflow survives, remove the build.

See [`DIAGNOSIS.md`](DIAGNOSIS.md) for the exact log lines.

## Not uploaded

The full local workspace is not in this repository. It is about 737 MB and contains environment files, license files, and a leaked WaveShield build. Do not commit those to a public repository.
