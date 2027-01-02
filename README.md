<p align="right">
  <strong>English</strong> | <a href="README.zh-CN.md">中文文档</a>
</p>

# SKERNEL Parts

Prebuilt parts of PHP for [SKERNEL](https://github.com/super-kernel-tools/skernel), the command-line project tool of [SuperKernel](https://github.com/super-kernel). SKERNEL builds, runs, and packages a project with a static PHP of its own. When it builds that PHP on a machine, it keeps the objects of the build as parts: PHP's core, each extension, and the libraries that they use. A later PHP whose extensions are all among them is linked from those parts with [Zig](https://ziglang.org) in seconds instead of being built. This repository publishes such parts for every extension it offers, so that a PHP with any combination of them can be linked without a build on the machine.

You do not use this repository directly: it is made for SKERNEL.

> [!NOTE]
> From `1.0.0-rc.19` on, SKERNEL reads the parts of this repository when no set of parts on the machine serves a PHP that it needs, except for a project that sets `"prebuilt": false`. Whatever that setting says, it also takes Zig from here from `1.0.0-rc.28` on, which every link and a build on Linux need, and from `1.0.0-rc.30` on the sources of every build and, for a project that limits the version of `swoole` or `redis`, the list of their releases that this repository holds, from which it selects the release that the runtime has. SKERNEL `1.0.0-rc.18` and earlier do not read it; they download prebuilt runtimes from [super-kernel-tools/runtimes](https://github.com/super-kernel-tools/runtimes) instead.

## What is published

Each release, named `php-<version>-<recipe>`, holds the parts of one PHP version for one recipe. The recipe is a hash of what SKERNEL builds PHP with: the format of the parts, the static-php-cli and Zig releases, from SKERNEL 1.0.0-rc.30 on the digest of its source manifest, which the section [Sources](#sources) describes, the build options, the patches that SKERNEL applies to PHP's sources, and what it asks static-php-cli for to complete an extension: the switches and libraries that give `mbstring` its regex functions and `gd` JPEG, WebP, and FreeType, with a function of each feature that the build has to have. SKERNEL computes it, so parts built with another recipe are never mixed with its own. For each platform a release holds:

| Asset | Content |
| --- | --- |
| `<platform>.json` | The index of the parts: the extensions and their versions, what each part needs, the flags of each link, and the archive of each group with its SHA-256 digest and the digests of the files that it holds. |
| `<platform>-core-<digest>.tar.gz` | PHP's core, which every link needs. |
| `<platform>-ext-<extension>-<digest>.tar.gz` | The objects of one extension. |
| `<platform>-lib-<library>-<digest>.tar.gz` | One library that an extension or the core links. |
| `<platform>-stubs-<digest>.tar.gz` | On macOS, text stubs of the system's libraries, so that a link needs neither Xcode nor its command line tools. |
| `<platform>-license-<digest>.tar.gz` | The licenses of PHP, the extensions, and the libraries. |

`<digest>` is the start of a digest of the files that an archive holds, so a link downloads only the groups that it needs, and an archive keeps its name for as long as its files stay the same.

Parts are published for `linux-x86_64`, `linux-aarch64`, `macos-aarch64`, and `macos-x86_64`, the last for Intel Macs as long as GitHub provides Intel macOS runners, for the latest release of the PHP branch that a new SuperKernel project requires. They cover these extensions, at the versions that SKERNEL selects for a SuperKernel project:

`bcmath`, `bz2`, `calendar`, `ctype`, `curl`, `dba`, `dom`, `exif`, `fileinfo`, `filter`, `ftp`, `gd`, `gettext`, `gmp`, `iconv`, `intl`, `ldap`, `libxml`, `mbstring`, `mysqli`, `mysqlnd`, `odbc`, `opcache`, `openssl`, `pcntl`, `pdo`, `pdo_mysql`, `pdo_odbc`, `pdo_pgsql`, `pdo_sqlite`, `pgsql`, `phar`, `posix`, `readline`, `redis`, `session`, `shmop`, `simplexml`, `soap`, `sockets`, `sodium`, `sqlite3`, `swoole`, `sysvmsg`, `sysvsem`, `sysvshm`, `tidy`, `tokenizer`, `xml`, `xmlreader`, `xmlwriter`, `xsl`, `zip`, and `zlib`.

`gd` has JPEG, WebP, and FreeType, and `mbstring` its regex functions. `gmp` is left out on Intel Macs, where Zig cannot link it, and so are `pdo_dblib`, `pdo_firebird`, `enchant`, `ffi`, and `snmp` everywhere. SKERNEL builds the PHP of a project that needs one of them on the machine.

## How the parts are built

The `Publish` workflow checks every hour whether a SKERNEL, PHP, or PECL release changed what SKERNEL would build, and then runs the latest SKERNEL release on GitHub-hosted runners of each platform; it also runs when a change to the workflow or its scripts reaches `main`, and on demand. On each platform it creates a project with `skernel new`, requires every offered extension and `super-kernel/redis`, which brings SuperKernel's version ranges of `swoole` and `redis`, pins the project to the releases of both that the check found on PECL, so that a runner whose view of PECL is older fails instead of building an older release, and lets SKERNEL build that project's PHP in an empty SKERNEL home, as it would on your machine. Before it builds, it mirrors the PHP and PECL sources that a build may take into the releases that the section [Sources](#sources) describes, and a run in which that fails builds nothing. SKERNEL builds it with its pinned releases of static-php-cli and, on Linux, Zig, and keeps the parts.

Before anything is published, SKERNEL links PHP from these parts, as it would on your machine, and every PHP has to run: with every extension together, also packaged as an application; with each extension alone, where one real call into it has to succeed; and for the projects that `skernel new` creates, alone and with `super-kernel/redis`, `super-kernel/mysql`, or both, whose tests pass and whose packaged application starts. On macOS, every linked program may name only the system's libraries. A PHP that SKERNEL would build instead of linking fails the run, and a failed platform publishes nothing.

An archive is never replaced or removed. A platform's index is replaced only by the index of a newer set of the same recipe, such as one with a newer `swoole`, and only once every archive that it names is published; the archives of the previous index stay.

## Zig

SKERNEL links PHP with a pinned release of [Zig](https://ziglang.org), whose official archives are `.tar.xz`. The release `zig-<version>` holds the same Zig as `.tar.gz`, which SKERNEL 1.0.0-rc.28 and later download on every platform and unpack without any program of the machine, for each Zig release that this repository lists in `zig/`, starting with `zig-0.17.1`:

| Asset | Content |
| --- | --- |
| `zig-<target>-<version>.tar.gz` | The official archive `zig-<target>-<version>.tar.xz`, decompressed and compressed again with `gzip -n -9`, so that its tar stream is byte for byte the official one. |

`<target>` is `x86_64-linux`, `aarch64-linux`, `x86_64-macos`, or `aarch64-macos`. The `Publish Zig` workflow downloads each official archive from Zig's community mirrors, or from ziglang.org when no mirror serves it, and checks it against the SHA-256 that [ziglang.org](https://ziglang.org/download/) publishes. It repacks the archive and checks its tar stream against the SHA-256 and the size that `zig/<version>.tsv` records, once unpacked and once more from the `.tar.gz`. It runs when its own files change on `main`, and on demand; a pull request that changes them repacks and checks every archive without publishing anything. Each archive is published once and never replaced or removed, and a run fails before it uploads anything when the release holds an archive with another tar stream. The notes of the release list the SHA-256 and the size of each tar stream.

## Sources

SKERNEL builds PHP with static-php-cli from the sources of PHP, its extensions, and the libraries that they use. `sources/manifest.json` pins one version of every source that depends neither on the PHP version nor on the releases of `swoole` and `redis` that SKERNEL selects, by the content of its archive, and the release `sources-<digest>` holds those sources, so that a build takes the same sources today and in a year. `<digest>` is the first 16 hex characters of the SHA-256 of `sources/manifest.json`. Each change of the manifest comes as a new release, and an older release stays for whoever pins it:

| Asset | Content |
| --- | --- |
| `<source>-<version>.tar.gz` | One source, such as `openssl-3.5.10.tar.gz`, or `micro-fb6d497b6f4c.tar.gz` for a commit. An upstream `.tar.gz` or `.tgz` archive is kept byte for byte; an upstream `.tar.xz` archive is decompressed and compressed again with `gzip -n -9`, so that its tar stream is byte for byte the upstream one. |
| `pkg-config-<platform>-<release>.tar.gz` | static-php-cli's `pkg-config` for one platform, from the release `<release>` of static-php-cli's hosted packages, compressed again in the same way. |
| `manifest.json` | The manifest itself, unchanged: for each source its version, its upstream URL and the SHA-256 of that archive, the SHA-256 and the size of its tar stream, for an archive that GitHub generates from Git the commit, the file name, and where static-php-cli reads its license from; the offered extensions of each platform; and for `pkg-config` the same pins and the file that a build takes from the archive. |
| `index.json` | Each archive's name, SHA-256, and size, as GitHub reports them. It is uploaded last, so a release that holds it is complete. |

`<source>` is static-php-cli's name of the source. The first manifest pins 30 sources, which are about 210 MB with the four `pkg-config` archives, at the versions that the release `php-8.4.29-bcc2e7643de92f12` was built from.

The `Publish Sources` workflow downloads each upstream archive without any credential and checks it against the SHA-256 that the manifest pins. It repacks the archive and checks its tar stream against the pinned SHA-256 and size, and for an archive that GitHub generates from Git the commit that the pax header of the tar stream names against the pinned commit, once from the upstream archive and once more from the `.tar.gz`. It runs when its own files change on `main`, and on demand; a pull request that changes them downloads, repacks, and checks every archive without publishing anything. Each asset is published once and never replaced or removed, and a run fails before it uploads anything when the release holds an archive with another tar stream.

A maintainer changes the manifest with `php sources/update.php`, which needs PHP 8.4, `gh`, and `xz`. It resolves each source as static-php-cli 2.8.5 would, or takes the versions given as `<source>=<version>`; downloads each archive and checks it against the digest that its upstream publishes where there is one, such as GitHub's digest of a release asset; measures its tar stream; writes the manifest; and prints the old and the new versions. The same versions give the same manifest byte for byte. The change goes through a pull request, where the diff of the manifest is the review and the workflow checks every archive again.

The sources that do depend on the PHP version or on the selected releases of `swoole` and `redis` are kept in two releases that only grow, so that a build takes the same archive of each of them today and in a year:

| Release and asset | Content |
| --- | --- |
| `sources-php-src`: `php-<version>.tar.gz` | php.net's own source archive of a PHP release, byte for byte, for each release within SuperKernel's PHP range. |
| `sources-pecl`: `<extension>-<version>.tgz` | PECL's archive of a stable release of `swoole` or `redis` within SuperKernel's ranges, as PECL served it when it was first mirrored. |
| `index.json`, in each | Each archive's name, version, file name, SHA-256, and size, as GitHub reports them, and the day in UTC when it was first mirrored. |

Before the `Publish` workflow builds, it adds to them what a build may take: the PHP releases that its check found within SuperKernel's PHP range, and every stable release of `swoole` and `redis` on PECL that the project it builds accepts. It downloads each archive without any credential. A PHP archive has to match the SHA-256 that php.net's release index publishes for that file, or the run fails. PECL publishes no digest, so a PECL archive has to be a gzip tar that holds only `package.xml` and `<extension>-<version>/`, and `index.json` records its SHA-256 as first mirrored. An archive that a release holds already is not downloaded again, and a later download that differs from the digest that `index.json` records is reported, while the archive first mirrored stays. An archive is never replaced or removed; `index.json` is the one asset that is replaced, each time archives are added, once they are uploaded. A run fails before it uploads anything when a check fails, or when a release holds an archive with another digest than its `index.json` records. A pull request that changes the process downloads and checks these archives without publishing anything.

SKERNEL 1.0.0-rc.30 and later take every source that a build unpacks from these releases, or from the mirror that `SKERNEL_PARTS_STORE` names, with `"prebuilt": false` too, and download only the sources that the SKERNEL home does not keep yet: the sources of the manifest that SKERNEL carries, with `pkg-config`, from its `sources-<digest>`; the source of PHP from `sources-php-src`, or from php.net where that release does not hold it; and `swoole` and `redis` from `sources-pecl`, at the newest release that the project accepts among those that it holds. Each archive is checked as the section [Digests](#digests) describes, and a build stops when this repository or the mirror cannot give a source, instead of downloading it from its upstream. Besides these releases and php.net, a build of the extensions offered here reads only PECL's list of releases, for its notice of a newer release of `swoole` or `redis`; on Linux, where it compiles with Zig, the release `zig-<version>` that the section [Zig](#zig) describes, from this repository or the mirror, when the SKERNEL home does not hold that Zig yet; and, the first time a SKERNEL home builds with the static-php-cli release that SKERNEL pins, that release's binary from static-php-cli's releases on `github.com`, never from a mirror, checked against the SHA-256 that SKERNEL pins. It needs no `curl`, no `git`, and no `api.github.com`. For an extension that this repository does not offer on the platform, such as `snmp`, SKERNEL says that static-php-cli downloads the sources that the manifest does not pin, and static-php-cli downloads them from their upstreams, unchecked, with `curl`, and with `git` for a source that it clones. SKERNEL 1.0.0-rc.29 and earlier let static-php-cli download every source from its upstream.

## Digests

The index records the SHA-256 digest of each archive and of each file in it. The digests guard against a damaged or incomplete download. They are published in the same releases as the archives, so the trust in the parts rests on this repository and its workflow.

Zig is checked against its official release instead: a SKERNEL that downloads Zig from here pins the digest of each official archive and of the tar stream inside it, decompresses the `.tar.gz`, and checks the SHA-256 and the size of its tar stream before it unpacks anything, so the trust in Zig rests on its official release and not on this repository.

The sources are pinned by their manifest in the same way: it records the SHA-256 and the size of each tar stream, so a reader that carries a copy of the manifest can check each archive of `sources-<digest>`, whoever serves it, before it unpacks anything. SKERNEL 1.0.0-rc.30 and later carry that copy and do so.

The releases `sources-php-src` and `sources-pecl` record the SHA-256 of each archive in their `index.json`. A PHP archive can also be checked against the SHA-256 that php.net publishes for it, whoever serves it, as SKERNEL 1.0.0-rc.30 and later do. A PECL archive can be checked only against the digest that this repository recorded when it first mirrored it, so the trust in those archives rests on this repository and on PECL at that moment.

## Mirrors

A company or a region may mirror this repository; there is no official mirror. SKERNEL 1.0.0-rc.23 and later read the indexes and download the parts from the mirror that the environment variable `SKERNEL_PARTS_STORE` names, and everything else that they take from this repository as well, such as Zig and, from 1.0.0-rc.30 on, the sources of builds, as [SKERNEL's README](https://github.com/super-kernel-tools/skernel#managed-php) describes. The static-php-cli binary that a build runs does not come from this repository: SKERNEL downloads it from static-php-cli's release on `github.com` whatever the variable names, as the section [Sources](#sources) says, so users who build from source still reach `github.com` once per SKERNEL home and static-php-cli release. Only an `https://` address is accepted.

A mirror holds a directory for each release tag with all of that release's files, such as `<address>/php-8.4.29-bcc2e7643de92f12/linux-x86_64.json` and `<address>/zig-0.17.1/`. Fill it, in its root directory, with each release that the SKERNEL releases of its users need: the `php-<version>-<recipe>` releases of their PHP versions and recipes, and the `zig-<version>` release of the Zig that SKERNEL pins, which SKERNEL 1.0.0-rc.28 and later download on every platform, and the releases of sources that the following paragraphs name. The release `inputs` is not needed:

```bash
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --skip-existing
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --pattern '*.json' --clobber
```

Keep the mirror current. An archive is never replaced, but a newer set of the same recipe replaces a platform's index, and a new PHP release or recipe comes as a new release. The first command adds the archives that are new, and the second then replaces the indexes, so that no index names an archive that the mirror lacks.

SKERNEL 1.0.0-rc.30 and later take the sources of every build from the mirror, with `"prebuilt": false` too, so a mirror on which its users build from source also holds the `sources-<digest>` release of the source manifest that each of their SKERNEL releases carries, in the directory of its tag, such as `<address>/sources-c10d28299c059537/index.json` for SKERNEL 1.0.0-rc.30. Such a release does not change once its `index.json` is there, so it is downloaded once:

```bash
gh release download sources-<digest> -R super-kernel-tools/parts -D sources-<digest>
```

Such a mirror also holds `sources-php-src` and `sources-pecl`, in the directories of their tags, such as `<address>/sources-pecl/index.json`. A mirror whose users run SKERNEL 1.0.0-rc.30 or later needs `sources-pecl` even without builds when their projects limit the version of `swoole` or `redis`, as every project that `skernel new` creates does: SKERNEL selects that release from its index, which it reads at most once a day, for every runtime that such a project needs, one linked from prebuilt parts or already in the SKERNEL home included. Both releases only grow, so keep them current as the releases of parts: the first command adds the archives that are new, and the second then replaces the index, so that it names no archive that the mirror lacks:

```bash
gh release download sources-php-src -R super-kernel-tools/parts -D sources-php-src --skip-existing
gh release download sources-php-src -R super-kernel-tools/parts -D sources-php-src --pattern index.json --clobber
gh release download sources-pecl -R super-kernel-tools/parts -D sources-pecl --skip-existing
gh release download sources-pecl -R super-kernel-tools/parts -D sources-pecl --pattern index.json --clobber
```

Trust a mirror as you trust this repository: its index decides the digests that SKERNEL checks the parts against, so a mirror that alters an index can alter the parts. Zig is still checked against the pinned digest of its official archive, the sources of `sources-<digest>` can be checked against the manifest that pins them, and each PHP archive against php.net's digest; a mirror that alters the index of `sources-pecl` can alter its archives.

## License

The scripts and the workflows of this repository are released under the [MIT License](LICENSE). The parts are builds of PHP, its extensions, and the libraries they link, each under its own license, which the license archive of each platform holds. The Zig archives hold Zig's official builds, with Zig's own license. The source archives hold the sources as their upstreams publish them, each under its own license.
