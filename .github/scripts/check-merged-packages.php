<?php

/**
 * @file
 * Fails when a package required by a merged composer file is not in the lock.
 *
 * Composer_site.json is merged by wikimedia/composer-merge-plugin. On a build
 * without vendor/, the plugin is installed first and then runs a second
 * update with the merged requirements. When that second update fails,
 * Composer reverts the lock and still exits 0, leaving a site without any of
 * the composer_site.json packages. This check makes that a failure.
 */

$root = json_decode(file_get_contents('composer.json'), TRUE);
$lock = json_decode(file_get_contents('composer.lock'), TRUE);
$locked = [];
foreach (array_merge($lock['packages'] ?? [], $lock['packages-dev'] ?? []) as $package) {
  $locked[strtolower($package['name'])] = TRUE;
}

$missing = [];
$checked = 0;
foreach ($root['extra']['merge-plugin']['include'] ?? [] as $file) {
  $merged = json_decode(file_get_contents($file), TRUE);
  foreach (array_keys($merged['require'] ?? []) as $name) {
    // Platform requirements (php, ext-*) are not packages.
    if (!str_contains($name, '/')) {
      continue;
    }
    $checked++;
    if (!isset($locked[strtolower($name)])) {
      $missing[] = "$name ($file)";
    }
  }
}

if ($missing) {
  fwrite(STDERR, "::error title=Merged packages missing::" . count($missing) . " of $checked packages from the merged composer files are not in composer.lock; the merge-plugin update did not apply.\n");
  fwrite(STDERR, implode("\n", $missing) . "\n");
  exit(1);
}
echo "All $checked packages from the merged composer files are locked.\n";
