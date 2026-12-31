#!/bin/bash
set -e

###############################################################################
# General configurations
###############################################################################
#DDR_SPEED=3200
#SERDES=8_5_2 # 8x10g
#SERDES=13_5_2 # dual 100g
#SERDES=20_5_2 # dual 40g

###############################################################################
# Misc
###############################################################################
: ${RELEASE:=ls-6.6.52-2.2.0}
: ${CPU_SPEED:=2000}
: ${DDR_SPEED:=2900}
: ${BUS_SPEED:=700}
# SoC revision
# - 1 lx2160a preview version
# - 2 (default)
: ${CPU_REVISION:=2}
# Target configuration (SoC, module, board, serdes)
: ${TARGET:=LX2160A_CEX7_HONEYCOMB_8_5_2}
# SoC Boot Source
# - auto
# - sdhc1 (microSD)
# - sdhc2 (eMMC)
# - xspi (SPI NOR Flash)
: ${BOOTSOURCE:=auto}
# Boot Flash
# - primary (default)
# - secondary (Clearfog-CX / Honeycomb Backup Flash)
: ${BOOTFLASH:=primary}
: ${SHALLOW:=false}
# Local cache of unpatched git repositories, to avoid cloning from the internet
# - (empty): disabled (default)
# - directory: entries are created on first use
: ${GIT_CACHE_DIR:=}
# Compiler cache (cache lives in ./.ccache)
# - 1: disabled (default)
# - 0: enabled (effective only when toolchain on the path links to ccache)
: ${CCACHE_DISABLE:=1}
: ${SECURE:=false}
: ${ATF_DEBUG:=false}
# Baudrate of the serial console
: ${CONSOLE_BAUDRATE:=115200}
# Distribution for rootfs
# - ubuntu
# - debian
: ${DISTRO:=ubuntu}
# Ubuntu Version
# - focal (20.04)
# - jammy (22.04)
# - noble (24.04)
: ${UBUNTU_VERSION:=noble}
: ${UBUNTU_ROOTFS_SIZE:=650M}
# Debian Version
# - bullseye (11)
# - bookworm (12)
: ${DEBIAN_VERSION:=bookworm}
: ${DEBIAN_ROOTFS_SIZE:=650M}
: ${APTPROXY:=}
# Build date embedded in binaries, in seconds since the epoch (see "date +%s")
# - (unset): time of invocation (default)
# - fixed value: same timestamps across invocations, e.g. for CI building many
#   targets in a row. Avoids relinking of otherwise unchanged components.
: ${SOURCE_DATE_EPOCH:=$(date +%s)}

if [ "x$SHALLOW" == "xtrue" ]; then
	SHALLOW_FLAG="--depth 1000"
fi

# we don't have status code checks for each step - use "-e" with a trap instead
function error() {
	status=$?
	printf "ERROR: Line %i failed with status %i: %s\n" $BASH_LINENO $status "$BASH_COMMAND" >&2
	exit $status
}
trap error ERR
# inherit the trap in functions and subshells
set -E
set -e

mkdir -p build images
ROOTDIR=`pwd`
if [ -n "$GIT_CACHE_DIR" ]; then
	GIT_CACHE_DIR=`realpath -m "$GIT_CACHE_DIR"`
fi
PARALLEL=$(getconf _NPROCESSORS_ONLN) # Amount of parallel jobs for the builds
SPEED=${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}

export CROSS_COMPILE=aarch64-linux-gnu-
export ARCH=arm64

# honoured directly by e.g. gcc (__DATE__, __TIME__), u-boot and mkimage
export SOURCE_DATE_EPOCH
# linux uses its own variable
export KBUILD_BUILD_TIMESTAMP="$(LC_ALL=C date -u -d "@${SOURCE_DATE_EPOCH}")"

export CCACHE_DIR=$ROOTDIR/.ccache
if [ "x$CCACHE_DISABLE" == "x0" ]; then
	# ccache ignores the value of CCACHE_DISABLE and only checks whether it is set,
	# so it has to be unset to enable caching.
	unset CCACHE_DISABLE
else
	# effective only when toolchain on the path links to ccache (see docker/Dockerfile)
	export CCACHE_DISABLE
fi

REPO_PREFIX=`git log -1 --pretty=format:%h || echo unknown`
echo "Repository prefix for images is $REPO_PREFIX"
# Version of this repository for embedding in binaries:
# short commit hash, with "-dirty" suffix when there are uncommitted changes.
REPO_VERSION=`git describe --always --dirty --exclude='*' 2>/dev/null || echo unknown`
echo "Repository version for binaries is $REPO_VERSION"
# linux: takes the place of the build counter in "uname -v" ("#<version> SMP ...").
# Keep it short, the whole string including date is cut at 64 characters.
export KBUILD_BUILD_VERSION="${REPO_VERSION}"

case "${TARGET}" in
	LX2160A_CEX6_EVB_3_3_*)
		ATF_PLATFORM=lx2160acex6
		DPC=evb-s1_3-s2_0-dpc.dtb
		DPL=evb-s1_3-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-cex6-evb.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
	;;
	LX2160A_CEX7_CLEARFOG-CX_0_0_0)
		# no serdes ports, can be used as base for new configurations
		ATF_PLATFORM=lx2160acex7
		DPC=lx2160a/LX2160A-CEX7/null-s1_0-s2_0-dpc.dtb
		DPL=lx2160a/LX2160A-CEX7/null-s1_0-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-clearfog-cx.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
	;;
	LX2160A_CEX7_CLEARFOG-CX_4_5_*|LX2160A_CEX7_CLEARFOG-CX_8_5_*|LX2160A_CEX7_CLEARFOG-CX_8S_5_*|LX2160A_CEX7_CLEARFOG-CX_18_5_*)
		ATF_PLATFORM=lx2160acex7
		DPC=clearfog-cx-s1_8-s2_0-dpc.dtb
		DPL=clearfog-cx-s1_8-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-clearfog-cx.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-clearfog-cx
	;;
	LX2160A_CEX7_CLEARFOG-CX_20_5_*)
		ATF_PLATFORM=lx2160acex7
		DPC=clearfog-cx-s1_20-s2_0-dpc.dtb
		DPL=clearfog-cx-s1_20-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-clearfog-cx.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-clearfog-cx
	;;
	LX2160A_CEX7_HONEYCOMB_4_5_*|LX2160A_CEX7_HONEYCOMB_8_5_*|LX2160A_CEX7_HONEYCOMB_8S_5_*)
		ATF_PLATFORM=lx2160acex7
		DPC=clearfog-cx-s1_8-s2_0-dpc.dtb
		DPL=clearfog-cx-s1_8-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-honeycomb.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-honeycomb
		RCW_BOARD=CLEARFOG-CX
	;;
	LX2160A_CEX7_HONEYCOMB_20_5_*)
		# for clearfog-cx revision 1.2 and earlier (with QSFP, without retimer)
		ATF_PLATFORM=lx2160acex7
		DPC=clearfog-cx-s1_20-s2_0-dpc.dtb
		DPL=clearfog-cx-s1_20-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-honeycomb.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-honeycomb
		RCW_BOARD=CLEARFOG-CX
	;;
	LX2160A_CEX7_HALF-TWINS_8S_9_2)
		ATF_PLATFORM=lx2160acex7
		ATF_DISABLE_S5=1
		DPC=half-twins-s1_8-s2_9-dpc.dtb
		DPL=half-twins-s1_8-s2_9-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-half-twins.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-half-twins
		UBOOT_ETHPRIME="DPMAC13@sgmii" # right-most bottom sfp port
		RCW_BOARD=HALF-TWINS
	;;
	LX2160A_CEX7_TWINS-RIGHT_8S_9_2)
		ATF_PLATFORM=lx2160acex7
		ATF_DISABLE_S5=1
		DPC=twins-s1_8-s2_9-dpc.dtb
		DPL=twins-s1_8-s2_9-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-twins-right.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-twins-right
		UBOOT_ETHPRIME="DPMAC13@sgmii" # right-most bottom sfp port
		RCW_BOARD=TWINS
	;;
	LX2160A_CEX7_TWINS-LEFT_8S_9_2)
		ATF_PLATFORM=lx2160acex7
		ATF_DISABLE_S5=1
		DPC=twins-s1_8-s2_9-dpc.dtb
		DPL=twins-s1_8-s2_9-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2160a-twins-left.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2160a-twins-left
		UBOOT_ETHPRIME="DPMAC13@sgmii" # right-most bottom sfp port
		RCW_BOARD=TWINS
	;;
	LX2162A_SOM_CLEARFOG_0_0_0)
		# no serdes ports, can be used as base for new configurations
		ATF_PLATFORM=lx2162asom
		ATF_DISABLE_S5=1
		DPC=lx2160a/LX2160A-CEX7/null-s1_0-s2_0-dpc.dtb
		DPL=lx2160a/LX2160A-CEX7/null-s1_0-s2_0-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2162a-clearfog.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2162a-sr-som
	;;
	LX2162A_SOM_CLEARFOG_3_9_0|LX2162A_SOM_CLEARFOG_18_9_0)
		ATF_PLATFORM=lx2162asom
		ATF_DISABLE_S5=1
		DPC=clearfog-s1_3-s2_9-dpc.dtb
		DPL=clearfog-s1_3-s2_9-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2162a-clearfog.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2162a-clearfog
		UBOOT_ETHPRIME="DPMAC18@sgmii" # right-most bottom rj45 port
	;;
	LX2162A_SOM_CLEARFOG_3_7_0|LX2162A_SOM_CLEARFOG_3_11_0|LX2162A_SOM_CLEARFOG_18_7_0|LX2162A_SOM_CLEARFOG_18_11_0)
		ATF_PLATFORM=lx2162asom
		ATF_DISABLE_S5=1
		DPC=clearfog-s1_3-s2_7-dpc.dtb
		DPL=clearfog-s1_3-s2_7-dpl.dtb
		DEFAULT_FDT_FILE="freescale/fsl-lx2162a-clearfog.dtb"
		OPTEE_PLATFORM=ls-lx2160ardb
		UBOOT_DEFCONFIG=lx2160acex7_tfa_defconfig
		UBOOT_FDT=fsl-lx2162a-clearfog
		UBOOT_ETHPRIME="DPMAC18@sgmii" # right-most bottom rj45 port
	;;
	*)
		echo "Please specify a supported TARGET configuration"
		exit -1
	;;
esac

case "${TARGET}_${BOOTFLASH}" in
	LX2160A_CEX7_HONEYCOMB_*_secondary|LX2160A_CEX7_CLEARFOG-CX_*_secondary)
		FLASH_TYPE=W25Q32
		FLASH_SIZE=4M
		FLASH_SWAPPED=y
	;;
	*_primary)
		FLASH_TYPE=MT35XU512A
		FLASH_SIZE=64M
		FLASH_SWAPPED=n
	;;
	*)
		echo "Please specify a supported BOOTFLASH configuration"
		exit -1
	;;
esac

# extract components from TARGET variable if length == 6
OLDIFS=$IFS
IFS="_" arr=($TARGET)
SOC=${arr[0]}
MODULE=${arr[1]}
BOARD=${arr[2]}
SERDES=${arr[3]}_${arr[4]}_${arr[5]}
IFS=$OLDIFS

case "${DISTRO}" in
	debian|ubuntu)
		:
	;;
	*)
		echo "Please use one of the supported distros"
		exit -1
	;;
esac

echo "Checking all required tools are installed"

# Check if git is configured
GIT_CONF=`git config user.name || true`
if [ "x$GIT_CONF" == "x" ]; then
	echo "git is not configured! using fake email and username ..."
	export GIT_AUTHOR_NAME="SolidRun lx2160a_build Script"
	export GIT_AUTHOR_EMAIL="support@solid-run.com"
	export GIT_COMMITTER_NAME="${GIT_AUTHOR_NAME}"
	export GIT_COMMITTER_EMAIL="${GIT_AUTHOR_EMAIL}"
fi

###############################################################################
# catch magic interactive shell option
###############################################################################

if [ $# -ge 1 ] && [ "x$1" = "xshell" ]; then
	# spawn interactive shell
	export $(compgen -v)
	bash
	exit $?
fi

echo "Building boot loader"
cd $ROOTDIR

###############################################################################
# source code cloning
###############################################################################
QORIQ_COMPONENTS="u-boot atf ddr-phy-binary rcw restool mc-utils linux dpdk cst mdio-proxy-module optee_os qoriq-mc-binary phy-ti-ds250dfx10-module sfp-sim-module"
for i in $QORIQ_COMPONENTS; do
	if [[ ! -d $ROOTDIR/build/$i ]]; then

		cd $ROOTDIR/build
		# a branch moves: pin it with COMMIT
		CHECKOUT=${RELEASE/ls/lf}
		COMMIT=
		URL=https://github.com/nxp-qoriq/$i

		case "$i" in
		linux)
			CHECKOUT=main
			COMMIT=a522a9955927556602df5ed2d8be68cd72531f16
			URL=https://git.kernel.org/pub/scm/linux/kernel/git/netdev/net.git
		;;
		phy-ti-ds250dfx10-module)
			CHECKOUT=develop
			COMMIT=a434047e80bfccdec417978bfc957d51fef25a64
			URL=https://github.com/SolidRun/phy-ti-ds250dfx10-module.git
		;;
		sfp-sim-module)
			CHECKOUT=develop
			COMMIT=1c19d28b9a7494cf8cc4193f867632a6614f1184
			URL=https://github.com/SolidRun/sfp-sim-module.git
		;;
		mc-utils|qoriq-mc-binary)
			CHECKOUT=mc_release_10.39.0
		;;
		esac

		CLONE_URL=$URL
		if [ -n "$GIT_CACHE_DIR" ]; then
			CACHE_REPO="$GIT_CACHE_DIR/$i-${COMMIT:-$CHECKOUT}.git"
			if [ -n "$SHALLOW_FLAG" ] && [ ! -d "$CACHE_REPO" ]; then
				CACHE_REPO="$GIT_CACHE_DIR/$i-${COMMIT:-$CHECKOUT}-shallow.git"
			fi
			if [ ! -d "$CACHE_REPO" ]; then
				echo "Caching $URL head $CHECKOUT in $CACHE_REPO"
				mkdir -p "$GIT_CACHE_DIR"
				rm -rf "$CACHE_REPO.tmp"
				if [ -n "$SHALLOW_FLAG" ] && [ -n "$COMMIT" ]; then
					# fetch only the pinned commit
					git init -q --bare -b $CHECKOUT "$CACHE_REPO.tmp"
					git -C "$CACHE_REPO.tmp" fetch --depth 1 $URL "$COMMIT:refs/heads/$CHECKOUT"
				else
					git clone --bare --single-branch $SHALLOW_FLAG $URL -b $CHECKOUT "$CACHE_REPO.tmp"
				fi
				if [ -n "$COMMIT" ] && ! git -C "$CACHE_REPO.tmp" cat-file -e "$COMMIT^{commit}"; then
					echo "Commit $COMMIT of $i not found in $URL head $CHECKOUT"
					exit 1
				fi
				mv "$CACHE_REPO.tmp" "$CACHE_REPO"
				echo "Cached $i at commit `git -C "$CACHE_REPO" rev-parse HEAD`"
			fi
			# book-keeping only
			if [ ! -f "${CACHE_REPO%.git}.head" ]; then
				echo "`git -C "$CACHE_REPO" rev-parse HEAD` $URL $CHECKOUT" > "${CACHE_REPO%.git}.head"
			fi
			CLONE_URL="file://$CACHE_REPO"
		fi
		echo "Cloning $CLONE_URL head $CHECKOUT"
		if [ -n "$SHALLOW_FLAG" ] && [ -n "$COMMIT" ] && [ -z "$GIT_CACHE_DIR" ]; then
			# fetch only the pinned commit
			git init -q -b $CHECKOUT $i
			git -C $i remote add origin $URL
			git -C $i fetch --depth 1 --update-head-ok origin "$COMMIT:refs/heads/$CHECKOUT"
		else
			git clone $SHALLOW_FLAG $CLONE_URL -b $CHECKOUT $i
		fi
		cd $i
		git remote set-url origin $URL
		if [ -n "$COMMIT" ]; then
			if ! git cat-file -e "$COMMIT^{commit}"; then
				echo "Commit $COMMIT of $i not found in $CLONE_URL head $CHECKOUT"
				exit 1
			fi
			echo "Resetting $i to pinned commit $COMMIT"
			git reset --hard $COMMIT
		fi

		echo "Cloned $i at commit `git rev-parse HEAD`"

		if [[ -d $ROOTDIR/patches/$i/ ]]; then
			echo "Applying patches/$i/*.patch"
			git am $ROOTDIR/patches/$i/*.patch
		fi
	fi
done

# catch magic download option: stop after cloning and patching sources,
# e.g. for CI to keep downloads apart from the first build
if [ $# -ge 1 ] && [ "x$1" = "xdownload" ]; then
	echo "Sources are cloned and patched, skipping build"
	exit 0
fi

###############################################################################
# build steps, invoked from the build sequence below
###############################################################################
do_build_restool() {
	cd $ROOTDIR/build/restool
	CC=${CROSS_COMPILE}gcc DESTDIR=./install prefix=/usr make install
}

do_build_rcw() {
	local BOARD_TARGETS="lx2160acex6_rev2 lx2160acex7 lx2160acex7_rev2 lx2162asom_rev2"

	local STAMP=$ROOTDIR/images/tmp/rcw.stamp
	local STATE
	local board

	cd $ROOTDIR/build/rcw

	# All rcw of all boards are built, independent from the selected
	# configuration. The Makefiles do not track changes to included files,
	# and take long even when there is nothing to do. Therefore skip this
	# step entirely unless the sources (commit, uncommitted changes and
	# untracked files) or the list of boards changed since the last build.
	STATE=`{
		echo "${BOARD_TARGETS}"
		git rev-parse HEAD
		git status --porcelain
		git diff HEAD
		git ls-files -z --others --exclude-standard | xargs -0 -r sha256sum
	} | sha256sum`
	if [ -f "$STAMP" ] && [ "x$STATE" = "x`cat "$STAMP"`" ]; then
		echo "RCW sources are unchanged, skipping"
		return 0
	fi

	rm -f "$STAMP"
	# build each board directly, the top-level Makefile ignores errors
	for board in ${BOARD_TARGETS}; do
		make -s -C $board clean
		make -s -C $board -j${PARALLEL}
		make -s -C $board DESTDIR=${ROOTDIR}/images/tmp/$board install
	done
	echo "$STATE" > "$STAMP"
}

do_build_uboot() {
	local FRAGMENT=$ROOTDIR/images/tmp/uboot_runme_additions.config

	# generate config fragment with build-time options,
	# merged before kconfig resolves dependent defaults (e.g. ENV_OFFSET)
	mkdir -p $(dirname $FRAGMENT)
	: > $FRAGMENT
	test -n "${DEFAULT_FDT_FILE}" && printf "CONFIG_DEFAULT_FDT_FILE=\"%s\"\n" "${DEFAULT_FDT_FILE}" >> $FRAGMENT || true
	test -n "${UBOOT_FDT}" && printf "CONFIG_DEFAULT_DEVICE_TREE=\"%s\"\n" "${UBOOT_FDT}" >> $FRAGMENT || true
	test -n "${UBOOT_ETHPRIME}" && printf "CONFIG_ETHPRIME=\"%s\"\n" "${UBOOT_ETHPRIME}" >> $FRAGMENT || true
	printf "CONFIG_LX2160ACEX7_BOOTMEDIA_%s=y\n" "${FLASH_SIZE}" >> $FRAGMENT
	printf "CONFIG_LX2160ACEX7_XSPI_SWAPPED_CS=%s\n" "${FLASH_SWAPPED}" >> $FRAGMENT || true
	printf "CONFIG_BAUDRATE=%s\n" "${CONSOLE_BAUDRATE}" >> $FRAGMENT
	# appended to the version banner, after the build date
	printf "CONFIG_IDENT_STRING=\" lx2160a_build-%s\"\n" "${REPO_VERSION}" >> $FRAGMENT

	cd $ROOTDIR/build/u-boot
	./scripts/kconfig/merge_config.sh configs/${UBOOT_DEFCONFIG} $ROOTDIR/configs/u-boot/lx2k_additions.config $FRAGMENT

	make olddefconfig
	make -j${PARALLEL}
	make savedefconfig
}

do_build_opteeos() {
	rm -rf $ROOTDIR/images/tmp/optee
	mkdir -p $ROOTDIR/images/tmp/optee

	# build optee devkit
	cd $ROOTDIR/build/optee_os/
	rm -rf out
	make -s -j${JOBS} \
		ARCH=arm \
		PLATFORM=${OPTEE_PLATFORM} \
		CROSS_COMPILE64=${CROSS_COMPILE} \
		CROSS_COMPILE32=${CROSS_COMPILE} \
		CFG_ARM64_core=y \
		CFG_OPTEE_REVISION_EXTRA="-lx2160a_build-${REPO_VERSION}" \
		ta_dev_kit

	# TODO: build external TAs

	# build optee os
	cd $ROOTDIR/build/optee_os/
	make -s -j${JOBS} \
		ARCH=arm \
		PLATFORM=${OPTEE_PLATFORM} \
		CROSS_COMPILE64=aarch64-linux-gnu- \
		CROSS_COMPILE32=arm-linux-gnueabihf- \
		CFG_ARM64_core=y \
		CFG_OPTEE_REVISION_EXTRA="-lx2160a_build-${REPO_VERSION}"

	cp out/arm-plat-ls/core/tee-pager_v2.bin $ROOTDIR/images/tmp/optee
}

do_build_atf() {
	local UBOOT_BINARY=$ROOTDIR/build/u-boot/u-boot.bin
	local DDR_PHY_BIN_PATH=$ROOTDIR/build/ddr-phy-binary/lx2160a
	local BUILD=release
	local DEBUG_FLAGS=
	local REV=
	if [ ${CPU_REVISION} -gt 1 ]; then
		REV=_rev${CPU_REVISION}
	fi
	if $ATF_DEBUG; then
		BUILD=debug
		DEBUG_FLAGS="DEBUG=1 LOG_LEVEL=40 DDR_DEBUG=yes DDR_PHY_DEBUG=yes"
	fi
	if [ -z "${RCW_BOARD}" ]; then
		RCW_BOARD=${BOARD}
	fi
	if [ -z "${FLASH_TYPE}" ]; then
		FLASH_TYPE=MT35XU512A
	fi
	local BOOT_MODE=
	# atf create_pbl appends 24 bytes of additional instructions - max size is 4072
	local rcwsize_max=4072
	case ${BOOTSOURCE} in
	auto)
		BOOT_MODE=auto
		RCW_BOOTSOURCE=auto
		# for auto-boot atf create_pbl does not append any additional instructions
		rcwsize_max=4096
		;;
	sdhc1)
		BOOT_MODE=sd
		RCW_BOOTSOURCE=sdhc
		;;
	sdhc2)
		BOOT_MODE=emmc
		RCW_BOOTSOURCE=sdhc
		;;
	xspi)
		BOOT_MODE=flexspi_nor
		RCW_BOOTSOURCE=xspi
		;;
	*)
		echo "\"${BOOTSOURCE}\" is not a supported boot source!"
		exit 1
	esac
	local rcwimg=$ROOTDIR/images/tmp/${SOC,,}${MODULE,,}${REV}/${RCW_BOARD,,}/rcw_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}_${RCW_BOOTSOURCE}.bin
	if [ ! -e "${rcwimg}" ]; then
		echo "cannot stat \"${rcwimg}\"!"
		echo "Please specify a supported combination of BOOTSOURCE, CPU_REVISION, CPU_SPEED, BUS_SPEED, TARGET."
		return 1
	fi
	local rcwsize=$(stat -c "%s" $rcwimg)
	if [ ${rcwsize} -gt ${rcwsize_max} ]; then
		echo "RCW exceeds maximum size!"
		return 1
	fi

	local DDR_FIP_OFFSET DDR_FIP_MAX_SIZE
	local FIP_OFFSET FIP_MAX_SIZE
	local FUSE_FIP_OFFSET FUSE_FIP_MAX_SIZE
	case ${FLASH_SIZE} in
	4M)
		DDR_FIP_OFFSET=0x020000
		DDR_FIP_MAX_SIZE=0x020000
		FIP_OFFSET=0x040000
		FIP_MAX_SIZE=0x1b0000
		FUSE_FIP_OFFSET=0x200000
		FUSE_FIP_MAX_SIZE=0x020000
		;;
	64M)
		DDR_FIP_OFFSET=0x800000
		DDR_FIP_MAX_SIZE=0x032000
		FIP_OFFSET=0x100000
		FIP_MAX_SIZE=0x400000
		FUSE_FIP_OFFSET=0x880000
		FUSE_FIP_MAX_SIZE=0x080000
		;;
	*)
		echo "\"${FLASH_SIZE}\" is not a supported boot image size!"
		exit 1
	esac

	rm -rf $ROOTDIR/images/tmp/atf
	mkdir -p $ROOTDIR/images/tmp/atf
	cd $ROOTDIR/build/atf/

	if [ "x$SECURE" == "xtrue" ]; then
		echo "Secure Boot is not supported!"
		return 1
	fi

	# BUILD_STRING replaces the default (git describe of atf), so include that, too
	local ATF_VERSION=`git describe --always --dirty --tags 2>/dev/null || echo unknown`

	make realclean
	make \
		-j${PARALLEL} \
		PLAT=${ATF_PLATFORM} \
		BUILD_STRING="${ATF_VERSION}-lx2160a_build-${REPO_VERSION}" \
		DISABLE_S5=${ATF_DISABLE_S5:=0} \
		BOOT_MODE=${BOOT_MODE} \
		RCW=${rcwimg} \
		BL32=$ROOTDIR/images/tmp/optee/tee-pager_v2.bin SPD=opteed \
		BL33=${UBOOT_BINARY} \
		DDR_PHY_BIN_PATH=$DDR_PHY_BIN_PATH \
		FLASH_TYPE=${FLASH_TYPE} \
		CONSOLE_BAUDRATE=${CONSOLE_BAUDRATE} \
		DDR_FIP_OFFSET=${DDR_FIP_OFFSET} DDR_FIP_MAX_SIZE=${DDR_FIP_MAX_SIZE} \
		FIP_OFFSET=${FIP_OFFSET} FIP_MAX_SIZE=${FIP_MAX_SIZE} \
		FUSE_FIP_OFFSET=${FUSE_FIP_OFFSET} FUSE_FIP_MAX_SIZE=${FUSE_FIP_MAX_SIZE} \
		${DEBUG_FLAGS} \
		all fip pbl fip_ddr

	cp -v $ROOTDIR/build/atf/build/${ATF_PLATFORM}/${BUILD}/bl2_${BOOT_MODE}.pbl $ROOTDIR/images/tmp/atf/bl2.pbl
	cp -v $ROOTDIR/build/atf/build/${ATF_PLATFORM}/${BUILD}/fip.bin $ROOTDIR/images/tmp/atf/
	if $SECURE; then
		cp -v $ROOTDIR/build/atf/build/${ATF_PLATFORM}/${BUILD}/ddr_fip_sec.bin $ROOTDIR/images/tmp/atf/
		cp -v $ROOTDIR/build/atf/build/${ATF_PLATFORM}/${BUILD}/fuse_fip.bin $ROOTDIR/images/tmp/atf/
	else
		cp -v $ROOTDIR/build/atf/build/${ATF_PLATFORM}/${BUILD}/ddr_fip.bin $ROOTDIR/images/tmp/atf/ddr_fip.bin
	fi
}

do_build_mcutils() {
	cd $ROOTDIR/build/mc-utils
	make -C config/
}

do_build_kernel() {
	# passed to every make invocation of the kernel, including external modules
	local KERNEL_MAKEARGS="LD=ld.lld"

	cd $ROOTDIR/build/linux
	# The output of merge_config.sh is long, and the same on each run unless
	# its inputs changed. Keep it in a file, to print it only when it differs
	# from the last run, and a summary otherwise.
	MERGE_LOG=$ROOTDIR/images/tmp/linux_merge_config.log
	MERGE_STATUS=0
	mkdir -p $ROOTDIR/images/tmp
	MAKEFLAGS="$KERNEL_MAKEARGS" ./scripts/kconfig/merge_config.sh arch/arm64/configs/defconfig $ROOTDIR/configs/linux/lx2k_additions.config > $MERGE_LOG.new 2>&1 || MERGE_STATUS=$?
	# names of temporary files differ on each run
	sed -i -E 's;\.tmp\.config\.[[:alnum:]]+;.tmp.config;g' $MERGE_LOG.new
	if [ $MERGE_STATUS -ne 0 ] || ! cmp -s $MERGE_LOG.new $MERGE_LOG; then
		cat $MERGE_LOG.new
	else
		echo "merge_config.sh: output is unchanged since the last run:" \
			"`grep -c "is redefined by fragment" $MERGE_LOG.new || true` values redefined by fragments," \
			"`grep -c "not in final .config" $MERGE_LOG.new || true` requested values not in final .config," \
			"see $MERGE_LOG"
	fi
	mv $MERGE_LOG.new $MERGE_LOG
	if [ $MERGE_STATUS -ne 0 ]; then
		echo "merge_config.sh failed with status $MERGE_STATUS"
		exit $MERGE_STATUS
	fi
	make $KERNEL_MAKEARGS olddefconfig
	#make $KERNEL_MAKEARGS menuconfig
	make -j${PARALLEL} $KERNEL_MAKEARGS all #Image dtbs
	KRELEASE=`make $KERNEL_MAKEARGS kernelrelease`

	cat > kernel2160cex7.its << EOF
/dts-v1/;
/ {
	description = "arm64 kernel, ramdisk and FDT blob";
	#address-cells = <1>;
	images {
		kernel {
			description = "ARM64 Kernel";
			data = /incbin/("arch/arm64/boot/Image.gz");
			type = "kernel_noload";
			arch = "arm64";
			os = "linux";
			compression = "gzip";
			load = <0>;
			entry = <0>;
			hash@1 {
				algo = "crc32";
			};
		};
		initrd {
			description = "initrd for arm64";
			data = /incbin/("../../patches/ramdisk_rootfs_arm64.ext4.gz");
			type = "ramdisk";
			arch = "arm64";
			os = "linux";
			compression = "none";
			load = <0x00000000>;
			entry = <0x00000000>;
			hash@1 {
				algo = "crc32";
			};
		};
		lx2160acex7-dtb {
			description = "lx2160acex7-dtb";
			data = /incbin/("arch/arm64/boot/dts/freescale/fsl-lx2160a-clearfog-cx.dtb");
			type = "flat_dt";
			arch = "arm64";
			os = "linux";
			compression = "none";
			load = <0x90000000>;
			hash@1 {
				algo = "crc32";
			};
		};
	};
	configurations {
		lx2160acex7 {
			description = "config for lx2160acex7";
			kernel = "kernel";
			ramdisk = "initrd";
			fdt = "lx2160acex7-dtb";
                };
	};
};		
EOF

	mkimage -f kernel2160cex7.its kernel-lx2160acex7.itb
	\rm -rf $ROOTDIR/images/tmp/linux
	mkdir -p $ROOTDIR/images/tmp/linux
	mkdir -p $ROOTDIR/images/tmp/linux/boot/freescale
	make -s -j${PARALLEL} $KERNEL_MAKEARGS INSTALL_MOD_PATH=$ROOTDIR/images/tmp/linux/ INSTALL_MOD_STRIP=1 modules_install
	cp $ROOTDIR/build/linux/arch/arm64/boot/Image $ROOTDIR/images/tmp/linux/boot
	cp $ROOTDIR/build/linux/arch/arm64/boot/Image.gz $ROOTDIR/images/tmp/linux/boot
	cp $ROOTDIR/build/linux/arch/arm64/boot/dts/freescale/fsl-lx216*.dtb $ROOTDIR/images/tmp/linux/boot/freescale/


	# Build mdio-proxy kernel module
	if [[ -d ${ROOTDIR}/build/mdio-proxy-module ]]; then
		cd "${ROOTDIR}/build/mdio-proxy-module"

		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" modules
		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" INSTALL_MOD_PATH=$ROOTDIR/images/tmp/linux/ INSTALL_MOD_STRIP=1 INSTALL_MOD_DIR=kernel/extra modules_install
	fi

	# Build retimer kernel module
	if [[ -d ${ROOTDIR}/build/phy-ti-ds250dfx10-module ]]; then
		cd "${ROOTDIR}/build/phy-ti-ds250dfx10-module"

		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" modules
		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" INSTALL_MOD_PATH=$ROOTDIR/images/tmp/linux/ INSTALL_MOD_STRIP=1 INSTALL_MOD_DIR=kernel/extra modules_install
	fi

	# Build sfp simulator kernel modules and device-tree overlays
	if [[ -d ${ROOTDIR}/build/sfp-sim-module ]]; then
		cd "${ROOTDIR}/build/sfp-sim-module"

		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" modules
		make -C "${ROOTDIR}/build/linux" CROSS_COMPILE="$CROSS_COMPILE" ARCH=arm64 $KERNEL_MAKEARGS M="$PWD" INSTALL_MOD_PATH=$ROOTDIR/images/tmp/linux/ INSTALL_MOD_STRIP=1 INSTALL_MOD_DIR=kernel/extra modules_install
		install -v -m644 -D -t "${ROOTDIR}/images/tmp/linux/lib/firmware/sfp-sim" overlays/*.dtbo
	fi

	# regenerate modules dependencies
	depmod -b "${ROOTDIR}/images/tmp/linux" -F "${ROOTDIR}/build/linux/System.map" ${KRELEASE}
}

function pkg_kernel() {
# package kernel individually
	rm -f "${ROOTDIR}/images/linux/linux.tar*"
	cd "${ROOTDIR}/images/tmp/linux"; tar -c --owner=root:0 -f "${ROOTDIR}/images/linux-${REPO_PREFIX}.tar" boot/* lib/*; cd "${ROOTDIR}"
}

function pkg_kernel_headers() {
	# Build external Linux Headers package for compiling modules
	cd "${ROOTDIR}/build/linux"
	rm -rf "${ROOTDIR}/images/tmp/linux-headers"
	mkdir -p ${ROOTDIR}/images/tmp/linux-headers
	tempfile=$(mktemp)
	find . -name Makefile\* -o -name Kconfig\* -o -name \*.pl > $tempfile
	find arch/arm64/include include scripts tools/include -type f -o -type l >> $tempfile
	tar -c -f - -T $tempfile | tar -C "${ROOTDIR}/images/tmp/linux-headers" -xf -
	cd "${ROOTDIR}/build/linux"
	find arch/arm64/include .config Module.symvers include scripts -type f -o -type l > $tempfile
	tar -c -f - -T $tempfile | tar -C "${ROOTDIR}/images/tmp/linux-headers" -xf -
	rm -f $tempfile
	unset tempfile
	cd "${ROOTDIR}/images/tmp/linux-headers"

	# ship no compiled host programs, build-hostprogs.sh builds them on the build host
	find scripts -type f ! -name '*.*' -exec sh -c 'head -c4 "$1" | grep -q ELF' _ {} \; -delete
	find scripts -name '*.o' -delete
	# as scripts/package/install-extmod-build, plus dtc
	cat scripts/Makefile - > scripts/Kbuild <<-'EOF'
	subdir-y += dtc
	hostprogs-always-y += mod/modpost
	mod/modpost-objs := $(addprefix mod/, modpost.o file2alias.o sumversion.o symsearch.o)
	EOF
	cat > build-hostprogs.sh <<-'EOF'
	#!/bin/sh
	# Build the programs used for compiling external modules.
	set -e
	cd "$(dirname "$0")"
	make ARCH=arm64 "$@" run-command KBUILD_RUN_COMMAND='+$(MAKE) $(build)=scripts/basic'
	make ARCH=arm64 "$@" run-command KBUILD_RUN_COMMAND='+$(MAKE) $(build)=scripts'
	EOF
	chmod +x build-hostprogs.sh

	tar cpf "${ROOTDIR}/images/linux-headers-${REPO_PREFIX}.tar" .config *
}

do_bootstrap_ubuntu() {
	mkdir -p $ROOTDIR/build/ubuntu
	cd $ROOTDIR/build/ubuntu

	EXTRA_PKGS=
	case "${UBUNTU_VERSION}" in
		focal)
			# EOL May 2025
			UBUNTU_BASE_URL=http://cdimage.ubuntu.com/ubuntu-base/releases/20.04/release/ubuntu-base-20.04.5-base-arm64.tar.gz
		;;
		jammy)

			UBUNTU_BASE_URL=http://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/ubuntu-base-22.04.5-base-arm64.tar.gz
		;;
		noble)
			UBUNTU_BASE_URL=http://cdimage.ubuntu.com/ubuntu-base/releases/24.04.3/release/ubuntu-base-24.04.5-base-arm64.tar.gz
			EXTRA_PKGS="unminimize util-linux-extra"
		;;
		*)
			echo "Error: Unsupported Ubuntu Version \"\${UBUNTU_VERSION}\"! To proceed please add support to runme.sh."
			exit 1
		;;
	esac

	# (re-)generate only if rootfs doesn't exist or runme script has changed
	if [ ! -f $UBUNTU_VERSION.ext4 ] || [[ ${ROOTDIR}/${BASH_SOURCE[0]} -nt $UBUNTU_VERSION.ext4 ]]; then
		echo Building Ubuntu rootfs

		rm -f ubuntu-base.dl
		wget -nv -c -O ubuntu-base.dl "${UBUNTU_BASE_URL}"

		rm -rf rootfs
		mkdir rootfs
		fakeroot -- tar -C rootfs -xpf ubuntu-base.dl

cat > rootfs/stage2.sh << EOF
#!/bin/sh

# mount pseudo-filesystems
mount -vt proc proc /proc
mount -vt sysfs sysfs /sys

# mount tmpfs for apt caches
mount -t tmpfs tmpfs /var/lib/apt/
mount -t tmpfs tmpfs /var/cache/apt/

# configure dns
cat /proc/net/pnp > /etc/resolv.conf

# configure hostname
echo "localhost" > /etc/hostname
echo "127.0.0.1 localhost" > /etc/hosts

# configure apt proxy
test -n "$APTPROXY" && printf 'Acquire::http { Proxy "%s"; }\n' $APTPROXY | tee -a /etc/apt/apt.conf.d/proxy || true

# The console is a terminal, on which apt and dpkg print progress indicators.
# Avoid them for a shorter log: pipe the output, and don't let apt run dpkg in
# a pseudo-terminal.
apt-get update | cat
env DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true LC_ALL=C LANGUAGE=C LANG=C apt-get -o Dpkg::Use-Pty=0 dist-upgrade -y | cat
env DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true LC_ALL=C LANGUAGE=C LANG=C \
	apt-get -o Dpkg::Use-Pty=0 install --no-install-recommends -y apt apt-utils bc busybox ethtool fdisk i2c-tools ifupdown iproute2 iptables iputils-ping isc-dhcp-client kmod less libatomic1 lm-sensors locales net-tools ntpdate openssh-server pciutils procps psmisc python3 sudo systemd-sysv tee-supplicant wget xz-utils $EXTRA_PKGS | cat
apt-get clean

# set root password
echo "root\nroot" | passwd

# populate fstab
printf "/dev/root / ext4 defaults 0 1\\n" > /etc/fstab

# enable watchdog service
sed -i "s;[# ]*RuntimeWatchdogSec=.*\$;RuntimeWatchdogSec=30;g" /etc/systemd/system.conf

# wipe machine-id (regenerates during first boot)
echo uninitialized > /etc/machine-id

# remove apt proxy
rm -f /etc/apt/apt.conf.d/proxy

# delete self
rm -f /stage2.sh

# flush disk
sync

# power-off
reboot -f
EOF
		chmod +x rootfs/stage2.sh

		rm -f rootfs.ext4
		truncate -s $UBUNTU_ROOTFS_SIZE rootfs.ext4

		# create filesystem from first stage
		fakeroot mkfs.ext4 -L rootfs -d rootfs rootfs.ext4

		qemu-system-aarch64 \
			-m 1G \
			-M virt \
			-cpu max,pauth-impdef=on,sve=on \
			-smp 4 \
			-device virtio-rng-device \
			-netdev user,id=eth0 \
			-device virtio-net-device,netdev=eth0 \
			-drive file=rootfs.ext4,if=none,format=raw,id=hd0,discard=unmap \
			-device virtio-blk-device,drive=hd0 \
			-nographic \
			-no-reboot \
			-kernel "${ROOTDIR}/images/tmp/linux/boot/Image" \
			-append "earlycon console=ttyAMA0 root=/dev/vda rootfstype=ext4 ip=dhcp rw init=/stage2.sh"
		:

		# fix errors
		s=0
		e2fsck -fy rootfs.ext4 || s=$?
		if [ $s -ge 4 ]; then
			echo "Error: Couldn't repair generated rootfs."
			exit 1
		fi

		mv rootfs.ext4 $UBUNTU_VERSION.ext4
	fi

	# export final rootfs for next steps
	ROOTFS=ubuntu-core
	cp --sparse=always $UBUNTU_VERSION.ext4 $ROOTDIR/images/tmp/$ROOTFS.ext4
}

do_bootstrap_debian() {
	mkdir -p $ROOTDIR/build/debian
	cd $ROOTDIR/build/debian

	case "${DEBIAN_VERSION}" in
		bullseye)
			EXCLUDE=--exclude=gcc-9-base
		;;
		bookworm)
			EXCLUDE=
		;;
		*)
			echo "Error: Unsupported Debian Version \"\${DEBIAN_VERSION}\"! To proceed please add support to runme.sh."
			exit 1
		;;
	esac

	# (re-)generate only if rootfs doesn't exist or runme script has changed
	if [ ! -f $DEBIAN_VERSION.ext4 ] || [[ ${ROOTDIR}/${BASH_SOURCE[0]} -nt $DEBIAN_VERSION.ext4 ]]; then
		echo Building Debian rootfs

		# use apt mirror, if available
		URL="https://deb.debian.org/debian"
		if [ ! -z "$APTPROXY" ]; then
			MIRROR="$APTPROXY/debian"
		else
			MIRROR="$URL"
		fi

		# bootstrap a first-stage rootfs
		rm -rf stage1
		fakeroot debootstrap --variant=minbase \
			--arch=arm64 --components=main,contrib,non-free \
			--foreign \
			--include=apt-transport-https,busybox,ca-certificates,curl,e2fsprogs,ethtool,fdisk,haveged,i2c-tools,ifupdown,iputils-ping,isc-dhcp-client,iw,initramfs-tools,lm-sensors,localepurge,nano,net-tools,ntpdate,openssh-server,pciutils,psmisc,rfkill,sudo,systemd-sysv,tee-supplicant,tio,usbutils,wget,wpasupplicant,xz-utils \
			${EXCLUDE} \
			$DEBIAN_VERSION \
			stage1 \
			$MIRROR

		# prepare init-script for second stage inside VM
cat > stage1/stage2.sh << EOF
#!/bin/sh

# run second-stage bootstrap
/debootstrap/debootstrap --second-stage

# mount pseudo-filesystems
mount -vt proc proc /proc
mount -vt sysfs sysfs /sys

# configure dns
cat /proc/net/pnp > /etc/resolv.conf

# configure default locale
echo en_GB.UTF-8 UTF-8 >> /etc/locale.gen
echo "locales locales/default_environment_locale string en_GB.UTF-8" | debconf-set-selections
dpkg-reconfigure -f noninteractive locales

# clean all other locales to save space
sed -i "s;#\?\(USE_DPKG\)$;#\1;g" /etc/locale.nopurge
sed -i "s;#\?\(DONTBOTHERNEWLOCALE\)$;\1;g" /etc/locale.nopurge
sed -i "s;#\?\(NEEDSCONFIGFIRST\);en\nen_GB\nen_GB.UTF-8;g" /etc/locale.nopurge
localepurge
sed -i "s;#\?\(USE_DPKG\)$;\1;g" /etc/locale.nopurge
dpkg-reconfigure -f noninteractive localepurge

# clean documentation to save more space
find /usr/share/doc/ -type f ! -name changelog -delete

# set root password
echo "root\nroot" | passwd

# populate fstab
printf "/dev/root / ext4 defaults 0 1\\n" > /etc/fstab

# enable watchdog service
sed -i "s;[# ]*RuntimeWatchdogSec=.*\$;RuntimeWatchdogSec=30;g" /etc/systemd/system.conf

# wipe machine-id (regenerates during first boot)
echo uninitialized > /etc/machine-id

# remove apt proxy from sources.list
sed -i "s;$MIRROR;$URL;g" /etc/apt/sources.list

# clean caches
apt-get clean
rm -rf /var/lib/apt/lists/*

# delete self
rm -f /stage2.sh

# flush disk
sync

# power-off
reboot -f
EOF
		chmod +x stage1/stage2.sh

		stagesize=$(LANG=C du -B 1048576 -s stage1 | cut -f1)

		rm -f rootfs.ext4
		truncate -s $DEBIAN_ROOTFS_SIZE rootfs.ext4
		truncate -s +${stagesize}M rootfs.ext4

		# create filesystem from first stage
		fakeroot mkfs.ext4 -L rootfs -d stage1 rootfs.ext4

		qemu-system-aarch64 \
			-m 1G \
			-M virt \
			-cpu max,pauth-impdef=on,sve=on \
			-smp 4 \
			-device virtio-rng-device \
			-netdev user,id=eth0 \
			-device virtio-net-device,netdev=eth0 \
			-drive file=rootfs.ext4,if=none,format=raw,id=hd0,discard=unmap \
			-device virtio-blk-device,drive=hd0 \
			-nographic \
			-no-reboot \
			-kernel "${ROOTDIR}/images/tmp/linux/boot/Image" \
			-append "earlycon console=ttyAMA0 root=/dev/vda rootfstype=ext4 ip=dhcp rw init=/stage2.sh"
		:


		# fix errors
		s=0
		e2fsck -fy rootfs.ext4 || s=$?
		if [ $s -ge 4 ]; then
			echo "Error: Couldn't repair generated rootfs."
			exit 1
		fi

		# shrink to desired size
		resize2fs rootfs.ext4 $DEBIAN_ROOTFS_SIZE
		truncate -s $DEBIAN_ROOTFS_SIZE rootfs.ext4

		mv rootfs.ext4 $DEBIAN_VERSION.ext4
	fi

	# export final rootfs for next steps
	ROOTFS=debian
	cp --sparse=always $DEBIAN_VERSION.ext4 $ROOTDIR/images/tmp/$ROOTFS.ext4
}

function build_dpdk() {
	cd $ROOTDIR/build
	rm -rf "${ROOTDIR}/images/tmp/dpdk"

	RECONFIGURE=
	if [ -d "$ROOTDIR/images/tmp/dpdk-build" ]; then
		RECONFIGURE=--reconfigure
	fi

	meson setup $RECONFIGURE -Dexamples=all --buildtype release --strip --default-library shared --cross-file dpdk/config/arm/arm64_dpaa_linux_gcc dpdk-build dpdk
	meson compile -C dpdk-build

	export DESTDIR="$ROOTDIR/images/tmp/dpdk"
	mkdir -p $DESTDIR/usr/local/bin
	find dpdk-build/examples -type f -executable -maxdepth 1 -exec install -m755 {} $DESTDIR/usr/local/bin/ \;
	aarch64-linux-gnu-strip --strip-unneeded $DESTDIR/usr/local/bin/*
	meson install --quiet -C dpdk-build
	install -v -m755 dpdk/nxp/dpaa2/dynamic_dpl.sh $DESTDIR/usr/local/bin/
	install -v -m755 dpdk/nxp/dpaa2/destroy_dynamic_dpl.sh $DESTDIR/usr/local/bin/
}

function pkg_dpdk() {
	# package dpdk individually
	rm -f "${ROOTDIR}/images/dpdk.tar*"
	cd "${ROOTDIR}/images/tmp/dpdk"; tar -c --owner=root:0 -f "${ROOTDIR}/images/dpdk-${REPO_PREFIX}.tar" *; cd "${ROOTDIR}"
}

###############################################################################
# build sequence
###############################################################################
echo "Building restool"
do_build_restool

echo "Building RCW"
do_build_rcw

echo "Build u-boot"
do_build_uboot

echo "Building optee-os"
do_build_opteeos

echo "Building atf"
do_build_atf

echo "Building mc-utils"
do_build_mcutils

echo "Building the kernel"
do_build_kernel
pkg_kernel
pkg_kernel_headers

if [[ $DISTRO == ubuntu ]]; then
	do_bootstrap_ubuntu
fi
if [[ $DISTRO == debian ]]; then
	do_bootstrap_debian
fi

if [ -z "$ROOTFS" ] || [ ! -f "$ROOTDIR/images/tmp/$ROOTFS.ext4" ]; then
	echo "Internal Error: No rootfs was generated!"
	exit 1
fi
ROOTFS_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/$ROOTFS.ext4)

# catch magic bootstrap-rootfs option: stop after the distro rootfs was
# generated, e.g. for CI to keep its generation apart from the first build
if [ $# -ge 1 ] && [ "x$1" = "xbootstrap-rootfs" ]; then
	echo "Distro rootfs is generated, skipping remaining build"
	exit 0
fi

echo "Building DPDK"
build_dpdk
pkg_dpdk


###############################################################################
# assembling images
###############################################################################
function do_generate_extlinux_conf() {
	local EXTLINUX=$1
	local DISKIMAGE=$2
	local PARTNUMBER=$3
	local PARTUUID=`blkid -s PTUUID -o value ${DISKIMAGE}`
	PARTUUID=${PARTUUID}'-0'${PARTNUMBER} # specific partition uuid

	mkdir -p $(dirname ${EXTLINUX})

	cat > ${EXTLINUX} << EOF
timeout 30
default linux
menu title linux-lx2160a boot options
label primary
    menu label primary kernel
    linux /boot/Image.gz
    fdtdir /boot/
    APPEND earlycon=pl011,mmio32,0x21c0000 arm-smmu.disable_bypass=0 default_hugepagesz=1024m hugepagesz=1024m hugepages=2 pci=pcie_bus_perf root=PARTUUID=$PARTUUID rw rootwait page_owner=on \${bootargs}
EOF
}

function do_install_extlinux_conf() {
	local EXTLINUX="$1"
	local FSIMG="$2"

	e2mkdir -G 0 -O 0 $FSIMG:extlinux
	e2cp -G 0 -O 0 $EXTLINUX $FSIMG:extlinux/
}

function do_install_kernel() {
	local FSIMG="$1"

	echo "Installing kernel to rootfs"
	e2mkdir -G 0 -O 0 $FSIMG:boot
	e2cp -v -G 0 -O 0 $ROOTDIR/images/tmp/linux/boot/Image.gz $FSIMG:boot/
	e2mkdir -G 0 -O 0 $FSIMG:boot/freescale
	e2cp -v -G 0 -O 0 $ROOTDIR/images/tmp/linux/boot/freescale/fsl-lx216*.dtb $FSIMG:boot/freescale/

	# copy modules with a single invocation each for all directories and all
	# files, starting a process per file takes long
	cd $ROOTDIR/images/tmp/linux/
	find lib -xtype d -printf "$FSIMG:usr/%p\\0" | xargs -0 e2mkdir -G 0 -O 0
	# -p preserves mode and time, but also the owner: use fakeroot for root ownership
	find lib -xtype f -print0 | fakeroot e2cp -v -0 -a -p -s $ROOTDIR/images/tmp/linux -d $FSIMG:usr
}

function do_install_restool() {
	local FSIMG="$1"

	echo "Installing restool to rootfs"
	cd $ROOTDIR/build/restool/install/usr/bin
	# -p preserves mode and time, but also the owner: use fakeroot for root ownership
	fakeroot e2cp -p ls-append-dpl ls-main restool $FSIMG:/usr/bin/
	cd $ROOTDIR/
	e2ln images/tmp/$ROOTFS.ext4:/usr/bin/ls-main /usr/bin/ls-addmux
	e2ln images/tmp/$ROOTFS.ext4:/usr/bin/ls-main /usr/bin/ls-addni
	e2ln images/tmp/$ROOTFS.ext4:/usr/bin/ls-main /usr/bin/ls-addsw
	e2ln images/tmp/$ROOTFS.ext4:/usr/bin/ls-main /usr/bin/ls-listmac
	e2ln images/tmp/$ROOTFS.ext4:/usr/bin/ls-main /usr/bin/ls-listni
}

function do_install_udev_rules() {
	local FSIMG="$1"

	find "$ROOTDIR/configs/linux" -type f -iname "*.rules" -printf "%f\0" | e2cp -v -G 0 -O 0 -P 644 -0 -s "$ROOTDIR/configs/linux" -d "$FSIMG:/etc/udev/rules.d"
}

function do_allocate_disk_image() {
	local IMAGE="$1"
	local PART1_SIZE=$2

	rm -f $IMAGE
	truncate -s 64M $IMAGE
	truncate -s +$PART1_SIZE $IMAGE

	parted --script $IMAGE mklabel msdos mkpart primary 64MiB $((64*1024*1024+PART1_SIZE-1))B
}

echo "Assembling rootfs"
do_install_kernel $ROOTDIR/images/tmp/$ROOTFS.ext4
do_install_restool $ROOTDIR/images/tmp/$ROOTFS.ext4
do_install_udev_rules $ROOTDIR/images/tmp/$ROOTFS.ext4

# collect generated images
declare -a IMAGES

echo "Assembling disk images"
do_allocate_disk_image $ROOTDIR/images/tmp/$ROOTFS.img $ROOTFS_SIZE
ROOTFS_IMG_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/$ROOTFS.img)

# generate extlinux.conf after partition table, to pick up generated random partuuid
do_generate_extlinux_conf $ROOTDIR/images/tmp/extlinux/extlinux.conf $ROOTDIR/images/tmp/$ROOTFS.img 1
do_install_extlinux_conf $ROOTDIR/images/tmp/extlinux/extlinux.conf $ROOTDIR/images/tmp/$ROOTFS.ext4
dd if=$ROOTDIR/images/tmp/$ROOTFS.ext4 of=$ROOTDIR/images/tmp/$ROOTFS.img bs=1M seek=64 conv=notrunc status=none

# add default prefix for short DPL/DPC variables
if [[ ! $DPL =~ / ]]; then
	DPL="${SOC,,}/${SOC^^}-${MODULE^^}/$DPL"
fi
if [[ ! $DPC =~ / ]]; then
	DPC="${SOC,,}/${SOC^^}-${MODULE^^}/$DPC"
fi

# select MC firmware file
MC=`ls $ROOTDIR/build/qoriq-mc-binary/lx216?a/ | grep -v sha256sum | cut -f1`
MC=`ls $ROOTDIR/build/qoriq-mc-binary/lx216?a/${MC}`

# record a region in the flashrom layout file of the image being populated
# LAYOUT must be set, no-op otherwise
# usage: do_layout_add <name> <offset in 512-byte blocks> <size in bytes>
do_layout_add() {
	[ -n "${LAYOUT}" ] || return 0
	local NAME="$1"
	local START=$(($2 * 512))
	local SIZE=$3

	[ ${SIZE} -gt 0 ] || return 0
	printf "%08x:%08x %s\n" ${START} $((START + SIZE - 1)) "${NAME}" >> "${LAYOUT}"
}

# shared function for placing artifacts in boot image
do_populate_bootimg_64M() {
	local IMG="$1"
	local BOOTSOURCE="$2"
	local LAYOUT="$3"

	local PBL_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/bl2.pbl)
	if [[ ${BOOTSOURCE} == sdhc* ]]; then
		# RCW+PBI+BL2 at 0x1000 (block 0x8)
		if [ $PBL_SIZE -gt $((1024*1024 - 8*512)) ]; then
			echo "ERROR: PBL too large"
			return 1
		fi
		dd if=$ROOTDIR/images/tmp/atf/bl2.pbl of=images/${IMG} bs=512 seek=8 conv=notrunc status=none
	elif [ "${BOOTSOURCE}" = "xspi" ]; then
		# RCW+PBI+BL2 at 0x0000000 (block 0x0000)
		if [ $PBL_SIZE -gt $((1024*1024)) ]; then
			echo "ERROR: PBL too large"
			return 1
		fi
		dd if=$ROOTDIR/images/tmp/atf/bl2.pbl of=images/${IMG} bs=512 seek=0 conv=notrunc status=none
	fi
	do_layout_add pbl 0 ${PBL_SIZE}

	# FIP (BL31+BL32+BL33) at 0x0100000 (block 0x800)
	local FIP_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/fip.bin)
	if [ $FIP_SIZE -gt $((4*1024*1024)) ]; then
		echo "ERROR: FIP too large"
		return 1
	fi
	dd if=$ROOTDIR/images/tmp/atf/fip.bin of=images/${IMG} bs=512 seek=2048 conv=notrunc status=none
	do_layout_add fip 2048 ${FIP_SIZE}

	# U-Boot environment at 0x0500000 (block 0x2800), redundant copy at 0x0510000 (block 0x2880)
	dd if=/dev/zero of=images/${IMG} bs=512 seek=10240 conv=notrunc count=256 status=none
	do_layout_add env 10240 $((256*512))

	# DDR PHY FIP at 0x0800000 (block 0x4000)
	dd if=$ROOTDIR/images/tmp/atf/ddr_fip.bin of=images/${IMG} bs=512 seek=16384 conv=notrunc status=none
	do_layout_add ddr_fip 16384 $(stat -c "%s" $ROOTDIR/images/tmp/atf/ddr_fip.bin)

	# Fuse header FIP at 0x0880000 (block 0x4400)
	if [ "x$SECURE" == "xtrue" ]; then
		dd if=$ROOTDIR/images/tmp/atf/fuse_fip.bin of=images/${IMG} bs=512 seek=17408 conv=notrunc status=none
		do_layout_add fuse_fip 17408 $(stat -c "%s" $ROOTDIR/images/tmp/atf/fuse_fip.bin)
	fi

	# DPAA2-MC at 0x0a00000 (block 0x5000)
	dd if=${MC} of=images/${IMG} bs=512 seek=20480 conv=notrunc status=none
	do_layout_add mc 20480 $(stat -c "%s" ${MC})

	# DPAA2 DPL at 0x0d00000 (block 0x6800)
	dd if=$ROOTDIR/build/mc-utils/config/${DPL} of=images/${IMG} bs=512 seek=26624 conv=notrunc status=none
	do_layout_add dpl 26624 $(stat -c "%s" $ROOTDIR/build/mc-utils/config/${DPL})

	# DPAA2 DPC at 0x0e00000 (block 0x7000)
	dd if=$ROOTDIR/build/mc-utils/config/${DPC} of=images/${IMG} bs=512 seek=28672 conv=notrunc status=none
	do_layout_add dpc 28672 $(stat -c "%s" $ROOTDIR/build/mc-utils/config/${DPC})

	# DTB at 0x0f00000 (block 0x7800)
	dd if=$ROOTDIR/images/tmp/linux/boot/${DEFAULT_FDT_FILE} of=images/${IMG} bs=512 seek=30720 conv=notrunc status=none
	do_layout_add dtb 30720 $(stat -c "%s" $ROOTDIR/images/tmp/linux/boot/${DEFAULT_FDT_FILE})

	# Kernel at 0x1000000 (block 0x8000)
	local KERNEL_SIZE=$(stat -c "%s" $ROOTDIR/build/linux/kernel-lx2160acex7.itb)
	if [ $KERNEL_SIZE -gt $((48*1024*1024)) ]; then
		echo "ERROR: Kernel too large"
		return 1
	fi
	dd if=$ROOTDIR/build/linux/kernel-lx2160acex7.itb of=images/${IMG} bs=512 seek=32768 conv=notrunc status=none
	do_layout_add kernel 32768 ${KERNEL_SIZE}
}

# shared function for placing artifacts in dense boot image 4mb size
do_populate_bootimg_4M() {
	local IMG="$1"
	local BOOTSOURCE="$2"
	local LAYOUT="$3"

	local PBL_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/bl2.pbl)
	if [[ ${BOOTSOURCE} == sdhc* ]]; then
		# RCW+PBI+BL2 at 0x1000 (block 0x8)
		if [ $PBL_SIZE -gt $((128*1024 - 8*512)) ]; then
			echo "ERROR: PBL too large"
			return 1
		fi
		dd if=$ROOTDIR/images/tmp/atf/bl2.pbl of=images/${IMG} bs=512 seek=8 conv=notrunc status=none
	elif [ "${BOOTSOURCE}" = "xspi" ]; then
		# RCW+PBI+BL2 at 0x0000000 (block 0x0000)
		if [ $PBL_SIZE -gt $((128*1024)) ]; then
			echo "ERROR: PBL too large"
			return 1
		fi
		dd if=$ROOTDIR/images/tmp/atf/bl2.pbl of=images/${IMG} bs=512 seek=0 conv=notrunc status=none
	fi
	do_layout_add pbl 0 ${PBL_SIZE}

	# DDR PHY FIP at 0x0020000 (block 0x100)
	local DDR_FIP_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/ddr_fip.bin)
	if [ $DDR_FIP_SIZE -gt $((128*1024)) ]; then
		echo "ERROR: DDR FIP too large"
		return 1
	fi
	dd if=$ROOTDIR/images/tmp/atf/ddr_fip.bin of=images/${IMG} bs=512 seek=256 conv=notrunc status=none
	do_layout_add ddr_fip 256 ${DDR_FIP_SIZE}

	# FIP (BL31+BL32+BL33) at 0x0040000 (block 0x200)
	local FIP_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/fip.bin)
	if [ $FIP_SIZE -gt $((1728*1024)) ]; then
		echo "ERROR: FIP too large"
		return 1
	fi
	dd if=$ROOTDIR/images/tmp/atf/fip.bin of=images/${IMG} bs=512 seek=512 conv=notrunc status=none
	do_layout_add fip 512 ${FIP_SIZE}

	# U-Boot environment at 0x01F0000 (block 0xf80)
	dd if=/dev/zero of=images/${IMG} bs=512 seek=3968 conv=notrunc count=128 status=none
	do_layout_add env 3968 $((128*512))

	# Fuse header FIP at 0x0200000 (block 0x1000)
	if [ "x$SECURE" == "xtrue" ]; then
		local FUSE_FIP_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/atf/fuse_fip.bin)
		if [ $FUSE_FIP_SIZE -gt $((128*1024)) ]; then
			echo "ERROR: FUSE FIP too large"
			return 1
		fi
		dd if=$ROOTDIR/images/tmp/atf/fuse_fip.bin of=images/${IMG} bs=512 seek=4096 conv=notrunc status=none
		do_layout_add fuse_fip 4096 ${FUSE_FIP_SIZE}
	fi

	# DPAA2-MC at 0x0220000 (block 0x1100)
	local MC_SIZE=$(stat -c "%s" ${MC})
	if [ $MC_SIZE -gt $((1792*1024)) ]; then
		echo "ERROR: MC FW too large"
		return 1
	fi
	dd if=${MC} of=images/${IMG} bs=512 seek=4352 conv=notrunc status=none
	do_layout_add mc 4352 ${MC_SIZE}

	# DTB at 0x03e0000 (block 0x1f00)
	local DTB_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/linux/boot/${DEFAULT_FDT_FILE})
	if [ $DTB_SIZE -gt $((100*1024)) ]; then
		echo "ERROR: DTB too large"
		return 1
	fi
	dd if=$ROOTDIR/images/tmp/linux/boot/${DEFAULT_FDT_FILE} of=images/${IMG} bs=512 seek=7936 conv=notrunc status=none
	do_layout_add dtb 7936 ${DTB_SIZE}

	# DPAA2-MC Signature at 0x03f9000 (block 0x1fc8)
	dd if=/dev/zero of=images/${IMG} bs=512 seek=8136 conv=notrunc count=8 status=none
	do_layout_add mc_sig 8136 $((8*512))

	# DPAA2 DPC Signature at 0x03fa000 (block 0x1fd0)
	dd if=/dev/zero of=images/${IMG} bs=512 seek=8144 conv=notrunc count=8 status=none
	do_layout_add dpc_sig 8144 $((8*512))

	# DPAA2 DPL Signature at 0x03fb000 (block 0x1fd8)
	dd if=/dev/zero of=images/${IMG} bs=512 seek=8152 conv=notrunc count=8 status=none
	do_layout_add dpl_sig 8152 $((8*512))

	# DPAA2 DPC at 0x03fc000 (block 0x1fe0)
	local DPC_SIZE=$(stat -c "%s" $ROOTDIR/build/mc-utils/config/${DPC})
	if [ $DPC_SIZE -gt $((2*1024)) ]; then
		echo "ERROR: DPC too large"
		return 1
	fi
	dd if=$ROOTDIR/build/mc-utils/config/${DPC} of=images/${IMG} bs=512 seek=8160 conv=notrunc status=none
	do_layout_add dpc 8160 ${DPC_SIZE}

	# DPAA2 DPL at 0x03fc800 (block 0x1fe4)
	local DPL_SIZE=$(stat -c "%s" $ROOTDIR/build/mc-utils/config/${DPL})
	if [ $DPL_SIZE -gt $((14*1024)) ]; then
		echo "ERROR: DPL too large"
		return 1
	fi
	dd if=$ROOTDIR/build/mc-utils/config/${DPL} of=images/${IMG} bs=512 seek=8164 conv=notrunc status=none
	do_layout_add dpl 8164 ${DPL_SIZE}

	# no Kernel
}

# generate SD boot image
if ([ "${BOOTSOURCE}" = "auto" ] || [[ ${BOOTSOURCE} == sdhc1 ]]); then
	echo "Assembling SD Boot Image"
	cd $ROOTDIR/

	IMG=${SOC,,}_rev${CPU_REVISION}_${MODULE,,}_${BOARD,,}_sd_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}-${REPO_PREFIX}.img
	cp --sparse=always $ROOTDIR/images/tmp/$ROOTFS.img images/${IMG}
	do_populate_bootimg_${FLASH_SIZE} "${IMG}" sdhc ""

	IMAGES+=("images/${IMG}")
fi

# generate eMMC boot image
if ([ "${BOOTSOURCE}" = "auto" ] || [[ ${BOOTSOURCE} == sdhc2 ]]); then
	echo "Assembling eMMC Boot Image"
	cd $ROOTDIR/

	IMG=${SOC,,}_rev${CPU_REVISION}_${MODULE,,}_${BOARD,,}_emmc_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}-${REPO_PREFIX}.img
	cp --sparse=always $ROOTDIR/images/tmp/$ROOTFS.img images/${IMG}
	do_populate_bootimg_${FLASH_SIZE} "${IMG}" sdhc ""

	IMAGES+=("images/${IMG}")
fi

# generate SPI boot image
if ([ "${BOOTSOURCE}" = "auto" ] || [ "${BOOTSOURCE}" = "xspi" ]); then
	echo "Assembling XSPI Boot Image"
	cd $ROOTDIR/

	XSPI_IMG=${SOC,,}_rev${CPU_REVISION}_${MODULE,,}_${BOARD,,}_xspi_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}-${REPO_PREFIX}.img
	if [ "${BOOTFLASH}" = "secondary" ]; then
		XSPI_IMG=${SOC,,}_rev${CPU_REVISION}_${MODULE,,}_${BOARD,,}_xspi_backup_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}-${REPO_PREFIX}.img
	fi
	rm -rf $ROOTDIR/images/${XSPI_IMG}
	truncate -s ${FLASH_SIZE} $ROOTDIR/images/${XSPI_IMG}

	XSPI_LYO="${XSPI_IMG%.img}.layout"
	: > "$ROOTDIR/images/${XSPI_LYO}"

	do_populate_bootimg_${FLASH_SIZE} "${XSPI_IMG}" xspi "$ROOTDIR/images/${XSPI_LYO}"

	IMAGES+=("images/${XSPI_IMG}")
	IMAGES+=("images/${XSPI_LYO}")
fi

# generate auto boot image (sd + emmc + xspi)
if [ "${BOOTSOURCE}" = "auto" ]; then
	echo "Assembling SD Auto Boot Image"
	cd $ROOTDIR/

	# generate partition 1 for boot image
	# rootfs image + xspi image of flash size + one block for xspi layout file
	BOOTPART_SIZE=$((ROOTFS_IMG_SIZE + ${FLASH_SIZE%M}*1024*1024 + 4096))
	# add 5% free space, plus 1M for filesystem metadata
	BOOTPART_SIZE=$((BOOTPART_SIZE + BOOTPART_SIZE/20 + 1024*1024))
	# round up to 4k, the max of fs block size and sd sector size
	BOOTPART_SIZE=$(( (BOOTPART_SIZE + 4095) / 4096 * 4096 ))
	rm -f $ROOTDIR/images/tmp/boot.part
	truncate -s $BOOTPART_SIZE $ROOTDIR/images/tmp/boot.part
	# few static files only: no journal, no resize or root reserve, minimum inodes
	mkfs.ext4 -b 4096 -O ^has_journal,^resize_inode -m 0 -N 16 -F $ROOTDIR/images/tmp/boot.part
	BOOTPART_SIZE=$(stat -c "%s" $ROOTDIR/images/tmp/boot.part)

	# generate boot image
	IMG=${SOC,,}_rev${CPU_REVISION}_${MODULE,,}_${BOARD,,}_multi_${CPU_SPEED}_${BUS_SPEED}_${DDR_SPEED}_${SERDES}-${REPO_PREFIX}.img
	rm -rf $ROOTDIR/images/${IMG}
	do_allocate_disk_image $ROOTDIR/images/${IMG} $BOOTPART_SIZE

	if [ "${BOOTFLASH}" = "secondary" ]; then
		e2cp -G 0 -O 0 $ROOTDIR/images/${XSPI_IMG} $ROOTDIR/images/tmp/boot.part:/xspi_backup.img
		e2cp -G 0 -O 0 $ROOTDIR/images/${XSPI_LYO} $ROOTDIR/images/tmp/boot.part:/xspi_backup.layout
	else
		e2cp -G 0 -O 0 $ROOTDIR/images/${XSPI_IMG} $ROOTDIR/images/tmp/boot.part:/xspi.img
		e2cp -G 0 -O 0 $ROOTDIR/images/${XSPI_LYO} $ROOTDIR/images/tmp/boot.part:/xspi.layout
	fi

	do_populate_bootimg_${FLASH_SIZE} "${IMG}" sdhc

	# Copy boot image of flash size excluding MBR to rootfs image, making it bootable
	dd if=images/${IMG} of=$ROOTDIR/images/tmp/$ROOTFS.img bs=512 seek=1 skip=1 count=$((${FLASH_SIZE%M}*1024*1024/512 - 1)) conv=notrunc status=none

	# Copy rootfs image as a file into boot image for eMMC installation
	e2cp -G 0 -O 0 $ROOTDIR/images/tmp/$ROOTFS.img $ROOTDIR/images/tmp/boot.part:/emmc.img
	dd if=$ROOTDIR/images/tmp/boot.part of=$ROOTDIR/images/${IMG} bs=1M seek=64 status=none

	IMAGES+=("images/${IMG}")
fi

# print compiler cache statistics when enabled and available
if [ -z "${CCACHE_DISABLE+x}" ] && which ccache 2>&1 >/dev/null; then
	echo "Compiler cache statistics:"
	ccache -s
fi

# list generated images
for IMG in ${IMAGES[@]}; do
	echo "Generated ${IMG}"
done
