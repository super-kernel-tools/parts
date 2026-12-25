#!/bin/sh
# Prints the extensions whose parts this repository publishes for a platform, one per line.
#
# They are PHP's official extensions that static-php-cli builds into one static PHP, and swoole and redis, which
# SuperKernel uses. Left out: pdo_dblib and pdo_firebird, which static-php-cli does not know; enchant, which it marks
# unfinished; ffi, which a static PHP on Linux cannot use to load a library; and snmp, which reports an error at every
# start on Linux. SKERNEL builds the PHP of a project that needs one of them on the machine.
#
# Usage: extensions.sh <platform>
set -eu

platform=$1

for extension in \
    bcmath bz2 calendar ctype curl dba dom exif fileinfo filter ftp gd gettext gmp iconv intl ldap libxml mbstring \
    mysqli mysqlnd odbc opcache openssl pcntl pdo pdo_mysql pdo_odbc pdo_pgsql pdo_sqlite pgsql phar posix readline \
    redis session shmop simplexml soap sockets sodium sqlite3 swoole sysvmsg sysvsem sysvshm tidy tokenizer xml \
    xmlreader xmlwriter xsl zip zlib; do
    # Zig refuses a branch relocation in GMP's assembly for x86_64 on macOS, so gmp cannot be linked there.
    if [ "$extension" = gmp ] && [ "$platform" = macos-x86_64 ]; then
        continue
    fi

    echo "$extension"
done
