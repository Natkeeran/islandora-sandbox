#!/usr/bin/env bash
# Prints the CI matrix as one line of JSON: {"include":[{drupal, php, constraint, experimental, reason}]}.
#
# Same rule as digitalutsc/reusable_workflows' islandora-module-ci.yml:
#   - majors: every major drupal.org lists in supported_branches
#   - minors: the MINORS_PER_MAJOR newest minors of each major that have a
#     stable release and are still supported
#   - a major with no stable release yet (the next major) gets its newest
#     branch, non-blocking
# In addition, a version outside composer.json's own drupal/core-recommended
# constraint is non-blocking: the site only claims to work on what it
# requires, and the other versions are reported so the distance to them is
# visible, not enforced. The constraint is read as a caret range (^11.4 =
# 11.4 and later 11.x), which is what this project uses.
#
# PHP: DEFAULT_PHP (what the deployed image runs), raised to the minor's own
# minimum when that is higher.
#
# Environment: MINORS_PER_MAJOR (2), DEFAULT_PHP (8.4), DRUPAL_VERSIONS
# (override, JSON array of minors, e.g. '["11.4"]'), COMPOSER_JSON (composer.json).
set -euo pipefail

minors_per_major=${MINORS_PER_MAJOR:-2}
default_php=${DEFAULT_PHP:-8.4}
override=${DRUPAL_VERSIONS:-}
composer_json=${COMPOSER_JSON:-composer.json}

fail() { echo "::error title=Drupal matrix::$*" >&2; exit 1; }
fetch() { curl -fsSL --retry 3 --retry-all-errors "$@"; }

site_constraint=$(jq -r '.require["drupal/core-recommended"] // empty' "$composer_json")
site_min=$(grep -oE '[0-9]+(\.[0-9]+)?' <<<"$site_constraint" | head -n1 || true)
[ -n "$site_min" ] || fail "No Drupal version in require.drupal/core-recommended ('$site_constraint') of $composer_json"
site_major=${site_min%%.*}
site_minor=0
if [[ $site_min == *.* ]]; then site_minor=${site_min#*.}; fi

if [ -n "$override" ]; then
  plan=$(jq -r '.[] | "\(.) false"' <<<"$override")
else
  feed_url=https://updates.drupal.org/release-history/drupal/current
  feed=$(fetch "$feed_url") || fail "Could not download $feed_url"
  supported=$(sed -n 's:.*<supported_branches>\(.*\)</supported_branches>.*:\1:p' <<<"$feed" | tr ',' '\n' | sed 's/\.$//' | grep . || true)
  [ -n "$supported" ] || fail "No <supported_branches> in $feed_url (feed format changed?)"
  bad=$(grep -vE '^[0-9]+\.[0-9]+$' <<<"$supported" || true)
  [ -z "$bad" ] || fail "Unexpected supported branch(es) in $feed_url: $(tr '\n' ' ' <<<"$bad")"
  releases=$(grep -oE '<version>[0-9]+\.[0-9]+\.[0-9]+[^<]*</version>' <<<"$feed" | sed -E 's:</?version>::g' || true)
  [ -n "$releases" ] || fail "No <version> entries in $feed_url (feed format changed?)"

  # One line per Drupal minor: "<minor> <next major?>"
  plan=""
  while read -r major; do
    released=$(grep -E "^${major}\.[0-9]+\.[0-9]+$" <<<"$releases" | cut -d. -f1,2 | sort -uVr || true)
    if [ -n "$released" ]; then
      stable=$(grep -Fx -f <(grep -E "^${major}\." <<<"$supported") <<<"$released" | head -n "$minors_per_major" || true)
      if [ -n "$stable" ]; then
        plan+=$(awk '{print $0 " false"}' <<<"$stable")$'\n'
      fi
    else
      plan+="$(grep -E "^${major}\." <<<"$supported" | sort -Vr | head -n1) true"$'\n'
    fi
  done < <(cut -d. -f1 <<<"$supported" | sort -un)
fi

rows=()
while read -r minor next_major; do
  [ -n "$minor" ] || continue
  core=https://git.drupalcode.org/project/drupal/-/raw/${minor}.x
  constraint_php=$(fetch "$core/core/composer.json" | jq -r '.require.php // empty') \
    || fail "Could not download $core/core/composer.json"
  min_php=$(grep -oE '[0-9]+\.[0-9]+' <<<"$constraint_php" | head -n1 || true)
  [ -n "$min_php" ] || fail "No PHP version in require.php ('$constraint_php') of $core/core/composer.json"
  php=$(printf '%s\n' "$default_php" "$min_php" | sort -V | tail -n1)

  # "~12.0.0" only matches stable releases; a major without one needs its
  # pre-releases allowed.
  constraint="~${minor}.0"
  reason=""
  if [ "$next_major" = true ]; then
    constraint="~${minor}.0@dev"
    reason="next major, no stable release yet"
  elif [ "${minor%%.*}" != "$site_major" ] || [ "${minor#*.}" -lt "$site_minor" ]; then
    reason="composer.json requires drupal/core-recommended $site_constraint"
  fi
  experimental=false
  [ -z "$reason" ] || experimental=true
  rows+=("$(jq -cn --arg d "$minor" --arg p "$php" --arg c "$constraint" --arg r "$reason" --argjson e "$experimental" \
    '{drupal:$d, php:$p, constraint:$c, experimental:$e, reason:$r}')")
done <<<"$plan"

[ "${#rows[@]}" -gt 0 ] || fail "Computed an empty Drupal matrix"
printf '%s\n' "${rows[@]}" | jq -sc '{include: sort_by(.drupal | split(".") | map(tonumber))}'
