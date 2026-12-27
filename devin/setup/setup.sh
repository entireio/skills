#!/usr/bin/env bash
# Install, check, and remove Entire in a Devin environment.
# Works with the Bash 3.2 that ships with macOS.
set -euo pipefail

# Bump a version and its digests together. The digests come from checksums.txt
# in each GitHub release. Keeping them here, not fetching them, means a release
# that is changed later fails to install.
CLI_VERSION=0.14.1
GRAPH_VERSION=0.6.0
BRAIN_VERSION=0.7.0

digest() {
  case "$1" in
    cli_linux_amd64) echo c34d70b69a1ac4b4dfbf8122582f4f788b5dd35dda5c2da8b521fb122804eb73 ;;
    cli_linux_arm64) echo 4942283bcaa6886fec754696786362c1d67b2b376417bc5d9bc96bf76895d407 ;;
    cli_darwin_amd64) echo 766a189ab8e04fff5c9723b372d5c5f0806bf72e84be75d02ed8e661c9ee0aa0 ;;
    cli_darwin_arm64) echo fa2508148b53ef7c6639999b9fb39bde593fdcec03792e7cb6887b2a1622c751 ;;
    graph_linux_amd64) echo b1600fdfb6dfbbc1bd0b53ee319c6db87b5af5804206a6f7b1a105f3e97b87ca ;;
    graph_linux_arm64) echo f11f38f2b8625f83f911a177e7667648e01a37e7174b4fc1c36c392469c13c97 ;;
    graph_darwin_amd64) echo cc100d91043a9b3caa67fed827d8388ab81ab7f661bb4f361b1334e39775a8de ;;
    graph_darwin_arm64) echo 99a047aada9811c0cb9ed20925079d85ca41e8a9d1726b73cf8575622d0de10f ;;
    brain_linux_amd64) echo bea0d1d70d4fac22ab209fc78943603197e7db7f39fe92a2858ef8c2f8d6c0de ;;
    brain_linux_arm64) echo 68a9d88bfe569c29afe1902c1a13bbab7ef1981c4d40139c0d017f85234ac269 ;;
    brain_darwin_amd64) echo 4a247da32a79d03156ad207ed2353c57ac243eb92711a20f08bce7daa6ebd023 ;;
    brain_darwin_arm64) echo f56ffa8b84e6357c3196d512e5a5af2ec4c06a94990d2e6753675474ce30fa4b ;;
  esac
}

usage() {
  cat <<'EOF'
Install, check, and remove Entire in a Devin environment.

Before install, run a command as "setup.sh <command>". After it:

  entire devin install          Install the Entire CLI, Graph, and Brain at
                                pinned versions. Safe to run again
  entire devin install-capture  Install the Devin capture agent. Not available
                                yet
  entire devin check            Say what is missing and how to fix it. Changes
                                nothing. Exits 1 if there is something to fix
  entire devin check --tools    Check only the tools, for a snapshot build
  entire devin uninstall        Remove what install added

Environment:
  ENTIRE_DEVIN_PREFIX  Install under this directory. The default is /usr/local,
                       or ~/.local when /usr/local needs a password.
EOF
}

die() {
  echo "Error: $1" >&2
  [ $# -lt 2 ] || echo "Fix: $2" >&2
  exit 1
}

# --- Where things live -------------------------------------------------------
# Files go in $PREFIX/lib/entire-devin, with links in $PREFIX/bin. Uninstall
# removes a link only if it points into that directory.

SUDO=""
WANT_PREFIX=""

can_write() {
  local dir="$1"
  while [ ! -e "$dir" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir" ] && [ -w "$dir" ]
}

use_prefix() {
  PREFIX="$1"
  LIB="$PREFIX/lib/entire-devin"
  SUDO=""
  if can_write "$LIB" && can_write "$PREFIX/bin"; then return 0; fi
  if command -v sudo >/dev/null && sudo -n true 2>/dev/null; then SUDO=sudo; return 0; fi
  return 1
}

# The prefix that this copy was installed under, if it is an installed copy.
own_prefix() {
  local self="${BASH_SOURCE[0]}"
  [ ! -L "$self" ] || self=$(readlink "$self")
  case "$self" in /*/lib/entire-devin/bin/entire-devin) echo "${self%/lib/entire-devin/bin/entire-devin}" ;; esac
}

find_install() {
  local p
  if [ -n "$WANT_PREFIX" ]; then
    set -- "$WANT_PREFIX"
  else
    set -- /usr/local "$HOME/.local"
  fi
  for p in "$@"; do
    [ -d "$p/lib/entire-devin" ] || continue
    use_prefix "$p" || true
    return 0
  done
  return 1
}

as_owner() { ${SUDO:+"$SUDO"} "$@"; }

# --- Install -----------------------------------------------------------------

platform() {
  local os arch
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    *) die "this script supports Linux and macOS, not $(uname -s)." \
      "On Windows, install the CLI with: irm https://entire.com/install.ps1 -UseBasicParsing | iex" ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=amd64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *) die "Entire has no release for $(uname -m)." "Use an x86-64 or ARM64 machine." ;;
  esac
  echo "${os}_${arch}"
}

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

download_cli() {
  local file="entire_$1.tar.gz" want base
  want=$(digest "cli_$1")
  for base in https://install.entire.com https://github.com/entireio/cli/releases/download; do
    if curl -fsSL --proto '=https' --connect-timeout 10 --speed-limit 1024 --speed-time 30 \
      -o "$TMP/$file" "$base/v$CLI_VERSION/$file"; then
      [ "$(sha256 "$TMP/$file")" = "$want" ] ||
        die "$base served an Entire CLI $CLI_VERSION that does not match the pinned checksum. Nothing was installed." \
          "Do not work around this. Report it at https://github.com/entireio/skills/issues"
      tar -xzf "$TMP/$file" -C "$TMP" entire git-remote-entire
      return 0
    fi
    echo "Could not download from $base." >&2
  done
  die "could not download the Entire CLI $CLI_VERSION." \
    "Allow install.entire.com, or github.com and *.githubusercontent.com, in the network policy. Then run this again."
}

# A link or file with our name that we did not make belongs to someone else.
check_link() {
  local link="$PREFIX/bin/$1"
  if [ -L "$link" ]; then
    case "$(readlink "$link")" in "$LIB"/*) return 0 ;; esac
  elif [ ! -e "$link" ]; then
    return 0
  fi
  die "$link already exists and this script did not install it." \
    "Remove it, or set ENTIRE_DEVIN_PREFIX to another directory. Then run this again."
}

# Another user must not be able to swap a file that this script installs.
check_directories() {
  local dir
  [ ! -L "$LIB" ] || die "$LIB is a link." "Remove it, then run this again."
  for dir in "$PREFIX" "$PREFIX/bin" "$PREFIX/lib" "$LIB" "$LIB/bin"; do
    [ -d "$dir" ] || continue
    [ -z "$(find "$dir/." -prune -perm -0002)" ] ||
      die "any user can write to $dir." "Run: chmod o-w \"$dir\". Or set ENTIRE_DEVIN_PREFIX to another directory."
  done
}

install_file() {
  as_owner cp "$1" "$LIB/bin/.$2.new"
  as_owner chmod 755 "$LIB/bin/.$2.new"
  as_owner mv -f "$LIB/bin/.$2.new" "$LIB/bin/$2"
  as_owner ln -sfn "$LIB/bin/$2" "$PREFIX/bin/$2"
}

# The archive's pinned digest, then the digest of each program taken from it.
cli_record() { printf '%s\n' "$(digest "cli_$1")" "$(sha256 "$LIB/bin/entire")" "$(sha256 "$LIB/bin/git-remote-entire")"; }

installed_cli_is_current() {
  [ -x "$LIB/bin/entire" ] && [ -x "$LIB/bin/git-remote-entire" ] &&
    [ "$(cat "$LIB/cli.sha256" 2>/dev/null)" = "$(cli_record "$1")" ]
}

cli_version() { "$1" version 2>/dev/null | sed -n 's/^Entire CLI \([^ ]*\).*/\1/p' | head -n 1; }

# "plugin list" words its first line differently when no plugin is installed.
plugin_dir() {
  "$1" plugin list 2>/dev/null |
    sed -n -e 's/^Managed plugin directory: \(.*\)\/bin$/\1/p' -e 's/^No plugins installed in \(.*\)\/bin\.$/\1/p'
}

plugin_field() { sed -n "s/^$3: //p" "$1/pkg/$2/manifest.yml" 2>/dev/null | head -n 1; }

install_plugin() {
  local name="$1" version="$2" want cli="$LIB/bin/entire" dir log
  want=$(digest "${name}_$3")
  dir=$(plugin_dir "$cli")
  [ -n "$dir" ] || die "the Entire CLI did not report its plugin directory." "Run: entire plugin list"

  if [ "$(plugin_field "$dir" "$name" sha256)" = "$want" ] && [ -x "$dir/bin/entire-$name" ]; then
    echo "$name $version is already installed."
    return 0
  fi
  # Someone else's plugin stays as it is, whatever its version.
  if { [ -e "$dir/bin/entire-$name" ] || [ -L "$dir/bin/entire-$name" ]; } &&
    ! grep -qx "$name" "$LIB/plugins" 2>/dev/null; then
    echo "Kept your existing $name plugin. This script did not install it."
    return 0
  fi

  # The CLI checks the archive against the release's checksums.txt before it
  # unpacks it, so a changed release is caught here first.
  log="$TMP/$name.log"
  curl -fsSL --proto '=https' --connect-timeout 10 --max-time 60 -o "$TMP/$name.sums" \
    "https://github.com/entireio/entire-$name/releases/download/v$version/checksums.txt" ||
    die "could not download the checksums for the $name plugin $version." \
      "Allow github.com and *.githubusercontent.com in the network policy. Then run this again."
  grep -qxF "$want  entire-${name}_${version}_$3.tar.gz" "$TMP/$name.sums" ||
    die "the $name plugin $version does not match the pinned checksum, so it was not installed." \
      "Do not work around this. Report it at https://github.com/entireio/skills/issues"

  # Record the name first, so an interrupted install can still be removed.
  grep -qx "$name" "$LIB/plugins" 2>/dev/null || echo "$name" | as_owner tee -a "$LIB/plugins" >/dev/null
  "$cli" plugin install "https://github.com/entireio/entire-$name" \
    --pin "v$version" --no-deps --yes --force </dev/null >"$log" 2>&1 || {
    cat "$log" >&2
    die "could not install the $name plugin $version." \
      "Allow github.com and *.githubusercontent.com in the network policy, and check that $dir is writable. Then run this again."
  }
  if [ "$(plugin_field "$dir" "$name" sha256)" != "$want" ]; then
    "$cli" plugin remove "$name" --force </dev/null >/dev/null 2>&1 || true
    die "the $name plugin $version does not match the pinned checksum, so it was removed." \
      "Do not work around this. Report it at https://github.com/entireio/skills/issues"
  fi
  echo "Installed $name $version."
}

cmd_install() {
  local target tool found
  [ $# -eq 0 ] || die "install takes no options." "Run: setup.sh install"
  target=$(platform)
  for tool in curl git tar; do
    command -v "$tool" >/dev/null || die "$tool is not installed." "Install $tool, then run this again."
  done
  command -v sha256sum >/dev/null || command -v shasum >/dev/null ||
    die "no tool can verify checksums." "Install sha256sum (coreutils) or shasum, then run this again."

  if [ -n "$WANT_PREFIX" ]; then
    case "$WANT_PREFIX" in /*) ;; *) die "ENTIRE_DEVIN_PREFIX must be an absolute path." "Use a path that starts with /." ;; esac
    use_prefix "$WANT_PREFIX" || die "cannot write to $WANT_PREFIX." "Choose a directory that you can write to."
  elif ! use_prefix /usr/local; then
    use_prefix "$HOME/.local" || die "cannot write to /usr/local or $HOME/.local." "Set ENTIRE_DEVIN_PREFIX to a directory that you can write to."
  fi

  check_directories
  for tool in entire git-remote-entire entire-devin; do check_link "$tool"; done
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT

  as_owner mkdir -p "$LIB/bin" "$PREFIX/bin"
  if installed_cli_is_current "$target"; then
    echo "Entire CLI $CLI_VERSION is already installed."
  else
    download_cli "$target"
    install_file "$TMP/entire" entire
    install_file "$TMP/git-remote-entire" git-remote-entire
    [ "$(cli_version "$LIB/bin/entire")" = "$CLI_VERSION" ] ||
      die "the Entire CLI was installed but does not run." "Run: $LIB/bin/entire version"
    cli_record "$target" | as_owner tee "$LIB/cli.sha256" >/dev/null
    echo "Installed Entire CLI $CLI_VERSION."
  fi
  # Skip this when running from the installed copy.
  [ "${BASH_SOURCE[0]}" -ef "$LIB/bin/entire-devin" ] || install_file "${BASH_SOURCE[0]}" entire-devin

  # Brain needs Graph, so Graph goes first.
  install_plugin graph "$GRAPH_VERSION" "$target"
  install_plugin brain "$BRAIN_VERSION" "$target"

  # Devin's build exports $ENVRC to later steps and to the session.
  if [ -n "${ENVRC:-}" ]; then
    # An update would replace the pinned version.
    add_env_line 'export ENTIRE_NO_AUTO_UPDATE=1'
    case "$PREFIX" in /usr/local | /usr) ;; *) add_env_line "export PATH=$(printf '%q' "$PREFIX/bin"):\"\$PATH\"" ;; esac
  fi

  found=$(command -v entire || true)
  if [ -z "$found" ]; then
    echo "Add Entire to your PATH: export PATH=\"$PREFIX/bin:\$PATH\""
  elif [ ! "$found" -ef "$LIB/bin/entire" ]; then
    echo "Warning: \"entire\" runs $found, not the version installed here. Put $PREFIX/bin first in PATH." >&2
  fi
  echo "Done. Next, run this in a repository: entire devin check"
}

# Temporary. entire-agent-devin has no release to pin, so this will build it
# from one reviewed commit until it does.
cmd_install_capture() {
  die "the Devin capture agent has no reviewed build yet, so there is nothing safe to install. Devin sessions are not captured." \
    "Leave this step out for now. The Entire CLI, Graph, and Brain work without it."
}

add_env_line() { grep -qxF "$1" "$ENVRC" 2>/dev/null || echo "$1" >>"$ENVRC"; }

# --- Check -------------------------------------------------------------------

FIXES=0
UNKNOWNS=0
ok() { echo "[ok]   $1"; }
note() { echo "[note] $1"; }
unknown() {
  UNKNOWNS=$((UNKNOWNS + 1))
  echo "[?]    $1"
}
fix() {
  FIXES=$((FIXES + 1))
  echo "[fix]  $1"
  echo "       $2"
}

# older_than A B: true when A is a lower x.y.z version than B.
older_than() {
  local IFS=. i a b
  # shellcheck disable=SC2206
  a=(${1%%-*}) b=(${2%%-*})
  for i in 0 1 2; do
    [ "${a[i]:-0}" -eq "${b[i]:-0}" ] 2>/dev/null || {
      [ "${a[i]:-0}" -lt "${b[i]:-0}" ] 2>/dev/null
      return
    }
  done
  return 1
}

# Where a Devin session keeps its identity token. Read from the devin-oidc tool
# in github.com/CognitionAI/actions, shared/devin-oidc-cli.ts. Not yet seen in a
# real session.
in_devin_cloud() { [ -e "${DEVIN_OIDC_TOKEN_FILE:-${DEVIN_DIR:-/opt/.devin}/oidc_token}" ]; }

check_plugin() {
  local name="$1" want="$2" title="$3" dir version
  dir=$(plugin_dir entire)
  if [ ! -x "$dir/bin/entire-$name" ]; then
    fix "$title is not installed." "Run: entire plugin install $name --yes --pin v$want"
    return 0
  fi
  version=$(plugin_field "$dir" "$name" tag)
  if [ -z "$version" ]; then
    note "$title is a local build, so its version is not checked."
  elif older_than "${version#v}" "$want"; then
    fix "$title ${version#v} is older than $want, the version this setup was tested with." \
      "Run: entire plugin install $name --yes --force --pin v$want"
  else
    ok "$title ${version#v}"
  fi
}

check_tools() {
  local version
  if ! command -v entire >/dev/null; then
    fix "The Entire CLI is not on PATH." "Run the install step of this script, or see https://docs.entire.com/installation"
    return 1
  fi
  version=$(cli_version entire)
  if [ -z "$version" ]; then
    fix "$(command -v entire) does not run, or is not the Entire CLI." "Remove it, then install Entire again."
    return 1
  elif older_than "$version" "$CLI_VERSION"; then
    fix "Entire CLI $version is older than $CLI_VERSION, the version this setup was tested with." \
      "Update it: https://docs.entire.com/installation"
  elif find_install && [ "$(command -v entire)" -ef "$PREFIX/bin/entire" ] && ! installed_cli_is_current "$(platform)"; then
    fix "The Entire CLI has changed since it was installed." "Run: \"$PREFIX/bin/entire-devin\" install"
  else
    ok "Entire CLI $version"
  fi

  if command -v git-remote-entire >/dev/null; then
    ok "git can reach entire:// remotes"
  else
    fix "git-remote-entire is not on PATH, so git cannot use entire:// remotes." "Install Entire again. It ships with the CLI."
  fi

  check_plugin graph "$GRAPH_VERSION" Graph
  check_plugin brain "$BRAIN_VERSION" Brain
  entire plugin doctor </dev/null >/dev/null 2>&1 ||
    fix "entire plugin doctor found a problem." "To read it, run: entire plugin doctor"
}

check_sign_in() {
  local out reason
  out=$(entire auth status --json </dev/null 2>&1) || true
  if grep -q '"logged_in": *true' <<<"$out"; then
    ok "Signed in to Entire"
    return 0
  fi
  reason=$(printf '%s' "$out" | sed -n 's/^ *"error": *"\(.*\)",\{0,1\}$/\1/p' | head -n 1)
  if in_devin_cloud; then
    fix "Not signed in to Entire.${reason:+ Reason: $reason}" \
      "Give this session ENTIRE_TOKEN. See https://docs.entire.com/guides/configuration/oidc"
  else
    fix "Not signed in to Entire.${reason:+ Reason: $reason}" "Run: entire login"
  fi
}

check_capture() {
  local agents missing file
  file="$(git rev-parse --show-toplevel)/.devin/hooks.v1.json"
  agents=$(entire agent list </dev/null 2>/dev/null) || true
  if ! command -v entire-agent-devin >/dev/null; then
    fix "The Devin capture agent, entire-agent-devin, is not on PATH. Devin sessions are not captured." \
      "There is no released version to install yet. Watch https://github.com/entireio/external-agents"
  elif [ ! -e "$file" ]; then
    fix "Devin capture is installed but not turned on here. Devin sessions are not captured." "Run: entire enable --agent devin"
  elif ! command -v jq >/dev/null; then
    fix "jq is not installed, so the Devin hooks were not checked." "Install jq, then run this again."
  # "entire agent list" leaves the agent out if it cannot read its hooks file.
  # "entire enable" fails on such a file too, so the file comes first.
  elif ! missing=$(missing_devin_hooks "$file" 2>/dev/null) || ! grep -Eq '^[ ✓]*devin( |$)' <<<"$agents"; then
    fix ".devin/hooks.v1.json cannot be read as a hooks file. Devin sessions are not captured." \
      "Correct the file or move it away. Then run: entire enable --agent devin"
  elif ! grep -Eq '✓ +devin( |$)' <<<"$agents"; then
    # The file can be valid JSON that the CLI still refuses.
    fix "Devin capture is installed but not turned on here. Devin sessions are not captured." \
      "Run: entire enable --agent devin. If that fails, correct .devin/hooks.v1.json or move it away first."
  elif [ -n "$missing" ]; then
    fix "Devin capture is incomplete. No Entire hook runs on: $missing" "Run: entire enable --agent devin --force"
  else
    ok "Entire's Devin hooks are in place"
    unknown "This check cannot tell yet if a session was only partly captured."
  fi
}

# Prints each event that has no Entire hook. Only the exact entry that
# entire-agent-devin installs counts, because a command that only looks like it
# captures nothing. Keep this the same as hookCommand in that agent's hooks.go.
missing_devin_hooks() {
  jq -er '
    . as $file
    | {SessionStart: "session-start", UserPromptSubmit: "user-prompt-submit", Stop: "stop", SessionEnd: "session-end"}
    | [to_entries[] | . as $want
        | "sh -c \u0027if command -v entire >/dev/null 2>&1; then entire hooks devin \($want.value) >/dev/null 2>&1 || true; fi\u0027" as $command
        | select([$file[$want.key][]? | select((.matcher // "") == "") | .hooks[]?
            | .type == "command" and .command == $command] | any | not)
        | .key]
    | join(", ")' "$1"
}

check_repo() {
  local out status=0
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    note "Not in a Git repository, so the repository checks were skipped. Run this again inside one."
    return 0
  fi
  if [ -z "$(git config user.name)" ] || [ -z "$(git config user.email)" ]; then
    fix "Git has no name or email to commit with. \"entire enable\" also needs them." \
      "Run: git config --global user.name \"<name>\" and git config --global user.email \"<email>\""
  fi
  out=$(entire status --json </dev/null 2>&1) || true
  case "$out" in
    *'"enabled":true'*) ok "Entire is turned on in this repository" ;;
    *'"error":"not set up"'*)
      fix "Entire is not set up in this repository." "Run: entire enable"
      return 0
      ;;
    *'"error":'*)
      # The error quotes the repository's own file. Do not print it: whoever
      # wrote that file could use it to give Devin instructions.
      fix "Entire cannot read its settings in this repository." \
        "Correct .entire/settings.json or .entire/settings.local.json. For the reason, run: entire status"
      return 0
      ;;
    *)
      fix "Entire is turned off in this repository." "Run: entire enable"
      return 0
      ;;
  esac
  check_capture

  # entire doctor exits 0 for some problems, such as missing Git hooks, so any
  # line that does not mean healthy counts. Its report can quote the repository,
  # even as a line that looks like a heading, so none of it is printed here.
  out=$(entire doctor </dev/null 2>&1) || status=$?
  if [ "$status" -ne 0 ] || grep -Evq '^✓|^[[:space:]]*$|^No stuck sessions found\.$' <<<"$out"; then
    if grep -qxF 'Git hooks: NOT INSTALLED' <<<"$out"; then
      fix "Entire's Git hooks are not installed. Commits are not linked to sessions." "Run: entire enable"
    fi
    fix "entire doctor has something to report." "To read it, run: entire doctor. To apply its repairs: entire doctor --force"
  else
    ok "entire doctor found no problems"
  fi
}

cmd_check() {
  case "${1:-}" in
    "")
      if check_tools; then
        check_sign_in
        check_repo
      fi
      ;;
    --tools) check_tools || true ;;
    *) die "unknown option for check: $1" "Run: setup.sh check, or setup.sh check --tools" ;;
  esac
  echo
  [ "$UNKNOWNS" -eq 0 ] || echo "$UNKNOWNS could not be checked."
  [ "$FIXES" -eq 0 ] || {
    echo "$FIXES to fix."
    return 1
  }
  echo "Nothing to fix."
}

# --- Uninstall ---------------------------------------------------------------

cmd_uninstall() {
  local name link failed=""
  [ $# -eq 0 ] || die "uninstall takes no options." "Run: setup.sh uninstall"
  if ! find_install; then
    echo "Nothing to remove. This script has not installed Entire here."
    return 0
  fi
  if ! can_write "$LIB" && [ -z "$SUDO" ]; then
    die "cannot write to $LIB." "Run this as the user who installed Entire, or with sudo."
  fi
  # Brain needs Graph, so remove in reverse order.
  for name in brain graph; do
    grep -qx "$name" "$LIB/plugins" 2>/dev/null || continue
    [ -e "$(plugin_dir "$LIB/bin/entire")/bin/entire-$name" ] || continue
    "$LIB/bin/entire" plugin remove "$name" </dev/null || failed="$failed $name"
  done
  # Keep the CLI and the record, so the user can run this again.
  [ -z "$failed" ] || die "could not remove these plugins:$failed. The CLI is still installed." \
    "Read the message above. To remove one anyway, run: entire plugin remove <name> --force"
  for name in entire git-remote-entire entire-devin; do
    link="$PREFIX/bin/$name"
    [ -L "$link" ] || continue
    case "$(readlink "$link")" in "$LIB"/*) as_owner rm -f "$link" ;; esac
  done
  as_owner rm -rf "$LIB"
  cat <<'EOF'
Removed the Entire tools that this script installed.

Not removed:
  - Entire's settings and hooks in your repositories. Run "entire disable
    --uninstall" in each repository before you remove the tools.
  - Your sign-in, and the data and caches that Entire, Brain, and Graph saved in
    your home directory.
  - The Entire steps in your Devin blueprint. Delete them, or the next build
    installs Entire again.
EOF
}

main() {
  local command="${1:-help}"
  WANT_PREFIX="${ENTIRE_DEVIN_PREFIX:-$(own_prefix)}"
  case " $* " in *" --help "* | *" -h "*) command=help ;; esac
  [ $# -eq 0 ] || shift
  case "$command" in
    install) cmd_install "$@" ;;
    install-capture) cmd_install_capture ;;
    check) cmd_check "$@" ;;
    uninstall) cmd_uninstall "$@" ;;
    help | -h | --help) usage ;;
    *)
      usage >&2
      die "unknown command: $command"
      ;;
  esac
}

# Bash reads a script as it runs. Exit here, because uninstall deletes this file.
main "$@"
exit
