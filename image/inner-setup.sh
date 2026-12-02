#!/usr/bin/env bash
# image/inner-setup.sh: unkernel at $UNKERNEL_REF in /cache/unkernel, built
# with its ./setup.sh (toolchain, kernels, base bundle; resumes where it
# stopped). Sourced by inner-build.sh and inner-page.sh in the container.
: "${UNKERNEL_REF:?}"
export JOBS="${JOBS:-$(nproc)}"
src=/cache/unkernel
if [ ! -d "$src/.git" ]; then
  printf '\033[1;34m==> %s\033[0m\n' "Cloning unkernel"
  git clone https://github.com/pithings/unkernel.git "$src"
fi
cd "$src"
git fetch -q origin
git checkout -q --force "$UNKERNEL_REF"   # also undoes a previous run's patch
printf '\033[1;34m==> %s\033[0m\n' "unkernel $(git rev-parse --short HEAD): ./setup.sh (first run ~15 min, then incremental)"
./setup.sh
