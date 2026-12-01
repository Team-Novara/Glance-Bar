#!/usr/bin/env bash
set -euo pipefail

# The nested invocation runs as the invoking user on an isolated X11 desktop.
if [[ ${1:-} == --desktop ]]; then
  openbox >"$XDG_RUNTIME_DIR/openbox.log" 2>&1 &
  wm_pid=$!
  /usr/bin/app &
  app_pid=$!
  cleanup_desktop() {
    kill "$app_pid" "$wm_pid" 2>/dev/null || true
    wait "$app_pid" "$wm_pid" 2>/dev/null || true
  }
  trap cleanup_desktop EXIT
  for ((i=0; i<45; i++)); do
    kill -0 "$app_pid" "$wm_pid"
    if xdotool search --all --onlyvisible --pid "$app_pid" --name '^Glance Bar$' >/dev/null; then
      sleep 3
      xdotool search --all --onlyvisible --pid "$app_pid" --name '^Glance Bar$' >/dev/null
      echo "Installed /usr/bin/app (PID $app_pid) owns a visible Glance Bar window under X11."
      exit 0
    fi
    sleep 1
  done
  echo "Timed out waiting for the installed product window." >&2
  exit 1
fi

package=$(realpath "${1:?pass the deb path}")
name=$(dpkg-deb -f "$package" Package)
[[ "$name" == glance-bar && $(dpkg-deb -f "$package" Architecture) == amd64 ]]
if [[ -e /usr/bin/app ]] || dpkg-query -W -f='${db:Status-Status}' "$name" 2>/dev/null | grep -qx installed; then
  echo "An installation already exists. Use a clean Ubuntu test machine." >&2
  exit 1
fi

state=$(mktemp -d)
cleanup() {
  sudo apt-get purge -y "$name" >/dev/null
  rm -rf "$state"
}
trap cleanup EXIT
sudo apt-get install -y "$package"
dpkg-query -L "$name" | grep -Fx /usr/bin/app
[[ -x /usr/bin/app ]]
export XDG_CONFIG_HOME="$state/config" XDG_DATA_HOME="$state/data" XDG_RUNTIME_DIR="$state/runtime"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
mkdir -m 700 "$XDG_RUNTIME_DIR"
export GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 WEBKIT_DISABLE_DMABUF_RENDERER=1
if ! bwrap --ro-bind / / --unshare-user /usr/bin/true >/dev/null 2>&1; then
  # Some hosted images restrict unprivileged user namespaces via AppArmor.
  export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
  echo "WebKit sandbox disabled for this isolated smoke process: user namespace probe failed."
fi
dbus-run-session -- xvfb-run -a --server-args="-screen 0 1280x800x24" bash "$0" --desktop
cleanup
trap - EXIT
[[ ! -e /usr/bin/app ]]
echo "Package purged. Installed executable removed."
