
sigtools := "sig-tools/config"
mbn_sign := "sig-tools/target/release/mbn-sign"
JOBS := `nproc`
mkimage := "u-boot/.output/tools/mkimage"
cdba_host := "lion.cdba"
cdba_board := "rb3gen2"
fit := "rb3gen2-tfa"
just := just_executable()

# Default to .env file for cross-compiling
set dotenv-filename := ".env.x86_64"
set dotenv-required := true
set dotenv-load := true

[private]
_ensure file pretty extra="":
	@if ! [ -e "{{file}}" ]; then \
		echo "{{pretty}} {{file}} missing! {{extra}}"; \
		exit 1; \
	fi

_clone repo target args="":
	@if ! [ -d {{target}} ]; then \
		git clone {{repo}} {{target}} {{args}}; \
	fi

[group('utils')]
clone: \
	(_clone "https://git.codelinaro.org/linaro/qcomlt/boot/tfa.git" "tfa" "-b caleb/bringup") \
	(_clone "https://git.codelinaro.org/linaro/qcomlt/boot/optee_os" "optee_os" "-b caleb/bringup") \
	(_clone "https://github.com/coreboot/qc_blobs" "qc_blobs") \
	(_clone "https://git.codelinaro.org/linaro/qcomlt/u-boot.git" "u-boot" "-b casey/tfa")

pull:
	git pull --rebase --autostash
	git -C tfa pull --rebase --autostash
	git -C optee_os pull --rebase --autostash
	git -C u-boot pull --rebase --autostash

[group('utils')]
sig-tools: (_clone "https://git.codelinaro.org/linaro/qcomlt/boot/sig-tools-temp" "sig-tools" "-b caleb/tf-a")
	#!/bin/bash -e
	if [ -f "{{mbn_sign}}" ]; then
		echo "sig-tools already built"
		exit 0
	fi
	cd sig-tools && cargo build --release

[private]
prep:
	@mkdir -p build
	touch build/u-boot.config

# CROSS_COMPILE is set from .env
_tfa prefix="": (_ensure "./libqtisec.a" "qtiseclib" "The qc_blobs version is out of date! This must be obtained manually")
	#!/bin/sh -x
	# TF-A build system is broken and doesn't do incremental builds properly so be safe
	rm -rf tfa/build
	{{prefix}} make -C tfa -j{{JOBS}} CROSS_COMPILE=$CROSS_COMPILE PLAT=sc7280 \
		QTISECLIB_PATH=$PWD/libqtisec.a ENABLE_BACKTRACE=1 \
		LOG_LEVEL=0 QTI_RUNTIME_UART=1 QTI_XPU_BYPASS=1 QTI_BL31_IN_PIMEM=1 DEBUG=1 SPD=opteed
	# QTI_XPU_BYPASS=1 

[group('build')]
tfa: _tfa

# Build OP-TEE
[group('build')]
optee:
	make -C optee_os -j{{JOBS}} PLATFORM=qcom-sc7280
	@cd optee_os && ./scripts/gen_compile_commands.py out .

# Combine TF-A and OP-TEE
[group('build')]
tz: sig-tools tfa optee
	./createtz.py -o tfa.tz.elf tfa/build/sc7280/debug/bl31/bl31.elf optee_os/out/arm-plat-qcom/core/tee.elf
	{{mbn_sign}} tfa.tz.elf tfa.tz.mbn tz \
		{{sigtools}}/data.toml {{sigtools}}/qcm6490.toml;

# Build TZ image with only TF-A
[group('build')]
tfa-standalone: sig-tools tfa
	{{mbn_sign}} tfa/build/sc7280/debug/bl31/bl31.elf tfa.tz.mbn tz \
		{{sigtools}}/data.toml {{sigtools}}/qcm6490.toml;

# Build U-Boot
[group('build')]
u-boot type="second": prep sig-tools
	#!/bin/bash -e
	if ! [ -d u-boot/.output ] || [ -f build/u-boot.build ]; then
		echo "Building U-Boot"
		make -C u-boot CC=${CROSS_COMPILE}gcc O=.output \
			CROSS_COMPILE=${CROSS_COMPILE} qcm6490_defconfig;
		rm -f build/u-boot.build;
	fi
	make -C u-boot CC=${CROSS_COMPILE}gcc O=.output \
		CROSS_COMPILE=${CROSS_COMPILE} -j{{JOBS}}
	(
		cd u-boot
		./scripts/gen_compile_commands.py -d .output .
	)

	{{mbn_sign}} u-boot/.output/u-boot.elf u-boot.uefi.mbn aboot \
		{{sigtools}}/data.toml {{sigtools}}/qcm6490.toml;


# For now we don't build the first-stage u-boot since it requires sig-tools
# which isn't public yet.
# missing deps for flash: sig-tools (u-boot "first")

# Flash the TZ partition with the U-Boot image
[group('run')]
flash: (_ensure "./xbl.elf" "XBL image") (_ensure "./prog_firehose_ddr.elf" "Firehose loader")
	@echo "Please put your board in EDL mode"
	@echo "Flashing xbl.elf..."
	sudo edl --loader ./prog_firehose_ddr.elf w xbl_a xbl.elf
	@echo "Flashing tfa.tz.mbn..."
	sudo edl --loader ./prog_firehose_ddr.elf w tz_a tfa.tz.mbn
	@echo "Flashing u-boot.uefi.mbn..."
	sudo edl --loader ./prog_firehose_ddr.elf w uefi_a u-boot.uefi.mbn
	sudo edl reset > /dev/null 2>&1
	@echo
	@echo "==> Done, board should boot to U-Boot fastboot mode, attach a cable to the secondary micro-USB port"

# Build a FIT iamge with everything for chain-booting
[group('build')]
build: prep tfa optee u-boot tz
	@echo
	@echo
	@echo "Built TZ image    : ./tfa.tz.mbn"
	@echo "Built U-Boot image: ./u-boot.uefi.mbn"
	@echo
	@echo "Flash them from EDL mode with {{just}} flash"

# We rely on a BIG hack to be able to "fastboot boot" a FIT image. Since the fastboot command normally
# wraps anything you feed it in an Android boot image header. The board is hardcoded to boot immediately
# after we stage the image.
[group('run')]
boot: (_ensure "./rb3gen2-tfa.itb" "FIT image" "Did you run 'just build' first?")
	fastboot stage rb3gen2-tfa.itb

[group('run')]
cdba:
	cdba -h {{cdba_host}} -b {{cdba_board}} -t 99999 ./{{fit}}.itb

# Cheeky way to ignore files without messing with .gitignore
[private]
exclude file repo:
	#!/bin/sh
	if ! [ -d {{repo}}/.git ]; then
		exit 0
	fi
	if ! grep -q {{file}} {{repo}}/.git/info/exclude; then
		echo -e "{{file}}" >> {{repo}}/.git/info/exclude
	fi

# Generate .clangd config files for each repo, this is necessary for clangd
# to work with vscode in multi-workspace mode.
[private]
clangd repo:
	#!/bin/bash -e
	[[ -f {{repo}}/.clangd ]] && exit 0
	cat <<-EOF > {{repo}}/.clangd
	If:
	  PathMatch: {{repo}}/.*

	CompileFlags:
	  CompilationDatabase: {{repo}}/compile_commands.json
	EOF

[group('utils')]
clangd-config: (exclude ".clangd" "tfa") (exclude "compile_commands.json" "tfa") \
		(exclude ".clangd" "optee_os") (exclude ".clangd" "u-boot") \
		(clangd "tfa") (clangd "optee_os") (clangd "u-boot")

# Generate compile_commands.json for TF-A and install .clangd configs
[group('utils')]
tfa-compdb: clangd-config (_tfa "bear --append --")
	@mv compile_commands.json tfa/

[private]
default:

# A silly recipe that does nothing but looks pretty
[group('utils')]
and:
