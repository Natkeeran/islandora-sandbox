# Composer install failure on the `drupal-11` branch

Date: 2026-12-01. Composer 2.9.8, PHP 8.3.36. `composer.lock` was deleted, so `composer install` resolves everything from scratch.

**Status: not resolved.** The advisory error is fixed. Resolution still fails on `drupal/media_revisions_ui`.

## 1. Security advisory block on `league/flysystem` (fixed)

Error:

```
drupal/flysystem[2.2.0, ..., 2.3.1] require league/flysystem ^1.0.3 -> found league/flysystem[1.0.3, ..., 1.1.10]
but these were not loaded, because they are affected by security advisories
("PKSA-w9tt-7782-78jx", "PKSA-pwh8-d4fr-nywn").
```

Cause: the ignore IDs were under `config.policy.advisories.ignore-id`, which Composer 2.9.8 does not read. `config.audit.ignore` was empty.

Fix: both IDs are now in `config.audit.ignore` in `composer.json`:

```json
"audit": {
   "ignore": {
      "PKSA-w9tt-7782-78jx": "league/flysystem 1.x required by drupal/flysystem 2.x (islandora dependency)",
      "PKSA-pwh8-d4fr-nywn": "league/flysystem 1.x required by drupal/flysystem 2.x (islandora dependency)"
   }
}
```

The dry-run no longer reports this error. The old `policy` block is still in `composer.json` and can be deleted.

## 2. Modules with no Drupal 11 release (open)

After the advisory fix, `composer update --dry-run` failed on `drupal/getjwtonlogin`:

```
drupal/getjwtonlogin 2.0.3 requires drupal/core ^8 || ^9 || ^10
drupal/search_api_solr 4.4.0 conflicts with drupal/core 10.6.23
```

After `getjwtonlogin` was removed from `composer_site.json`, the same failure moved to `drupal/media_revisions_ui`:

```
drupal/media_revisions_ui 2.1.0 requires drupal/core ^9.3 || ^10
drupal/search_api_solr 4.4.0 conflicts with drupal/core 10.6.23
```

Likely cause: both modules rely on `mglaman/composer-drupal-lenient` to relax their `drupal/core` constraint (see `extra.drupal-lenient.allowed-list` and `drupal-11-upgrade.md`). The plugin is not in `vendor/`, so it is not active. With no lock file, Composer has to resolve all packages before it can install the plugin, so it cannot get past these modules on its own. This has not been confirmed by a successful run.

### Option A: remove `media_revisions_ui`

- Remove `"drupal/media_revisions_ui": "2.1.0"` from `composer_site.json` (line 97).
- `drupal-11-upgrade.md` already suggests using core's media Revisions tab instead.
- With both modules gone, nothing needs the lenient plugin. Whether another conflict sits behind this one is unknown until the dry-run passes.

Leftovers in `composer.json` to clean up (harmless as they stand):

- the `drupal/media_revisions_ui` patch entry in `extra.patches` (lines 371–372)
- `extra.drupal-lenient.allowed-list`, which still names `drupal/getjwtonlogin` (line 389) and `drupal/media_revisions_ui`

### Option B: keep the module and bootstrap the lenient plugin

The committed lock contains `mglaman/composer-drupal-lenient` 2.0.0 and `drupal/core` 11.4.10, so installing from it should put the plugin in `vendor/`:

```
git checkout HEAD -- composer.lock
composer install
composer update
```

Not yet run. The committed lock predates the removal of `getjwtonlogin`, so `composer update` is needed afterwards to bring it in line with the current `composer_site.json`.

An alternative that leaves the lock deleted is `composer global require mglaman/composer-drupal-lenient`, which changes the global Composer setup.

## What `drupal/getjwtonlogin` provided

It adds a JWT to Drupal's JSON login response (it depends on `drupal/jwt` for signing). `POST /user/login?_format=json` returns an extra `access_token` field, which a client can send as a bearer token on later REST requests. Which client on the site consumed that token was not checked.

## Re-test

```
composer update --dry-run --no-interaction
```
