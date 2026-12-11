#!/bin/bash
#
# Run this command in your terminal to install.
: '

curl -L 20goto10.run | bash

Or, on a computer without curl (such as a fresh Debian):

wget -qO- https://20goto10.run | bash

' :

# This script installs aptdate and its terminal reminder on a Debian or Ubuntu computer.
# Run it again at any time to update aptdate to the latest version.
set -euo pipefail

if ! command -v apt-get >/dev/null; then
    echo "This computer does not use apt. aptdate works only on Debian and Ubuntu." >&2
    exit 1
fi
if [ "$EUID" -eq 0 ]; then
    as_root() { "$@"; }
else
    [ -n "${APTDATE_SELF_UPDATE:-}" ] || echo "Installing aptdate. sudo asks for your password."
    as_root() { sudo "$@"; }
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

cat > "$WORK_DIR/aptdate" <<'APTDATE'
#!/bin/bash
set -euo pipefail

if [ -t 1 ]; then
    BOLD=$'\e[1m' DIM=$'\e[2m' RED=$'\e[31m' GREEN=$'\e[32m' YELLOW=$'\e[33m' RESET=$'\e[0m'
else
    BOLD="" DIM="" RED="" GREEN="" YELLOW="" RESET=""
fi

if [ "$EUID" -eq 0 ]; then
    as_root() { "$@"; }
    PASSWORD_NOTE=""
else
    as_root() { sudo "$@"; }
    PASSWORD_NOTE=" (needs your password)"
fi

# Wait up to five minutes if automatic updates are already using apt, instead of failing at once.
APT_WAIT=(-o DPkg::Lock::Timeout=300)

heading() { printf '\n%s== %s ==%s\n' "$BOLD" "$1" "$RESET"; }
explain() { printf '%s%s%s\n' "$DIM" "$1" "$RESET"; }

package_summary() {
    local summary
    summary=$(apt-cache show --no-all-versions "$1" 2>/dev/null | awk -F': ' '/^Description(-[a-z_A-Z]+)?:/ {print $2; exit}')
    printf '%s' "${summary:-no description}"
}

record_run() { as_root touch /var/lib/aptdate/last-run; }

# Ubuntu writes /var/run/reboot-required after updates that need a restart. Debian usually does not,
# so also compare the running kernel with the newest one installed.
newest_installed_kernel() {
    find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null | sed 's/^vmlinuz-//' | sort -V | tail -n 1
}

report_restart() {
    local newest_kernel
    newest_kernel=$(newest_installed_kernel)
    if [ -f /var/run/reboot-required ]; then
        echo "${YELLOW}${BOLD}Restart your computer to finish the update.${RESET}"
        if [ -f /var/run/reboot-required.pkgs ]; then
            explain "These packages need the restart:"
            sort -u /var/run/reboot-required.pkgs | sed 's/^/  /'
        fi
    elif [ -n "$newest_kernel" ] && [ "$newest_kernel" != "$(uname -r)" ]; then
        echo "${YELLOW}${BOLD}Restart your computer to finish the update.${RESET}"
        explain "A newer Linux kernel is installed ($newest_kernel) than the one running ($(uname -r))."
    else
        return 1
    fi
}

# Ubuntu names a newer release here. do-release-upgrade exits with 0 only when one is available, and the
# Prompt line in /etc/update-manager/release-upgrades decides which releases it looks for.
report_new_release() {
    command -v do-release-upgrade >/dev/null || return 0
    local release_check
    if release_check=$(timeout 30 do-release-upgrade -c 2>/dev/null); then
        heading "New Ubuntu release"
        tail -n 2 <<< "$release_check" | head -n 1
        explain "aptdate does not upgrade Ubuntu. Run sudo do-release-upgrade when you are ready."
    fi
}

# An Ubuntu release upgrade turns off every source that is not Ubuntu's own. It adds Enabled: no to a
# .sources file, and comments out a .list file it cannot convert and renames it to .list.disabled.
# Prints one line per turned-off source: the file, the address and the suite.
turned_off_sources() {
    local file
    for file in /etc/apt/sources.list.d/*.disabled; do
        [ -f "$file" ] || continue
        sed -n 's/^#[[:space:]]*deb[[:space:]]\+\(\[[^]]*\][[:space:]]\+\)\{0,1\}\([^[:space:]]\+\)[[:space:]]\+\([^[:space:]]\+\).*/\2 \3/p' "$file" |
            while read -r address suite; do printf '%s %s %s\n' "$file" "$address" "$suite"; done
    done
    for file in /etc/apt/sources.list.d/*.sources; do
        [ -f "$file" ] || continue
        awk -v RS= -v file="$file" '{
            enabled = 1; address = ""; suite = ""
            count = split($0, lines, "\n")
            for (i = 1; i <= count; i++) {
                key = tolower(lines[i]); sub(/:.*/, "", key)
                value = lines[i]; sub(/^[^:]*:[ \t]*/, "", value)
                if (key == "enabled" && tolower(value) ~ /^no/) enabled = 0
                if (key == "uris") address = value
                if (key == "suites") suite = value
            }
            if (!enabled) print file, address, suite
        }' "$file"
    done
}

# A package such as claude-desktop writes its own source when it is configured. Names the installed
# package whose install script mentions the source's server, if there is one.
package_that_writes_source() {
    local server
    server=$(sed 's#^[a-z+]*://##; s#/.*##' <<< "$1")
    grep -lF "$server" /var/lib/dpkg/info/*.postinst 2>/dev/null | sed -n '1{s#.*/##; s/\.postinst$//; s/:.*//; p}' || true
}

report_turned_off_sources() {
    local sources_off file address suite package release
    sources_off=$(turned_off_sources)
    [ -n "$sources_off" ] || return 0
    release=$(. /etc/os-release && echo "${VERSION_CODENAME:-}")
    heading "Sources that are turned off"
    explain "A release upgrade turns off every source that is not Ubuntu's own. You get no updates from these until you turn them back on."
    while read -r file address suite; do
        printf '  %s%s%s\n      %s%s, suite %s%s\n' "$BOLD" "$file" "$RESET" "$DIM" "$address" "$suite" "$RESET"
        package=$(package_that_writes_source "$address")
        if [ -n "$package" ] && [[ "$file" == *.disabled ]]; then
            printf '      The %s package writes this source. To turn it back on, run:\n' "$package"
            printf '      sudo dpkg-reconfigure %s && sudo rm %s\n' "$package" "$file"
        elif [ -n "$package" ]; then
            printf '      The %s package writes this source. To turn it back on, run:\n' "$package"
            printf '      sudo dpkg-reconfigure %s\n' "$package"
        elif [[ "$file" == *.disabled ]]; then
            printf '      The upgrade could not convert this file. Write the source again as a .sources file\n'
            printf '      (see man sources.list), then delete this one. Delete it too if you no longer use it.\n'
        else
            printf '      Check that the supplier publishes packages for %s. If the suite names an older\n' "${release:-this release}"
            printf '      release, change it to %s. Then change Enabled: no to Enabled: yes:\n' "${release:-this one}"
            printf '      sudoedit %s\n' "$file"
        fi
    done <<< "$sources_off"
    explain "Delete the file of any source you no longer use, and aptdate stops listing it."
    explain "When you have turned a source back on, run aptdate again to get its updates."
}

human_size() { numfmt --to=iec --suffix=B "$1"; }

# Lines under an apt heading such as "The following upgrades have been deferred", as one name per line.
apt_section() {
    awk -v title="$2" 'index($0, title) {inside = 1; next} inside && /^  / {print; next} {inside = 0}' <<< "$1" | tr -s ' ' '\n' | sed '/^$/d'
}

# aptdate checks whether a newer version of itself is published, and lists it with the other
# updates. It installs it only when you answer yes, using the exact copy it checked.
APTDATE_SOURCE=https://20goto10.run/
PUBLISHED_INSTALLER=""
fetch_published_installer() {
    if command -v curl >/dev/null; then
        curl -fsSL --max-time 5 "$APTDATE_SOURCE" 2>/dev/null
    elif command -v wget >/dev/null; then
        wget -qO- --timeout=5 "$APTDATE_SOURCE" 2>/dev/null
    fi
}

aptdate_is_outdated() {
    PUBLISHED_INSTALLER=$(fetch_published_installer) || return 1
    local published_aptdate published_reminder
    published_aptdate=$(sed -n '/^cat > "$WORK_DIR\/aptdate" <</,/^APTDATE$/p' <<< "$PUBLISHED_INSTALLER" | sed '1d;$d')
    published_reminder=$(sed -n '/^cat > "$WORK_DIR\/reminder.sh" <</,/^REMINDER$/p' <<< "$PUBLISHED_INSTALLER" | sed '1d;$d')
    [ -n "$published_aptdate" ] || return 1
    [ "$published_aptdate" != "$(cat /usr/local/bin/aptdate)" ] || [ "$published_reminder" != "$(cat /usr/local/share/aptdate/reminder.sh 2>/dev/null)" ]
}

heading "Checking for updates"
explain "Downloading the latest package lists from the servers${PASSWORD_NOTE}."
as_root apt-get "${APT_WAIT[@]}" update -qq
echo "${GREEN}Package lists are up to date.${RESET}"
APTDATE_UPDATE=0
if aptdate_is_outdated; then APTDATE_UPDATE=1; fi

UPGRADE_PREVIEW=$(apt-get -s full-upgrade 2>/dev/null)
AUTOREMOVE_PREVIEW=$(apt-get -s autoremove 2>/dev/null)

mapfile -t UPGRADE_LINES < <(grep '^Inst ' <<< "$UPGRADE_PREVIEW" || true)
mapfile -t UPGRADE_REMOVALS < <(awk '/^Remv / {print $2}' <<< "$UPGRADE_PREVIEW")
mapfile -t AUTOREMOVE_PACKAGES < <(awk '/^Remv / {print $2}' <<< "$AUTOREMOVE_PREVIEW")
mapfile -t DEFERRED_PACKAGES < <(apt_section "$UPGRADE_PREVIEW" "deferred due to phasing")
mapfile -t KEPT_BACK_PACKAGES < <(apt_section "$UPGRADE_PREVIEW" "have been kept back")

UPDATE_PATTERN='^Inst [^ ]+ \[([^]]+)\] \(([^ ]+)'
NEW_PATTERN='^Inst [^ ]+ \(([^ ]+)'
SECURITY_COUNT=0
if [ ${#UPGRADE_LINES[@]} -gt 0 ]; then
    heading "Packages to update (${#UPGRADE_LINES[@]})"
    explain "Each line shows the package, what it is, and the version change."
    explain "\"security\" means the update fixes a known security problem. Install these soon."
    for line in "${UPGRADE_LINES[@]}"; do
        name=$(awk '{print $2}' <<< "$line")
        change="" kind=""
        if [[ "$line" =~ $UPDATE_PATTERN ]]; then
            change="${BASH_REMATCH[1]} -> ${BASH_REMATCH[2]}"
            kind="update"
        elif [[ "$line" =~ $NEW_PATTERN ]]; then
            change="new, version ${BASH_REMATCH[1]}"
            kind="new"
        fi
        tag=""
        if [[ "$line" == *-security* ]]; then
            tag=" ${RED}[security]${RESET}"
            SECURITY_COUNT=$((SECURITY_COUNT + 1))
        elif [ "$kind" = "new" ]; then
            tag=" ${YELLOW}[new package]${RESET}"
        fi
        printf '  %s%s%s%s\n' "$BOLD" "$name" "$RESET" "$tag"
        printf '      %s\n' "$(package_summary "$name")"
        printf '      %s%s%s\n' "$DIM" "$change" "$RESET"
    done
    DOWNLOAD_BYTES=$(apt-get --print-uris -qq full-upgrade 2>/dev/null | awk '{total += $3} END {print total + 0}')
    echo
    echo "Download size: $(human_size "$DOWNLOAD_BYTES")"
fi

if [ ${#UPGRADE_REMOVALS[@]} -gt 0 ]; then
    heading "Packages the update must remove (${#UPGRADE_REMOVALS[@]})"
    explain "The new versions conflict with these packages. Read this list with care before you continue."
    for name in "${UPGRADE_REMOVALS[@]}"; do
        printf '  %s%s%s\n      %s\n' "$BOLD" "$name" "$RESET" "$(package_summary "$name")"
    done
fi

if [ ${#AUTOREMOVE_PACKAGES[@]} -gt 0 ]; then
    FREED_KB=$(dpkg-query -W -f='${Installed-Size}\n' "${AUTOREMOVE_PACKAGES[@]}" | awk '{total += $1} END {print total + 0}')
    heading "Unused packages to remove (${#AUTOREMOVE_PACKAGES[@]}, frees $(human_size $((FREED_KB * 1024))))"
    explain "Other packages installed these as helpers. Nothing needs them now, so removing them is safe."
    for name in "${AUTOREMOVE_PACKAGES[@]}"; do
        printf '  %s%s%s\n      %s\n' "$BOLD" "$name" "$RESET" "$(package_summary "$name")"
    done
fi

if [ ${#DEFERRED_PACKAGES[@]} -gt 0 ]; then
    heading "Updates that wait for later (${#DEFERRED_PACKAGES[@]})"
    explain "Ubuntu sends some updates to a few computers at a time, to find problems early."
    explain "This computer is not in the group yet. A later run installs them. You do not need to do anything."
    printf '  %s\n' "${DEFERRED_PACKAGES[@]}"
fi

if [ ${#KEPT_BACK_PACKAGES[@]} -gt 0 ]; then
    heading "Updates held back (${#KEPT_BACK_PACKAGES[@]})"
    explain "apt cannot install these without other changes it will not make on its own."
    printf '  %s\n' "${KEPT_BACK_PACKAGES[@]}"
fi

if [ "$APTDATE_UPDATE" -eq 1 ]; then
    heading "aptdate itself"
    explain "A newer version of aptdate is published at 20goto10.run. It installs last, after the packages."
fi

APT_CHANGES=$((${#UPGRADE_LINES[@]} + ${#UPGRADE_REMOVALS[@]} + ${#AUTOREMOVE_PACKAGES[@]}))
if [ "$APT_CHANGES" -eq 0 ] && [ "$APTDATE_UPDATE" -eq 0 ]; then
    echo
    echo "${GREEN}Your system is up to date. There is nothing to do.${RESET}"
    record_run
    report_restart || true
    report_new_release
    report_turned_off_sources
    exit 0
fi

heading "Summary"
APTDATE_NOTE=""
if [ "$APTDATE_UPDATE" -eq 1 ]; then APTDATE_NOTE=", plus a newer aptdate"; fi
echo "  ${#UPGRADE_LINES[@]} to update (${SECURITY_COUNT} security), $((${#UPGRADE_REMOVALS[@]} + ${#AUTOREMOVE_PACKAGES[@]})) to remove${APTDATE_NOTE}"
echo
read -r -p "Install these changes now? (Y/n): " confirm
if [[ "$confirm" =~ ^[Nn] ]]; then
    echo "Cancelled. Nothing was changed."
    exit 0
fi

if [ "$APT_CHANGES" -gt 0 ]; then
    heading "Installing updates"
    as_root apt-get "${APT_WAIT[@]}" full-upgrade -y
    heading "Removing unused packages"
    as_root apt-get "${APT_WAIT[@]}" autoremove -y
    heading "Deleting downloaded package files"
    explain "apt keeps a copy of each file it downloaded. The updates are installed, so these copies are not needed."
    as_root apt-get "${APT_WAIT[@]}" clean
fi

heading "Done"
record_run
report_restart || echo "${GREEN}All updates are installed. You do not need to restart.${RESET}"
report_new_release
report_turned_off_sources

if [ "$APTDATE_UPDATE" -eq 1 ]; then
    heading "Updating aptdate"
    NEW_INSTALLER=$(mktemp)
    printf '%s\n' "$PUBLISHED_INSTALLER" > "$NEW_INSTALLER"
    # exec, so this copy of aptdate stops reading itself before the installer replaces it.
    APTDATE_SELF_UPDATE=1 exec bash -c 'bash "$1"; status=$?; rm -f "$1"; exit "$status"' aptdate-update "$NEW_INSTALLER"
fi
APTDATE

cat > "$WORK_DIR/reminder.sh" <<'REMINDER'
# Shows how many days have passed since the last aptdate run, when a terminal opens.
aptdate_reminder() {
    case $- in *i*) ;; *) return 0 ;; esac
    if [ ! -f /var/lib/aptdate/last-run ]; then
        printf '\033[33m%s\033[0m\n' "aptdate has no record of a run on this computer. Run aptdate to update your system."
        return 0
    fi
    aptdate_days_since=$(( ($(date +%s) - $(stat -c %Y /var/lib/aptdate/last-run)) / 86400 ))
    if [ "$aptdate_days_since" -ge 7 ]; then
        printf '\033[1;33m%s\033[0m\n' "Last aptdate run: $aptdate_days_since days ago. Run aptdate to update your system."
    elif [ "$aptdate_days_since" -eq 0 ]; then
        printf '\033[90m%s\033[0m\n' "Last aptdate run: today."
    elif [ "$aptdate_days_since" -eq 1 ]; then
        printf '\033[90m%s\033[0m\n' "Last aptdate run: 1 day ago."
    else
        printf '\033[90m%s\033[0m\n' "Last aptdate run: $aptdate_days_since days ago."
    fi
    unset aptdate_days_since
}
aptdate_reminder
unset -f aptdate_reminder
REMINDER

as_root install -d /usr/local/bin /usr/local/share/aptdate /var/lib/aptdate
as_root install -m 755 "$WORK_DIR/aptdate" /usr/local/bin/aptdate
as_root install -m 644 "$WORK_DIR/reminder.sh" /usr/local/share/aptdate/reminder.sh

REMINDER_HOOK='if [ -r /usr/local/share/aptdate/reminder.sh ]; then . /usr/local/share/aptdate/reminder.sh; fi'
for shell_startup_file in /etc/bash.bashrc /etc/zsh/zshrc; do
    [ -f "$shell_startup_file" ] || continue
    grep -qxF "$REMINDER_HOOK" "$shell_startup_file" || printf '\n%s\n' "$REMINDER_HOOK" | as_root tee -a "$shell_startup_file" >/dev/null
done

if [ -n "${APTDATE_SELF_UPDATE:-}" ]; then
    echo "aptdate is updated."
else
    echo "aptdate is installed. Run aptdate now, or open a new terminal to see the reminder."
fi
