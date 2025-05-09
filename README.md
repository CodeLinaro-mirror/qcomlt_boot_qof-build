# Open firmware for the RB3 Gen 2

This repository contains all the necessary pieces to build and boot TF-A,
OP-TEE, and U-Boot on the RB3 Gen 2.

## Current boot flow

TF-A, OP-TEE and U-Boot are provided as "drop-in" replacements for Qualcomms
trustzone and bootloader with the goal of minimising changes required in the
Linux kernel, particularly to avoid a different devicetree based on if the board
is using TF-A or QTEE.

## Building

This project uses a `just` for building, see the build recipes in the
[justfile](./justfile).

### Prerequisites

The following dependencies must be installed and available in your path:

- just
- cargo / rust
- [EDL tool](https://github.com/bkerler/edl) (to flash xbl and tz)
- git
- aarch64-linux-gnu-gcc and binutils
- U-Boot tools (mkimage) - *optional: see below*
- ... Other build tools for U-Boot/TF-A/OP-TEE
  - pyelftools (python3-pyelftoolsust)

#### Kernel

A Linux kernel fork with necessary patches for RB3 Gen 2 can be found at:
<https://git.codelinaro.org/caleb_connolly/kernel/-/commits/caleb/rb3gen2-tfa-optee/>.
This branch contains the minimal DTS changes to boot properly and bring up the
WPSS.

### Files

The following files must be provided and placed in the same directory as this
README:

- `prog_firehose_ddr.elf` loader for RB3 Gen 2 (from QCM6490_bootbinaries)
- `xbl.elf` with the weakened XBL_SEC which disables image authentication

### Build steps

First, clone everything with:

```sh
just clone
```

#### Provisioning

Boot your board into EDL mode, you can then ~~build and~~ flash the first stage
U-Boot by running:

```sh
just flash
```

If you have access to sig-tools, you can build and sign the first-stage U-Boot
with

```sh
just u-boot first
```

#### Build the rest

You can try everything at once with:

```sh
just build
```

This will compile each component and then build the final FIT image
`./rb3gen2-tfa.itb` containing everything.

##### Building each component manually

But you may prefer to go through step by step, in which case...

First let's build the second stage U-Boot:

```sh
just u-boot
```

Then TF-A

```sh
just tfa
```

OP-TEE OS

```sh
just optee
```

Then build the FIT image.

```sh
just build
```

Now, finally, you can boot everything up:

```sh
just boot
```

This /would/ be a simple `fastboot boot rb3gen2-tfa.itb`, but unfortunately that
isn't possible because the fastboot tool insists on wrapping anything that
*isn't* an Android boot image in the Android boot image header which breaks our
tooling in U-Boot (we're boting a FIT image, not an Android boot image!).

This is worked around by making U-Boot immediately boot whatever you upload to
it, so we effectively repurpose `fastboot stage` as a janky `fastboot boot`.

## Development

This repo is setup to work with vscode in "workspace mode". Open a new vscode
window, press F1 (or ctrl+shift+P) and search `Open workspace from file`, then
browse to the `bootup.code-workspace` file in this repository and open it.

Clangd support is included, although it depends on `bear` for TF-A since it
doesn't have a way to generate a `compile_commands.json` file by itself. You can
generate it as follows (note that this will fully rebuild TF-A):

```sh
just tfa-compdb
```

To set the workspace up so that clangd uses the correct `compile_command.json`
for each project you can run:

```sh
just clangd-config
```

Then restart clangd (F1 and search "clangd restart") and you should be good to
go.

Note that this step only needs to be done once!

### Iteration cycle

After making changes to any part of the boot chain, everything can be rebuilt
again with `just build`

Build and boot with:

```sh
just build and boot
```

Or if using CDBA for automated power cycling

```sh
just cdba_host=your-server cdba_board=rb3gen2 build and cdba
```

The `and` recipe does absolutely nothing, but it may help with human
comprehension :)
