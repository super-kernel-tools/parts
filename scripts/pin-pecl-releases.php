<?php

declare(strict_types=1);

/*
 * Prints a Composer requirement, as ext-<name>:<version>, for each PECL extension whose release SKERNEL selects and
 * whose versions the project limits: the newest stable release in the given list that the project accepts. Requiring
 * it pins the project to that list. SKERNEL selects the newest stable release on PECL that the project accepts, and
 * fails when PECL does not list it, which PECL's CDN can serve hours old, so a run then retries instead of building an
 * older release. The constraints are read as SKERNEL reads them: the root requirements, the development ones of a
 * development installation, and those of every installed package, less every conflict.
 *
 * With --all it prints instead every release in the list that the project accepts, as <name> <version>, newest first:
 * of PHP those that the root requirement on php accepts, as SKERNEL resolves a project's PHP, and of each of these
 * extensions every release that it would select. mirror-sources.sh keeps their sources.
 *
 * Usage: php pin-pecl-releases.php [--all] <composer/semver autoloader> <releases> <project>
 * The releases are lines of a name, php or an extension's, and a version, such as those of list-inputs.sh; others are
 * ignored.
 */

use Composer\Semver\Semver;

$arguments = array_slice($argv, 1);
$all = '--all' === ($arguments[0] ?? null);

if ($all) {
    array_shift($arguments);
}

if (3 !== count($arguments)) {
    fwrite(STDERR, "Usage: php pin-pecl-releases.php [--all] <composer/semver autoloader> <releases> <project>\n");

    exit(2);
}

[$autoloader, $list, $project] = $arguments;

require $autoloader;

$read = static fn(string $path): array => json_decode(
    (string) file_get_contents($path),
    true,
    512,
    JSON_THROW_ON_ERROR,
);
$manifest = $read($project . '/composer.json');
$installed = $read($project . '/vendor/composer/installed.json');
$requirements = [
    $manifest['require'] ?? [],
];
$conflicts = [
    $manifest['conflict'] ?? [],
];

if (true === ($installed['dev'] ?? false)) {
    $requirements[] = $manifest['require-dev'] ?? [];
}

foreach ($installed['packages'] ?? [] as $package) {
    $requirements[] = $package['require'] ?? [];
    $conflicts[] = $package['conflict'] ?? [];
}

$releases = [];

foreach (file($list, FILE_IGNORE_NEW_LINES) ?: [] as $line) {
    $fields = explode(' ', $line);

    if (2 === count($fields)) {
        $releases[$fields[0]][] = $fields[1];
    }
}

if ($all) {
    $php = $manifest['require']['php'] ?? null;

    foreach (Semver::rsort($releases['php'] ?? []) as $release) {
        if (!is_string($php) || Semver::satisfies($release, $php)) {
            echo 'php ', $release, "\n";
        }
    }
}

// The links of an extension, by the lowercase name that Composer compares.
$links = static function (array $lists, string $link): array {
    $found = [];

    foreach ($lists as $list) {
        foreach ($list as $name => $constraint) {
            if ($link === strtolower((string) $name)) {
                $found[] = (string) $constraint;
            }
        }
    }

    return $found;
};

foreach ([
    'redis',
    'swoole',
] as $name) {
    $constraints = array_values(array_filter(
        $links($requirements, 'ext-' . $name),
        static fn(string $constraint): bool => '*' !== trim($constraint),
    ));
    $rejected = $links($conflicts, 'ext-' . $name);

    if ([] === $links($requirements, 'ext-' . $name) || ([] === $constraints && [] === $rejected)) {
        continue;
    }

    $accepts = static fn(string $release): bool => array_all(
        $constraints,
        static fn(string $constraint): bool => Semver::satisfies($release, $constraint),
    ) && !array_any($rejected, static fn(string $constraint): bool => Semver::satisfies($release, $constraint));
    $accepted = array_values(array_filter(Semver::rsort($releases[$name] ?? []), $accepts));

    if ([] === $accepted) {
        fwrite(STDERR, sprintf("The list names no stable release of %s that %s accepts.\n", $name, $project));

        exit(1);
    }

    if (!$all) {
        echo 'ext-', $name, ':', $accepted[0], "\n";

        continue;
    }

    foreach ($accepted as $release) {
        echo $name, ' ', $release, "\n";
    }
}
