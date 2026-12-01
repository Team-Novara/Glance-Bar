#!/usr/bin/env bash
set -euo pipefail

executable=/usr/bin/glance-bar
desktop='/usr/share/applications/Glance Bar.desktop'

installed_pid() {
  local pid
  for pid in $(pgrep -u "$UID" -x glance-bar); do
    if [[ $(readlink "/proc/$pid/exe") == "$executable" ]]; then
      echo "$pid"
      return 0
    fi
  done
  return 1
}

# The nested invocation runs as the invoking user on an isolated X11 desktop.
if [[ ${1:-} == --desktop ]]; then
  openbox >"$XDG_RUNTIME_DIR/openbox.log" 2>&1 &
  wm_pid=$!
  app_pid=''
  player_pid=''
  profile="$XDG_RUNTIME_DIR/mpris-methods.profile"
  stdbuf -oL dbus-monitor --session --profile "type='method_call',interface='org.freedesktop.DBus',member='ListNames'" \
    "type='method_call',path='/org/mpris/MediaPlayer2',interface='org.freedesktop.DBus.Properties'" > "$profile" &
  monitor_pid=$!
  cleanup_desktop() {
    if [[ -n "$app_pid" ]]; then
      timeout 12s /usr/bin/python3 "$(dirname "$0")/diagnose-packaged-mpris.py" "$app_pid" "$profile" || true
    fi
    if [[ -n "$player_pid" ]]; then kill "$player_pid" 2>/dev/null || true; fi
    kill "$monitor_pid" 2>/dev/null || true
    if [[ -n "$app_pid" && $(readlink "/proc/$app_pid/exe") == "$executable" ]]; then
      kill "$app_pid" 2>/dev/null || true
    fi
    kill "$wm_pid" 2>/dev/null || true
    wait "$wm_pid" 2>/dev/null || true
  }
  trap cleanup_desktop EXIT
  if [[ ${MPRIS_VALIDATION:-0} == 1 ]]; then
    # Enable the native WebKit accessibility bridge before the product starts.
    unset NO_AT_BRIDGE
    gsettings set org.gnome.desktop.interface toolkit-accessibility true
    gdbus call --session --dest org.a11y.Bus --object-path /org/a11y/bus \
      --method org.freedesktop.DBus.Properties.Set org.a11y.Status IsEnabled '<true>'
  fi
  if [[ ${REPLAY_TIMING:-} == before-launch ]]; then
    track="$XDG_RUNTIME_DIR/early.flac"
    ffmpeg -nostdin -loglevel error -f lavfi -i anullsrc=r=22050:cl=mono -t 60 \
      -metadata title="Glance validation track" -metadata artist="MPRIS fixture" "$track"
    vlc --intf=dummy --extraintf=dbus --no-one-instance --no-video --aout=dummy --loop "$track" </dev/null &
    player_pid=$!
    for ((i=0; i<40; i++)); do
      if [[ $(playerctl --player=vlc metadata xesam:title 2>/dev/null) == "Glance validation track" ]]; then break; fi
      sleep .25
    done
    [[ $(playerctl --player=vlc metadata xesam:title) == "Glance validation track" ]]
    echo "VLC exposed its track before GIO launched the installed product."
  fi
  gio launch "$desktop"
  for ((i=0; i<45; i++)); do
    kill -0 "$wm_pid"
    if [[ -z "$app_pid" ]]; then app_pid=$(installed_pid || true); fi
    if [[ -n "$app_pid" ]]; then
      [[ $(readlink "/proc/$app_pid/exe") == "$executable" ]]
      if xdotool search --all --onlyvisible --pid "$app_pid" --name '^Glance Bar$' >/dev/null; then
        sleep 3
        [[ $(readlink "/proc/$app_pid/exe") == "$executable" ]]
        xdotool search --all --onlyvisible --pid "$app_pid" --name '^Glance Bar$' >/dev/null
        echo "$desktop launched $executable (PID $app_pid), which owns a visible Glance Bar window under X11."
        if [[ ${MPRIS_VALIDATION:-0} == 1 ]]; then
          timeout --kill-after=5s 150s /usr/bin/python3 "$(dirname "$0")/smoke-installed-mpris.py" "$app_pid"
        fi
        exit 0
      fi
    fi
    sleep 1
  done
  echo "Timed out waiting for the installed product window." >&2
  exit 1
fi

package=$(realpath "${1:?pass the deb path}")
name=$(dpkg-deb -f "$package" Package)
[[ "$name" == glance-bar && $(dpkg-deb -f "$package" Architecture) == amd64 ]]
if [[ -e "$executable" || -e "$desktop" ]] || dpkg-query -W -f='${db:Status-Status}' "$name" 2>/dev/null | grep -qx installed; then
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
files=$(dpkg-query -L "$name")
grep -Fx "$executable" <<< "$files"
grep -Fx "$desktop" <<< "$files"
if grep -Fxq '/usr/bin/app' <<< "$files"; then
  echo "The package still claims the generic /usr/bin/app." >&2
  exit 1
fi
[[ -x "$executable" ]]
grep -Ex 'Exec=(/usr/bin/)?glance-bar( %[fFuU])?' "$desktop"
icon=$(sed -n 's/^Icon=//p' "$desktop")
[[ "$icon" =~ ^[A-Za-z0-9_.-]+$ ]]
icon_file="/usr/share/icons/hicolor/32x32/apps/$icon.png"
grep -Fx "$icon_file" <<< "$files"
[[ -s "$icon_file" ]]
export XDG_CONFIG_HOME="$state/config" XDG_DATA_HOME="$state/data" XDG_CACHE_HOME="$state/cache" XDG_RUNTIME_DIR="$state/runtime"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"
mkdir -m 700 "$XDG_RUNTIME_DIR"
export GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 WEBKIT_DISABLE_DMABUF_RENDERER=1
if ! bwrap --ro-bind / / --unshare-user /usr/bin/true >/dev/null 2>&1; then
  # Some hosted images restrict unprivileged user namespaces via AppArmor.
  export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
  echo "WebKit sandbox disabled for this isolated smoke process: user namespace probe failed."
fi
xvfb-run -a --server-args="-screen 0 1280x800x24" dbus-run-session -- bash "$0" --desktop
cleanup
trap - EXIT
[[ ! -e "$executable" && ! -e "$desktop" ]]
echo "Package purged. Installed executable removed."
