WAVESHIELD VPS FIX
==================

Read this first: two separate failures
--------------------------------------
1) Load order is wrong. The VPS starts WaveShield last (35 of 35). Every
   other resource loads @WaveShield/resource/include.lua before WaveShield's
   exports exist, so the client log fills with:

     Invalid WaveShield installation, please start WaveShield first
     @WaveShield/resource/include.lua:5: No such export IsEventProtected
       in resource WaveShield

   This part is fixed by starting WaveShield before every other resource.

2) The build itself is broken. In CitizenFX_log_2026-12-04T074156.log:

     line 2985  Creating script environments for WaveShield
     line 2986  Luraph Script:3555: Luraph Script:205: Luraph Script:338:
                @WaveShield/resource/include.lua:5: C stack overflow
     line 2997  Disconnected by server
     line 2998  You have been banned by WaveShield for cheating.
     line 2999  BanId: 84533

   The stack overflow happens inside WaveShield's own obfuscated
   include.lua when its client environment is created. It is not caused by
   another resource. Reordering can remove the missing-export errors, but it
   cannot repair the Luraph blob. If the stack overflow survives the reorder,
   remove WaveShield.

Step 0: look before you touch anything
--------------------------------------
Run this first. It only reads files and prints a report. It writes nothing.

1. Copy this VPS-FIX folder to the VPS.
2. Right-click RUN-CHECK-WAVESHIELD.bat and Run as administrator.
   (or: powershell -ExecutionPolicy Bypass -File .\CHECK-WAVESHIELD-IMPACT.ps1)
3. Read the three sections:
   - Startup order: is WaveShield before or after other resources?
   - Resources WaveShield touched: exact files and injected lines. These are
     WaveShield's lines, not your own code.
   - Build identity: SHA-256 of include.lua and whether it is the known
     leaked FMA build.

The order fix changes ONLY .cfg files (server.cfg and other cfg files). It
does not edit, move, or delete any resource folder. It backs up every cfg it
changes. It refuses to apply while FXServer is running.

The removal fix does edit resource fxmanifest.lua files, but only to comment
WaveShield's injected lines and restore .wsbak originals. It backs up every
file first and moves WaveShield out instead of deleting it.

The files are the leaked FMA/fma.wtf build. Its include.lua is a Luraph
v14.4.2 blob and its anti-crack code can ban the player after the crash.
Do not patch the blob, do not reuse its auth\license.txt, and do not run it
on a production server to test.

Path A: keep WaveShield, fix startup order
------------------------------------------
Run this first. It backs up every file, moves WaveShield above all other
resources, keeps the auth/perms lines together, and verifies the result.

1. Copy this VPS-FIX folder to the VPS.
2. Stop FXServer completely in txAdmin.
3. Right-click RUN-FIX-WAVESHIELD-ORDER.bat and Run as administrator.
4. Read the REPORT. It lists the exact lines it will move.
5. Type APPLY and press Enter.
6. Start FXServer.
7. Watch the console:
   - no "Invalid WaveShield installation"
   - no "No such export IsEventProtected"
   - no "No such export checkConvar"
   - no "No such export checkHttpRequest"
8. Join once and check the FiveM client log:
   - no "C stack overflow"
   - no "script deadloop"
   - no "You have been banned by WaveShield"

If the client still logs "C stack overflow" in Luraph Script, the order fix
did not repair the build. Go to Path B. Do not keep restarting the server.

Path B: remove WaveShield (safe fallback)
-----------------------------------------
This kit removes WaveShield from the server safely:

  - stops nothing by itself; you stop FXServer first
  - moves WaveShield and WaveShieldPerms out of resources
  - restores clean fxmanifest.lua from .wsbak when available
  - otherwise comments every injected WaveShield line
  - comments active ensure/start/exec/set waveshield lines
  - moves copied WaveShield files into quarantine
  - backs up every file it edits
  - scans again and tells you if anything is left

It does not delete evidence. Everything goes to:

  C:\WaveShield-Quarantine\<date-time>\

How to run Path B:

1. Stop FXServer completely in txAdmin.
2. Right-click RUN-FIX-WAVESHIELD.bat and Run as administrator.
3. Read the REPORT.
4. Type APPLY and press Enter.
5. Start FXServer.
6. Check the console:
   - no "WaveShield"
   - no "@WaveShield/resource/include.lua"
   - no "No such export checkConvar"
   - no "No such export checkHttpRequest"
7. Join once and check the FiveM client log:
   - no "C stack overflow"
   - no "script deadloop"
   - no "You have been banned by WaveShield"

Panel bans
----------
If the WaveShield panel is reachable, open Bans and delete:

  BanId 30399
  BanId 84533

If the panel is offline, the bans cannot be enforced because the WaveShield
resource is no longer on the server. These are WaveShield-local bans, not
Cfx.re global bans.

Manual path (if the default is wrong)
-------------------------------------
The order script defaults to:

  C:\Users\Administrator\Desktop\Dynasty\ESXLegacy_332119.base

If your server is elsewhere, run it manually:

  powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-ORDER.ps1 -ServerRoot "D:\FXServer\server-data"

Then apply:

  powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-ORDER.ps1 -ServerRoot "D:\FXServer\server-data" -Apply

The removal script works the same way:

  powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-VPS.ps1 -ServerRoot "D:\FXServer\server-data"
  powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-VPS.ps1 -ServerRoot "D:\FXServer\server-data" -Apply

Rollback
--------
Every changed file is copied to a backup folder before edit. The order script
uses <server>\WaveShield-Order-Backup-<time>\. The removal script uses
C:\WaveShield-Quarantine\<time>\. To undo, copy the originals back.

Do not put this WaveShield build back on a live server. It is cracked and
will crash and ban again.

Do not
------
- Do not patch the Luraph include.lua.
- Do not reinstall this WaveShield build.
- Do not reuse its auth\license.txt.
- Do not add --allow-fs-write to FXServer.
- Do not run the local test pack with the production sv_licenseKey.

If you still need anti-cheat, install an official licensed build from
waveshield.xyz. The cracked files cannot be repaired by configuration.
