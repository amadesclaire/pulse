#!/bin/sh
# Run from workspace root with the freshly built CLI as argument.
set -eu
cli=$1
root=$PWD
tmp=$(mktemp -d "$root/tools/pulse_cli/.resident.XXXXXX")
fixture=apps/probe/main.blood
cleanup() {
    if [ -n "${pid:-}" ]; then
        "$cli" inspect --rpc '{"id":"q","method":"pulse.exit"}' || kill "$pid" || :
        wait "$pid" || :
    fi
    cd "$root"
    rm -rf "$tmp"
}
trap cleanup EXIT

"$cli" build macos -o "$tmp/dist" pulse_cli.main
"$tmp/dist"/app --help >/dev/null
grep '"binary":"app"' "$tmp/dist"/pulse_package.json
if "$cli" build apk -o "$tmp/unsupported" pulse_cli.main; then exit 1; fi
test ! -e "$tmp/unsupported/pulse_package.json"
mkdir -p "$tmp/apps/probe" "$tmp/tools"
cp workspace.blood "$tmp/"
cp -R packages "$tmp/"
cp -R tools/pulse_vm_service "$tmp/tools/"
cd "$tmp"
cat > apps/probe/package.blood <<'MANIFEST'
Package {
    name: "probe"
    entry: "probe.main"
    deps: [
        Dep { name: "pulse_vm_service" }
        Dep { name: "pulse_foundation" }
        Dep { name: "pulse_driver" }
        Dep { name: "pulse_widgets" }
        Dep { name: "pulse_display_list" }
        Dep { name: "pulse_rendering" }
        Dep { name: "pulse_text_input" }
    ]
}
MANIFEST
cp "$root/tools/pulse_cli/probe.fixture" "$fixture"
"$cli" run --hot probe.main &
pid=$!
for i in $(seq 1 100); do
    if "$cli" attach 2>/dev/null; then break; fi
    kill -0 "$pid"
    sleep 0.2
done
root() { "$cli" inspect --rpc '{"id":"r","method":"ext.flutter.inspector.getRootWidget"}'; }
root | grep 'before 0'
"$cli" inspect --rpc '{"id":"t","method":"ext.flutter.driver","params":{"command":"tap","finderType":"ByText","text":"before 0"}}' | grep '"isError":false'
root | grep 'before 1'
if "$cli" inspect --rpc '{"id":"x","method":"reloadSources","params":{"isolateId":"absent"}}'; then exit 1; fi
sed 's/before/after/' "$root/tools/pulse_cli/probe.fixture" > "$fixture"
"$cli" reload probe.main
root | grep 'after 1'
"$cli" inspect --rpc '{"id":"e","method":"ext.flutter.driver","params":{"command":"enter_text","text":"edited"}}' | grep '"isError":false'
root | grep 'edited' | grep 'after 1'
sed 's/after/done/' "$fixture" > "$fixture.next"
mv "$fixture.next" "$fixture"
"$cli" reload probe.main
root | grep 'done 1'
root | grep 'edited'
echo 'invalid source' >> "$fixture"
if "$cli" reload; then exit 1; fi
root | grep 'done 1'
root | grep 'edited'
"$cli" inspect --rpc '{"id":"q","method":"pulse.exit"}'
wait "$pid"
pid=
test ! -e build/pulse.sock
if "$cli" attach; then exit 1; fi
