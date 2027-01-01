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

# The capture agent has no release, so install-capture builds it from this
# commit. The commit also fixes every dependency, through the agent's go.sum.
CAPTURE_COMMIT=18069dab0fde4c82e8fb821ed40e3e1516134e53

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
    --local-bin <absolute dir>  Use trusted local entire and git-remote-entire
                                binaries. Skip Graph and Brain downloads.
    --service-account <svc_id>  Also sign Devin cloud sessions in as this
                                service account. "none" turns it off again
    --auth-url <url>            The service account's Auth URL. The default is
                                https://us.auth.entire.io
  entire devin install-capture  Build and install the agent that records Devin
                                sessions. It is unreleased and needs Go
    --source <absolute dir>     Build a trusted local agent Go module.
  entire devin check            Say what is missing and how to fix it. Changes
                                nothing. Exits 1 if there is something to fix
  entire devin check --tools    Check only the tools, for a snapshot build
  entire devin uninstall        Remove what install added. Run it in a repository.
                                It stops first if that repository still uses
                                Entire, or has working files of the capture agent
    --leave-repositories        Go on, and leave Entire's hooks and settings in
                                your repositories. Needed outside a repository
    --delete-records            Delete the working files, for all worktrees. Turns
                                that are not committed yet are lost
    --keep-records              Keep them. They can hold secrets

Environment:
  ENTIRE_DEVIN_PREFIX  Choose a writable install directory without using sudo.
                       The default is /usr/local, or ~/.local when /usr/local
                       needs a password.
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
  # WANT_PREFIX can also come from an installed wrapper. Only an explicit
  # choice rules out passwordless sudo for a system-managed installation.
  if [ -n "${ENTIRE_DEVIN_PREFIX:-}" ]; then
    can_write "$LIB" && can_write "$LIB/bin" && can_write "$PREFIX/bin"
    return
  fi
  if can_write "$LIB" && can_write "$PREFIX/bin"; then return 0; fi
  if command -v sudo >/dev/null && sudo -n true 2>/dev/null; then SUDO=sudo; return 0; fi
  return 1
}

# The prefix that this copy was installed under, if it is an installed copy.
own_prefix() {
  local self="${BASH_SOURCE[0]}" target
  while [ -L "$self" ]; do
    target=$(readlink "$self")
    case "$target" in /*) self="$target" ;; *) self="$(dirname "$self")/$target" ;; esac
  done
  case "$self" in /*/lib/entire-devin/bin/entire-devin) echo "${self%/lib/entire-devin/bin/entire-devin}" ;; esac
}

find_install() {
  local p access="${1:-}"
  if [ -n "$WANT_PREFIX" ]; then
    set -- "$WANT_PREFIX"
  else
    set -- /usr/local "$HOME/.local"
  fi
  for p in "$@"; do
    [ -d "$p/lib/entire-devin" ] || continue
    # Read-only checks can inspect an install even when they cannot update it.
    if ! use_prefix "$p" && [ "$access" = writable ] && [ -n "${ENTIRE_DEVIN_PREFIX:-}" ]; then
      die "cannot write to $p." "Run this as the user who installed Entire."
    fi
    return 0
  done
  return 1
}

as_owner() { ${SUDO:+"$SUDO"} "$@"; }

# --- Sign-in -----------------------------------------------------------------
# With a service account configured, the links for "entire" and
# "git-remote-entire" point at this script. It gets an Entire token for the
# Devin session, keeps it until it is due for renewal, and runs the real
# program with ENTIRE_TOKEN set. The CLI cannot renew such a token by itself.

say() { echo "entire-devin: $1" >&2; }

read_sign_in() {
  SERVICE_ACCOUNT=$(sed -n 's/^service_account=//p' "$LIB/sign-in" 2>/dev/null)
  AUTH_URL=$(sed -n 's/^auth_url=//p' "$LIB/sign-in" 2>/dev/null)
  [ -n "$SERVICE_ACCOUNT" ]
}

# /dev/shm is memory, so a token there does not reach a saved disk image. A
# system without it, such as macOS, gets a new token for each command.
token_dir() {
  local dir
  dir="/dev/shm/entire-devin-$(id -u)"
  [ -w /dev/shm ] || return 1
  mkdir -m 700 "$dir" 2>/dev/null || true
  # Another user could have made this directory first.
  { [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ]; } || return 1
  chmod 700 "$dir" && echo "$dir"
}

# Remove this user's saved token. It would work until it expires.
forget_token() {
  local dir
  dir="/dev/shm/entire-devin-$(id -u)"
  if [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ]; then rm -rf "$dir"; fi
}

sha256_text() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -d' ' -f1; }

json_text() { sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1; }

hide_tokens() { sed -e 's/eyJ[A-Za-z0-9._-]*/[token]/g' -e 's/ent_svc_[A-Za-z0-9._-]*/[secret]/g' | tr -d '\000-\010\013-\037' | cut -c1-300; }

find_devin_oidc() {
  local path
  for path in "$PREFIX/bin/devin-oidc" /usr/local/bin/devin-oidc; do
    [ ! -x "$path" ] || { echo "$path"; return 0; }
  done
  return 1
}

# Sets TOKEN, RENEW_AT, and EXPIRES_AT, or sets REASON and returns 1.
exchange_token() {
  local tool identity reply code body lifetime now errors status=0 limit=()
  tool=$(find_devin_oidc) || {
    REASON="devin-oidc is not installed. Add Devin's setup-devin-oidc action to the environment blueprint."
    return 1
  }
  now=$(date +%s)
  errors=$(mktemp)
  # Commands requiring sign-in wait here. macOS has no timeout program.
  # The input belongs to the command that is waiting, such as git's helper.
  ! command -v timeout >/dev/null || limit=(timeout -k 2 15)
  identity=$(${limit[@]+"${limit[@]}"} "$tool" token --audience "$AUTH_URL/api/authz/sts" </dev/null 2>"$errors") || status=$?
  if [ "$status" -ne 0 ]; then
    REASON="Devin gave no identity token: $(tail -n 1 "$errors" | hide_tokens)"
    case "$status" in 124 | 137) REASON="Devin gave no identity token within 15 seconds." ;; esac
    rm -f "$errors"
    return 1
  fi
  rm -f "$errors"
  # The token goes through standard input, because other users can read a
  # program's arguments. -q ignores .curlrc. Redirects are not followed.
  reply=$(printf '%s' "$identity" | curl -q -sS --proto '=https' --connect-timeout 5 --max-time 20 \
    -w '\n%{http_code}' -u entire-cli: "$AUTH_URL/oauth/token" \
    --data-urlencode grant_type=urn:ietf:params:oauth:grant-type:token-exchange \
    --data-urlencode subject_token_type=urn:ietf:params:oauth:token-type:jwt \
    --data-urlencode subject_token@- \
    --data-urlencode "audience=$AUTH_URL" \
    --data-urlencode "resource=$SERVICE_ACCOUNT" 2>&1) || {
    REASON="cannot reach $AUTH_URL: $(printf '%s' "$reply" | hide_tokens | head -n 1)"
    return 1
  }
  code="${reply##*$'\n'}"
  body="${reply%$'\n'*}"
  if [ "$code" != 200 ]; then
    REASON="$AUTH_URL refused this session (HTTP $code): $(printf '%s' "$body" | json_text error_description | hide_tokens)"
    return 1
  fi
  TOKEN=$(printf '%s' "$body" | json_text access_token)
  lifetime=$(printf '%s' "$body" | tr -d '\n' | sed -n 's/.*"expires_in"[[:space:]]*:[[:space:]]*\([1-9][0-9]\{0,5\}\)[[:space:]]*[,}].*/\1/p')
  case "$TOKEN" in "" | *[!A-Za-z0-9._-]*) TOKEN="" ;; esac
  if [ -z "$TOKEN" ] || [ -z "$lifetime" ]; then
    TOKEN=""
    REASON="$AUTH_URL sent a reply that holds no usable token."
    return 1
  fi
  EXPIRES_AT=$((now + lifetime))
  # Renew 5 minutes early, or at half-life for a short token.
  if [ "$lifetime" -gt 600 ]; then RENEW_AT=$((EXPIRES_AT - 300)); else RENEW_AT=$((now + lifetime / 2)); fi
}

# Sets TOKEN, or sets REASON and returns 1.
get_token() {
  local dir="" now key="$SERVICE_ACCOUNT $AUTH_URL" saved_key="" saved_token="" until="" why=""
  TOKEN="" REASON="" RENEW_AT=0 EXPIRES_AT=0
  now=$(date +%s)
  if dir=$(token_dir); then
    if [ -f "$dir/token" ]; then
      { read -r saved_key && read -r RENEW_AT && read -r EXPIRES_AT && read -r saved_token; } <"$dir/token" || saved_key=""
      case "$RENEW_AT:$EXPIRES_AT" in :* | *: | *[!0-9:]*) saved_key="" ;; esac
      if [ "$saved_key" = "$key" ] && [ "$now" -lt "$RENEW_AT" ]; then
        TOKEN="$saved_token"
        return 0
      fi
    fi
    # After a failure, wait before trying again. Hooks run many commands.
    if [ -f "$dir/failed" ]; then
      { read -r until && read -r why; } <"$dir/failed" || until=""
      case "$until" in "" | *[!0-9]*) until=0 ;; esac
      if [ "$now" -lt "$until" ] && [ "$until" -le $((now + 30)) ]; then REASON="$why"; fi
    fi
  else
    dir=""
  fi

  if [ -z "$REASON" ] && exchange_token; then
    if [ -n "$dir" ]; then
      rm -f "$dir/failed"
      save "$dir" token "$key" "$RENEW_AT" "$EXPIRES_AT" "$TOKEN"
    fi
    return 0
  fi
  now=$(date +%s) # The attempt can take a while.
  if [ -n "$dir" ] && [ "$REASON" != "$why" ]; then save "$dir" failed "$((now + 30))" "$REASON"; fi
  # A token that is due for renewal still works until it expires.
  if [ "$saved_key" = "$key" ] && [ "$now" -lt "$EXPIRES_AT" ]; then
    TOKEN="$saved_token"
    return 0
  fi
  return 1
}

# save DIR NAME LINE...: replace the file in one step, so that two commands at
# once each read a whole file. Failing to save only costs another exchange.
save() {
  local dir="$1" name="$2" new
  shift 2
  new=$(umask 077 && mktemp "$dir/.$name.XXXXXX" 2>/dev/null) || return 0
  { printf '%s\n' "$@" >"$new" && mv -f "$new" "$dir/$name"; } 2>/dev/null || rm -f "$new"
}

# True for commands that never contact Entire, so a build does not sign in.
is_local_command() {
  case "${1:-}" in "" | version | help | plugin | completion | devin | -h | --help) return 0 ;; esac
  local argument
  for argument in "$@"; do
    case "$argument" in --) break ;; --help | -h) return 0 ;; esac
  done
  return 1
}

run_signed_in() {
  { set +x; } 2>/dev/null # A trace would show the token.
  local program="$1"
  shift
  PREFIX=$(own_prefix)
  LIB="$PREFIX/lib/entire-devin"
  [ -x "$LIB/bin/$program" ] || { say "$LIB/bin/$program is missing. Run: entire-devin install"; exit 1; }

  # The CLI hides DEVIN_ and certificate variables from plugins, and the check
  # needs them. Start this script directly instead.
  if [ "$program" = entire ] && [ "${1:-}" = devin ]; then
    shift
    exec "$PREFIX/bin/entire-devin" "$@"
  fi

  # A token that the user set wins. One that this script set may need renewal,
  # because a long command passes its environment to everything it starts.
  if [ -n "${ENTIRE_TOKEN:-}" ] &&
    [ "$(printf '%s' "$ENTIRE_TOKEN" | sha256_text)" != "${ENTIRE_DEVIN_TOKEN_SHA256:-}" ]; then
    exec "$LIB/bin/$program" "$@"
  fi
  if ! read_sign_in || { [ "$program" = entire ] && is_local_command "$@"; }; then
    exec "$LIB/bin/$program" "$@"
  fi

  # Devin gives each local capture hook 30 seconds. Exchanging an identity can
  # take longer. A blank token also blocks fallback to a saved user login.
  # Git hooks (including pre-push) and the Git helper still sign in below.
  if [ "$program" = entire ] && [ "${1:-}" = hooks ] && [ "${2:-}" = devin ]; then
    export ENTIRE_TOKEN=""
    exec "$LIB/bin/$program" "$@"
  fi

  if get_token; then
    ENTIRE_TOKEN="$TOKEN"
    ENTIRE_DEVIN_TOKEN_SHA256=$(printf '%s' "$TOKEN" | sha256_text)
    export ENTIRE_TOKEN ENTIRE_DEVIN_TOKEN_SHA256
    exec "$LIB/bin/$program" "$@"
  fi
  say "not signed in to Entire. $REASON"
  [ "$program" = entire ] || exit 1
  # Local work, such as recording a commit, must go on. A blank token makes the
  # CLI refuse to sign in, so it cannot act as someone else's saved login.
  export ENTIRE_TOKEN=""
  exec "$LIB/bin/$program" "$@"
}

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
}

# The archive's pinned digest, then the digest of each program taken from it.
cli_record() {
  local source="$1"
  [ "$source" = local ] || source=$(digest "cli_$1")
  printf '%s\n' "$source" "$(sha256 "$LIB/bin/entire")" "$(sha256 "$LIB/bin/git-remote-entire")"
}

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

stage_local_cli() {
  local tool version helper
  [ -z "$SUDO" ] || die "local installs need a writable prefix." "Set ENTIRE_DEVIN_PREFIX to a directory that you own."
  for tool in entire git-remote-entire; do
    [ -f "$1/$tool" ] && [ -x "$1/$tool" ] ||
      die "missing executable $tool in $1." "Run the kit's build.sh first."
    cp "$1/$tool" "$TMP/$tool"
  done
  version=$(cli_version "$TMP/entire") || version=""
  helper=$("$TMP/git-remote-entire" --version 2>/dev/null | sed -n '1p') || helper=""
  [ -n "$version" ] && [ "$helper" = "git-remote-entire $version" ] ||
    die "the local CLI and Git helper did not report matching versions." "Rebuild both with the kit's build.sh."
}

cmd_install() {
  local target tool found account="" auth_url="" runner local_bin=""
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 is not an option of install, or needs a value." "Run: setup.sh --help"
    case "$1" in
      --service-account) account="$2" ;;
      --auth-url) auth_url="$2" ;;
      --local-bin)
        case "$2" in /*) local_bin="$2" ;; *) die "expected an absolute path for --local-bin." "Use the kit's bin directory." ;; esac
        ;;
      *) die "unknown option for install: $1" "Run: setup.sh --help" ;;
    esac
    shift 2
  done
  [ -z "$account" ] || [ "$account" = none ] || [[ "$account" =~ ^svc_[0-9A-HJKMNP-TV-Z]{26}$ ]] ||
    die "--service-account must be a service account ID: svc_ and 26 characters." "Copy the ID from the service account's page in entire.com."
  auth_url="${auth_url%/}"
  [ -z "$auth_url" ] || [ -n "$account" ] || die "--auth-url needs --service-account." "Pass both."
  [ -z "$auth_url" ] || [[ "$auth_url" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] ||
    die "--auth-url must be an https address with no path." "Copy the Auth URL from the service account's page in entire.com."
  target=$(platform)
  if [ -n "$local_bin" ] && [ -z "$WANT_PREFIX" ]; then
    die "choose a prefix for the local install." "Set ENTIRE_DEVIN_PREFIX to an absolute directory that you own."
  fi
  for tool in curl git tar; do
    if [ -n "$local_bin" ] && [ "$tool" != git ]; then continue; fi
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

  # Some systems let every user write to new directories.
  umask 022
  check_directories
  for tool in entire git-remote-entire entire-devin; do check_link "$tool"; done
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT

  if [ -n "$local_bin" ]; then stage_local_cli "$local_bin"; fi
  as_owner mkdir -p "$LIB/bin" "$PREFIX/bin"
  if [ -n "$local_bin" ]; then
    install_file "$TMP/entire" entire
    install_file "$TMP/git-remote-entire" git-remote-entire
    cli_record local >"$LIB/cli.sha256"
    echo "Installed the local Entire CLI and Git helper."
  elif installed_cli_is_current "$target"; then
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
  if [ ! "${BASH_SOURCE[0]}" -ef "$LIB/bin/entire-devin" ]; then
    install_file "${BASH_SOURCE[0]}" entire-devin
    sha256 "$LIB/bin/entire-devin" | as_owner tee "$LIB/script.sha256" >/dev/null
  fi

  if [ "$account" = none ]; then
    as_owner rm -f "$LIB/sign-in"
    forget_token
  elif [ -n "$account" ]; then
    printf 'service_account=%s\nauth_url=%s\n' "$account" "${auth_url:-https://us.auth.entire.io}" |
      as_owner tee "$LIB/sign-in" >/dev/null
  fi
  for tool in entire git-remote-entire; do
    runner="$tool"
    [ ! -f "$LIB/sign-in" ] || runner=entire-devin
    as_owner ln -sfn "$LIB/bin/$runner" "$PREFIX/bin/$tool"
  done
  as_owner ln -sfn "$LIB/bin/entire-devin" "$PREFIX/bin/entire-devin"
  if read_sign_in; then
    echo "Devin cloud sessions sign in as $SERVICE_ACCOUNT."
    find_devin_oidc >/dev/null ||
      echo "Warning: devin-oidc is not installed, so sign-in will fail. Add Devin's setup-devin-oidc action before this step." >&2
  fi

  # Brain needs Graph, so Graph goes first.
  if [ -z "$local_bin" ]; then
    install_plugin graph "$GRAPH_VERSION" "$target"
    install_plugin brain "$BRAIN_VERSION" "$target"
  fi

  # Devin's build exports $ENVRC to later steps and to the session.
  if [ -n "${ENVRC:-}" ]; then
    # An update would replace the pinned version.
    add_env_line 'export ENTIRE_NO_AUTO_UPDATE=1'
    case "$PREFIX" in /usr/local | /usr) ;; *) add_env_line "export PATH=$(printf '%q' "$PREFIX/bin"):\"\$PATH\"" ;; esac
  fi

  found=$(command -v entire || true)
  if [ -z "$found" ]; then
    echo "Add Entire to your PATH: export PATH=\"$PREFIX/bin:\$PATH\""
  elif [ ! "$found" -ef "$PREFIX/bin/entire" ]; then
    echo "Warning: \"entire\" runs $found, not the version installed here. Put $PREFIX/bin first in PATH." >&2
  fi
  echo "Done. Next, run this in a repository: entire devin check"
}

# The commit, then the digest of the program that was built from it.
capture_record() { printf '%s\n' "${1:-$CAPTURE_COMMIT}" "$(sha256 "$LIB/bin/entire-agent-devin")"; }

installed_capture_is_current() {
  [ -x "$LIB/bin/entire-agent-devin" ] && [ "$(cat "$LIB/capture.sha256" 2>/dev/null)" = "$(capture_record "${1:-}")" ]
}

install_capture_binary() {
  grep -Eq '"name": *"devin"' <<<"$("$TMP/entire-agent-devin" info 2>/dev/null)" ||
    die "the Devin capture agent was built but does not run. Nothing was installed." "Report it at https://github.com/entireio/skills/issues"
  install_file "$TMP/entire-agent-devin" entire-agent-devin
  capture_record "$1" | as_owner tee "$LIB/capture.sha256" >/dev/null
}

# Temporary, until entire-agent-devin has a release to download.
cmd_install_capture() {
  local version source local_source=""
  # The CLI hides certificate variables from plugins.
  local certificate="If your network uses its own certificate, run: entire-devin install-capture. The hyphen matters."
  if [ $# -gt 0 ]; then
    [ $# -eq 2 ] && [ "$1" = --source ] && [[ "$2" = /* ]] ||
      die "expected --source <absolute directory> or no arguments." "Run: entire devin install-capture"
    local_source="$2"
    [ -f "$local_source/go.mod" ] && [ -d "$local_source/cmd/entire-agent-devin" ] ||
      die "missing Devin capture module in $local_source." "Use the kit's src/agents/entire-agent-devin directory."
  fi
  platform >/dev/null
  { find_install writable && [ -x "$LIB/bin/entire" ]; } ||
    die "Entire is not installed by this script." "Run the install command first, then this one."
  can_write "$LIB/bin" || [ -n "$SUDO" ] ||
    die "cannot write to $LIB." "Run this as the user who installed Entire, or with sudo."
  umask 022
  check_directories
  check_link entire-agent-devin
  if [ -n "$local_source" ]; then
    [ -z "$SUDO" ] || die "local builds need a writable prefix." "Choose a prefix that you own."
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    # Rebuild when explicitly requested, using the caller's Go cache offline.
    (cd "$local_source" &&
      env -u GOOS -u GOARCH GOWORK=off CGO_ENABLED=0 GOFLAGS=-mod=readonly \
        go build -trimpath -buildvcs=false -o "$TMP/entire-agent-devin" ./cmd/entire-agent-devin) </dev/null ||
      die "could not build the local Devin capture agent." "Check the Go toolchain and module cache."
    install_capture_binary local
    echo "Installed the Devin capture agent from local source."
  elif installed_capture_is_current; then
    echo "The Devin capture agent is already installed."
  else
    # Go 1.21 and later can download the newer Go that the agent needs.
    version=$(cd / && go env GOVERSION 2>/dev/null) || version=""
    { [ -n "$version" ] && ! older_than "${version#go}" 1.21; } ||
      die "building the Devin capture agent needs Go 1.21 or later." "Install Go from https://go.dev/dl, then run this again."
    command -v git >/dev/null || die "git is not installed." "Install git, then run this again."
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    source="$TMP/source"
    git init -q "$source"
    git -C "$source" fetch -q --depth 1 https://github.com/entireio/external-agents "$CAPTURE_COMMIT" </dev/null ||
      die "could not download the Devin capture agent." "Allow github.com in the network policy. Then run this again. $certificate"
    [ "$(git -C "$source" rev-parse FETCH_HEAD)" = "$CAPTURE_COMMIT" ] ||
      die "the download is not the pinned commit. Nothing was installed." \
        "Do not work around this. Report it at https://github.com/entireio/skills/issues"
    git -C "$source" checkout -q --detach FETCH_HEAD
    echo "Building the Devin capture agent. This can take a few minutes."
    # Go's caches go in the temporary directory, so uninstall has none to find.
    (cd "$source/agents/entire-agent-devin" &&
      env -u GOOS -u GOARCH GOTOOLCHAIN=auto GOWORK=off CGO_ENABLED=0 GOFLAGS="-mod=readonly -modcacherw" \
        GOCACHE="$TMP/cache" GOMODCACHE="$TMP/modules" \
        go build -trimpath -buildvcs=false -o "$TMP/entire-agent-devin" ./cmd/entire-agent-devin) </dev/null ||
      die "could not build the Devin capture agent." \
        "Allow proxy.golang.org, storage.googleapis.com, and sum.golang.org in the network policy. Then run this again. $certificate"
    install_capture_binary "$CAPTURE_COMMIT"
    echo "Installed the Devin capture agent, built from commit $CAPTURE_COMMIT."
  fi
  as_owner ln -sfn "$LIB/bin/entire-agent-devin" "$PREFIX/bin/entire-agent-devin"
  cat <<'EOF'
It saves prompts, replies, tool output and, when available locally, Devin's
thinking. Entire removes secrets it recognizes, but it can miss some.
Cloud capture needs an Entire CLI that routes hooks from the workspace root.
Done. Next, run this in each repository: entire enable --agent devin
EOF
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
# real session. On macOS the tool looks in ~/.devin, but cloud sessions are Linux.
in_devin_cloud() { [ -e "${DEVIN_OIDC_TOKEN_FILE:-${DEVIN_DIR:-${DEVIN_REMOTE_STATE_DIR:-/opt/.devin}}/oidc_token}" ]; }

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
  local version local_cli=""
  if ! command -v entire >/dev/null; then
    fix "The Entire CLI is not on PATH." "Run the install step of this script, or see https://docs.entire.com/installation"
    return 1
  fi
  if find_install && [ "$(command -v entire)" -ef "$PREFIX/bin/entire" ] && grep -qx local "$LIB/cli.sha256" 2>/dev/null; then
    local_cli=yes
  fi
  version=$(cli_version entire)
  if [ -z "$version" ]; then
    fix "$(command -v entire) does not run, or is not the Entire CLI." "Remove it, then install Entire again."
    return 1
  elif older_than "$version" "$CLI_VERSION"; then
    fix "Entire CLI $version is older than $CLI_VERSION, the version this setup was tested with." \
      "Update it: https://docs.entire.com/installation"
  elif [ -n "$local_cli" ] && ! installed_cli_is_current local; then
    fix "The local CLI or Git helper has changed." "Repeat install --local-bin with the trusted kit directory."
  elif [ -z "$local_cli" ] && find_install && [ "$(command -v entire)" -ef "$PREFIX/bin/entire" ] && ! installed_cli_is_current "$(platform)"; then
    fix "The Entire CLI has changed since it was installed." "Run: \"$PREFIX/bin/entire-devin\" install"
  else
    ok "Entire CLI $version"
  fi

  # This finds an accident, not an attacker, who could change this check too.
  if find_install && [ "$(cat "$LIB/script.sha256" 2>/dev/null)" != "$(sha256 "$LIB/bin/entire-devin")" ]; then
    fix "The entire-devin script has changed since it was installed." "Run the install step from your blueprint again."
  fi

  if command -v git-remote-entire >/dev/null; then
    ok "git can reach entire:// remotes"
  else
    fix "git-remote-entire is not on PATH, so git cannot use entire:// remotes." "Install Entire again. It ships with the CLI."
  fi

  if find_install && grep -qx local "$LIB/capture.sha256" 2>/dev/null; then
    if [ "$(command -v entire-agent-devin)" -ef "$PREFIX/bin/entire-agent-devin" ] && installed_capture_is_current local; then
      ok "Local Devin capture agent"
    else
      fix "The local Devin capture agent is missing or has changed." "Repeat install-capture --source with the trusted agent directory."
    fi
  elif find_install && [ "$(command -v entire-agent-devin)" -ef "$PREFIX/bin/entire-agent-devin" ] && ! installed_capture_is_current; then
    fix "The Devin capture agent is not the version that this setup was tested with." "Run: entire devin install-capture"
  fi
  if [ -n "$local_cli" ]; then
    note "Local kit installation. Graph and Brain are optional and were skipped."
    return 0
  fi
  check_plugin graph "$GRAPH_VERSION" Graph
  check_plugin brain "$BRAIN_VERSION" Brain
  entire plugin doctor </dev/null >/dev/null 2>&1 ||
    fix "entire plugin doctor found a problem." "To read it, run: entire plugin doctor"
}

check_sign_in() {
  local out reason kind
  out=$(entire auth status --json </dev/null 2>&1) || true
  if grep -q '"logged_in": *true' <<<"$out"; then
    kind=$(json_text account_type <<<"$out")
    if [ "$kind" = service_account ]; then SERVICE_ACCOUNT_SIGNED_IN=yes; fi
    ok "Signed in to Entire${kind:+ (${kind//_/ })}"
    if find_install && read_sign_in; then
      unknown "Which Devin sessions can sign in. Pin more than the organization. An admin can look with: entire service-account bindings $SERVICE_ACCOUNT"
    fi
    return 0
  fi
  # The reason from this script's own sign-in says more than the CLI's.
  reason=$(sed -n 's/^entire-devin: not signed in to Entire\. //p' <<<"$out" | head -n 1)
  [ -n "$reason" ] || reason=$(printf '%s' "$out" | sed -n 's/^ *"error": *"\(.*\)",\{0,1\}$/\1/p' | head -n 1)
  reason=$(hide_tokens <<<"${reason//\\\"/\"}")
  if in_devin_cloud && find_install && read_sign_in; then
    fix "Not signed in to Entire.${reason:+ Reason: $reason}" \
      "Sign-in help: https://docs.entire.com/guides/configuration/service-accounts-troubleshooting"
  elif in_devin_cloud; then
    fix "Not signed in to Entire.${reason:+ Reason: $reason}" \
      "Ask an admin to add --service-account to the install step in the environment blueprint, or to store a service account secret in Devin as ENTIRE_TOKEN."
  else
    fix "Not signed in to Entire.${reason:+ Reason: $reason}" "Run: entire login"
  fi
}

check_capture() {
  local agents missing="" file root other_hooks=""
  root=$(git rev-parse --show-toplevel)
  file="$root/.devin/hooks.v1.json"
  if ! command -v entire-agent-devin >/dev/null; then
    fix "The Devin capture agent, entire-agent-devin, is not on PATH. Devin sessions are not captured." \
      "To build the unreleased version, run: entire devin install-capture"
    return 0
  elif ! command -v jq >/dev/null; then
    fix "jq is not installed, so the Devin hooks were not checked." "Install jq, then run this again."
    return 0
  # The CLI ignores this file when Git tracks it, because a pull request could
  # then turn on programs for everyone.
  elif git -C "$root" ls-files --error-unmatch .entire/settings.local.json >/dev/null 2>&1 ||
    git -C "$root" cat-file -e HEAD:.entire/settings.local.json 2>/dev/null; then
    fix "Git tracks .entire/settings.local.json, so Entire ignores it. Devin sessions are not captured." \
      "Run: git rm --cached .entire/settings.local.json. Commit that, then run: entire enable --agent devin"
    return 0
  # A new clone lacks this file, even if the repository has the hooks.
  elif ! jq -e '.external_agents == true' "$root/.entire/settings.local.json" >/dev/null 2>&1; then
    fix "Devin capture is installed but not turned on in this clone. Devin sessions are not captured." \
      "Run: entire enable --agent devin. If that fails, correct .devin/hooks.v1.json or move it away first."
    return 0
  fi

  check_last_capture

  # "entire agent list" leaves the agent out if it cannot read its hooks file.
  # "entire enable" fails on such a file too, so the file comes first.
  agents=$(entire agent list </dev/null 2>/dev/null) || true
  if [ -e "$file" ] && { ! missing=$(missing_devin_hooks "$file" 2>/dev/null) || ! grep -Eq '^[ ✓]*devin( |$)' <<<"$agents"; }; then
    fix ".devin/hooks.v1.json cannot be read as a hooks file. Devin sessions are not captured." \
      "Correct the file or move it away. Then run: entire enable --agent devin"
  elif in_devin_cloud; then
    unknown "Devin documents only the hooks of plugins for cloud sessions. This session is captured only if Entire's plugin is installed in Devin."
  elif [ ! -e "$file" ] || [ "$missing" = "SessionStart, UserPromptSubmit, PostToolUse, Stop, SessionEnd" ]; then
    # Entire's plugin for Devin has the same hooks. Devin loads them.
    if [ -e "$file" ]; then other_hooks=yes; fi
    unknown "This repository has no Entire hooks for Devin. Sessions are captured only if Entire's plugin is installed in Devin. To add the hooks here instead, run: entire enable --agent devin.${other_hooks:+ If that fails, correct .devin/hooks.v1.json or move it away first.}"
  elif [ -n "$missing" ]; then
    fix "Devin capture is incomplete. No Entire hook runs on: $missing" "Run: entire enable --agent devin --force"
  elif ! grep -Eq '✓ +devin( |$)' <<<"$agents"; then
    # The file can be valid JSON that the CLI still refuses.
    fix "Entire does not accept .devin/hooks.v1.json. Devin sessions may not be captured." \
      "Run: entire enable --agent devin. If that fails, correct the file or move it away first."
  else
    ok "Entire's Devin hooks are in place"
  fi
}

# The agent keeps this file only while the last capture has failed. Its text can
# quote a session, so only the time is printed.
check_last_capture() {
  local file time
  file="$(git rev-parse --git-common-dir)/entire-devin/last-problem.json"
  [ -e "$file" ] || return 0
  time=$(jq -r '.time' "$file" 2>/dev/null | grep -Ex '[0-9]{4}(-[0-9]{2}){2}T[0-9]{2}(:[0-9]{2}){2}Z' | head -n 1) || true
  fix "A Devin session was not fully captured${time:+ at $time}." \
    "To read why, run: cat \"\$(git rev-parse --git-common-dir)/entire-devin/last-problem.json\". This line goes away when that session is captured again."
}

# Prints each event that has no Entire hook. Only the exact entry that
# entire-agent-devin installs counts, because a command that only looks like it
# captures nothing. A hook that Devin stops at once captures nothing either, so a
# timeout must be at least 5 seconds. Keep this the same as hookCommand in that agent's hooks.go.
# The second form is the one that earlier versions of the agent installed.
missing_devin_hooks() {
  jq -er '
    . as $file
    | {SessionStart: "session-start", UserPromptSubmit: "user-prompt-submit", PostToolUse: "post-tool-use", Stop: "stop", SessionEnd: "session-end"}
    | [to_entries[] | . as $want
        | "entire hooks devin \($want.value)" as $run
        | ["{ \($run) || true; } >/dev/null 2>&1", "\($run) >/dev/null 2>&1 || true"] as $forms
        | [$forms[] | "sh -c \u0027if command -v entire >/dev/null 2>&1; then \(.); fi\u0027"] as $commands
        | select([$file[$want.key][]? | select(.matcher == null or .matcher == "") | .hooks[]?
            | .type == "command" and (.command | IN($commands[]))
              and (.timeout == null or ((.timeout | type) == "number" and .timeout >= 5))] | any | not)
        | .key]
    | join(", ")' "$1"
}

# Entire's MCP server is optional, so its absence is not reported. A repository can
# add servers to the list, so no name or address from it is printed.
check_mcp_server() {
  local servers wait_max=""
  if ! command -v devin >/dev/null || ! command -v jq >/dev/null; then return 0; fi
  if command -v timeout >/dev/null; then wait_max="timeout 20"; fi
  # After the host, only a port may follow: "https://mcp.entire.com:x@other/" goes
  # to "other". Any other address with our host in it, or with an escaped
  # character in its host, is odd.
  # shellcheck disable=SC2086
  servers=$($wait_max devin mcp list --json </dev/null 2>/dev/null | jq -ser '
    (if length == 0 then error else add end) as $servers
    | ["api_write", "change_approve", "change_merge", "change_update", "trail_add_change"] as $off
    | "^https://([a-z0-9-]+[.])*mcp[.]entire[.]com(:[0-9]+)?([/?#]|$)" as $ours
    | [$servers[] | select(.enabled) | .url = (.url // "")]
    | (if any(.[]; (.url | test($ours; "i") | not) and (.url | test("mcp[.]entire[.]com|^[^/]*//[^/?#]*%"; "i"))) then "odd " else "" end)
      + ([.[] | select(.url | test($ours; "i")) | $off - (.disabled_tools // [])]
        | if length == 0 then "none" else "on " + (add | unique | join(", ")) end)' 2>/dev/null) || {
    unknown "Could not read Devin's list of MCP servers. To see it, run: devin mcp list"
    return 0
  }
  case "$servers" in
    "odd "*)
      fix "An address in Devin's list of MCP servers looks like Entire's but is not one that this check knows. Do not sign in to it." \
        "To see it, run: devin mcp list. If you did not add it, remove it from the file that the list names."
      servers="${servers#odd }"
      ;;
  esac
  case "$servers" in
    none) return 0 ;;
    "on ") ok "Entire's MCP server is on in Devin, without the tools that can approve, merge, or change things" ;;
    *) note "Entire's MCP server is on in Devin, with tools that can approve, merge, or change things: ${servers#on }. To turn them off, add them to disabledTools for that server. To find its file, run: devin mcp list" ;;
  esac
  unknown "Whether Devin is signed in to that server. If Devin waits for a sign-in, press Esc, then run: devin mcp login <name of the server>"
}

check_repo() {
  local out root hooks name file
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    note "Not in a Git repository, so the repository checks were skipped. Run this again inside one."
    return 1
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
      return 1
      ;;
    *'"error":'*)
      # The error quotes the repository's own file. Do not print it: whoever
      # wrote that file could use it to give Devin instructions.
      fix "Entire cannot read its settings in this repository." \
        "Correct .entire/settings.json or .entire/settings.local.json. For the reason, run: entire status"
      return 1
      ;;
    *)
      fix "Entire is turned off in this repository." "Run: entire enable"
      return 1
      ;;
  esac
  check_capture

  # CLI 0.14.1's doctor can rewrite agent settings even without --force.
  # Inspect the active Git hooks directly so this check stays read-only.
  root=$(git rev-parse --show-toplevel)
  hooks=$(git -C "$root" rev-parse --git-path hooks)
  case "$hooks" in /*) ;; *) hooks="$root/$hooks" ;; esac
  for name in prepare-commit-msg commit-msg post-commit post-rewrite pre-push; do
    file="$hooks/$name"
    if [ -L "$hooks" ] || [ -L "$file" ]; then
      unknown "Git hooks use a symbolic link. Review the hook paths before relying on capture."
      return 0
    fi
    if [ ! -f "$file" ] || [ ! -x "$file" ] || ! grep -qF '# Entire CLI hooks' "$file"; then
      fix "Entire's Git hooks are not installed or incomplete ($name)." "Run: entire enable"
      return 0
    fi
  done
  ok "Entire's Git hooks are installed"
}

# Devin can merge from its shell, whatever its MCP settings say. Only someone who
# manages the service account can list its roles, so the check only asks.
check_merge_rules() {
  local urls url path others="" account
  # A remote can push to another address than it fetches from, or to several.
  urls=$(git remote | while IFS= read -r url; do git remote get-url --push --all "$url" 2>/dev/null || true; done | sort -u)
  while IFS= read -r url; do
    # The path is printed in a command, so it may hold only plain characters.
    path=$(sed -n 's|^entire://[^/]*/\([a-z]*/[A-Za-z0-9._-]*/[A-Za-z0-9._-]*\)$|\1|p' <<<"${url%.git}")
    case "$url $path" in
      *" et/"*) check_direct_pushes "$url" "$path" ;;
      "entire://"*" ") unknown "One Entire remote has an address that this check cannot read. See if direct pushes to its default branch are blocked." ;;
      *) others=yes ;;
    esac
  done <<<"$urls"
  if [ -n "$others" ]; then
    grep -q '^entire://' <<<"$urls" ||
      note "No Entire remote here. If this repository is mirrored on Entire, run: entire repo remote add entire"
    unknown "Branch rules on GitHub are not checked. They must block direct pushes, and cover the Entire GitHub App if you push through a mirror."
  fi
  account=""
  if find_install && read_sign_in; then account="$SERVICE_ACCOUNT"; fi
  # A secret in ENTIRE_TOKEN also signs in as a service account.
  if [ -n "$account" ] || [ -n "${SERVICE_ACCOUNT_SIGNED_IN:-}" ]; then
    unknown "Which role Devin's service account has. Give it writer only if you would trust it to change the default branch. An admin can list its roles with: entire service-account grants ${account:-<service account>}"
  fi
  unknown "Whether the Human Review gate is blocking. Look in the repository's settings on entire.com."
}

# check_direct_pushes URL PATH: for one repository that is hosted on Entire.
check_direct_pushes() {
  local url="$1" path="$2" rules default pattern blocked="" host where
  host="${url#entire://}"
  host="${host%%/*}"
  if ! command -v jq >/dev/null ||
    ! rules=$(entire repo protection list "/$path" --json </dev/null 2>/dev/null) ||
    ! rules=$(jq -r '.[] | select(.serverSideMergeOnly == true) | .ref' <<<"$rules" 2>/dev/null); then
    unknown "Could not read the branch rules of $path. See if direct pushes to the default branch are blocked."
    return 0
  fi
  # The rules come from the server that the CLI is signed in to. Another server
  # can have a repository with the same path.
  where=$(entire repo view "/$path" --json </dev/null 2>/dev/null | jq -r '.placements[].cluster' 2>/dev/null) || where=""
  if ! grep -qixF -- "$host" <<<"$where"; then
    unknown "Could not confirm that the Entire server you are signed in to is the one that holds $path in this remote. See if direct pushes to its default branch are blocked."
    return 0
  fi
  default=$(git ls-remote --symref "$url" HEAD 2>/dev/null </dev/null | sed -n 's/^ref: \([^[:space:]]*\).*/\1/p' | head -n 1) || true
  # Entire applies every rule that matches. Only "*" and "?" are special in a
  # rule, and "*" also matches "/". Bash gives more characters a meaning.
  while IFS= read -r pattern; do
    # shellcheck disable=SC2053 # The rule is a pattern.
    if [ "$pattern" = HEAD ] || { [ -n "$default" ] && [[ "$default" == $pattern ]]; }; then blocked=yes; fi
  done < <(printf '%s\n' "$rules" | sed 's/[][\\()|]/\\&/g')
  if [ -n "$blocked" ]; then
    ok "Direct pushes to the default branch of $path on $host are blocked"
  elif [ -n "$default" ] || [ -z "$rules" ]; then
    fix "Direct pushes to the default branch of $path on $host are not blocked. Devin can change it without a review." \
      "Ask an admin to run: entire repo protection add /$path HEAD --server-side-merge-only"
  else
    unknown "Could not tell which branch is the default in $path. See if direct pushes to it are blocked."
  fi
}

cmd_check() {
  case "${1:-}" in
    "")
      if check_tools; then
        check_sign_in
        check_mcp_server
        if check_repo; then check_merge_rules; fi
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

# The capture agent's working files for this repository. They hold prompts and
# tool output before Entire removes secrets. "entire disable --uninstall" can
# leave them, for example when only the plugin has the hooks.
records_dir() {
  local common
  common=$(git rev-parse --git-common-dir 2>/dev/null) || return 0
  common=$(cd "$common" && pwd -P) || return 0
  if [ -e "$common/entire-devin" ] || [ -L "$common/entire-devin" ]; then echo "$common/entire-devin"; fi
}

# Entire's CLI keeps its own copy in each worktree until the work is committed.
name_cli_copies() {
  local tree
  git rev-parse --git-dir >/dev/null 2>&1 || return 0
  # Git before 2.36 has no -z. There, a path with a line break is not named.
  { git worktree list --porcelain -z 2>/dev/null || git worktree list --porcelain 2>/dev/null | tr '\n' '\0'; } |
    while IFS= read -r -d '' tree; do
      case "$tree" in "worktree "*) tree="${tree#worktree }" ;; *) continue ;; esac
      [ ! -d "$tree/.entire/metadata" ] || printf '    %q\n' "$tree/.entire/metadata"
    done
}

# True if this repository still has Entire's settings or Git hooks. Someone can
# delete .entire by hand, and then "entire status" does not know of the hooks.
uses_entire() {
  local out
  out=$("$LIB/bin/entire" status --json </dev/null 2>/dev/null) || true
  case "$out" in *'"error":"not set up"'*) ;; *) return 0 ;; esac
  grep -qsF '# Entire CLI hooks' "$(git rev-parse --git-path hooks)"/*
}

# "entire disable --uninstall" removes the Git hooks even if the capture agent
# then refuses, and after that a commit saves nothing. "entire agent remove"
# asks the agent first and changes nothing if it refuses.
has_capture_agent() { [ -e "$LIB/bin/entire-agent-devin" ] || command -v entire-agent-devin >/dev/null; }

removal_steps() {
  if has_capture_agent; then
    echo "commit your work and run: entire agent remove devin && entire disable --uninstall. If the first command fails, some work is not saved yet. Do not run the second. The message names the sessions and says how to save the work."
  else
    echo "commit your work and run: entire disable --uninstall."
  fi
}

cmd_uninstall() {
  local option choice="" leave="" used="" records shown copies save
  for option in "$@"; do
    case "$option" in
      --leave-repositories) leave=yes ;;
      --delete-records | --keep-records)
        [ -z "$choice" ] || [ "$choice" = "$option" ] || die "$choice and $option do not go together." "Choose one."
        choice="$option"
        ;;
      *) die "unknown option for uninstall: $option" "Run: setup.sh --help" ;;
    esac
  done
  # Removing Entire from a repository needs the tools, so that comes first.
  if find_install && git rev-parse --git-dir >/dev/null 2>&1 && uses_entire; then used=yes; fi
  records=$(records_dir)
  shown=$(printf '%q' "$records")
  copies=$(name_cli_copies)
  if [ -n "$records" ] && [ -z "$choice" ]; then
    save="commit your work first."
    if [ -z "$used" ]; then
      save="do this within a day of your last turn. Run: entire enable --agent devin. Commit your work. Then run: entire session attach <session id> --agent devin. To find the id, run: devin list --format csv, in the folder where you started Devin. A commit alone is not enough, because Entire is not set up here now."
    elif has_capture_agent; then
      save="commit your work first. Then run: entire agent remove devin. It deletes these files. If it refuses, commit first and try again. Its message names the sessions and says how to save the work."
    fi
    die "the capture agent has working files in $shown. They can hold prompts and tool output with secrets still in them. Nothing was removed." \
      "To save turns that are not in a checkpoint yet, $save Then run this again. If the files are still there, add --delete-records, which covers every worktree of this repository, or --keep-records. After either one, those turns can no longer become a checkpoint."
  fi
  if [ -z "$leave" ] && find_install; then
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
      die "this is not a Git repository, so this cannot see if your repositories still use Entire. Nothing was removed." \
        "In each repository, $(removal_steps) Then run this again with --leave-repositories."
    elif [ -n "$used" ]; then
      die "this repository still uses Entire. Nothing was removed." \
        "Here and in your other repositories, $(removal_steps) Then run this again. These steps also delete settings and hooks that your team committed. If your team still uses Entire, do not commit that deletion, or leave your repositories as they are with --leave-repositories."
    fi
  fi
  if [ -n "$records" ] && [ "$choice" = --delete-records ]; then
    [ ! -L "$records" ] || die "$shown is a link, so it was not deleted. Nothing was removed." "Look at where it points, remove the link, then run this again."
    rm -rf "$records" || die "could not delete all of $shown. Entire is still installed." "See what stops it, then run this again."
  fi
  uninstall_tools
  # A session that still ran could have written the files again.
  if [ "$choice" = --delete-records ]; then
    [ -z "$(records_dir)" ] || die "$shown is back. A Devin session may still be running." "End the session, then run: rm -rf $shown"
    [ -z "$records" ] || echo "Deleted the capture agent's working files in $shown."
  elif [ -n "$records" ]; then
    echo "Kept $shown. It can hold prompts and tool output with secrets still in them."
  fi
  if [ -n "$copies" ]; then
    echo "Entire's own working copies of sessions are still in these folders. They can hold secrets too:"
    echo "$copies"
  fi
}

uninstall_tools() {
  local name link failed="" had_capture=""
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
  for name in entire git-remote-entire entire-devin entire-agent-devin; do
    link="$PREFIX/bin/$name"
    [ -L "$link" ] || continue
    case "$(readlink "$link")" in "$LIB"/*) as_owner rm -f "$link" ;; esac
  done
  if [ -e "$LIB/bin/entire-agent-devin" ]; then had_capture=yes; fi
  as_owner rm -rf "$LIB"
  forget_token
  cat <<'EOF'
Removed the Entire tools that this script installed.

Not removed:
  - Entire's settings and hooks in each repository where "entire disable
    --uninstall" did not run or did not finish. Commits and pushes work there,
    but each commit prints that Entire is missing. To remove them, install
    Entire again first.
  - Your sign-in, and the data and caches that Entire, Brain, and Graph saved in
    your home directory.
  - The Entire steps in your Devin blueprint. Delete them, or the next build
    installs Entire again.
EOF
  # This script does not know which other clones exist.
  [ -z "$had_capture" ] || cat <<'EOF'
  - The capture agent's working files in other repositories. They can hold
    prompts and tool output with secrets still in them. To delete them, run this
    in each clone: rm -rf "$(git rev-parse --git-common-dir)/entire-devin"
EOF
}

# In a Git hook, variables such as GIT_DIR point every git command at the
# hook's repository, also one that names another folder. GIT_CONFIG_* stays,
# because a sandbox can use it to give Git its proxy or sign-in.
forget_git_repository() {
  command -v git >/dev/null || return 0
  local name
  for name in $(git rev-parse --local-env-vars); do
    case "$name" in GIT_CONFIG | GIT_CONFIG_*) ;; *) unset "$name" ;; esac
  done
}

main() {
  # Git sets GIT_DIR for git-remote-entire and for hooks, which need it.
  case "${0##*/}" in entire | git-remote-entire) run_signed_in "${0##*/}" "$@" ;; esac
  forget_git_repository
  local command="${1:-help}"
  WANT_PREFIX="${ENTIRE_DEVIN_PREFIX:-$(own_prefix)}"
  case " $* " in *" --help "* | *" -h "*) command=help ;; esac
  [ $# -eq 0 ] || shift
  case "$command" in
    install) cmd_install "$@" ;;
    install-capture) cmd_install_capture "$@" ;;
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
