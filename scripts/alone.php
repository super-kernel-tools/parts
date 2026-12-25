<?php

declare(strict_types=1);

/*
 * Prints the composer.json of a project that requires one extension of a set of parts and no other, so that SKERNEL
 * links that PHP from the set. It requires the set's PHP release; swoole and redis, whose release SKERNEL selects, at
 * the version that the set has, and another extension, which comes with PHP and reports a version that Composer cannot
 * always read, such as mysqlnd's, at any version. SKERNEL runs only a SuperKernel application, so the project also
 * requires super-kernel/context and super-kernel/di, which need no extension, at the versions that the project from
 * `skernel new` locked, with its stability settings.
 *
 * Usage: php alone.php <index.json of the set> <project from skernel new> <extension>
 */

if (4 !== $argc) {
    fwrite(STDERR, "Usage: php alone.php <index.json of the set> <project from skernel new> <extension>\n");

    exit(2);
}

[, $path, $project, $extension] = $argv;
$index = json_decode((string) file_get_contents($path), true, 512, JSON_THROW_ON_ERROR);
$manifest = json_decode((string) file_get_contents($project . '/composer.json'), true, 512, JSON_THROW_ON_ERROR);
$lock = json_decode((string) file_get_contents($project . '/composer.lock'), true, 512, JSON_THROW_ON_ERROR);

if (!array_key_exists($extension, $index['extensions'])) {
    fwrite(STDERR, sprintf("The set in %s has no %s.\n", dirname($path), $extension));

    exit(1);
}

$require = [
    'php'               => $index['php'],
    'ext-' . $extension => in_array($extension, ['redis', 'swoole'], true) ? $index['extensions'][$extension] : '*',
];

foreach ($lock['packages'] as $package) {
    if (in_array($package['name'], ['super-kernel/context', 'super-kernel/di'], true)) {
        $require[$package['name']] = $package['version'];
    }
}

if (4 !== count($require)) {
    fwrite(STDERR, sprintf("The project in %s has not locked super-kernel/context and super-kernel/di.\n", $project));

    exit(1);
}

echo json_encode([
    'name'              => 'parts/alone-' . str_replace('_', '-', $extension),
    'require'           => $require,
    'minimum-stability' => $manifest['minimum-stability'] ?? 'stable',
    'prefer-stable'     => $manifest['prefer-stable'] ?? false,
], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES), "\n";
