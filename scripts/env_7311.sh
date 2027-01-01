# Shared toolchain defaults for the Bash scripts that build Linux 7.3.11.
# Keep discovery local so sourcing this file leaves the caller's build state alone.
_op13_setup_llvm_7311() {
    local repo dir
    repo=$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) || return 1
    for dir in "${LLVM_DIR:-}" "$repo/toolchain/clang-r584948c" /usr/lib/llvm-22; do
        [[ -n $dir && -d $dir/bin ]] || continue
        if [[ ${PATH%%:*} != "$dir/bin" ]]; then
            export PATH="$dir/bin${PATH:+:$PATH}"
        fi
        if [[ -z ${LIBCLANG_PATH:-} && -d $dir/lib ]]; then
            LIBCLANG_PATH=$dir/lib
        fi
        break
    done
    if [[ -n ${LIBCLANG_PATH:-} ]]; then
        export LIBCLANG_PATH
    fi
}
_op13_setup_llvm_7311
unset -f _op13_setup_llvm_7311

export RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-1.98.1}
export LC_ALL=C.UTF-8
JOBS=${JOBS:-$(nproc 2>/dev/null || echo 12)}
