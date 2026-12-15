# Operation Wolf — for MEGA65

**Operation Wolf** is Taito's 1987 light-gun shooter. You fight through six missions behind enemy lines with a mounted Uzi and a handful of grenades, rescuing hostages on the way.

This project is a **MEGA65 port of Jotego's [jtrastan](https://github.com/jotego/jtcores/tree/master/cores/rastan) FPGA core** (part of JTCORES). The same core also runs Rastan Saga, which has its own MEGA65 port: [Rastan_MEGA65_r3_r6](https://github.com/sho3string/Rastan_MEGA65_r3_r6). The game logic, including the Taito C-chip, comes unchanged from jtrastan, apart from the two fixes listed under Technical notes. The MEGA65 side adds:

- the memory layout across BRAM and HyperRAM;
- the ROM loading, with a loading screen;
- the light gun, aimed with a joystick, the keyboard, a Commodore 1351 mouse or an Amiga mouse;
- the on-screen menu and DIP switches.

The core uses [MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65) and [QNICE-FPGA](https://github.com/sy2002/QNICE-FPGA) for MEGA65 integration, SD-card ROM loading, configuration and the on-screen menu.

## Credits

- **Jotego (Jose Tejada) and JTCORES contributors**: the jtrastan core, JTFRAME (including the light-gun and crosshair modules), JT5205 and the other reusable FPGA components used by this project.
- **Raki (ika-musume)**:
  - IKAOPM, the YM2151 core;
  - IKA87AD, the uPD78C11 core that runs the Taito C-chip.
- **Jorge Cwik (ijor)**: FX68K, the cycle-accurate 68000 core.
- **Daniel Wallner and contributors**: T80 Z80 CPU core.
- **sy2002, MJoergen and the MiSTer2MEGA65 contributors**: MEGA65 framework and related integration.
- **Paul Gardner-Stephen and the MEGA65 team**: the Amiga mouse direction tables, from the MEGA65 core's `mouse_input.vhdl`.
- **Taito**: the original Operation Wolf arcade game.

This is an unofficial port, not an official Taito release.

## How to install the core

### 1. Obtain the original MAME ROMs

You need two MAME ROM sets. **ROMs are not included in this repository.**

- **`opwolf.zip`**: Operation Wolf (World), set `opwolf`. The second World set, `opwolfa`, also works. The zip must contain the C-chip EPROM `b20-18.73`. Older `opwolf.zip` files, from before MAME emulated the C-chip, don't have it.
- **`cchip.zip`**: the Taito C-chip device set, containing the uPD78C11 mask ROM `cchip_upd78c11.bin`.

The conversion scripts read the files directly from the two ZIPs; you do **not** need to extract them first:

| Region | ROM files | CRC32 |
|---|---|---|
| Main CPU (68000) | `b20-05-02.40`, `b20-03-02.30`, `b20-04.39`, `b20-20.29` | `3ffbfe3a`, `fdabd8a5`, `216b4838`, `d244431a` (`opwolfa`: `6043188e` instead of `d244431a`) |
| Sound CPU (Z80) | `b20-07.10` | `45c7ace3` |
| ADPCM samples | `b20-08.21` | `f3e19c64` |
| Tiles | `b20-13.13` | `f6acdab1` |
| Sprites | `b20-14.72` | `89f889e5` |
| C-chip EPROM | `b20-18.73` | `5987b4e9` |
| C-chip mask ROM | `cchip_upd78c11.bin` (in `cchip.zip`) | `43021521` |

The scripts find every chip by its CRC32, so the file names inside the ZIPs don't matter. The conversion stops if a chip is missing or doesn't match, so a wrong or bad ROM set is caught before it reaches the MEGA65. If a C-chip file is missing, the script says which one and where to find it.

The US and Japanese sets (`opwolfu`, `opwolfj`, `opwolfjsc`) are not supported. They need different light-gun offsets, which this core doesn't use.

### 2. Generate the MEGA65 ROM images

Operation Wolf's ROMs have to be interleaved and split into one file per memory region before the core can load them. Three conversion scripts are provided, and all three produce identical files:

- `opwolf.ps1`: Windows PowerShell
- `opwolf.sh`: Linux/macOS Bash
- `build_opwolf_roms.py`: Python

The layout follows Jotego's MiSTer MRA for this game. The first five files are byte-identical to the matching regions of the MiSTer `.rom` file.

#### Windows / PowerShell

Place `opwolf.ps1`, `opwolf.zip` and `cchip.zip` in the same directory and run:

```powershell
.\opwolf.ps1
```

If Windows displays a warning because the script was downloaded from the Internet, unblock it first:

```powershell
Unblock-File .\opwolf.ps1
```

If script execution is disabled on your system, run it once with:

```powershell
powershell -ExecutionPolicy Bypass -File .\opwolf.ps1
```

The script works with Windows PowerShell 5.1 and PowerShell 7, with no extra modules.

#### Linux / macOS

Place `opwolf.sh`, `opwolf.zip` and `cchip.zip` in the same directory. Make the script executable if necessary:

```bash
chmod +x opwolf.sh
```

Then run:

```bash
./opwolf.sh
```

The Bash version requires `bash` and `perl`, with the `IO::Uncompress::Unzip` and `Compress::Raw::Zlib` modules (both are part of a standard Perl installation).

#### Python

```bash
python3 build_opwolf_roms.py opwolf.zip cchip.zip
```

The Python script requires Python 3 and uses only standard-library modules.

#### Options

| | PowerShell | Bash | Python |
|---|---|---|---|
| Game ZIP (default `opwolf.zip`) | first argument | first argument | first argument |
| C-chip ZIP (default `cchip.zip`) | second argument | second argument | second argument |
| Output directory (default `arcade/opwolf`) | `-Out <dir>` | `-o <dir>` | `-o <dir>` |

### 3. Generated ROM files

By default, the scripts create the directory:

```text
arcade/opwolf
```

The expected files, from the `opwolf` set, are:

| File | Size (bytes) | CRC32 | Contents |
|---|---:|---|---|
| `opwolf_main.rom` | 262144 | `2EA25847` | Main 68000 program |
| `opwolf_snd.rom` | 65536 | `45C7ACE3` | Z80 sound program |
| `opwolf_pcm.rom` | 524288 | `F3E19C64` | ADPCM samples |
| `opwolf_scr.rom` | 524288 | `F6ACDAB1` | PC080SN tiles |
| `opwolf_obj.rom` | 524288 | `89F889E5` | PC090OJ sprites |
| `opwolf_cchip_mask.rom` | 4096 | `43021521` | C-chip uPD78C11 mask ROM |
| `opwolf_cchip_eprom.rom` | 8192 | `5987B4E9` | C-chip EPROM |

With the `opwolfa` set, `opwolf_main.rom` has a different CRC32; the other files are the same.

### 4. Create the settings file

The core saves your on-screen menu settings in `/arcade/opwolf/opwolfcfg`. This file must already exist, and be exactly **98 bytes** of `0xFF`; otherwise the core still runs but doesn't save settings.

On Linux/macOS, from the repository:

```bash
cd M2M/tools && ./make_config.sh opwolfcfg auto
```

On Windows (PowerShell), in your `arcade\opwolf` folder:

```powershell
[IO.File]::WriteAllBytes("$PWD\opwolfcfg", [byte[]](,0xFF * 98))
```

When a new version of the core changes the menu, the size changes too: delete the old `opwolfcfg` and create it again. Your settings then go back to the defaults once.

### 5. Copy the ROMs to the MEGA65 SD card

Copy the generated files into this directory on your MEGA65 SD card:

```text
/arcade/opwolf/
```

Your SD-card directory should look like this:

```text
/arcade/opwolf/
    opwolf_main.rom
    opwolf_snd.rom
    opwolf_pcm.rom
    opwolf_scr.rom
    opwolf_obj.rom
    opwolf_cchip_mask.rom
    opwolf_cchip_eprom.rom
    opwolfcfg
```

You can use either the bottom SD card slot or the rear one. As with other MEGA65 cores, the rear SD card takes precedence when both are present.

### 6. Install the MEGA65 core

Install the Operation Wolf `.cor` file using the standard MEGA65 core installation procedure. Use the version built for your MEGA65 hardware revision (R3/R3A, R4, R5 or R6).

### 7. Start the game

Launch the core with the ROM files present in `/arcade/opwolf/`. The ROMs (about 1.9 MB) take a little while to load from the SD card; a loading screen shows the progress. Press **HELP** to open the on-screen menu for controls, display options and the original arcade DIP switches.

## Game setup

### Controls

Pick the aiming device under **Aim with** in the on-screen menu:

| Aim with | Aim | Bullet | Grenade |
|---|---|---|---|
| Joystick (default) | Joystick in port 1 | Fire | Second button on pin 9 (POTX) |
| 1351 mouse port 1 | Commodore 1351 mouse, or a mouse adapter in 1351 mode | Left button | Right button |
| Amiga mouse port 1 | Amiga mouse, or an adapter in Amiga mode such as the mouSTer | Left button | Right button (see below) |

| Game action | Keyboard |
|---|---|
| Aim | Cursor keys |
| Bullet | `Z` or `Space` |
| Grenade | `X` or `Return` |
| Start | `1` |
| Coin 1 / Coin 2 | `5` / `6` |
| Service | `9` |
| Pause | `Caps Lock` |

The keyboard works in every aiming mode. A crosshair shows where you are aiming. It hides itself after a few seconds without movement, and **Show crosshair** turns it off completely.

More settings in the on-screen menu:

- **Joystick aim**: how fast the joystick and the cursor keys move the crosshair.
- **Mouse speed**: how far the crosshair moves per mouse movement, for both mouse types. Choices: Slow (half), Normal, Fast (double) and Faster (three times).
- **Flip joystick ports**: swaps port 1 and port 2.

**Amiga mouse right button.** On a real Amiga, the computer drives the right-button line high, but the MEGA65 can only read it. An original Amiga mouse on its own therefore can't signal its right button on the MEGA65. The right button works with a mouse or adapter that drives the line itself, such as the mouSTer, or through a pull-up adapter. Without one of those, throw grenades with `X` or `Return`.

The second button (POTX) only counts once something drives that line, so an empty port doesn't hold the grenade button down.

### DIP switches

The on-screen menu exposes Operation Wolf's original DIP switches:

| Setting | Options |
|---|---|
| Difficulty | Easy / Medium / Hard / Hardest |
| Magazines at start | 4 / 5 / 6 / 7 |
| Coin A | 1 Coin 1 Credit, 2 Coins 1 Credit, 3 Coins 1 Credit, 4 Coins 1 Credit |
| Coin B | 1 Coin 2 Credits, 1 Coin 3 Credits, 1 Coin 4 Credits, 1 Coin 6 Credits |
| Allow continue | Off / On |
| Discount when continuing | Off / On |
| Demo sounds | Off / On |
| Japanese text | Off / On |
| Service mode | Off / On |

### Video and audio

The game uses a **horizontal** screen layout (320×240). The MEGA65 framework provides HDMI and analogue video configuration through the on-screen menu, including 15 kHz modes for compatible CRT displays.

Audio comes from a **YM2151** (music) and two **MSM5205** ADPCM channels (gunfire, explosions and voices), as on the original board.

Opening the on-screen menu or pressing `Caps Lock` freezes the whole game, sound and C-chip included, and it continues where it left off when you close the menu.

## Technical notes

Not everything fits in the MEGA65's FPGA block RAM:

- **HyperRAM**: the 68000 program, the Z80 program and the ADPCM samples, read through small caches.
- **Block RAM**: the tiles, sprites, both C-chip ROMs and all of the game's RAM. That uses 354 of the 365 block-RAM tiles.

The core runs at 53.39 MHz.

Two fixes to Jotego's code were needed because of HyperRAM's longer access times. Neither shows up on MiSTer, which uses SDRAM:

- **Sound commands**: the model of the PC060HA, the chip that passes sound commands from the 68000 to the Z80, now follows the Z80's actual clock. After the Z80 waited for HyperRAM, its catch-up cycles were too short for the chip to see. The Z80 then received stray commands, including one that faded the sound down to silence.
- **Pause**: pausing now stops the C-chip and the sound CPU as well as the 68000. Before, the game showed TILT when the menu was closed.

## Upstream projects and components

- [JTCORES / JTFRAME — Jotego](https://github.com/jotego/jtcores) (jtrastan, JTFRAME, JT5205)
- [IKAOPM and IKA87AD — Raki](https://github.com/ika-musume)
- [FX68K — ijor](https://github.com/ijor/fx68k)
- [MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65)
- [QNICE-FPGA](https://github.com/sy2002/QNICE-FPGA)

Individual source files keep their own copyright notices and licences. The project as a whole is GPL v3 (see `LICENSE`). IKAOPM and IKA87AD use BSD-style licences; see `CORE/jotego`.

## Status and issue reports

This README describes the **Operation Wolf (World)** sets `opwolf` and `opwolfa`.

For problems with this MEGA65 port, report the following to this project's issue tracker:

- the MEGA65 revision;
- the ROM set;
- the aiming device;
- what happened, and how to reproduce it.

Please do not report MEGA65-specific problems to Jotego or the other upstream projects unless the issue also happens in their own cores.
