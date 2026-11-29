# Development: building and modifying the App

How to build, modify, test and install `lock_in+pid_harmonic` v2.3.33 (branch `master`). The internal
structure is explained in [Structure.md](Structure.md) and the registers in [FPGA.md](FPGA.md).

- [Source tree](#source-tree)
- [Software requirements](#software-requirements)
- [Building everything](#building-everything)
- [Makefiles and targets](#makefiles-and-targets)
- [C controller (`controllerhf.so`)](#c-controller-controllerhfso)
- [Tools of `c/` (`lock`, `osc`, streaming)](#tools-of-c-lock-osc-streaming)
- [FPGA (Vivado 2020.1)](#fpga-vivado-20201)
- [Web interface (`index.html`)](#web-interface-indexhtml)
- [Registers and `config_tool.py`](#registers-and-config_toolpy)
- [Simulations and tests (`test/`)](#simulations-and-tests-test)
- [Installing on the board](#installing-on-the-board)
- [Versioning and packages](#versioning-and-packages)

## Source tree

```
rp_lock-in_pid_h/
├── Makefile                 # all = App build + zip + tar into archive/
├── settings.sh              # environment for the C build (Vivado 2015.2 + Linaro)
├── _build_number            # BUILD_NUMBER=N (incremented by make clean_*), not versioned
├── README.md  CHANGELOG.md  CITATION.cff  LICENSE (GPL-3.0)
├── doc/                     # this documentation
├── archive/                 # built packages (*.zip, *.tar.gz), not versioned
├── resources/
│   ├── config_tool.py       # register table -> code generator (see below)
│   ├── doc_tool.py
│   ├── sync_transport.sh    # v2.3.34: md5 check / copy of the common <App>/data sources into the other lock-in repos
│   ├── remote_control/http_version/   # control_finn.py, example_usage.py (HTTP API client)
│   ├── remote_control/shh_version/    # SSH client (deprecated)
│   ├── streaming/           # TCP receiver for the streaming (server.c, read_bin.py)
│   ├── process_web_download/, rp_cmds/, code_helpers/ (muxer generator, sin/cos tables)
│   └── README.md            # streaming and remote control notes
└── lock_in+pid_harmonic/    # the App (this folder is what is installed on the board)
    ├── Makefile             # controller, c tools, FPGA, target/, zip, tar, upload
    ├── index.html           # web interface (HTML + JS in one file)
    ├── css/  js/            # styles, jquery.mousewheel, js.cookie
    ├── info/info.json       # name and version shown by the Ecosystem; icon.png
    ├── nginx.conf           # extra HTTP endpoints (Lua): /lock, /osc, /streaming, ..., /data (v2.3.34)
    ├── lua/data.lua         # v2.3.34: POST /lock_in+pid_harmonic/data (common to the lock-in Apps)
    ├── fpga.sh              # Ecosystem 2.0: loads fpga.bit.bin with fpgautil when the App starts
    ├── fpga.conf            # path of the .bit (Ecosystem 0.9x)
    ├── fpga.bit.bin, red_pitaya.bit, fpga.bit   # FPGA images (built)
    ├── controllerhf.so      # C controller (built, versioned)
    ├── src/                 # C controller sources
    │   ├── main.c / main.h  # parameter table, rp_set_params / rp_get_params / rp_get_signals
    │   ├── worker.c / .h    # scope worker thread, auto-set, measurements
    │   ├── fpga.c / fpga.h  # scope registers (0x40100000)
    │   ├── lock.c / .h, fpga_lock.c / .h   # lock registers (0x40600000)
    │   ├── calib.c, generate.c, fpga_awg.c, pid.c, fpga_pid.c   # from the original scope App
    │   ├── lua_data.c, lua_json.c / .h   # v2.3.34: rp_lua_data() of lua/data.lua (common to the lock-in Apps)
    │   └── Makefile
    ├── c/                   # tools run on the board: lock, osc, streaming, stream_tcp_osc_cmd
    │   ├── *.c, Makefile, lock.txt, osc.txt, load_bit.sh, stream_start.sh
    ├── py/                  # Python scripts run on the board (hugo.py, lock_from_registers.py, ...)
    ├── fpga/                # FPGA project (Vivado 2020.1, RedPitaya-FPGA structure)
    │   ├── Makefile  README.md  red_pitaya_vivado_Z10.tcl  synCheck.sh
    │   ├── rtl/rtl/         # common Red Pitaya RTL (classic/rp_scope_*.v modified by this App)
    │   ├── prj/v0.94/rtl/   # red_pitaya_top.sv, red_pitaya_ps.sv, lock.v, lock/*.v
    │   ├── prj/v0.94/{ip,sdc}, prj/barebones/ip, sdc/, brd/
    │   └── prj/v0.94/out/   # build products (not versioned)
    ├── doc/                 # design notes: lock_control.md, lock_capture.md (+ Doxygen setup)
    ├── test/                # simulations (xsim, node, native C)
    ├── upload_app.sh        # upload a package to a board through SSH
    └── target/              # staging folder for the packages (built, not versioned)
```

## Software requirements

| Tool | Version | Used for | Path on the development PC |
|---|---|---|---|
| Xilinx Vivado | **2020.1** | FPGA (synthesis, implementation, `bootgen`, xsim) | `/tools/Xilinx/Vivado/2020.1` (`VIVADO_SETTINGS`) |
| Xilinx Vivado (SDK) | 2015.2 | environment of the C build (`settings.sh`) | `/opt/Xilinx/Vivado/2015.2` |
| Linaro ARM toolchain | gcc-linaro-4.9-2015.02-3 (or 2014.11) `arm-linux-gnueabihf` | cross compiling the controller and the `c/` tools | `/opt/linaro/` |
| GNU make, zip, tar, sed | — | build and packaging | — |
| node.js | any recent (v22 used) | UI simulations in `test/` | — |
| gcc (PC) | — | `test/auto_set_c_sim` | — |
| Python 3 + numpy | — | `resources/config_tool.py`, remote control | — |

The Vivado 2015.2 installation is only needed because `settings.sh` sources it; the C code is compiled
with the Linaro toolchain (`CROSS_COMPILE=arm-linux-gnueabihf-`). Installation notes (kept from the README
of the 0.3.x series, tested on Ubuntu 16.04 at the time):

```bash
# development packages
sudo apt-get install make u-boot-tools curl xz-utils nano zip
# Linaro toolchain in /opt/linaro (settings.sh looks for 2015.02-3 or 2014.11)
TOOLCHAIN="http://releases.linaro.org/15.02/components/toolchain/binaries/arm-linux-gnueabihf/gcc-linaro-4.9-2015.02-3-x86_64_arm-linux-gnueabihf.tar.xz"
#TOOLCHAIN="http://releases.linaro.org/14.11/components/toolchain/binaries/arm-linux-gnueabihf/gcc-linaro-4.9-2014.11-x86_64_arm-linux-gnueabihf.tar.xz"
curl -O $TOOLCHAIN
sudo mkdir -p /opt/linaro && sudo chown $USER:$USER /opt/linaro
tar -xpf *linaro*.tar.xz -C /opt/linaro
# Vivado needs a gmake executable
sudo ln -s /usr/bin/make /usr/bin/gmake
# 32-bit libraries needed by old toolchains on 64-bit Ubuntu
sudo apt-get install libc6-dev-i386
```

Vivado 2015.2 (with the SDK) and Vivado 2020.1 are installed from the Xilinx installers. Only the C part
needs the 2015.2 environment; to build only user-space software Vivado is not needed if `settings.sh` is
adapted (it sources `/opt/Xilinx/Vivado/2015.2/settings64.sh`).

Load the C environment:

```bash
cd rp_lock-in_pid_h
source settings.sh          # sources /opt/Xilinx/Vivado/2015.2/settings64.sh, adds Linaro to PATH,
                            # exports TOOLCHAIN_PATH and CROSS_COMPILE=arm-linux-gnueabihf-
```

The FPGA Makefile loads Vivado 2020.1 by itself in a clean environment (`env -i`), so it does not matter
whether `settings.sh` was sourced: both environments never mix.

## Building everything

```bash
cd rp_lock-in_pid_h
source settings.sh
LANG=C make
```

This builds the controller, the `c/` tools and, if any FPGA source changed, the FPGA (about 30 min), then
`target/` and the packages `archive/lock_in+pid_harmonic-<version>-<build>-devbuild.{zip,tar.gz}`.

A typical rebuild after changing only C or the web page (as devAgent does, FPGA untouched):

```bash
source settings.sh
make -C lock_in+pid_harmonic clean_app && LANG=C make
```

`clean_app` and `clean_fpga` increment the build number in `_build_number`.

## Makefiles and targets

Root `Makefile`:

| Target | Action |
|---|---|
| `make` / `make all` | `make -C lock_in+pid_harmonic all zip tar` (packages in `archive/`) |
| `make clean` | `make -C lock_in+pid_harmonic clean` |
| `make upload` | `make -C lock_in+pid_harmonic upload` |

`lock_in+pid_harmonic/Makefile`:

| Target | Action |
|---|---|
| `all` | `controllerhf.so` + `c_tools` + `fpga` |
| `app` | `controllerhf.so` + `c_tools` |
| `controllerhf.so` | builds three variants of the controller: `controllerhf_dbg.so` (DEBUG on), `controllerhf_rld.so` (RELOAD dock) and `controllerhf.so` (the one packaged), editing `src/main.h` / `src/main.c` with `sed` between builds |
| `c_tools` | `make -C c all` (cross compiled `lock`, `osc`, `streaming`, `stream_tcp_osc_cmd`) |
| `fpga` | `red_pitaya.bit` (from `fpga/`), `fpga.bit` (copy) and `fpga.bit.bin` (bootgen) |
| `target/lock_in+pid_harmonic` | staging of the installable folder (also copies `upload_app.sh`, `resources/`, README, CHANGELOG; sets the version in `info.json` and `index.html`; removes `__pycache__`/`*.pyc`) |
| `zip`, `tar` | packages in `../archive/` (only the App entries of `target/`; `pkg_check` stops on anything else; `tar` also writes `<package>.md5`, the md5 of every file in it, 2.3.34-78) |
| `clean`, `clean_app`, `clean_fpga`, `clean_target` | clean all / C (`src`, `c`, `*.so`, target) / FPGA / target |
| `upload`, `upload_bit`, `upload_html`, `upload_py` | copy to the board by SSH (needs `RPIP`, on the command line or in `../_settings.env`, see below; `check_rpip` stops if it is empty). Since v2.3.15 they depend only on `target/` (`upload_html` sends the `index.html` of `target/`, with the version), make the file system writable with the `rw` script of the OS (`/opt/redpitaya/sbin/rw` with `PATH_REDPITAYA` exported on 2.0, `/boot/sbin/rw` on 0.9x), `upload` keeps `fpga.sh` at 755 and `upload_bit` also sends `fpga.bit.bin`. Never run by the build |

`lock_in+pid_harmonic/fpga/Makefile`: see [FPGA](#fpga-vivado-20201).

Settings file `_settings.env` (root, not versioned), read by both Makefiles:

```make
RPIP=rp-XXXXXX.local
RPOPTS=-l root -p 22
RPSCP=-P 22
```

## C controller (`controllerhf.so`)

- Sources in `lock_in+pid_harmonic/src/`, `src/Makefile`: `$(CROSS_COMPILE)gcc`, `-Wall -Werror -g -fPIC`,
  linked with `-shared -lm -lpthread`; `VERSION` and `REVISION` come from `info/info.json` and the build
  number through `CFLAGS`.
- Build: `make -C lock_in+pid_harmonic controllerhf.so` (with `settings.sh` loaded). The files
  `src/main_controllerhf.so_.c` and `src/main_controllerhf_rld.so_.c` are copies left by the Makefile.
- To install a new `.so` on a running board: copy it and **stop + start the App**
  (`/bazaar?stop=` then `/bazaar?start=lock_in+pid_harmonic`), so that nginx loads the new library.
- Debug output (`TRACE`) goes to the nginx log when built with `DEBUG` (`controllerhf_dbg.so`).

## Tools of `c/` (`lock`, `osc`, streaming)

| Tool | Source | Purpose |
|---|---|---|
| `lock` | `c/lock.c` | read/write the lock registers by name (`/lock_in+pid_harmonic/lock`) |
| `osc` | `c/osc.c` | read/write the scope registers by name, `dump` of both buffers (`/lock_in+pid_harmonic/osc`) |
| `streaming` | `c/streaming.c` | waits for `stream_cmd`, launches `stream_tcp_osc_cmd` (`/lock_in+pid_harmonic/streaming`, through `stream_start.sh`) |
| `stream_tcp_osc_cmd` | `c/stream_tcp_osc_cmd.c` | reads the scope buffers continuously and sends them over TCP: `stream_tcp_osc_cmd <host> <port> <send_min_len>` |

**From the development PC (cross compilation, since v2.3.10).** `c/Makefile` uses `$(CROSS_COMPILE)gcc`
with its own flags (`-g -std=gnu11 -fstack-protector-strong`, plus `-Wno-overflow` for `lock`/`osc`), the
same as the original binaries built on the board, independent of the `CFLAGS` of the App Makefile:

```bash
cd rp_lock-in_pid_h
source settings.sh                       # CROSS_COMPILE=arm-linux-gnueabihf-
make -C lock_in+pid_harmonic c_tools     # or: make -C lock_in+pid_harmonic/c all
make -C lock_in+pid_harmonic/c clean
```

`make all`, `make app` and the packages include `c_tools`, so the binaries in `target/` always match their
sources. Extra flags: `make -C lock_in+pid_harmonic/c EXTRA_CFLAGS=-Wall`.

**On the board (as before v2.3.10).** With `CROSS_COMPILE` empty the same Makefile uses the native `gcc`:

```bash
ssh root@rp-XXXXXX.local
export PATH_REDPITAYA=/opt/redpitaya; /opt/redpitaya/sbin/rw     # read-write file system (Ecosystem 2.0)
cd /opt/redpitaya/www/apps/lock_in+pid_harmonic/c
make clean && make all
```

The original binaries were built with gcc 5.4 on a 0.9x board. Whether RedPitaya_OS 2.04 still ships
`gcc` and `make` has **not been checked (a confirmar)**; cross compilation is the supported way.

## FPGA (Vivado 2020.1)

`lock_in+pid_harmonic/fpga/` follows the structure of
[RedPitaya-FPGA](https://github.com/RedPitaya/RedPitaya-FPGA) (project `v0.94`, model `Z10`), with the
`lock` module of the App. Details: `fpga/README.md`.

```bash
cd rp_lock-in_pid_h/lock_in+pid_harmonic/fpga
make            # prj/v0.94/out/red_pitaya.bit + prj/v0.94/out/fpga.bit.bin (bootgen)
make bit        # only the bitstream
make bin        # only fpga.bit.bin from an existing red_pitaya.bit
make project    # create prj/v0.94/build/redpitaya.xpr and open it in the Vivado GUI (no synthesis)
make clean      # remove the build products of PRJ
make help
```

Variables: `VIVADO_SETTINGS` (default `/tools/Xilinx/Vivado/2020.1/settings64.sh`), `PRJ` (`v0.94`),
`MODEL` (`Z10`), `DEFINES`. Any change in `rtl/`, `prj/v0.94/{rtl,ip,sdc}`, `sdc/`, `brd/` or the tcl
rebuilds the bitstream. After a build `synCheck.sh` writes a report (timing, critical warnings) to
`prj/v0.94/out/`; the log is `prj/v0.94/out/vivado.log`.

From the App folder, `make fpga` builds through this Makefile and copies `red_pitaya.bit`, `fpga.bit` and
`fpga.bit.bin` to the App. On Ecosystem 2.0 only `fpga.bit.bin` is used (by `fpga.sh`).

Where to change things:

| What | File |
|---|---|
| Lock module (registers, muxers, lock-in, outputs) | `prj/v0.94/rtl/lock.v` (bus decoder generated by `config_tool.py`) |
| Submodules (PID, filters, generator, ramp, lock control) | `prj/v0.94/rtl/lock/*.v`; tables of the generator `lock/data_*_ss.dat` (`resources/code_helpers/gen_sin_cos.py`) |
| Connections to ADC/DAC/scope/PWM/DIO | `prj/v0.94/rtl/red_pitaya_top.sv` |
| Scope (decimation, `osc_ctrl_i`, bus read) | `rtl/rtl/classic/rp_scope_com.v`, `rp_scope_cfg.v`, `rp_decim.v` |
| Constraints | `sdc/red_pitaya.xdc`, `prj/v0.94/sdc/` |

Known: timing does not fully close; the App works. The timing of the v2.3.23 image (new `lock_ctrl.v`) is not in the
CHANGELOG (**a confirmar**). v2.3.20: WNS −0.888 ns, TNS −217.4 ns (762 endpoints; the
references reach the lock-in 1 clock later than the outputs, so that the phase through the DAC is the one of v2.3.18).
v2.3.19: WNS −1.099 ns, TNS −207.5 ns (774 endpoints) after
adding pipeline registers to the lock-in, PIDs, generator and outputs ([`lock_latency.md`](../lock_in+pid_harmonic/doc/lock_latency.md));
v2.3.17: WNS −8.954 ns, TNS −9565 ns (v2.3.15: −10.035 / −8637), the worst paths were the long combinational paths of
the loop (PID → scope muxes, outputs). If you add logic between two registers of the loop, keep it short (8 ns) or
add a register and document its latency; the bus read of the lock module meets timing (+1.892 ns) with the 2-cycle multicycle constraint
of `prj/v0.94/sdc/red_pitaya.xdc` l. 82-83 (CHANGELOG v2.3.17, `devAgent.md`). If you add a register to the read
mux of `lock.v`, keep it a register of `adc_clk` held during `sys_ren` (as the `*_rd` copies), or the multicycle
constraint is no longer valid ([FPGA.md](FPGA.md#lock-module-0x40600000)). Simulations of `lock_ctrl.v` and of
the bus reads: see [test/](#simulations-and-tests-test).

## Web interface (`index.html`)

- Everything (HTML, CSS overrides, JavaScript) is in `index.html`; it uses jQuery, Bootstrap and Flot from
  the Ecosystem (`../assets/`) and `js/jquery.mousewheel.js`, `js/js.cookie.min.js` of the App.
- The version shown in the title is set when packaging (`var app_version = 'VERSION'` is replaced in
  `target/`): test with the file from `target/`, not from the source folder.
- To try a change on the board without rebuilding the rest, copy `index.html` (and `js/`, `css/`) to
  `/opt/redpitaya/www/apps/lock_in+pid_harmonic/` (`upload_app.sh -w <host>` does it) and reload the page;
  `nginx.conf` serves `index.html` with `Cache-Control: no-cache`.
- Syntax check: extract the scripts and run `node --check` (as devAgent does), and run the node
  simulations of `test/`, which load the functions of `index.html`.
- Blocks marked with comments like `[LOCK CAPTURE BEGIN]` / `[TRIG FROM GRAPH BEGIN]` are used by the
  simulations; keep the markers. Those of v2.3.31: `[RAMP CALC]` (l. 3512-3738) and `[RAMP UI]` (l. 3740-4050), the
  Ramp Controller; `[RESET ZOOM]` (l. 3400-3510, with the whole / half cycle); `[FORCEX]` (l. 326-459; extended in v2.3.32:
  retried POSTs, check of the window sent; see [Structure.md](Structure.md#time-window-of-the-plot-and-force-x)).
- The comments of the code ported from `lock_in+pid_plus` 2.2.0 are marked `v2.3.31 (plus 2.2.0-rcN)`; the same port
  went to `lock_in+pid` 2.2.16, `lock_in+pid_harmonic_hf` 2.3.21, `lock_in+pid_harmonic2` 2.4.14 and
  `lock_in+pid_square` 2.0.10 (`devAgent.md`, 2026-11-13). The localStorage key of the tab is
  `'lockin_ramp_tab_' + app_id`, so the same code serves every App. The Force X fix of v2.3.32 (from `lock_in+pid_plus`
  2.2.1, two rounds) is marked `v2.3.32 (plus 2.2.1)` (35 occurrences); the same port went to `lock_in+pid` 2.2.16,
  `lock_in+pid_harmonic_hf` 2.3.22, `lock_in+pid_harmonic2` 2.4.15 and `lock_in+pid_square` 2.0.11 (`devAgent.md`,
  2026-11-13 18:45 and 23:05).
- v2.3.33 (port of `lock_in+pid` 2.2.17): `src/calib.c` / `src/calib.h` are the same files as in `lock_in+pid` (md5
  `797d4a32…` / `045a9bde…`; keep them identical); `src/sig_scale.h` (display scale of the signals, header only) and the
  `[CALIB DISPLAY]` block of `index.html` (l. 3468-3596) hold the same rules and must change together (checked by
  `calib_display_sim.js`, 800 cases); their selector tables are those of this App (scope 0 … 24 with out1 / out2, PID
  inputs 0 … 15, outputs 0 … 15, lock-in input 0 … 7). Comments marked `v2.3.33`; some keep `v2.2.17` / `build 35` /
  `build 36` of lock_in+pid.

## Registers and `config_tool.py`

`resources/config_tool.py` keeps the list of the lock registers (name, width, sign, reset value,
description, UI widget) and of the scope registers, and regenerates the code between "dock" markers:

| Output | Docks |
|---|---|
| `fpga/prj/v0.94/rtl/lock.v` | `[WIREREG DOCK]`, `[FPGA MEMORY DOCK]` |
| `src/fpga_lock.h`, `src/lock.c`, `src/main.c`, `src/main.h` | register struct, `[FPGAUPDATE DOCK]`, `[MAINDEFH DOCK]`, parameter table |
| `index.html` | fields and selectors |
| `c/lock.c`, `c/osc.c`, `c/lock.txt`, `c/osc.txt` | `[LOCKREGS DOCK]`, `[OSCREGS DOCK]`, CSV files |
| `py/hugo.py` | register tables |

Usage (from inside `rp_lock-in_pid_h/`): `python3 resources/config_tool.py` (verilog, main, html, py), or
with arguments `verilog|fpga`, `main`, `html`, `py`, `rp_c`, `all`, `clean`. Each run moves the modified
files to `name_YYYYMMDD_HHmmss.ext` backups. Hand-written blocks inside a dock (e.g. the `c_block` of
`lock_control` in `[FPGAUPDATE DOCK]`) are kept in the table of the tool; review the diff after running it.
Updated for the v0.94 tree in v2.3.13; v2.3.15: `index=` of each register (for `TrgUnlock`, index 37 of the
scope) and the ranges of `lock.txt`/`osc.txt`; v2.3.17: the generated read mux of `lock.v` uses the `*_rd` copies
and loads `sys_rdata` only on reads. **The `html` output is out of date** (its `input_buttons` list is the one of
v2.3.13): `index.html` has been edited by hand since v2.3.15, do not regenerate it (`devAgent.md`, 2026-10-09 12:14).

After adding or changing a register: run the tool, rebuild FPGA + controller + tools, and update
[FPGA.md](FPGA.md).

## Simulations and tests (`test/`)

| Test | Command | What it checks |
|---|---|---|
| `lock_ctrl_tb.v` | `test/lock_ctrl_sim.sh [work_dir]` (Vivado 2020.1 xsim) | the lock state machine `lock_ctrl.v`; prints `TB RESULT: PASS` |
| `lock_ctrl_ui_sim.js` | `node test/lock_ctrl_ui_sim.js` | UI ↔ controller ↔ FPGA model of the lock control (v2.3.13) |
| `lock_capture_ui_sim.js` | `node test/lock_capture_ui_sim.js` | Capture Lock, Fire on click, restore, AUTO (v2.3.14) |
| `trig_from_graph_sim.js` | `node test/trig_from_graph_sim.js` | click → time conversion of *Choose from graph* (v2.3.12) |
| `trig_input_units_sim.js` | `node test/trig_input_units_sim.js [--old]` | Time / Level trigger fields with units, empty fields not sent as 0 (v2.3.16); case 10 (v2.3.31): *Ramp period* typed as `10 ms` key by key + Enter in triangle and sawtooth, clamp, not valid, wheel (43 checks) |
| `lock_bus_read_tb.sv` | `test/lock_bus_read_sim.sh [work_dir [lock.v]]` (Vivado 2020.1 xsim) | bus reads of `lock.v` through `sys_bus_cdc` with asynchronous clocks: `sys_rdata` stable when the PS takes it (v2.3.17); prints `TB RESULT: PASS` |
| `config_load_window_sim.js` | `node test/config_load_window_sim.js [--old]` | Config → load of the time window: conversion, and the real chunked send of `index.html` against a model of `rp_set_params()` (forceX handshake) plus a GET poll (v2.3.17) |
| `last_config_sim.js` | `node test/last_config_sim.js [index.html]` | "Load last config on init" (default checked, localStorage), restore of the last config / defaults on init, hold of the last config, Load last config / Reset to defaults, Restart and recoveries restore the tab state, Lock Control below Outputs (v2.3.27, 35 checks) |
| `config_load_block_sim.js` | `node test/config_load_block_sim.js [index.html]` | the option "Don't turn on PIDs and Ramp on config loading": unchecked by default, Config → load and Restart restore ramp / Scan enable / PIDs as saved, checked keeps them off, lock requests always 0 (v2.3.26, 10 checks) |
| `calib_test.c` | `gcc -Wall -Werror -Isrc -o /tmp/calib_test test/calib_test.c src/calib.c src/fpga.c -lm && /tmp/calib_test [dir]` | the calibration reader of `src/calib.c` (v2.3.33, same test as lock_in+pid 2.2.17) on EEPROM images built from real dumps (Gen2 Pro v2.0 format 6, RP2 format 1) and on garbage / corrupt images: full scales, offsets (LV / HV, sign), DAC full scale from `hw_rev`, factory zone and nominal fall-backs, and the scope volts equal to the official formula (38 checks) |
| `calib_display_sim.js` | `node test/calib_display_sim.js [index.html]` (needs `gcc`) | the `[CALIB DISPLAY]` block of the page (v2.3.33): scales of in1 / in2, in1-in2, lock-in displays (by the *Lock-in input*), ctrl_A / ctrl_B, out1 / out2 and the nominal signals with no calibration, Gen1 (RP2) and Gen2 values, HV, mixed ranges, probe, routing of Out1 / Out2 and PID inputs; 800 random cases compared with `src/sig_scale.h` (`test/sig_scale_dump.c` compiled with gcc); unit parsers; the real label functions (ramp, PID set point, level trigger) with Raw Mode on / off; units rule; static checks of the C (Raw Measure without offset, `calib_*` params, `PARAMS_NUM` 225) (49 checks; v2.3.33, 2nd commit: the one-line switch of the PID inputs in1 / in2 / in1-in2, page = C in both positions) |
| `disp_labels_sim.js` | `node test/disp_labels_sim.js [index.html]` | titles of the lock-in displays (X, Y, R, ϕ, F1 … F3) with Raw Mode on / off / on / off through the real `display_update()` (v2.3.33, bug 10 of lock_in+pid 2.2.17-36: they stayed `X [int]` after Raw Mode off; v2.3.32 fails 4 of 7); bug 11 (v2.3.33, 2nd commit, checks 11.1-11.3): the real `format_oom()` through the real `display_update()`, the case of the board (in2 HV, 97 counts) and a sweep of 331 integers × 2 signs × 12 scales: no exponential notation (10 checks; the page before fails 3) |
| `lock_latency_tb.sv` | `test/lock_latency_sim.sh [work_dir [old_ref]]` (Vivado 2020.1 xsim) | `lock.v` of the working tree side by side with the one of a commit (default v2.3.18): every signal is the old one delayed by the latency of [`lock_latency.md`](../lock_in+pid_harmonic/doc/lock_latency.md), bit by bit (v2.3.19); prints `TB RESULT: PASS` |
| `auto_set_c_sim/` | `test/auto_set_c_sim/run.sh [src dir]` | the real C controller compiled for the PC with fake `/dev/mem` (`fake_hw.h`, `harness.c`): AUTO after a capture, forceX; since v2.3.23 also a model of the circular scope buffer and of the lock pulse (slow windows, Capture Lock with history, time trigger after a stopped ramp); since v2.3.26 section 10: Auto waits for the trigger, forced after its time limit (`SIM_AUTO=1` runs only it); since v2.3.29 section 11: Raw Mode trigger level (threshold registers, AUTO in Raw Mode; since v2.3.30 also the AUTO level at the middle with a calibration offset and a normalized full scale other than 1 V, volts and Raw, and half counts; since v2.3.33 `calib.c` reads an EEPROM image with the old defaults, 0.6543 V and correction +585, written by `sim_eeprom_make()` through `fake_fopen()`, and 11.17-11.22: Measure in Raw Mode without the calibration offset, scale of the signal of each scope channel (`src/sig_scale.h`), the `calib_*` params) |
| `minor_ui_sim.js` | `node test/minor_ui_sim.js [index.html]` | wheel → τ/f text, X+ up to 68.72 s, labels (v2.3.18) |
| `ramp_mod_period_tb.v` | `test/ramp_mod_period_sim.sh [work_dir]` (Vivado 2020.1 xsim) | periods of the ramp floor/ceil triggers and of the harmonic modulation trigger on the RTL, the formulas used by Reset zoom (v2.3.21); prints `TB RESULT: PASS` |
| `reset_zoom_sim.js` | `node test/reset_zoom_sim.js [index.html] [--old]` | the real `resetZoom()` against a model of the time range code of `src/main.c` (v2.3.21; 0.98 × T and trace clearing since v2.3.23); since v2.3.31 cases C1-C15: whole period / rising half alternation with Scan floor and a triangle, Dec, break of the cycle by hand / window / ramp / trigger, sawtooth, Scan ceil, Source, slow scan, Lock osc. screen, handlers that call the break (55 checks) |
| `plot_wheel_sim.js` | `node test/plot_wheel_sim.js [index.html]` | mouse wheel on the plot: no key / SHIFT / ALT, limits, debounce, Capture Lock (v2.3.22) |
| `osc_presets_sim.js` | `node test/osc_presets_sim.js [index.html]` | the OscA\|OscB presets, the `usr` dialog and the Ext Trig → Trigger panel rule (v2.3.24) |
| `lock_quick_trig_sim.js` | `node test/lock_quick_trig_sim.js [index.html]` | the quick trigger buttons time / level / time+level of Lock Control: type set, pending click without POST, one click on the graph → values + one Trigger Lock (Capture Lock), cancel, ARMED / LOCKED, POST in flight (also LOCKED + POST in flight: release then request), message without layout shift, buttons in one centered flex row; uses the harness of `lock_capture_ui_sim.js` (v2.3.28, 57 checks) |
| `raw_trigger_sim.js` | `node test/raw_trigger_sim.js [index.html]` | the scope trigger level in Raw Mode (ADC counts): `[RAW TRIGGER]` block, Level field, Raw Mode button, Config → load, code checks of the page and of `src/` (v2.3.29, 45 checks; v2.3.30: half counts rounded as the controller and AUTO code checks, 53 checks; v2.3.33: volts of the Level field rounded with `trigLevelDecimals()`, 58 checks) |
| `ramp_ui_sim.js` | `node test/ramp_ui_sim.js [index.html]` | the `[RAMP CALC]` / `[RAMP UI]` blocks of the page (v2.3.31, 73 checks): cycle model of `gen_ramp.v` (period and value after the scan floor, triangle / sawtooth, both directions; the triangle rises after the floor in both directions), f → step (nearest frequency, float32 steps, limits), amplitude / offset round trip and clamps, parsers, wheel targets (1/10/100/1000 Hz, minimum move), zoom → limits (rising half of the triangle), UI flows (tabs, no drift on amplitude changes, sawtooth, Lock osc. screen on / zoom / follow / slow scan / capture / off / Single), *Ramp period* in s / ms, clamp, "-0 mV", half window, no tooltips, box of the tabs, tolerance $10^{-4}$ of the window. Reads the localStorage key from the page |
| `lua_data_test.py` | `python3 -I test/lua_data_test.py` (needs `gcc`, `requests`, `numpy`) | v2.3.34, POST `<App>/data`: host build of `src/lua_data.c` + `lua_json.c` + `test/lua_api_mock.c` reached with ctypes as `lua/data.lua` does (no LuaJIT on the PC): `dlopen(RTLD_NOLOAD)` (NULL before / after the load, same instance through a symlink), answers of `rp_lua_data()` (probe, cJSON numbers, strings, broken bodies, a 6 kB Config load in one body, more than `PARAMS_NUM` params), `control_finn.py` against a local server (100 calls, 0 `POST /data`; 404 / 405 → `/data`; the `control_finn.py` of 2.3.33 (commit `2d8fac0`) → `/data`; App not loaded / another App), static checks of `data.lua` / `nginx.conf` / Makefiles, App id from the URI, the same sources built for another App, only `rp_lua_data` exported, frozen FFI contract equal to 3.0.0; 2.3.34-78: the App loaded / unloaded by `test/rp_module_mock.c` (`rp_module_ctx` with the layouts of 2.00-35 and 2025.2), section G: running App only (a mapped, not running copy is never called; `app.id` `main_menu` with a resident foreign `.so`; another instance refused; failed start; no `rp_module_ctx` → 404; header layout vs `study_refs` and the `.dynsym` of the board nginx) (47 checks) |
| `lua_data_page_sim.js` | `node test/lua_data_page_sim.js [index.html] [--old]` | v2.3.34: the real `[LUA DATA]` block, `probeApp()` and `postParamsChunks()` against an nginx model: everything through `<App>/data` (100 sends, 0 `POST /data`), 404 / 405 → `/data` and kept until the next `probeApp()`, retry of a timed-out chunk on `<App>/data` without `xmin` / `xmax`, 500 = failure, probe answers (another App, none, none in time, first Lua request of 3.5 s), static checks (only POSTs of the page). 26 checks; the page of 2.3.33 (`--old`) fails 22 |
| `forcex_race_sim.js` | `node test/forcex_race_sim.js [index.html] [--old]` | the `[FORCEX]` block (v2.3.31, v2.3.32; from `lock_in+pid_plus` 2.2.0-rc4 / 2.2.1): harness of `lock_capture_ui_sim.js` with the real `sendParams()` / `doGetData()` / `loadParams()` / `resetZoom()` / `postParamsChunks()` and a model of the time range code of `src/main.c` (since v2.3.32 it follows `main.c`: `forcex_state`, ratio 0.03, `FORCEX_STALE_MS` 1500 ms, `GUI_XMIN` / `GUI_XMAX` compared as float32, POST without a window; GET answers carry the server params of when they started). Cases 1-4 (v2.3.31): 2nd Reset zoom at 25 moments of the polling, wheel zoom from t = 0 at 25 moments, forceX of another client, forceX of the POST answer. Case 5 (v2.3.32): the POST of the 1st click times out (nginx hung 2.5 s) and is retried, the 2nd click comes during the wait, 12 runs (timed-out POST lost / served at the end of the hang / plus a GET in the new units), the retry goes without `xmin` / `xmax`, kp changed during the wait, also back to the old value. Case 6 (v2.3.32, 2nd round): the POST is served at once and only its answer is lost (hook `__serve = true` of the board test), from s and from µs, 2nd click at 100 / 350 / 1000 / 1900 ms with 1 lost answer and at 2300 / 3000 ms with 2, plus 2 runs not served (16 runs); no units on the other side of ms, at most 12 POSTs per run. Case 7: a zoom 100× smaller right after a forceX, ignored by the server and sent again after `forcex_hold_ms`. **19 checks**, 19/19; `--old` on the first round of v2.3.32 fails 6b, 6c and 7b (with the sim of the first round, `--old` on v2.3.31 failed 5c and 5e) |
| `trig_level_test.c` | `gcc -Wall -Werror -Isrc -o /tmp/trig_level_test test/trig_level_test.c src/fpga.c -lm && /tmp/trig_level_test` | `osc_fpga_cnv_cnt_to_trig_v()` is the inverse of `osc_fpga_cnv_v_to_cnt()` for every 14-bit level (real `src/fpga.c`, v2.3.29); levels with a fraction rounded as the page, Math.round (v2.3.30) |

Run them from `lock_in+pid_harmonic/`. All exit with code 1 on failure. `--old` runs a check against the code of
the previous version (it must fail). `lock_ctrl_tb.v` covers 32-bit time triggers ≥ $2^{31}$ since v2.3.15 (cases
14-15). Results of v2.3.17 (`devAgent.md`, `build_logs/rp_lock-in_pid_h_20261009_2124_v2317c_sim.txt`):
`lock_ctrl_sim` 35/35, `lock_bus_read_sim` PASS (0 unstable reads of 4000), `lock_ctrl_ui_sim` 28/28,
`lock_capture_ui_sim` 63/63, `trig_input_units_sim` 38/38, `trig_from_graph_sim` 0 failures,
`config_load_window_sim` 21/21; `auto_set_c_sim` 14/14 (v2.3.15). Counts reported in the CHANGELOG for later
versions: `lock_ctrl_sim` 45/45, `auto_set_c_sim` 44/44, `lock_capture_ui_sim` 79/79, `reset_zoom_sim` 29/29 (v2.3.23);
`plot_wheel_sim` 59 checks (v2.3.22); `ramp_mod_period_sim` 10 checks (v2.3.21); `minor_ui_sim` 7 checks (v2.3.18);
`osc_presets_sim` 37 checks (v2.3.24). Full run on v2.3.31 (CHANGELOG, `devAgent.md` 2026-11-13 14:40): all **15** node
sims pass (`ramp_ui_sim` 73/73, `forcex_race_sim` 7/7, `reset_zoom_sim` 55/55, `trig_input_units_sim` 43/43,
`minor_ui_sim` 7/7, `config_load_window_sim` 21/21, `lock_capture_ui_sim` 79, `lock_ctrl_ui_sim` 28, `osc_presets_sim`
38, `plot_wheel_sim` 59, `raw_trigger_sim` 53, `lock_quick_trig_sim` 57, `last_config_sim` 35, `config_load_block_sim`
10, `trig_from_graph_sim` 0 failures); `auto_set_c_sim` 64/64; `trig_level_test` ALL PASS; `ramp_mod_period_sim.sh`
PASS. `config_load_window_sim`, `lock_capture_ui_sim`, `lock_ctrl_ui_sim` and `osc_presets_sim` take the `[FORCEX]`
block (they use the real `sendParams()`). v2.3.32 (CHANGELOG, `devAgent.md` 2026-11-13 18:45 and 23:05):
`forcex_race_sim` **19/19** (cases 5-7 new); the other node sims pass (source and target `index.html`); `node --check`
OK. The C and RTL tests were not run again (no C nor FPGA change). Board test of v2.3.32: PASS
(`reportes/lock-in_pid_h/2026-11-13_2312_forcex_retry2.md`, Apps folder; see
[Structure.md](Structure.md#a-post-retried-after-a-timeout-and-a-window-that-the-server-does-not-take-v2332)).
v2.3.33 (CHANGELOG, `devAgent.md` 2026-11-26): all **17** node sims pass (`calib_display_sim` 46/46, `disp_labels_sim`
7/7, `raw_trigger_sim` 58/58, the other 14 as in v2.3.32; `trig_from_graph_sim` NEW 0 failed, OLD 3 failed is the
old reference); `calib_test` 38/38, `trig_level_test` ALL PASS, `auto_set_c_sim` 70 OK / 0 FAIL; `node --check` OK.
Not tested on a board yet (guide: `reportes/lock-in_pid_h/2026-11-26_v2333_guia_prueba_calib.md`, Apps folder).

The Python client `control_finn.py` was tested by devAgent against a fake HTTP server of the board (Lua argument
order, `c/lock`/`c/osc`, 2.0 scope with trigger lock, a model of the C worker, `/data` that only answers a body
sent with the headers). Those scripts are not in the repository (devAgent scratchpad); the board tests are in
`reportes/lock-in_pid_h.md`.

On the board the reference test is the LOCK MODE procedure of `test_files/lock_test.md` (Apps root),
with `dummy_simulator` on a second board; reports in `reportes/lock-in_pid_h_lock_test/`.

## Installing on the board

From a package (`archive/*.tar.gz` or `.zip`, or a GitHub release):

```bash
tar -xzf lock_in+pid_harmonic-2.3.34-<build>-devbuild.tar.gz
./upload_app.sh rp-XXXXXX.local          # -p <ssh port>; -w uploads only index.html, js, css
ssh root@rp-XXXXXX.local systemctl restart redpitaya_nginx   # v2.3.34: nginx reads the new location <App>/data
```

**v2.3.34: restart nginx after installing** (or after changing `nginx.conf` / `lua/data.lua`): nginx reads the
`nginx.conf` of the Apps only when it starts. Until then `/lock_in+pid_harmonic/data` answers 404 and the page and
`control_finn.py` use `POST /data` (they work, but every POST leaves a connection open, as before). The console of the
page says so (`appDataPost: ... answered 404 ...`). Restarting nginx unloads the App: open the page again.

`upload_app.sh` installs an SSH key if needed, makes the file system writable (`/boot/sbin/rw`), replaces
`/opt/redpitaya/www/apps/lock_in+pid_harmonic/` and copies the App. By hand: copy the folder
`lock_in+pid_harmonic/` of the package (not the source folder) to `/opt/redpitaya/www/apps/` with the
file system in read-write mode, keeping `fpga.sh` executable (755).

After installing: open the App page, or stop + start it (`/bazaar?stop=`, `/bazaar?start=lock_in+pid_harmonic`)
if an older version was running. If `nginx.conf` changed, restart nginx
(`systemctl restart redpitaya_nginx`). On Ecosystem 2.0 `reload_fpga` is not supported: restarting the App
reloads the FPGA.

Notes for Ecosystem 2.0 (`testAgent.md`):

- In a non-interactive SSH, `rw` needs `PATH_REDPITAYA`: `export PATH_REDPITAYA=/opt/redpitaya; /opt/redpitaya/sbin/rw`.
  The `upload*` targets of the Makefile do so since v2.3.15, and `upload_app.sh` since v2.3.18 (l. 117-119:
  `/opt/redpitaya/sbin/rw` on Ecosystem 2.0, `/boot/sbin/rw` on 0.9x).
- Each `POST /data` (page, `curl`, `control_finn.py`) leaves an open connection in the nginx of the board; after
  long test sessions restart it with `systemctl restart redpitaya_nginx` (then start the App again)
  ([Remote.md](Remote.md#known-issue-of-the-ecosystem-post-data-leaves-connections-open)).
- Close any browser tab with the main menu of the board before testing: it can relaunch the main menu and
  unload the App.

## Versioning and packages

- Version: `lock_in+pid_harmonic/info/info.json` (`"version": "2.3.33-BUILD_NUMBER"`), `CHANGELOG.md`, `README.md`
  ("Current version"). Since v2.3.19 the build writes the version of `info.json` in `<title>` and in the page title
  of `target/…/index.html` (Makefile l. 101-102); the title in the source `index.html` (`Harmonic lock-in+PID (v2.3.33)`,
  l. 19 and the `page-title`) does not matter. Build number: `_build_number`.
  Revision: `REVISION` (default `devbuild`).
- Package name: `lock_in+pid_harmonic-<VER>-<BUILD_NUMBER>-<REVISION>.{zip,tar.gz}` in `archive/`.
- Branches: since 2026-10-15 `master` is the 2.3.x line (FPGA Vivado 2020.1, Ecosystem 2.0); the 0.3.x series
  (FPGA Vivado 2015.2, 0.9x / 1.0 ecosystems) stays in the tags `v0.3` .. `v0.3.11`. Tags `v2.3.11` .. `v2.3.32`.
  `devel2.0` is left as it was (up to its last commit) and is no longer used.
- Package of v2.3.33: `archive/lock_in+pid_harmonic-2.3.33-75-devbuild.{zip,tar.gz}` (tar.gz md5 `d0b42ff9…`, zip
  `a035f9e4…`; `controllerhf.so` `375dc822…`), with the same `fpga.bit.bin` (`d19dbce3…`) and `red_pitaya.bit`
  (`dedb1349…`) as v2.3.23 … v2.3.32: the C controller and the web page changed.
- Package of v2.3.32: `archive/lock_in+pid_harmonic-2.3.32-74-devbuild.{zip,tar.gz}` (tar.gz md5 `9c5d67e4…`, the build of
  the second round; v2.3.31: `-2.3.31-73-devbuild`), with the same `fpga.bit.bin` (`d19dbce3…`) as v2.3.23 … v2.3.31:
  only the web page (and the rebuilt `controllerhf.so`, same sources) changed.
