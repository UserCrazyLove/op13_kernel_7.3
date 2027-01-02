# Shared by the 7.3.11 test drivers. Resolve before inspecting any build output.
port_base() {
    local group=$1 override=$2 staged=${OP13_PORT_DIR:-$root/out/ports-7311}/$1
    local base=${override:-$staged}
    if [[ -z $override && ! -d $base ]]; then
        base=$root/../port/$group
    fi
    if [[ ! -d $base ]]; then
        echo "Missing $group sources at $base. Run bash scripts/stage_ports_7311.sh $group or set ${group^^}_BASE." >&2
        return 1
    fi
    realpath "$base"
}

# Legacy repositories pin the complete source tree, including generated Kbuilds.
# A staged directory may live inside the kernel Git checkout. Ignore its parent.
copy_port() {
    local base=$1 dest=$2 commit=$3 tree=$4
    if [[ -e $base/.git || -f $base/HEAD ]] &&
        git -C "$base" rev-parse --verify -q "$commit^{commit}" >/dev/null; then
        test "$(git -C "$base" rev-parse "$commit^{tree}")" = "$tree"
        git -C "$base" archive "$commit" | tar -x -C "$dest"
        if [[ $# == 6 ]]; then
            # The legacy media repository added touch in a separate commit.
            test "$(git -C "$base" rev-parse "$5:touch")" = "$6"
            git -C "$base" archive "$5" touch | tar -x -C "$dest"
        fi
    else
        tar -C "$base" --exclude=.git --exclude=.op13-port -cf - . | tar -C "$dest" -xf -
    fi
}
