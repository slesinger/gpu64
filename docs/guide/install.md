# Install the firmware and run a program

For owners of a [RAD cartridge](https://github.com/frntc/RAD) with a
Raspberry Pi 3A+ who just want to try gpu64. No building needed.

## 1. Download

From the project's **Releases** page, download:

| File | What |
|---|---|
| `gpu64-<version>-sdcard.zip` | For the SD card in the cartridge: firmware, the programs, game data |
| `gpu64-<version>-disks.zip` | The same programs as `.d64` disk images, for a C64 Ultimate or a floppy emulator |
| `SHA256SUMS` | Checksums |

Check the download: `sha256sum -c SHA256SUMS` (Linux/macOS), or
`certutil -hashfile <file> SHA256` on Windows.

## 2. Prepare the SD card

Use a card that already boots your RAD (FAT32, with RAD's bootloader files
and its `config.txt`). If you have none, set one up first from RAD's own
instructions.

1. Copy your card's contents somewhere as a backup.
2. Unzip `gpu64-<version>-sdcard.zip` **onto the card**, merging folders and
   overwriting `kernel_rad.img`. You now have `kernel_rad.img` and
   `RAD_PRG/gpu64/` (the programs, each game's data file next to it).
   On a C64 Ultimate only `kernel_rad.img` matters: the programs and their
   data go on the C64U's own SD card or USB stick (below).
3. Open `config.txt` on the card and make sure it contains
   `kernel=kernel_rad.img` and a line `armstub=rad-prefetch.bin` that is **not**
   commented out. Without the armstub the picture and menu are unstable.
4. Add these three lines to `config.txt`:
   ```
   scaling_kernel=8
   hdmi_group=1
   hdmi_mode=16
   ```
   gpu64 scales its picture to the screen by a whole number (3x on a 1080p
   screen, with a black frame around it). `scaling_kernel=8` keeps the
   pixels square and sharp instead of smoothed. The other two lines fix the
   HDMI mode at 1920x1080, 60 Hz. Without them the Pi asks the monitor at
   power-on, and a monitor that is asleep or switched to another input
   doesn't answer. The picture then comes up stretched to wide-screen and
   soft. If your screen can't show 1080p, use `hdmi_mode=4` (720p).

The card boots `kernel_rad.img`, not `kernel8.img`. Copying the firmware under
the wrong name is the most common reason "nothing changed".

## 3. Run something

gpu64 works in two machines and finds out by itself which one it is in.
There is nothing to select.

| Machine | What the cartridge does |
|---|---|
| Original C64 (or C128 in C64 mode) | gpu64 **and** a 16 MB REU at `$DF00`-`$DF0A` |
| C64 Ultimate | gpu64 only. The C64U's own REU is the REU; the cartridge leaves `$DF00`-`$DF0A` alone |

Card into the Pi in the cartridge, cartridge into the C64, HDMI cable into
the Pi, power on. The C64 starts at the BASIC prompt with gpu64 already
running. The HDMI screen shows a copy of the C64's text screen until a
program draws something.

The programs are in a folder `gpu64/`, the same in both machines:

| Folder | Contents |
|---|---|
| `1-games/` | `quake`, `stunts`, `nighthawk` |
| `2-examples/` | `01-hello` ... `11-sectors`, simplest first |
| `3-tests/` | `test-system` ... `test-world`: the conformance suite, each ends with `VERDICT PASS` or `FAIL` |

**Original C64:** press the cartridge button. The RAD menu opens; go into
`gpu64/2-examples/` and pick `01-hello.prg`.

**C64 Ultimate:** unzip `gpu64-<version>-disks.zip` onto the C64U's SD card
or USB stick. In its file browser, select `gpu64/2-examples/01-hello.d64`
and choose **Mount** (see [why not Run](#c64-ultimate-settings)). Then type:

```
LOAD"*",8,1
RUN
```

Every `.d64` holds one program, so `LOAD"*"` always loads the right one. The
same images work in any floppy emulator (SD2IEC and the like) on an original
C64.

The HDMI screen should show a picture and the C64 screen a line of text.
Try next: `05-bounce`, `08-cube`, `11-sectors`, then the games.

### Game data

A game comes as two files with the same name: the program and its data,
`quake.prg` + `quake.reu` (RAD card) or `quake.d64` + `quake.reu` (C64
Ultimate). **Keep them in the same folder.** The game loads its data by
itself when it starts and shows the progress ("LOADING QUAKE.REU 42"). You
never select the `.reu` yourself; the RAD menu does not even list it.

On a C64 Ultimate, gpu64 cannot read the C64U's SD card or USB stick, so
the first time you play a game:

1. In the C64U's file browser, move to `quake.reu`, press RETURN to open
   its menu, and choose **Load in to REU**.
2. Mount `quake.d64` and start the game with LOAD and RUN, as below.

The game copies the data onto the gpu64 cartridge's SD card ("COPYING ...
TO GPU64", then "SAVING ... ON GPU64"; Quake's 14 MB take about a minute).
Every later start loads that copy at once, without step 1. When a new
version of the game comes out, do step 1 once with the new `.reu`.

### C64 Ultimate settings

> **Disclaimer.** These settings were worked out and tested on one
> C64 Ultimate (Starlight Edition, firmware with REST API 0.1) in November
> 2026. Other units, firmware versions or setups may need different values.
> Changing them affects everything else you run on the C64U. Note your
> current values before you change anything. You apply them at your own risk.

gpu64 needs these settings in the C64U's menu, all under **C64 and
Cartridge Settings**. Leave everything else as it is.

| Setting | Value | Why |
|---|---|---|
| Cartridge Preference | Manual | Only in Manual does the C64U share the bus: External hands it all to the cartridge and switches the C64U's own REU off |
| Bus Sharing - I/O2 | Both | gpu64's registers are in I/O2 (`$DFD8`-`$DFDE`), next to the C64U's REU |
| RAM Expansion Unit | Enabled | Programs that use an REU use the C64U's own, and a game's `.reu` comes to gpu64 through it the first time |
| REU Size | 16 MB | The size gpu64's programs expect |
| Map Ultimate Audio $DF20-DFFF | Disabled | When on, it answers reads of gpu64's registers (`$DFD8`-`$DFDE`): every program fails and games report their data file missing |

Save the settings to flash so they survive a power cycle. The other Bus
Sharing items can stay as you have them. (On the
test unit the other Bus Sharing items were Both.)

**Start programs with LOAD and RUN, not with the C64U's Run.** The C64U's
own *Run* (in its file browser, or `run_prg` over the network) switches the
cartridge port off while it loads the program and does not switch it back
on. *Mount & Run* on a `.d64` does the same. gpu64 then sees nothing, and
HDMI shows the plain C64 screen copy. Choose *Mount* on the `.d64` instead
and type:

```
LOAD"*",8,1
RUN
```

If you used *Run* by mistake, power-cycle the C64U, or change and save any
setting in the menu: either switches the port back on.

The same settings are in [c64u-gpu64.json](c64u-gpu64.json). If the C64U
is on your network and its web interface (REST API) is enabled, you can apply
and save them from a PC:

```
curl -X POST -H 'Content-Type: application/json' \
     --data-binary @c64u-gpu64.json http://<c64u-address>/v1/configs
curl -X PUT http://<c64u-address>/v1/configs:save_to_flash
```

### Retro Replay / HDN Shell on the C64U

The C64U's built-in Retro Replay cartridge (the HDN Shell build,
`hdn-rr38p-tmp12reu.crt`) can stay on while you use gpu64. With the
settings above, the system test passed 46 of 46 and Quake ran E1M1 at the
same frame rate as with the cartridge off (tested 2026-11-29).

After a reset the Retro Replay shows its own menu. Press F7 (install
fastload) or F3 (normal reset) to get to BASIC, then LOAD and RUN as usual.
Manual is what lets it share the bus with gpu64.

### Forcing the machine type

If the cartridge guesses the machine wrong, add one line to `SD:RAD/rad.cfg`:
`MACHINE C64` or `MACHINE C64U` (`MACHINE AUTO` is the default). On an
original C64 it may take up to 10 seconds after power-on to decide if the
C64 is held in reset.

## If it does not work

- **HDMI shows a plain copy of the C64 text screen:** no command succeeded.
  Check the firmware name and armstub (step 2). On a C64 Ultimate check the
  [settings](#c64-ultimate-settings) and that the program was started with
  LOAD and RUN, not the C64U's *Run*. Then run `gpu64_test_system.prg`: it
  should end with `VERDICT PASS`.
- **A game says "PUT ... NEXT TO THE GAME":** the game could not load its
  data file. Either the `.reu` is not in the same folder as the game, under
  the same name, or gpu64 is not answering at all: run `3-tests/test-system`.
  On a C64 Ultimate that fails almost everything when *Ultimate Audio* is
  mapped; switch it off (see the settings above).
- **"C64U: LOAD ... INTO THE REU"**: gpu64 has no copy of the game's data
  yet and the C64U's REU does not hold it. Load the `.reu` into the REU in
  the C64U's file browser, then start the game again. If it keeps saying
  so with the right file loaded, the file is damaged: copy it again.
- **"C64U: TURN ON ITS REU"**: see [the settings](#c64-ultimate-settings).
- **Menu or picture unstable:** `armstub=rad-prefetch.bin` is commented out.
- **A program refuses to start or the HDMI is black:** run
  `gpu64/3-tests/test-system` and file an issue with what it prints.
