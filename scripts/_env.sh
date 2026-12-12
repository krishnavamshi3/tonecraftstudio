# Shared env for the dev scripts. Source me; don't execute.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export PROJECT_ID="${FIREBASE_PROJECT_ID:-demo-tonecraft}"

# firebase-tools >= 15.39 needs JDK >= 25 (Homebrew keg-only openjdk@25).
if [ -z "${JAVA_HOME:-}" ] || ! "$JAVA_HOME/bin/java" -version 2>&1 | grep -Eq 'version "(2[5-9]|[3-9][0-9])'; then
  BREW_JDK=/opt/homebrew/opt/openjdk@25/libexec/openjdk.jdk/Contents/Home
  [ -d "$BREW_JDK" ] && export JAVA_HOME="$BREW_JDK"
fi
[ -n "${JAVA_HOME:-}" ] && export PATH="$JAVA_HOME/bin:$PATH"

command -v firebase >/dev/null || { echo "firebase CLI not found (npm i -g firebase-tools)" >&2; return 1 2>/dev/null || exit 1; }
