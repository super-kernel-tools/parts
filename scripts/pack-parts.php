<?php

declare(strict_types=1);

/*
 * Packs a set of parts that SKERNEL kept into what a release of this repository offers for its platform: one .tar.gz
 * archive for each group of parts, which SKERNEL downloads only when a link needs it, and <platform>.json, the index of
 * the set with the archive of each group. A group is the core, an extension, a library, the stubs of the system's
 * libraries on macOS, or the licenses. An archive is named after its platform, its group, and the start of the digest
 * of the files that it holds, so the same parts keep their name in every run and other parts never take it. Its entries
 * are the files' paths in the set, so it unpacks into a set as SKERNEL keeps one.
 *
 * Usage: php pack-parts.php <set-directory> <output-directory>
 */

/*
 * The formats of a set's index that this script packs. Format 2 orders the objects by their paths and numbers the files
 * of each group from 0000, where format 1 listed them in the order of the build's links and numbered them across the
 * set; both keep the entries that the script reads, with the same meaning.
 */
const FORMATS = [1, 2];

if (3 !== $argc) {
    fwrite(STDERR, "Usage: php pack-parts.php <set-directory> <output-directory>\n");

    exit(2);
}

[, $set, $output] = $argv;
$fail = static function (string $message): never {
    fwrite(STDERR, $message . "\n");

    exit(1);
};
$index = json_decode((string) file_get_contents($set . '/index.json'), true, 512, JSON_THROW_ON_ERROR);

if (!in_array($index['format'], FORMATS, true)) {
    $fail(sprintf('The set in %s has the format %s, which this script does not know.', $set, $index['format']));
}

$groups = [];

foreach ($index['objects'] as $object) {
    $group = 'core' === $object['group'] ? 'core' : 'ext/' . $object['group'];

    // An object that the CLI and the micro runtime compile differently is kept once for each of them.
    foreach ($object['variants'] ?? [] as $variant) {
        $groups[$group][] = substr($object['file'], 0, -2) . '.' . $variant . '.o';
    }

    if (!isset($object['variants'])) {
        $groups[$group][] = $object['file'];
    }
}

foreach ($index['libraries'] as $library) {
    $groups['lib/' . $library][] = 'lib/' . $library;
}

foreach ($index['stubs'] as $stub) {
    $groups['stubs'][] = $stub;
}

$digests = $index['sha256'];

foreach (glob($set . '/license/*') ?: [] as $license) {
    $groups['license'][] = 'license/' . basename($license);
    $digests['license/' . basename($license)] = hash_file('sha256', $license);
}

$grouped = array_merge(...array_values($groups));

if ([] !== array_diff(array_keys($index['sha256']), $grouped) || count($grouped) !== count(array_unique($grouped))) {
    $fail(sprintf('The groups of the set in %s do not hold each of its parts once.', $set));
}

if (!is_dir($output) && !mkdir($output, 0o777, true)) {
    $fail(sprintf('Unable to create %s.', $output));
}

$archives = [];
ksort($groups);

foreach ($groups as $group => $files) {
    sort($files);
    $content = [];

    foreach ($files as $file) {
        if (hash_file('sha256', $set . '/' . $file) !== $digests[$file]) {
            $fail(sprintf('%s/%s does not match the digest of its set.', $set, $file));
        }

        $content[$file] = $digests[$file];
    }

    $name = sprintf(
        '%s-%s-%s.tar.gz',
        $index['platform'],
        // GitHub renames an asset whose name has another character, which a library's name can have.
        preg_replace('/[^A-Za-z0-9._-]/', '-', str_replace('/', '-', $group)),
        substr(hash('sha256', (string) json_encode($content, JSON_UNESCAPED_SLASHES)), 0, 16),
    );
    // Phar takes everything after the first dot of a name for its extension, which a library's name has, so the
    // archive is built under a plain name first.
    $tar = sprintf('%s/group-%d.tar', $output, count($archives));
    $archive = new PharData($tar);

    foreach ($files as $file) {
        $archive->addFile($set . '/' . $file, $file);
    }

    $archive->compress(Phar::GZ);
    unset($archive);
    unlink($tar);

    if (!rename($tar . '.gz', $output . '/' . $name)) {
        $fail(sprintf('Unable to name the archive of %s %s.', $group, $name));
    }

    $archives[$group] = [
        'name'   => $name,
        'sha256' => hash_file('sha256', $output . '/' . $name),
        'size'   => filesize($output . '/' . $name),
        'files'  => $content,
    ];
}

$index['archives'] = $archives;
$encoded = json_encode($index, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
file_put_contents($output . '/' . $index['platform'] . '.json', $encoded . "\n");
printf(
    "Packed PHP %s with %d extensions for %s, recipe %s, into %d archives of %.1f MB.\n",
    $index['php'],
    count($index['extensions']),
    $index['platform'],
    $index['recipe'],
    count($archives),
    array_sum(array_column($archives, 'size')) / 1048576,
);
