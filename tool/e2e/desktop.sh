#!/usr/bin/env bash
# The real desktop app in a virtual screen, with a home of its own and the stand-in agent. Prints what a phone pairs with.
#   tool/e2e/desktop.sh path/to/terminalvibe-native [folder]
# Ends with its process: Ctrl+C, or kill what is in <folder>/pids.
set -euo pipefail
app=$(realpath "${1:?the desktop program, terminalvibe-native}")
dir=${2:-$(mktemp -d)}
here=$(cd "$(dirname "$0")" && pwd)
export HOME=$dir/home
port=${PORT:-17690}
mkdir -p "$HOME/.terminalvibe" "$HOME/projects/hello" "$HOME/bin"
key=e2e0123456789abcdef01234
echo "{\"port\":$port,\"enabled\":true,\"token\":\"$key\"}" > "$HOME/.terminalvibe/mobile.json"
printf 'fn main() {\n    println!("Hello");\n}\n' > "$HOME/projects/hello/main.rs"
git -C "$HOME/projects/hello" init -q -b main 2>/dev/null || true
cp "$here/claude" "$HOME/bin/claude"
# Nothing of this computer's gets in: no sign-ins, and no agent but the stand-in. A real one would answer the tests' messages.
for f in .bash_profile .bashrc .profile; do echo 'export PATH=$HOME/bin:/usr/sbin:/usr/bin:/sbin:/bin' > "$HOME/$f"; done
clean=(env -i HOME="$HOME" PATH="$HOME/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin" SHELL=/bin/bash LANG=C.UTF-8 USER=tester DISABLE_AUTOUPDATER=1)
for how in -c -lc -ic; do
  got=$("${clean[@]}" bash $how 'command -v claude' 2>/dev/null </dev/null || true)
  [ "$got" = "$HOME/bin/claude" ] || { echo "bash $how finds another claude: '$got'. Not starting." >&2; exit 1; }
done
cd "$HOME/projects/hello"
screen=${SCREEN:-97}
Xvfb ":$screen" -screen 0 1280x800x24 -nolisten tcp >"$dir/xvfb.log" 2>&1 &
echo $! > "$dir/pids"
sleep 1
"${clean[@]}" DISPLAY=":$screen" "$app" >"$dir/desktop.log" 2>&1 &
echo $! >> "$dir/pids"
for _ in $(seq 60); do
  curl -sf --noproxy '*' -H "Authorization: Bearer $key" "http://127.0.0.1:$port/api/ping" >/dev/null && break
  sleep 0.5
done
curl -sf --noproxy '*' -H "Authorization: Bearer $key" "http://127.0.0.1:$port/api/ping" >/dev/null || { echo "The desktop didn't start:"; cat "$dir/desktop.log"; exit 1; } >&2
echo "TV_E2E_URL=http://127.0.0.1:$port TV_E2E_TOKEN=$key TV_E2E_DIR=$dir"
