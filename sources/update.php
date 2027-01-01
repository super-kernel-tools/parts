<?php

declare(strict_types=1);

/*
 * Writes sources/manifest.json, the recipe manifest of SKERNEL: every source of a build of PHP that depends neither on
 * the PHP version nor on the PECL releases that SKERNEL selects, pinned by the content of its tar stream, and
 * static-php-cli's pkg-config for each platform.
 *
 * Each source is resolved as static-php-cli 2.8.5 resolves it today, by the definitions of its config/source.json and
 * config/pkg.json at that tag: the latest GitHub release, release asset, or tag that its rules accept, the latest file
 * of a listing, a fixed URL, or the head of a Git branch. A source given as <name>=<version> is pinned at that version
 * instead; a fixed URL and PECL's latest release accept their own version only. With --keep, a source not given keeps
 * its entry unchanged. The sources are those of the current manifest and those given.
 *
 * Every upstream archive is downloaded anew, without any credential, and checked against the digest that its upstream
 * publishes where it publishes one: GitHub's digest of a release asset, or the checksum file that the table PUBLISHED
 * names. Its tar stream is hashed and counted, and for an archive that GitHub generates from Git, the commit that its
 * pax global header names is read and compared with the commit of the tag. The manifest is written canonically, so
 * that the same versions give the same bytes: keys in a fixed order, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES, and
 * LF line ends. The old and the new version of each entry are printed. The manifest's identity is the first 16 hex
 * characters of the file's SHA-256: the release sources-<digest> that publish.sh writes and the input of SKERNEL's
 * recipe, so every change of the file, a reformatting included, gives a new one.
 *
 * Needs PHP 8.4 with openssl and zlib, gh for the GitHub API, and xz for the .tar.xz upstreams.
 *
 * Usage: php sources/update.php [--keep] [<name>=<version> ...]
 */

const STATIC_PHP_CLI = ['repository' => 'crazywhalecc/static-php-cli', 'tag' => '2.8.5'];

// The platforms of the parts, as publish.yml builds them, with the names that static-php-cli gives them.
const PLATFORMS = [
    'linux-aarch64' => 'aarch64-linux',
    'linux-x86_64' => 'x86_64-linux',
    'macos-aarch64' => 'aarch64-macos',
    'macos-x86_64' => 'x86_64-macos',
];

/*
 * The checksum files that an upstream publishes beside its archives, other than GitHub's digest of a release asset:
 * a URL template, in which {stem} is the archive's URL without its extension and {directory} the URL of the
 * directory that holds it, and the hash algorithm of the checksums.
 */
const PUBLISHED = [
    'icu' => ['{directory}/SHASUM512.txt', 'sha512'],
    'ldap' => ['{stem}.sha3-512', 'sha3-512'],
    'libxslt' => ['{stem}.sha256sum', 'sha256'],
];

const FLAGS = JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR;
const USER_AGENT = 'super-kernel-tools-parts-sources-update';

function fail(string $message): never
{
    fwrite(STDERR, $message . "\n");

    exit(1);
}

/**
 * Calls the GitHub API through gh and decodes its answer; with $paginate, every page, as a list of the items.
 */
function github(string $path, bool $paginate = false): mixed
{
    $command = ['gh', 'api', '-H', 'Accept: application/vnd.github+json', $path];

    if ($paginate) {
        array_push($command, '--paginate', '--jq', '.[] | tojson');
    }

    $output = run($command);

    if (!$paginate) {
        return json_decode($output, true, 512, JSON_THROW_ON_ERROR);
    }

    return array_map(
        static fn(string $line): mixed => json_decode($line, true, 512, JSON_THROW_ON_ERROR),
        array_filter(explode("\n", $output), static fn(string $line): bool => '' !== $line),
    );
}

/**
 * Runs a command without a shell and returns what it wrote to STDOUT, failing when it fails.
 */
function run(array $command): string
{
    $process = proc_open($command, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);

    if (false === $process) {
        fail('Cannot run ' . $command[0] . '.');
    }

    $output = (string) stream_get_contents($pipes[1]);
    $error = (string) stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);

    if (0 !== proc_close($process)) {
        fail(sprintf("%s failed:\n%s", implode(' ', $command), trim($error)));
    }

    return $output;
}

/**
 * Sends an anonymous HTTP request, following redirects, and returns the final response's headers, lowercased, and
 * its body, which goes into $file when one is given.
 *
 * @return array{array<string, string>, string}
 */
function http(string $url, string $method = 'GET', ?string $file = null): array
{
    $context = stream_context_create(['http' => [
        'method' => $method,
        'user_agent' => USER_AGENT,
        'follow_location' => 1,
        'max_redirects' => 10,
        'timeout' => 120,
        'ignore_errors' => true,
    ]]);

    for ($attempt = 1; ; $attempt++) {
        $stream = @fopen($url, 'rb', false, $context);
        $headers = [];
        $status = 0;

        foreach (http_get_last_response_headers() ?? [] as $line) {
            if (1 === preg_match('~^HTTP/\S+ (\d{3})~', $line, $match)) {
                $status = (int) $match[1];
                $headers = [];
            } elseif (str_contains($line, ':')) {
                [$name, $value] = explode(':', $line, 2);
                $headers[strtolower(trim($name))] = trim($value);
            }
        }

        if (false !== $stream && 200 === $status) {
            break;
        }

        if (false !== $stream) {
            fclose($stream);
        }

        if (3 === $attempt || (400 <= $status && $status < 500)) {
            fail(sprintf('%s %s answered with the status %d.', $method, $url, $status));
        }

        sleep(5 * $attempt);
    }

    $body = '';

    if (null !== $file) {
        $target = fopen($file, 'wb');

        if (false === stream_copy_to_stream($stream, $target)) {
            fail(sprintf('The download of %s broke off.', $url));
        }

        fclose($target);
    } else {
        $body = (string) stream_get_contents($stream);
    }

    fclose($stream);

    return [$headers, $body];
}

/**
 * The version in an archive's file name: the last part that starts with a digit, after a hyphen, without the
 * extension and a -src suffix, with underscores read as dots, such as 77.1 of icu4c-77_1-src.tgz; null for a name
 * without one, such as a signature's.
 */
function fileVersion(string $file): ?string
{
    if (1 !== preg_match('~^(.+?)(\.tar\.gz|\.tar\.xz|\.tgz|\.txz)$~', $file, $archive)
        || 1 !== preg_match('~-(\d[\d._]*)$~', (string) preg_replace('~-src$~', '', $archive[1]), $match)) {
        return null;
    }

    return str_replace('_', '.', $match[1]);
}

/**
 * The version in the file name of an archive that is pinned, failing when it holds none.
 */
function requireFileVersion(string $file): string
{
    return fileVersion($file) ?? fail(sprintf('The file name %s holds no version.', $file));
}

/**
 * The version that a Git tag names: without what precedes its first digit, with hyphens and underscores read as
 * dots, such as 2.15.0 of VER-2-15-0.
 */
function tagVersion(string $tag): string
{
    return str_replace(['-', '_'], '.', (string) preg_replace('~^\D*~', '', $tag));
}

/**
 * Resolves a source by its definition in static-php-cli's source.json, at its latest version or at the one given.
 *
 * @return array{version: string, upstream: string, published: ?array{string, string, string}, commit: ?string}
 */
function resolve(string $name, array $definition, ?string $version): array
{
    $published = null;
    $commit = null;

    switch ($definition['type']) {
        case 'ghrel':
            // static-php-cli reads the first page of releases; a version given may be older.
            $path = "repos/{$definition['repo']}/releases";
            $releases = null === $version ? github($path) : github($path . '?per_page=100', true);
            $found = null;

            foreach ($releases as $release) {
                if (true === ($definition['prefer-stable'] ?? false) && true === $release['prerelease']) {
                    continue;
                }

                foreach ($release['assets'] as $asset) {
                    if (1 === preg_match('|' . $definition['match'] . '|', $asset['name'])
                        && (null === $version || fileVersion($asset['name']) === $version)) {
                        $found = [$release, $asset];

                        break 2;
                    }
                }
            }

            if (null === $found) {
                fail(sprintf('No release of %s has an asset of %s %s.', $definition['repo'], $name, $version ?? ''));
            }

            [$release, $asset] = $found;
            $version = requireFileVersion($asset['name']);
            $upstream = $asset['browser_download_url'];

            if ('' !== (string) ($asset['digest'] ?? '')) {
                $published = [substr($asset['digest'], strlen('sha256:')), 'sha256', 'of the GitHub release asset'];
            }

            break;

        case 'ghtar':
        case 'ghtagtar':
            $kind = 'ghtar' === $definition['type'] ? 'releases' : 'tags';
            $path = "repos/{$definition['repo']}/{$kind}" . ($definition['query'] ?? '');
            $entries = null === $version
                ? github($path)
                : github(preg_replace('~per_page=\d+~', 'per_page=100', $path) . (str_contains($path, '?') ? '' : '?per_page=100'), true);
            $found = null;

            foreach ($entries as $entry) {
                if (true === ($entry['prerelease'] ?? false) && true === ($definition['prefer-stable'] ?? false)) {
                    continue;
                }

                if (true === ($entry['draft'] ?? false)
                    && (true === ($definition['prefer-stable'] ?? false) || !$entry['tarball_url'])) {
                    continue;
                }

                if (isset($definition['match']) && 1 !== preg_match('|' . $definition['match'] . '|', $entry['tarball_url'])) {
                    continue;
                }

                $tag = $entry['tag_name'] ?? $entry['name'];

                if (null === $version || tagVersion($tag) === $version) {
                    $found = $entry;

                    break;
                }
            }

            if (null === $found) {
                fail(sprintf('No %s of %s gives %s %s.', $kind, $definition['repo'], $name, $version ?? ''));
            }

            $tag = $found['tag_name'] ?? $found['name'];
            $version = tagVersion($tag);
            $upstream = $found['tarball_url'];
            $commit = $found['commit']['sha'] ?? github("repos/{$definition['repo']}/commits/" . rawurlencode($tag))['sha'];

            break;

        case 'filelist':
            [, $page] = http($definition['url']);
            preg_match_all($definition['regex'], $page, $matches);
            $versions = [];

            // static-php-cli's Downloader::getFromFileList() word for word: no pre-release, the highest version.
            foreach ($matches['version'] ?? [] as $i => $listed) {
                foreach (['alpha', 'beta', 'rc', 'pre', 'nightly', 'snapshot', 'dev'] as $unstable) {
                    if (str_contains(strtolower($listed), $unstable)) {
                        continue 2;
                    }
                }

                $versions[$listed] = $matches['file'][$i];
            }

            uksort($versions, 'version_compare');

            if (null === $version) {
                $file = end($versions);
                $version = (string) key($versions);
            } else {
                $file = $versions[$version] ?? fail(sprintf('%s does not list %s %s.', $definition['url'], $name, $version));
            }

            if (false === $file) {
                fail(sprintf('%s lists no release of %s.', $definition['url'], $name));
            }

            $upstream = $definition['url'] . $file;

            break;

        case 'url':
            $url = $definition['url'];

            // PECL serves its latest release under the bare name; it is pinned by the versioned file name.
            if (1 === preg_match('~^https://pecl\.php\.net/get/([\w-]+)$~', $url, $match)) {
                if (null === $version) {
                    [$headers] = http($url, 'HEAD');

                    if (1 !== preg_match('~filename="?([\w.-]+\.tgz)~', $headers['content-disposition'] ?? '', $file)) {
                        fail(sprintf('%s names no file.', $url));
                    }

                    $version = requireFileVersion($file[1]);
                }

                $upstream = "https://pecl.php.net/get/{$match[1]}-{$version}.tgz";

                break;
            }

            $fixed = requireFileVersion(basename($url));

            if (null !== $version && $fixed !== $version) {
                fail(sprintf('static-php-cli 2.8.5 takes %s from the fixed URL %s, which is %s, not %s.', $name, $url, $fixed, $version));
            }

            $version = $fixed;
            $upstream = $url;

            break;

        case 'git':
            if (1 !== preg_match('~^https://github\.com/([\w.-]+/[\w.-]+?)(\.git)?$~', $definition['url'], $match)) {
                fail(sprintf('%s is not a GitHub repository.', $definition['url']));
            }

            $version ??= github("repos/{$match[1]}/commits/" . rawurlencode($definition['rev']))['sha'];

            if (1 !== preg_match('~^[0-9a-f]{40}$~', $version)) {
                fail(sprintf('%s is pinned by a full commit, not %s.', $name, $version));
            }

            $upstream = "https://codeload.github.com/{$match[1]}/tar.gz/{$version}";
            $commit = $version;

            break;

        default:
            fail(sprintf('%s has the source type %s, which this script does not resolve.', $name, $definition['type']));
    }

    if (isset(PUBLISHED[$name])) {
        [$template, $algorithm] = PUBLISHED[$name];
        $checksums = strtr($template, [
            '{stem}' => preg_replace('~\.(tar\.gz|tar\.xz|tgz|txz)$~', '', $upstream),
            '{directory}' => dirname($upstream),
        ]);
        [, $list] = http($checksums);
        $length = strlen(hash($algorithm, ''));

        if (1 !== preg_match('~^.*' . preg_quote(basename($upstream), '~') . '.*$~m', $list, $line)
            || 1 !== preg_match('~\b([0-9a-f]{' . $length . '})\b~', $line[0], $digest)) {
            fail(sprintf('%s holds no %s of %s.', $checksums, $algorithm, basename($upstream)));
        }

        $published = [$digest[1], $algorithm, 'in ' . $checksums];
    }

    return ['version' => $version, 'upstream' => $upstream, 'published' => $published, 'commit' => $commit];
}

/**
 * Downloads an upstream archive, checks it against its published digest, and measures its tar stream.
 *
 * @return array{upstream-sha256: string, tar-sha256: string, tar-bytes: int, pax-commit: ?string, first: string, stream: ?string, check: string}
 */
function measure(string $upstream, ?array $published, string $work, bool $keepStream = false): array
{
    $file = $work . '/upstream';
    http($upstream, 'GET', $file);
    $sha256 = hash_file('sha256', $file);
    $check = 'no published digest';

    if (null !== $published) {
        [$expected, $algorithm, $source] = $published;

        if (hash_file($algorithm, $file) !== $expected) {
            fail(sprintf('The download of %s does not match the %s %s %s.', $upstream, $algorithm, $expected, $source));
        }

        $check = 'checked against the ' . $algorithm . ' ' . $source;
    }

    $magic = (string) file_get_contents($file, false, null, 0, 6);

    if (str_starts_with($magic, "\x1f\x8b")) {
        $input = fopen('compress.zlib://' . $file, 'rb');
        $process = null;
    } elseif ("\xfd7zXZ\x00" === $magic) {
        $process = proc_open(['xz', '-dc', $file], [1 => ['pipe', 'w']], $pipes);
        $input = $pipes[1];
    } else {
        fail(sprintf('The download of %s is neither gzip nor xz.', $upstream));
    }

    $context = hash_init('sha256');
    $bytes = 0;
    $first = '';
    $stream = $keepStream ? '' : null;

    while (!feof($input)) {
        $chunk = (string) fread($input, 1 << 20);
        hash_update($context, $chunk);
        $bytes += strlen($chunk);

        if (strlen($first) < 1024) {
            $first .= substr($chunk, 0, 1024 - strlen($first));
        }

        if (null !== $stream) {
            $stream .= $chunk;
        }
    }

    fclose($input);

    if (null !== $process && 0 !== proc_close($process)) {
        fail(sprintf('xz cannot decompress the download of %s.', $upstream));
    }

    unlink($file);

    return [
        'upstream-sha256' => $sha256,
        'tar-sha256' => hash_final($context),
        'tar-bytes' => $bytes,
        'pax-commit' => paxCommit($first),
        'first' => $first,
        'stream' => $stream,
        'check' => $check,
    ];
}

/**
 * The commit that the pax global header at the start of a tar stream names, as git archive writes it.
 */
function paxCommit(string $first): ?string
{
    if (strlen($first) < 1024 || 'g' !== $first[156]) {
        return null;
    }

    return 1 === preg_match('~^\d+ comment=([0-9a-f]{40})$~m', substr($first, 512, 512), $match) ? $match[1] : null;
}

/**
 * The names of the members of a tar stream held in memory, as ustar and pax headers give them.
 *
 * @return list<string>
 */
function members(string $stream): array
{
    $members = [];
    $paxPath = null;

    for ($offset = 0; $offset + 512 <= strlen($stream); ) {
        $header = substr($stream, $offset, 512);

        if (str_repeat("\0", 512) === $header) {
            break;
        }

        $name = rtrim(substr($header, 0, 100), "\0");
        $prefix = rtrim(substr($header, 345, 155), "\0");
        $size = octdec(rtrim(substr($header, 124, 12), "\0 "));
        $type = $header[156];
        $data = substr($stream, $offset + 512, (int) $size);
        $offset += 512 + (int) ceil($size / 512) * 512;

        if ('x' === $type) {
            $paxPath = 1 === preg_match('~^\d+ path=(.*)$~m', $data, $match) ? $match[1] : null;

            continue;
        }

        if ('g' === $type) {
            continue;
        }

        $members[] = $paxPath ?? ('' === $prefix ? $name : $prefix . '/' . $name);
        $paxPath = null;
    }

    return $members;
}

/**
 * The license entries of a source, as a list of static-php-cli's license objects with their keys in a fixed order.
 */
function licenses(array $definition): array
{
    $licenses = $definition['license'] ?? fail('A source has no license in source.json.');

    if (isset($licenses['type'])) {
        $licenses = [$licenses];
    }

    return array_map(static function (array $license): array {
        return match ($license['type']) {
            'file' => ['type' => 'file', 'path' => $license['path']],
            'text' => ['type' => 'text', 'text' => $license['text']],
            default => fail(sprintf('The license type %s is unknown.', $license['type'])),
        };
    }, $licenses);
}

$options = array_slice($argv, 1);
$keep = in_array('--keep', $options, true);
$given = [];

foreach (array_diff($options, ['--keep']) as $option) {
    if (1 !== preg_match('~^([\w-]+)=(\S+)$~', $option, $match)) {
        fwrite(STDERR, "Usage: php sources/update.php [--keep] [<name>=<version> ...]\n");

        exit(2);
    }

    $given[$match[1]] = $match[2];
}

$directory = __DIR__;
$path = $directory . '/manifest.json';
$current = is_file($path)
    ? json_decode((string) file_get_contents($path), true, 512, JSON_THROW_ON_ERROR)
    : ['sources' => [], 'tools' => []];
$config = static fn(string $file): array => json_decode(run([
    'gh', 'api', '-H', 'Accept: application/vnd.github.raw',
    sprintf('repos/%s/contents/config/%s?ref=%s', STATIC_PHP_CLI['repository'], $file, STATIC_PHP_CLI['tag']),
]), true, 512, JSON_THROW_ON_ERROR);
$definitions = $config('source.json');
$packages = $config('pkg.json');
$work = sys_get_temp_dir() . '/sources-update-' . bin2hex(random_bytes(6));
mkdir($work);
register_shutdown_function(static function () use ($work): void {
    array_map('unlink', glob($work . '/*') ?: []);
    @rmdir($work);
});

$names = array_keys($current['sources']);

foreach (array_keys($given) as $name) {
    if ('pkg-config' !== $name && !in_array($name, $names, true)) {
        $names[] = $name;
    }
}

sort($names);
$sources = [];
$rows = [];

foreach ($names as $name) {
    $old = $current['sources'][$name] ?? null;

    if ($keep && !isset($given[$name]) && null !== $old) {
        $sources[$name] = $old;
        $rows[] = [$name, $old['version'], $old['version'], 'kept'];

        continue;
    }

    $definition = $definitions[$name] ?? fail(sprintf('static-php-cli 2.8.5 does not know the source %s.', $name));
    $resolved = resolve($name, $definition, $given[$name] ?? null);
    $measured = measure($resolved['upstream'], $resolved['published'], $work);
    $commit = $resolved['commit'];

    if (null !== $commit && $measured['pax-commit'] !== $commit) {
        fail(sprintf('The tar stream of %s names the commit %s, not %s.', $resolved['upstream'], $measured['pax-commit'] ?? 'none', $commit));
    }

    $entry = ['version' => $resolved['version'], 'upstream' => $resolved['upstream'], 'upstream-sha256' => $measured['upstream-sha256']];

    if (null !== $commit) {
        $entry['commit'] = $commit;
    }

    $suffix = 'git' === $definition['type'] ? substr($resolved['version'], 0, 12) : $resolved['version'];
    $sources[$name] = $entry + [
        'tar-sha256' => $measured['tar-sha256'],
        'tar-bytes' => $measured['tar-bytes'],
        'file' => "{$name}-{$suffix}.tar.gz",
        'license' => licenses($definition),
    ];
    $rows[] = [$name, $old['version'] ?? '-', $resolved['version'], $measured['check']];
}

// static-php-cli's pkg-config, one release of its hosted packages for every platform.
$tools = [];
$release = null;

foreach (PLATFORMS as $platform => $target) {
    $old = $current['tools']['pkg-config'][$platform] ?? null;

    if ($keep && !isset($given['pkg-config']) && null !== $old) {
        $tools['pkg-config'][$platform] = $old;
        $rows[] = ["pkg-config {$platform}", $old['version'], $old['version'], 'kept'];

        continue;
    }

    $package = $packages['pkg-config-' . $target] ?? fail(sprintf('static-php-cli 2.8.5 has no pkg-config for %s.', $target));
    $found = null;

    foreach (github("repos/{$package['repo']}/releases" . (isset($given['pkg-config']) ? '?per_page=100' : ''), isset($given['pkg-config'])) as $candidate) {
        if (isset($given['pkg-config']) && $candidate['tag_name'] !== $given['pkg-config']) {
            continue;
        }

        foreach ($candidate['assets'] as $asset) {
            if (1 === preg_match('|' . $package['match'] . '|', $asset['name'])) {
                $found = [$candidate['tag_name'], $asset];

                break 2;
            }
        }
    }

    if (null === $found) {
        fail(sprintf('No release of %s has the pkg-config of %s.', $package['repo'], $target));
    }

    [$tag, $asset] = $found;

    if (null !== $release && $release !== $tag) {
        fail(sprintf('The pkg-config of %s is in the release %s, not %s.', $target, $tag, $release));
    }

    $release = $tag;
    $digest = (string) ($asset['digest'] ?? '');
    $measured = measure(
        $asset['browser_download_url'],
        '' === $digest ? null : [substr($digest, strlen('sha256:')), 'sha256', 'of the GitHub release asset'],
        $work,
        true,
    );

    // static-php-cli unpacks a package with --strip-components 1; the manifest names the member as the tar holds it.
    $members = members((string) $measured['stream']);
    $top = explode('/', $members[0] ?? '')[0];
    $extract = [];

    foreach ($package['extract-files'] as $member => $destination) {
        if (!in_array($top . '/' . $member, $members, true)) {
            fail(sprintf('%s holds no %s.', $asset['browser_download_url'], $top . '/' . $member));
        }

        $extract[$top . '/' . $member] = str_replace('{pkg_root_path}/', '', $destination);
    }

    $tools['pkg-config'][$platform] = [
        'version' => $tag,
        'upstream' => $asset['browser_download_url'],
        'upstream-sha256' => $measured['upstream-sha256'],
        'tar-sha256' => $measured['tar-sha256'],
        'tar-bytes' => $measured['tar-bytes'],
        'file' => "pkg-config-{$platform}-{$tag}.tar.gz",
        'extract' => $extract,
    ];
    $rows[] = ["pkg-config {$platform}", $old['version'] ?? '-', $tag, $measured['check']];
}

$extensions = [];

foreach (array_keys(PLATFORMS) as $platform) {
    $extensions[$platform] = array_values(array_filter(
        explode("\n", run(['sh', dirname($directory) . '/scripts/extensions.sh', $platform])),
        static fn(string $line): bool => '' !== $line,
    ));
}

$manifest = ['format' => 1, 'extensions' => $extensions, 'sources' => $sources, 'tools' => $tools];
file_put_contents($path, json_encode($manifest, FLAGS) . "\n");

foreach ($rows as [$name, $from, $to, $check]) {
    printf("%-24s %-44s %-44s %s\n", $name, $from, $to, $check);
}

printf("Wrote %s, sources-%s.\n", $path, substr(hash_file('sha256', $path), 0, 16));
