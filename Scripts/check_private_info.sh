#!/bin/bash
# Stops private information from being published. Runs locally, changes nothing,
# and names the file and line without repeating what it found.
#
#   check_private_info.sh                 every file git would publish
#   check_private_info.sh --outgoing      commits on this branch not yet on a remote
#   check_private_info.sh --push REMOTE   commits being pushed (from the pre-push hook)
#   check_private_info.sh --app PATH      a built app
#
# It can't recognise names or read text in images: look at those yourself.
set -euo pipefail
export LC_ALL=C

EMAIL='[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,}'
# GitHub's private addresses, examples, git@host: remotes, icon@2x.png and react@18.2.0-rc.1.
# The first group of every *_OK is what stands before the match; it is kept.
EMAIL_OK='(^|[^A-Za-z0-9._%+-])([A-Za-z0-9._%+-]+@users\.noreply\.github\.com|noreply@[A-Za-z0-9.-]+|[A-Za-z0-9._%+-]+@example\.(com|org|net)|git@[A-Za-z0-9.-]+|[A-Za-z0-9._%+-]+@[0-9]x\.[a-z]+|[A-Za-z0-9._%+-]+@[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9.+-]*)'
# Random bytes in a binary can look like an address, so ask for a common ending there.
EMAIL_BINARY='[A-Za-z0-9._%+-]{3,}@([A-Za-z0-9-]{2,}\.)+(com|org|net|io|dev|app|me|edu|gov|eu|de|uk|fr|es|it|nl|in|bd)([^A-Za-z]|$)'
HOME_PATH='/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+/'
HOME_OK='(^|.)/(Users|home)/(runner|Shared|you|yourname|username|user|name)([^A-Za-z0-9._-]|$)'
TOKEN='(^|[^A-Za-z0-9])(gh[oprsu]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{22,}|glpat-[A-Za-z0-9_-]{20,}|npm_[A-Za-z0-9]{36}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|AIza[A-Za-z0-9_-]{35}|xox[abprs]-[A-Za-z0-9-]{10,}|[rs]k_live_[A-Za-z0-9]{16,}|SG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{32,}|[Bb]earer +[A-Za-z0-9._~+/-]{20,})|hooks\.slack\.com/services/[A-Za-z0-9]+/[A-Za-z0-9]+/[A-Za-z0-9]+|[a-z]://[^][:space:]/:@"]*:[^][:space:]/@$<{("]{4,}@|BEGIN ([A-Z]+ )*PRIVATE KEY'
SECRET_NAME='(password|passwd|passphrase|(^|[^a-z])(pass|pwd)|secret|(api|access|secret|private|signing|encryption)[_-]?key|(access|auth)[_-]?token)'
PASSWORD="$SECRET_NAME[\"']?[[:space:]]*[:=][[:space:]]*(\"[^\"\$<{(]{8,}\"|'[^'\$<{(]{8,}')"
PASSWORD_OK="(.|^)[:=][[:space:]]*[\"'](your|my|example|change|enter)[ _-][a-z _-]*[\"']" # api_key = "YOUR_API_KEY_HERE"
# "token" alone is a common word in code, so its value needs a digit.
QUOTED_TOKEN="token[\"']?[[:space:]]*[:=][[:space:]]*[\"']([^\"'[:space:]\$<{(]{7,}[0-9]|[0-9][^\"'[:space:]\$<{(]{7,})[^\"'[:space:]\$<{(]*[\"']"
# password=abc12345 or password: abc12345, as in settings files. Needs a digit, so code rarely matches.
BARE_PASSWORD="($SECRET_NAME|token)"'([[:space:]]*=[[:space:]]*|: +)([A-Za-z0-9_!@#%^&*+/=-]{4,}[0-9]|[0-9][A-Za-z0-9_!@#%^&*+/=-]{6,})[A-Za-z0-9_!@#%^&*+/=-]*[[:space:]]*(;.*|(#|//).*)?$'
SSN='(^|[^0-9-])[0-9]{3}-[0-9]{2}-[0-9]{4}([^0-9-]|$)'
SECRET_FILE='(^|/)(\.env(\.[^/]*)?|\.netrc|id_(rsa|dsa|ecdsa|ed25519)|[^/]*\.(p12|pfx|pem|key|cer|mobileprovision|provisionprofile|keychain|keychain-db|jks|keystore))$'
SECRET_FILE_OK='\.env\.(example|sample|template)$'

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
found="$work/found"; : > "$found"
TAB=$'\t'

# look LINES KIND PATTERN ALLOWED [GREP-FLAG]. LINES holds "place<TAB>line<TAB>text".
look() {
    sed -E "s~$4~\\1~g${5:+I}" "$1" | { grep -aE ${5:-} -e "$3" || true; } \
        | awk -F'\t' -v kind="$2" '{ print $1 ($2 == "" ? "" : " line " $2) " contains " kind }' >> "$found"
}

check_lines() { # LINES [EMAIL-PATTERN]
    look "$1" "an email address" "${2:-$EMAIL}" "$EMAIL_OK"
    look "$1" "a home-folder path" "$HOME_PATH" "$HOME_OK"
    look "$1" "a token or private key" "$TOKEN" '(^$)'
    look "$1" "a password or secret" "$PASSWORD|$QUOTED_TOKEN|$BARE_PASSWORD" "$PASSWORD_OK" -i
    look "$1" "a US social security number" "$SSN" '(^$)'
}

check_names() { # paths on stdin
    { grep -aE "$SECRET_FILE" || true; } | { grep -avE "$SECRET_FILE_OK" || true; } \
        | sed 's/$/ is a secret or certificate file/' >> "$found"
}

check_binary() { # PLACE, bytes on stdin
    cat > "$work/raw"
    case "$(head -c 2 "$work/raw" | od -An -tx1 | tr -d ' \n')" in
        fffe|feff) iconv -f UTF-16 -t UTF-8 "$work/raw" > "$work/utf8" 2>/dev/null && mv "$work/utf8" "$work/raw" ;; # text, not binary
    esac
    tr -c '[:print:]' '\n' < "$work/raw" | awk -v place="$1" 'length >= 6 { print place "\t\t" $0 }' > "$work/binary"
    check_lines "$work/binary" "$EMAIL_BINARY"
}

check_files() {
    cd "$(git rev-parse --show-toplevel)"
    git ls-files -co --exclude-standard -z > "$work/files"
    : > "$work/lines"
    local file
    while IFS= read -r -d '' file; do
        [ -e "$file" ] || [ -L "$file" ] || continue # deleted, not committed yet
        printf '%s\n' "$file" | check_names
        if [ -L "$file" ]; then
            printf '%s\t\t%s\n' "$file" "$(readlink "$file")" >> "$work/lines"
        elif [ ! -f "$file" ]; then
            continue # a nested repository
        elif [ ! -s "$file" ] || grep -qI '' "$file"; then
            PLACE="$file" awk '{ print ENVIRON["PLACE"] "\t" FNR "\t" $0 }' < "$file" >> "$work/lines"
        else
            check_binary "$file" < "$file"
        fi
    done < "$work/files"
    check_lines "$work/lines"
}

# Only what each commit adds. Older lines are already public.
check_commit() {
    local sha=$1 short=${1:0:7} file
    git log -1 --format='%an <%ae>%n%cn <%ce>%n%B' "$sha" \
        | awk -v place="commit $short (author or message)" '{ print place "\t\t" $0 }' > "$work/lines"
    git -c core.quotePath=false show --remerge-diff --format= --no-color --no-ext-diff --no-textconv \
        --no-renames --src-prefix=a/ --dst-prefix=b/ -U0 "$sha" \
        | awk -v commit="$short" '
            minus > 0 && /^-/ { minus--; next }
            plus > 0 && /^\+/ { plus--; print file " (commit " commit ")\t" line++ "\t" substr($0, 2); next }
            /^\+\+\+ / { file = substr($0, 7); sub(/\t$/, "", file); next }
            /^@@ / {
                split($2, a, ","); split($3, b, ",")
                minus = (a[2] == "" ? 1 : a[2]); plus = (b[2] == "" ? 1 : b[2])
                line = substr(b[1], 2) + 0
            }' >> "$work/lines"
    check_lines "$work/lines"

    git show --remerge-diff --format= --no-renames --diff-filter=d --name-only -z "$sha" > "$work/files"
    tr '\0' '\n' < "$work/files" | check_names
    git show --remerge-diff --format= --no-renames --diff-filter=d --numstat -z "$sha" \
        | tr '\0' '\n' | { grep -a "^-$TAB-$TAB" || true; } | cut -f3- > "$work/binaries"
    while IFS= read -r file; do
        git cat-file blob "$sha:$file" | check_binary "$file (commit $short)"
    done < "$work/binaries"
}

check_commits() { # git rev-list arguments
    git rev-list "$@" > "$work/commits"
    local sha
    while read -r sha; do check_commit "$sha"; done < "$work/commits"
}

case "${1:-}" in
    "") check_files ;;
    --outgoing) check_commits HEAD --not --remotes ;;
    --push)
        # One line per branch or tag: local ref, local id, remote ref, remote id.
        while read -r _ sha _ _; do
            case "$sha" in *[!0]*) ;; *) continue ;; esac # all zeros: deleting a branch
            if [ "$(git cat-file -t "$sha")" = tag ]; then
                git cat-file tag "$sha" | awk '{ print "tag\t\t" $0 }' > "$work/tag"
                check_lines "$work/tag"
            fi
            check_commits "$sha" --not --remotes="${2:?remote name missing}"
        done ;;
    --app)
        [ -d "${2:?app path missing}" ] || { echo "No app at $2" >&2; exit 2; }
        find "$2" -type f > "$work/files"
        check_names < "$work/files"
        while IFS= read -r file; do check_binary "${file#"$2"/}" < "$file"; done < "$work/files" ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

if [ -s "$found" ]; then
    echo "❌ Private information found. Nothing should be published yet:" >&2
    sort -u "$found" | sed 's/^/   /' >&2
    exit 1
fi
echo "✅ No private information found."
