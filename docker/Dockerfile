FROM python:slim-trixie

# enable backports
RUN printf "deb http://deb.debian.org/debian trixie-backports main\n" >> /etc/apt/sources.list

# retry at least 3 times to succeed on sketchy connections
RUN printf 'Acquire::http { Proxy "%s"; };\n' $APTPROXY | tee -a /etc/apt/apt.conf.d/proxy

# apt proxy (optional)
ARG APTPROXY=
RUN printf 'Acquire::Retries 3;\n' | tee -a /etc/apt/apt.conf.d/retry || true

# prevent dpkg interactive dialogues
ENV DEBIAN_FRONTEND=noninteractive

# install updates
RUN set -e; \
	apt-get update; \
	apt-get upgrade -y; \
	:

# Install packages
RUN set -e; \
	apt-get update; \
	apt-get --no-install-recommends -y install \
		acpica-tools bc bison build-essential ca-certificates ccache cmake cpio debian-archive-keyring debootstrap device-tree-compiler dosfstools e2fsprogs e2tools fakeroot fdisk file flex gdb-multiarch git grub-common kmod libelf-dev libncurses-dev libssl-dev libyaml-dev lzop make meson mtools ninja-build p7zip p7zip-full pahole pandoc parted pkg-config qemu-system-arm rsync sudo tar u-boot-tools unzip wget xz-utils yamllint; \
	dpkg-architecture --is arm64 || apt-get --no-install-recommends -y install crossbuild-essential-arm64; \
	:

RUN set -e; \
	apt-get -y install --no-install-recommends libpython3-dev python3-pip python3-setuptools python3-wheel swig; \
	export CFLAGS="-DPyInt_AsLong=PyLong_AsLong -DPyString_FromString=PyUnicode_FromString -DPyString_AsString=PyBytes_AsString -Wno-error=implicit-function-declaration -Wno-error=int-conversion"; \
	pip3 install importlib-metadata; \
	pip3 install dtschema; \
	pip3 install cryptography; \
	pip3 install pyelftools; \
	:

RUN apt-get install -y python3-pyelftools

# build environment
WORKDIR /work
ENV KBUILD_BUILD_HOST=localhost
# compiler cache: always on PATH, disabled by default
ENV PATH=/usr/lib/ccache:$PATH CCACHE_DISABLE=1
# let sudo keep caller's path
RUN echo 'Defaults !secure_path' > /etc/sudoers.d/keep-path

# passwordless sudo for any user
RUN echo 'ALL ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/nopasswd

# placeholder unprivileged build user, with the same default uid/gid as entry.sh.
# entry.sh drops and recreates it with the uid/gid passed on the command line;
# tools bypassing entry.sh (e.g. devcontainer on docker) can use it directly.
RUN useradd -m -s /bin/bash -u 1000 -g 100 -G sudo build

COPY shflags /
COPY entry.sh /
ENTRYPOINT ["/bin/sh", "/entry.sh"]
