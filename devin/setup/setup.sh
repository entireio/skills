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
    --service-account <svc_id>  Also sign Devin cloud sessions in as this
                                service account. "none" turns it off again
    --auth-url <url>            The service account's Auth URL. The default is
                                https://us.auth.entire.io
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
  local self="${BASH_SOURCE[0]}" target
  while [ -L "$self" ]; do
    target=$(readlink "$self")
    case "$target" in /*) self="$target" ;; *) self="$(dirname "$self")/$target" ;; esac
  done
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
  # Every command waits for this, also hooks. macOS has no timeout program.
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
  local target tool found account="" auth_url="" runner
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 is not an option of install, or needs a value." "Run: setup.sh --help"
    case "$1" in
      --service-account) account="$2" ;;
      --auth-url) auth_url="$2" ;;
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
  elif [ ! "$found" -ef "$PREFIX/bin/entire" ]; then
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

  # This finds an accident, not an attacker, who could change this check too.
  if find_install && [ "$(cat "$LIB/script.sha256" 2>/dev/null)" != "$(sha256 "$LIB/bin/entire-devin")" ]; then
    fix "The entire-devin script has changed since it was installed." "Run the install step from your blueprint again."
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
  local out reason kind
  out=$(entire auth status --json </dev/null 2>&1) || true
  if grep -q '"logged_in": *true' <<<"$out"; then
    kind=$(json_text account_type <<<"$out")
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
      "There is no released version to install yet. Watch https://github.com/entireio/external-agents"
    return 0
  elif ! command -v jq >/dev/null; then
    fix "jq is not installed, so the Devin hooks were not checked." "Install jq, then run this again."
    return 0
  # Git does not track this file, so a new clone lacks the setting even if the
  # repository has the hooks.
  elif ! jq -e '.external_agents == true' "$root/.entire/settings.local.json" >/dev/null 2>&1; then
    fix "Devin capture is installed but not turned on in this clone. Devin sessions are not captured." \
      "Run: entire enable --agent devin. If that fails, correct .devin/hooks.v1.json or move it away first."
    return 0
  fi

  # "entire agent list" leaves the agent out if it cannot read its hooks file.
  # "entire enable" fails on such a file too, so the file comes first.
  agents=$(entire agent list </dev/null 2>/dev/null) || true
  if [ -e "$file" ] && { ! missing=$(missing_devin_hooks "$file" 2>/dev/null) || ! grep -Eq '^[ ✓]*devin( |$)' <<<"$agents"; }; then
    fix ".devin/hooks.v1.json cannot be read as a hooks file. Devin sessions are not captured." \
      "Correct the file or move it away. Then run: entire enable --agent devin"
  elif [ ! -e "$file" ] || [ "$missing" = "SessionStart, UserPromptSubmit, Stop, SessionEnd" ]; then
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

# Devin can merge from its shell, whatever its MCP settings say. Only the
# repository's own rules stop a merge that nobody approved.
check_merge_rules() {
  local urls url path others=""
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
  unknown "Whether a merge needs a human review that the author cannot give. Look in the repository's settings on entire.com."
}

# check_direct_pushes URL PATH: for one repository that is hosted on Entire.
check_direct_pushes() {
  local url="$1" path="$2" rules default pattern blocked=""
  if ! command -v jq >/dev/null ||
    ! rules=$(entire repo protection list "/$path" --json </dev/null 2>/dev/null) ||
    ! rules=$(jq -r '.[] | select(.serverSideMergeOnly == true) | .ref' <<<"$rules" 2>/dev/null); then
    unknown "Could not read the branch rules of $path. See if direct pushes to the default branch are blocked."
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
    ok "Direct pushes to the default branch of $path are blocked"
  elif [ -n "$default" ] || [ -z "$rules" ]; then
    fix "Direct pushes to the default branch of $path are not blocked. Devin can change it without a review." \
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
  forget_token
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
  case "${0##*/}" in entire | git-remote-entire) run_signed_in "${0##*/}" "$@" ;; esac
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
