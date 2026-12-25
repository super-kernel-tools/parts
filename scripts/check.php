<?php

declare(strict_types=1);

/*
 * Checks a PHP that SKERNEL linked from the parts: every extension that it loads answers one real call, and every
 * extension that the arguments name is loaded. Run it with opcache.enable_cli=1, so that OPcache reports itself
 * enabled.
 *
 * Usage: php check.php <extension>...
 */

$output = static function (callable $write): string {
    ob_start();
    $write();

    return (string) ob_get_clean();
};
$checks = [
    'bcmath'     => static fn(): bool => '3' === bcadd('1', '2'),
    'bz2'        => static fn(): bool => 'abc' === bzdecompress(bzcompress('abc')),
    'calendar'   => static fn(): bool => 31 === cal_days_in_month(CAL_GREGORIAN, 1, 2026),
    'ctype'      => static fn(): bool => ctype_digit('123'),
    'curl'       => static fn(): bool => isset(curl_version()['version']),
    'dba'        => static fn(): bool => [] !== dba_handlers(),
    'dom'        => static fn(): bool => new DOMDocument()->loadXML('<a><b/></a>'),
    'exif'       => static fn(): bool => function_exists('exif_read_data'),
    'fileinfo'   => static fn(): bool => 'text/plain' === new finfo(FILEINFO_MIME_TYPE)->buffer('plain text'),
    'filter'     => static fn(): bool => 5 === filter_var('5', FILTER_VALIDATE_INT),
    'ftp'        => static fn(): bool => function_exists('ftp_connect'),
    // gd is built with JPEG, WebP, and FreeType.
    'gd'         => static fn(): bool => 3 === imagesx(imagecreatetruecolor(3, 2))
        && str_starts_with($output(static fn() => imagepng(imagecreatetruecolor(1, 1))), "\x89PNG")
        && str_starts_with($output(static fn() => imagejpeg(imagecreatetruecolor(2, 2))), "\xff\xd8")
        && str_starts_with($output(static fn() => imagewebp(imagecreatetruecolor(2, 2))), 'RIFF')
        && function_exists('imagettftext'),
    'gettext'    => static fn(): bool => 'x' === gettext('x'),
    'gmp'        => static fn(): bool => '6' === gmp_strval(gmp_mul('2', '3')),
    'iconv'      => static fn(): bool => 'a' === iconv('UTF-8', 'ASCII', 'a'),
    'intl'       => static fn(): bool => 'DE' === Locale::getRegion('de_DE')
        && '1,234.5' === new NumberFormatter('en_US', NumberFormatter::DECIMAL)->format(1234.5),
    'ldap'       => static fn(): bool => false !== ldap_connect('ldap://127.0.0.1:1'),
    'libxml'     => static fn(): bool => LIBXML_VERSION > 0,
    // mbstring is built with its regex functions.
    'mbstring'   => static fn(): bool => 'ÄB' === mb_strtoupper('äb') && false !== mb_ereg('b+', 'abbc'),
    'mysqli'     => static fn(): bool => mysqli_init() instanceof mysqli,
    'mysqlnd'    => static fn(): bool => extension_loaded('mysqlnd'),
    'odbc'       => static fn(): bool => function_exists('odbc_connect'),
    'opcache'    => static fn(): bool => true === (opcache_get_status(false)['opcache_enabled'] ?? null),
    'openssl'    => static fn(): bool => 32 === strlen(openssl_digest('a', 'sha256', true)),
    'pcntl'      => static fn(): bool => function_exists('pcntl_fork'),
    'pdo'        => static fn(): bool => class_exists(PDO::class),
    'pdo_mysql'  => static fn(): bool => in_array('mysql', PDO::getAvailableDrivers(), true),
    'pdo_odbc'   => static fn(): bool => in_array('odbc', PDO::getAvailableDrivers(), true),
    'pdo_pgsql'  => static fn(): bool => in_array('pgsql', PDO::getAvailableDrivers(), true),
    'pdo_sqlite' => static fn(): bool => 3 === (int) new PDO('sqlite::memory:')->query('select 1 + 2')->fetchColumn(),
    'pgsql'      => static fn(): bool => function_exists('pg_connect'),
    'phar'       => static fn(): bool => class_exists(Phar::class),
    'posix'      => static fn(): bool => posix_getpid() > 0,
    'readline'   => static fn(): bool => function_exists('readline'),
    'redis'      => static fn(): bool => class_exists(Redis::class),
    'session'    => static fn(): bool => '' !== session_name(),
    'shmop'      => static fn(): bool => function_exists('shmop_open'),
    'simplexml'  => static fn(): bool => 'b' === simplexml_load_string('<a><b/></a>')->children()[0]->getName(),
    'soap'       => static fn(): bool => class_exists(SoapClient::class),
    'sockets'    => static fn(): bool => false !== socket_create(AF_INET, SOCK_STREAM, SOL_TCP),
    'sodium'     => static fn(): bool => 32 === strlen(sodium_crypto_generichash('a')),
    'sqlite3'    => static fn(): bool => 3 === new SQLite3(':memory:')->querySingle('select 1 + 2'),
    'swoole'     => static function (): bool {
        $pushed = false;
        Swoole\Coroutine\run(static function () use (&$pushed): void {
            $channel = new Swoole\Coroutine\Channel(1);
            Swoole\Coroutine::create(static fn() => $channel->push('pushed'));
            $pushed = 'pushed' === $channel->pop(1.0);
        });

        return $pushed;
    },
    'sysvmsg'    => static fn(): bool => function_exists('msg_get_queue'),
    'sysvsem'    => static fn(): bool => function_exists('sem_get'),
    'sysvshm'    => static fn(): bool => function_exists('shm_attach'),
    'tidy'       => static fn(): bool => str_contains((string) tidy_parse_string('<p>a'), '</p>'),
    'tokenizer'  => static fn(): bool => T_OPEN_TAG === token_get_all('<?php ')[0][0],
    'xml'        => static fn(): bool => 1 === xml_parse(xml_parser_create(), '<a/>', true),
    'xmlreader'  => static fn(): bool => XMLReader::fromString('<a/>')->read(),
    'xmlwriter'  => static function (): bool {
        $writer = new XMLWriter();
        $writer->openMemory();
        $writer->writeElement('a', 'b');

        return '<a>b</a>' === $writer->outputMemory();
    },
    'xsl'        => static function (): bool {
        $style = new DOMDocument();
        $style->loadXML('<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">'
            . '<xsl:output method="text"/><xsl:template match="/">done</xsl:template></xsl:stylesheet>');
        $processor = new XSLTProcessor();
        $processor->importStylesheet($style);
        $document = new DOMDocument();
        $document->loadXML('<a/>');

        return 'done' === $processor->transformToXml($document);
    },
    'zip'        => static fn(): bool => class_exists(ZipArchive::class),
    'zlib'       => static fn(): bool => 'abc' === gzuncompress(gzcompress('abc')),
];
$expected = array_slice($argv, 1);
$failed = [];
$checked = [];

foreach ($checks as $name => $check) {
    if (!extension_loaded('opcache' === $name ? 'Zend OPcache' : $name)) {
        continue;
    }

    $checked[] = $name;

    try {
        if (true !== $check()) {
            $failed[] = $name;
        }
    } catch (Throwable $throwable) {
        $failed[] = sprintf('%s (%s)', $name, $throwable->getMessage());
    }
}

$missing = array_diff($expected, $checked);
$unchecked = array_diff(
    array_map(strtolower(...), get_loaded_extensions()),
    array_keys($checks),
    ['core', 'date', 'hash', 'json', 'pcre', 'random', 'reflection', 'spl', 'standard', 'zend opcache'],
);
printf(
    "Checked %s; failed: %s; not loaded: %s; loaded without a check: %s.\n",
    implode(', ', $checked),
    [] === $failed ? 'none' : implode('; ', $failed),
    [] === $missing ? 'none' : implode(', ', $missing),
    [] === $unchecked ? 'none' : implode(', ', $unchecked),
);

exit([] === $failed && [] === $missing && [] === $unchecked ? 0 : 1);
