# SAKE tools (AMD fork of VODKA)

## Bench-Scene.ps1

Captures frame times with PresentMon plus RAM and VRAM of the running game process
(`larp.exe`, `MiniXS.exe` or `vodka.exe`) and writes one short summary to compare builds.
It never starts, reads or changes game files.

### Bench protocol (keep it identical for every build)

1. Same settings every run: Series X profile, 3440x1440, same upscaler setting, no frame generation.
2. Load the bench save. Walk to the bench spot, stand still and leave the camera alone.
3. Wait 60 seconds after the world appears, so streaming and shader compiles settle.
4. From an **Administrator** PowerShell:

   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\SAKE\Bench-Scene.ps1 -Tag <build-name>
   ```

5. Switch back to the game during the 10 second countdown. The capture runs 120 seconds.
6. The summary is copied to the clipboard and saved to `C:\SAKE\bench\<tag>.summary.txt`.

Options: `-Seconds 120`, `-Countdown 10`, `-Process <name without .exe>`.

The `bottleneck` line compares PresentMon's GPU busy time with the frame time: 90% or more
means GPU-bound, 70% or less means CPU, stalls or sync are holding the frame.
