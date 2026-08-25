#!/bin/bash

set -euo pipefail

fail() {
  echo "setup-workstation: $*" >&2
  exit 1
}

script_dir=$(cd "$(dirname "$0")" && pwd -P)
case "$script_dir" in
  */Try\ Omarchy.app/Contents/Resources/scripts)
    app=$(cd "$script_dir/../../.." && pwd -P)
    ;;
  */macos)
    repo_dir=$(cd "$script_dir/.." && pwd -P)
    app="$repo_dir/dist/Try Omarchy.app"
    ;;
  *)
    fail "cannot locate Try Omarchy.app from $script_dir"
    ;;
esac
[[ -d $app && ! -L $app ]] || fail "missing $app"

for command in nc open ssh; do
  command -v "$command" >/dev/null || fail "$command is required"
done

ssh_port=${OMARCHY_QEMU_SSH_PORT:-2222}
guest_user=${TRY_OMARCHY_GUEST_USER:-${USER:-}}
[[ $ssh_port =~ ^[0-9]+$ ]] && (( ssh_port >= 1024 && ssh_port <= 65535 )) || {
  fail "OMARCHY_QEMU_SSH_PORT must be between 1024 and 65535"
}
[[ $guest_user =~ ^[a-z_][a-z0-9_-]*$ ]] || {
  fail "set TRY_OMARCHY_GUEST_USER to the account created in Omarchy"
}

if [[ -n ${OMARCHY_QEMU_GPU_STATE_ROOT:-} ]]; then
  host_ssh_dir="$OMARCHY_QEMU_GPU_STATE_ROOT/ssh"
else
  [[ -n ${HOME:-} ]] || fail "HOME is unavailable"
  host_ssh_dir="$HOME/Library/Application Support/Try Omarchy/SSH"
fi
host_ssh_key="$host_ssh_dir/id_ed25519"

if ! nc -z 127.0.0.1 "$ssh_port" 2>/dev/null; then
  open_arguments=(-n --env "OMARCHY_QEMU_SSH_PORT=$ssh_port")
  if [[ -n ${OMARCHY_QEMU_GPU_STATE_ROOT:-} ]]; then
    open_arguments+=(--env "OMARCHY_QEMU_GPU_STATE_ROOT=$OMARCHY_QEMU_GPU_STATE_ROOT")
  fi
  open_arguments+=("$app" --args --run-qemu --auto-start)
  open "${open_arguments[@]}"
fi

echo "Waiting for Try Omarchy SSH on 127.0.0.1:$ssh_port."
echo "On a new VM, finish the visible Omarchy owner setup as user '$guest_user'."

ssh_options=(
  -i "$host_ssh_key"
  -p "$ssh_port"
  -o BatchMode=yes
  -o ConnectTimeout=2
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR
)

ready=0
for _ in {1..1800}; do
  if [[ -f $host_ssh_key ]] && nc -z 127.0.0.1 "$ssh_port" 2>/dev/null && \
    ssh "${ssh_options[@]}" "$guest_user@127.0.0.1" \
      'test -x /usr/local/bin/try-omarchy-workstation' 2>/dev/null; then
    ready=1
    break
  fi
  sleep 1
done
(( ready )) || fail "SSH did not become ready within 30 minutes"

remote_command=/usr/local/bin/try-omarchy-workstation
for argument in "$@"; do
  printf -v quoted_argument '%q' "$argument"
  remote_command+=" $quoted_argument"
done

echo "SSH is ready. Starting workstation setup."
exec ssh -t "${ssh_options[@]}" "$guest_user@127.0.0.1" "$remote_command"
