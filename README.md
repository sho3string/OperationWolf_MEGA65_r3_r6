Operation Wolf for MEGA65
=========================

Taito's Operation Wolf (1987) on the MEGA65, using Jose Tejada's (jotego) jtrastan core
from [jtcores](https://github.com/jotego/jtcores/tree/master/cores/rastan) and the
[MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65) framework (develop branch).
This repository started as a copy of the Rastan port: the same jtrastan RTL runs
Rastan, Operation Wolf and Rainbow Islands. Here `CORE/verilog/jtrastan_header.v`
selects Operation Wolf with the C-chip and the light-gun offsets of the World sets.

Status: work in progress, not yet built with Vivado. In the Verilator simulation the
68000 boots and reports "C CHIP NOT RESPONSE" when the C-chip ROMs are placeholders,
so the real C-chip ROMs are needed for the next test.


ROMs
----

You need two MAME zips:

* `opwolf.zip`, set opwolf or opwolfa (World, rev 2). It must contain the C-chip
  EPROM `b20-18.73` (CRC 5987b4e9). Older opwolf.zip files from before MAME emulated
  the C-chip lack it.
* `cchip.zip` with the C-chip's uPD78C11 mask ROM `cchip_upd78c11.bin` (CRC 43021521).

The scripts find the chips by CRC32, so file names don't matter:

    python3 build_opwolf_roms.py opwolf.zip cchip.zip   # Python 3, any OS
    .\opwolf.ps1 opwolf.zip cchip.zip                    # Windows PowerShell 5.1 / PowerShell 7
    ./opwolf.sh opwolf.zip cchip.zip                     # Linux / macOS (perl)

All three write the same files to `arcade/opwolf`. Copy that folder to the root of the
SD card.

| File                     | Size   | Contents               | Loaded into |
|--------------------------|--------|------------------------|-------------|
| `opwolf_main.rom`        | 256 KB | 68000 program          | HyperRAM    |
| `opwolf_snd.rom`         | 64 KB  | Z80 program            | HyperRAM    |
| `opwolf_pcm.rom`         | 512 KB | ADPCM samples          | HyperRAM    |
| `opwolf_scr.rom`         | 512 KB | PC080SN tiles          | BRAM        |
| `opwolf_obj.rom`         | 512 KB | PC090OJ sprites        | BRAM        |
| `opwolf_cchip_mask.rom`  | 4 KB   | C-chip uPD78C11 mask   | BRAM        |
| `opwolf_cchip_eprom.rom` | 8 KB   | C-chip EPROM           | BRAM        |

Each file is the byte stream of the matching JTFRAME region; the first five are
byte-identical to the regions of the `.rom` file that `jtframe mra` makes for MiSTer.

To save the Options menu settings, also copy an empty settings file of `OPTM_SIZE`
(98) bytes to `/arcade/opwolf/opwolfcfg`:

    cd M2M/tools && ./make_config.sh opwolfcfg auto


Controls
--------

The light gun is emulated with JTFRAME's own modules, as on MiSTer: `jtframe_lightgun`
turns joystick or mouse movements into a screen position and `jtframe_crosshair` draws
the crosshair (it hides itself after a few seconds without movement).

| MEGA65                                   | Operation Wolf |
|------------------------------------------|----------------|
| 5 / 6                                    | Coin 1 / 2     |
| 1                                        | Start          |
| Joystick port 1 or cursor keys           | Aim            |
| Fire / Z / Space                         | Bullet         |
| 2nd button (POTX) / X / Return           | Grenade        |
| Caps Lock                                | Pause          |
| 9                                        | Service        |
| Help                                     | Options menu   |

With "Aim with: 1351 mouse port 1" in the Options menu, a Commodore 1351 mouse (or a
mouse in 1351 mode) in port 1 aims; its left button shoots and its right button throws a
grenade. The cursor keys still move the crosshair.

With "Aim with: Amiga mouse port 1", an Amiga (quadrature) mouse in port 1 aims. The core
decodes the mouse pulses on the four direction lines itself, with the same direction
tables as the MEGA65 core. The left button shoots and the right button (pin 9, POTX) throws a
grenade. The cursor keys still move the crosshair.

"Joystick aim" sets the crosshair speed for joystick and keys.

DIP switches in the Options menu: difficulty, ammo magazines at start, coinage (Taito
"World"), continue, discount when continuing, demo sounds, language, service mode.


Memory layout
-------------

* **HyperRAM**: the 68000 program, the Z80 program and the ADPCM samples. The Shell
  writes one file byte per 16-bit HyperRAM word, from 4k-word window 0x0200
  onwards (`C_HMAP_OPWOLF_*` in `globals.vhd`). `CORE/vhdl/hr_rom_cache.vhd`
  serves the four JTFRAME ROM buses (main, sound, ADPCM 0/1). Each bus has an
  8-line x 16-byte cache, and a miss reads one 16-word burst through an
  `avm_fifo` into the framework's `hr_core_*` port.
* **BRAM**: the tile and sprite ROMs, the C-chip ROMs, the scroll RAM, the object
  RAM, the palette RAM and the 68000 work RAM. On MiSTer the work RAM is in SDRAM.
  The QNICE Shell loads the graphics and C-chip ROMs through core devices 0x0100 to
  0x0103 (`mega65.vhd`). The two scroll layers share one BRAM port and take
  turns on alternate clocks.

The game logic needs about 290 BRAM36 blocks, which is the main risk on the
XC7A200T (365 blocks, plus what the framework uses). If implementation runs
out of BRAM, move the sprite ROM to HyperRAM as a fifth `hr_rom_cache` client.


The HyperRAM auto-load fix
--------------------------

On M2M develop (86de3aa) the Shell refused every `C_CRTROMTYPE_HYPERRAM` entry
of `C_CRTROMS_AUTO` with *"Illegal type or device id or 4k window or mode"*.
In `CRTROM_INIT`'s auto-load loop (`M2M/rom/crts-and-roms.asm`), the type
check compared `R2`, the pointer into `CRTROM_AUT_DEV`, instead of `R8`, the
entry type. The HyperRAM branch also fell through into the SDRAM/fatal path.
The manual-load loop was already right.

`M2M/rom/crtrom_test.asm` is a QNICE emulator testbed for it. It ends in FATAL
with the old code and lists all five records with the fix:

    cd CORE/m2m-rom && ./make_rom.sh
    cd ../../M2M/rom && ../QNICE/assembler/asm crtrom_test.asm
    ../QNICE/emulator/qnice -b 0x8000 ../QNICE/monitor/monitor.out crtrom_test.out < /dev/null

The develop branch also already contains the HyperRAM receive-timing pblock
fix (`a005873`, all four board XDCs).

While the ROMs load, the Shell shows a loading screen (core name, "ROM n of 5:
file name" and a progress bar). It is the loader from the Outrun port
(Outrun_MEGA65_r3_r6 commit `8cbd2d0`), in `crts-and-roms.asm` and `shell.asm`.


Building
--------

1. Build the QNICE tool chain once: `cd M2M/QNICE/tools && ./make-toolchain.sh`.
2. Open `CORE/CORE-R3.xpr` (or R4/R5/R6) in Vivado and generate the bitstream.
   The synthesis pre-hook `CORE/m2m-rom/synth_pre.tcl` builds the Shell ROM.
   It also copies the files that the Jotego modules load with `$readmem`
   (`microrom.mem`, `nanorom.mem`, `fir_192k_4k.hex`, ...) into the synthesis
   run directory.

The Verilog defines (`JTFRAME_*`) are in the `sources_1` fileset of the `.xpr`
files. The game type comes from `M65_HDR0..2` (default here: Operation Wolf, 0x0A 0x11 0xF4).

The Options menu is generated: edit `MENU` in `tools/gen_menu.py` and run
`python3 tools/gen_menu.py`. It rewrites `OPTM_ITEMS`/`OPTM_GROUPS` in
`config.vhd` and the `C_MENU_*` indices in `globals.vhd` together.


Simulation
----------

`sim/verilator` builds a Verilator model of `CORE/verilog/jtrastan_m65.v`. Its
C++ testbench serves the ROM buses from the files in `arcade/opwolf` and
writes frames as PPM images. The CPU and sound ROMs go through a model of the
HyperRAM cache, including its miss latency. The optional fifth argument is the
frame at which the testbench inserts a coin, presses start, aims and shoots.

    cd sim/verilator && ./build.sh
    cd run && ../obj_dir/Vjtrastan_m65 ../../../arcade/opwolf 700 25


Sources
-------

`CORE/jotego` holds the files of jtcores commit `c67a931` (2026-11-30) that
the jtrastan game needs, in jtcores' directory layout. jtcores' `jtframe` tool
generates `jtrastan_mmr.v`, `mem_ports.inc` and `fir_192k_4k.hex` on MiSTer.
They were generated with `jtframe mmr` / `jtframe mem` and copied here.
`CORE/verilog/jtrastan_header.v` replaces the header module that `jtframe mra`
generates. `CORE/verilog/jtrastan_m65.v` is the MEGA65 version of the
generated `jtrastan_game_sdram.v`.

Licenses: jtcores, JTFRAME, jt5205 and fx68k are GPL v3. IKAOPM (YM2151) and
IKA87AD (the C-chip's uPD78C11) are BSD 2-clause style; see the license files in
`CORE/jotego`.
