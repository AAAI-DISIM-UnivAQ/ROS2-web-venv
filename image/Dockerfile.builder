# Builder environment for the ros2jazzy unkernel image.
#
# Runs on the host's native architecture (arm64 on Apple Silicon, amd64 on
# Windows 11/WSL2 and most Linux PCs): unkernel's own build supports Linux
# x86-64 and arm64. Only the ROS 2 install step executes arm64 binaries, which
# on an amd64 host goes through QEMU (binfmt, set up by build.sh).
#
# Toolchain required by unkernel's ./setup.sh: Zig 0.16, Node.js >= 24 (JSPI),
# clang/lld/llvm >= 21 with the WebAssembly target, plus the usual build tools.
# If setup.sh reports something missing, add it here.

FROM debian:trixie

ARG ZIG_VERSION=0.16.0
# Node major: JSPI (WebAssembly.Suspending) must be on by default, which
# Node 24 lacks (flag only). unkernel's own CI builds with Node 26.
ARG NODE_MAJOR=26
ARG LLVM_VERSION=21

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential git curl wget ca-certificates gnupg lsb-release \
      python3 python3-venv xz-utils lz4 zstd \
      e2fsprogs cpio rsync sudo pkg-config autoconf automake libtool \
      uuid-dev liblz4-dev libzstd-dev zlib1g-dev liblzma-dev file jq \
      cmake ninja-build flex bison bc m4 bzip2 patch perl gzip tar \
    && rm -rf /var/lib/apt/lists/*

# LLVM/clang from apt.llvm.org (Debian trixie ships an older clang). The
# repository is added by hand: apt.llvm.org's llvm.sh relies on
# add-apt-repository (software-properties-common), which trixie does not have.
RUN curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key \
      | gpg --dearmor -o /usr/share/keyrings/apt.llvm.org.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/apt.llvm.org.gpg] http://apt.llvm.org/trixie/ llvm-toolchain-trixie-${LLVM_VERSION} main" \
      > /etc/apt/sources.list.d/llvm.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
      "clang-${LLVM_VERSION}" "lld-${LLVM_VERSION}" "llvm-${LLVM_VERSION}" \
    && rm -rf /var/lib/apt/lists/*
# Unversioned names (clang, clang++, ld.lld, wasm-ld, llvm-ar, ...) first on PATH
ENV PATH=/usr/lib/llvm-${LLVM_VERSION}/bin:$PATH

# Zig and Node.js: official tarballs for the build machine's architecture
RUN set -eu; \
    case "$(uname -m)" in \
      x86_64)  ZARCH=x86_64;  NARCH=x64 ;; \
      aarch64) ZARCH=aarch64; NARCH=arm64 ;; \
      *) echo "unsupported build architecture $(uname -m)" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "https://ziglang.org/download/${ZIG_VERSION}/zig-${ZARCH}-linux-${ZIG_VERSION}.tar.xz" \
      | tar -xJ -C /opt; \
    ln -s "/opt/zig-${ZARCH}-linux-${ZIG_VERSION}/zig" /usr/local/bin/zig; \
    NODE_TAR="$(curl -fsSL "https://nodejs.org/dist/latest-v${NODE_MAJOR}.x/SHASUMS256.txt" \
      | awk -v s="-linux-${NARCH}.tar.xz" '$2 ~ s"$" {print $2; exit}')"; \
    [ -n "$NODE_TAR" ] || { echo "no Node ${NODE_MAJOR}.x build for ${NARCH}" >&2; exit 1; }; \
    curl -fsSL "https://nodejs.org/dist/latest-v${NODE_MAJOR}.x/${NODE_TAR}" | tar -xJ -C /opt; \
    for b in node npm npx; do \
      ln -s "/opt/${NODE_TAR%.tar.xz}/bin/$b" "/usr/local/bin/$b"; \
    done; \
    node --version; \
    node -e 'process.exit(typeof WebAssembly.Suspending === "function" ? 0 : 1)' \
      || { echo "Node $(node --version) has no JSPI" >&2; exit 1; }

# unkernel's setup.sh does not run as root: build as "builder", with
# passwordless sudo for the one step that needs it (chroot install of ROS 2).
RUN useradd -m -u 1000 -s /bin/bash builder \
    && echo 'builder ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/builder \
    && chmod 440 /etc/sudoers.d/builder

USER builder
WORKDIR /home/builder
