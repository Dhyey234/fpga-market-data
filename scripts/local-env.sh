# Source from the repository root.
tool_root="$(pwd)/.tools/root"
if [ -d "$tool_root/usr/bin" ]; then
    export PATH="$tool_root/usr/bin:$PATH"
    export LD_LIBRARY_PATH="$tool_root/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    if [ -x "$tool_root/usr/bin/verilator" ]; then
        export VERILATOR_ROOT="$tool_root/usr/share/verilator"
    fi
fi
