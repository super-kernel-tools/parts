<p align="right">
  <a href="README.md">English</a> | <strong>中文文档</strong>
</p>

# SKERNEL 零件

为 [SKERNEL](https://github.com/super-kernel-tools/skernel) 预构建的 PHP 零件。SKERNEL 是 [SuperKernel](https://github.com/super-kernel) 的命令行项目工具，它用自己的静态 PHP 来构建、运行和打包项目。在一台机器上构建这个 PHP 时，SKERNEL 会把这次构建的目标文件保留为零件：PHP 核心、每个扩展以及它们用到的库。之后某个 PHP 的扩展如果都在其中，就用 [Zig](https://ziglang.org) 在几秒内从这些零件链接出来，而不必再构建。本仓库为它提供的每个扩展发布这样的零件，使任意组合这些扩展的 PHP 都能直接链接，不必在机器上构建。

你不需要直接使用本仓库：它是给 SKERNEL 用的。

> [!NOTE]
> 从 `1.0.0-rc.19` 起，SKERNEL 在本机没有哪套零件能用于它需要的 PHP 时读取本仓库的零件，设置了 `"prebuilt": false` 的项目除外。无论这项设置如何，从 `1.0.0-rc.28` 起，它还从这里取得 Zig，每次链接和 Linux 上的构建都需要它；从 `1.0.0-rc.30` 起，它还从这里取得每次构建的源码，并为限定了 `swoole` 或 `redis` 版本的项目读取本仓库保存的这两个扩展的版本列表，从中选出运行时所用的版本。SKERNEL `1.0.0-rc.18` 及更早版本不读取本仓库，而是从 [super-kernel-tools/runtimes](https://github.com/super-kernel-tools/runtimes) 下载预构建的运行时。

## 发布的内容

每个发布名为 `php-<version>-<recipe>`，存放一个 PHP 版本在一种配方下的零件。配方是 SKERNEL 构建 PHP 所用条件的哈希：零件的格式、static-php-cli 与 Zig 的版本、从 SKERNEL 1.0.0-rc.30 起还有它的源码清单的摘要（见 [源码](#源码) 一节）、构建选项、SKERNEL 给 PHP 源码打的补丁，以及它为补全扩展而向 static-php-cli 要求的内容：让 `mbstring` 具备正则函数、让 `gd` 具备 JPEG、WebP 和 FreeType 的开关与库，连同构建结果必须具备的、代表每项功能的一个函数。配方由 SKERNEL 计算，所以用别的配方构建的零件永远不会和它自己的混用。每个平台在一个发布中包含：

| 资产 | 内容 |
| --- | --- |
| `<platform>.json` | 零件的索引：扩展及其版本、每个零件需要什么、每次链接的参数，以及每组零件的压缩包，连同压缩包的 SHA-256 摘要和其中每个文件的摘要。 |
| `<platform>-core-<digest>.tar.gz` | PHP 核心，每次链接都需要它。 |
| `<platform>-ext-<extension>-<digest>.tar.gz` | 一个扩展的目标文件。 |
| `<platform>-lib-<library>-<digest>.tar.gz` | 某个扩展或核心链接的一个库。 |
| `<platform>-stubs-<digest>.tar.gz` | 在 macOS 上，系统库的文本存根，使链接既不需要 Xcode，也不需要它的命令行工具。 |
| `<platform>-license-<digest>.tar.gz` | PHP、各扩展和各个库的许可证。 |

`<digest>` 是压缩包中文件的摘要的开头部分。因此一次链接只下载它需要的那几组，而只要其中的文件不变，压缩包的名字也不变。

零件发布在 `linux-x86_64`、`linux-aarch64`、`macos-aarch64` 和 `macos-x86_64` 上（最后一个用于 Intel Mac，只要 GitHub 仍提供 Intel macOS Runner），对应新建 SuperKernel 项目所要求的 PHP 分支的最新发布。它们包含下列扩展，版本是 SKERNEL 为 SuperKernel 项目选定的版本：

`bcmath`、`bz2`、`calendar`、`ctype`、`curl`、`dba`、`dom`、`exif`、`fileinfo`、`filter`、`ftp`、`gd`、`gettext`、`gmp`、`iconv`、`intl`、`ldap`、`libxml`、`mbstring`、`mysqli`、`mysqlnd`、`odbc`、`opcache`、`openssl`、`pcntl`、`pdo`、`pdo_mysql`、`pdo_odbc`、`pdo_pgsql`、`pdo_sqlite`、`pgsql`、`phar`、`posix`、`readline`、`redis`、`session`、`shmop`、`simplexml`、`soap`、`sockets`、`sodium`、`sqlite3`、`swoole`、`sysvmsg`、`sysvsem`、`sysvshm`、`tidy`、`tokenizer`、`xml`、`xmlreader`、`xmlwriter`、`xsl`、`zip` 和 `zlib`。

`gd` 带有 JPEG、WebP 和 FreeType，`mbstring` 带有它的正则函数。Intel Mac 上没有 `gmp`，因为 Zig 无法在那里链接它；所有平台上都没有 `pdo_dblib`、`pdo_firebird`、`enchant`、`ffi` 和 `snmp`。需要其中某个扩展的项目，SKERNEL 会在机器上构建它的 PHP。

## 零件如何构建

`Publish` 工作流每小时检查一次 SKERNEL、PHP 或 PECL 是否有新的发布改变了 SKERNEL 要构建的内容，有变化时才在每个平台的 GitHub 托管 Runner 上运行最新发布的 SKERNEL；工作流或其脚本的改动合并到 `main` 时也会运行，还可以手动触发。在每个平台上，它用 `skernel new` 创建一个项目，要求每个提供的扩展以及 `super-kernel/redis`（它带来 SuperKernel 对 `swoole` 和 `redis` 的版本范围），把项目固定为检查时在 PECL 上看到的这两个扩展的版本，这样某个 Runner 看到的 PECL 列表较旧时，运行会失败，而不是构建出较旧的版本；然后让 SKERNEL 在一个空的 SKERNEL 主目录中像在你的机器上一样构建这个项目的 PHP。构建之前，它会把一次构建可能取用的 PHP 和 PECL 源码镜像到 [源码](#源码) 一节所述的发布中，这一步失败的运行不会构建任何东西。SKERNEL 用它固定版本的 static-php-cli（在 Linux 上还有固定版本的 Zig）构建，并保留零件。

在发布任何东西之前，SKERNEL 会像在你的机器上一样从这些零件链接 PHP，而且每个 PHP 都必须能运行：所有扩展一起链接，并且打包成应用；每个扩展单独链接，并且对它的一次真实调用必须成功；以及 `skernel new` 创建的项目，单独一个，或加上 `super-kernel/redis`、`super-kernel/mysql` 或两者，它们的测试必须通过，打包出的应用必须能启动。在 macOS 上，每个链接出的程序只能引用系统的库。只要 SKERNEL 改为构建而不是链接某个 PHP，这次运行就失败；失败的平台什么都不发布。

压缩包永远不会被替换或删除。一个平台的索引只会被同一配方下更新的一套零件的索引替换，例如带有更新的 `swoole` 的那一套，而且要等它列出的每个压缩包都已发布之后；之前那份索引的压缩包会保留。

## Zig

SKERNEL 用固定版本的 [Zig](https://ziglang.org) 链接 PHP，而 Zig 的官方压缩包是 `.tar.xz`。本仓库在 `zig/` 中列出的每个 Zig 版本都有一个发布 `zig-<version>`，以 `.tar.gz` 存放同样的 Zig，SKERNEL 1.0.0-rc.28 及更高版本在每个平台上都下载它，并且不借助机器上的任何程序解开它，第一个是 `zig-0.17.1`：

| 资产 | 内容 |
| --- | --- |
| `zig-<target>-<version>.tar.gz` | 官方压缩包 `zig-<target>-<version>.tar.xz` 解压后用 `gzip -n -9` 重新压缩的结果，因此其中的 tar 流与官方的逐字节相同。 |

`<target>` 为 `x86_64-linux`、`aarch64-linux`、`x86_64-macos` 或 `aarch64-macos`。`Publish Zig` 工作流从 Zig 的社区镜像下载每个官方压缩包，没有镜像提供时从 ziglang.org 下载，并用 [ziglang.org](https://ziglang.org/download/) 公布的 SHA-256 核对它。之后它重新打包，并用 `zig/<version>.tsv` 记录的 SHA-256 和大小核对 tar 流：解压后核对一次，再从写出的 `.tar.gz` 核对一次。它在自己的文件改动合并到 `main` 时运行，也可以手动触发；改动这些文件的拉取请求会重新打包并核对每个压缩包，但不发布任何东西。每个压缩包只发布一次，永远不会被替换或删除；如果发布中已有某个压缩包的 tar 流与记录不同，运行会在上传任何东西之前失败。发布说明列出了每个 tar 流的 SHA-256 和大小。

## 源码

SKERNEL 用 static-php-cli 从 PHP、它的扩展以及它们用到的库的源码构建 PHP。对于既不取决于 PHP 版本、也不取决于 SKERNEL 所选 `swoole` 和 `redis` 版本的每个源码，`sources/manifest.json` 按其压缩包的内容固定一个版本，发布 `sources-<digest>` 存放这些源码，使一次构建今天和一年后取到的源码相同。`<digest>` 是 `sources/manifest.json` 的 SHA-256 的前 16 个十六进制字符。清单每次改动都以一个新发布出现，较旧的发布会为固定它的使用者保留：

| 资产 | 内容 |
| --- | --- |
| `<source>-<version>.tar.gz` | 一个源码，例如 `openssl-3.5.10.tar.gz`，或者按提交固定的 `micro-fb6d497b6f4c.tar.gz`。上游的 `.tar.gz` 或 `.tgz` 压缩包逐字节保留；上游的 `.tar.xz` 压缩包解压后用 `gzip -n -9` 重新压缩，因此其中的 tar 流与上游的逐字节相同。 |
| `pkg-config-<platform>-<release>.tar.gz` | static-php-cli 为一个平台提供的 `pkg-config`，取自 static-php-cli 托管软件包的发布 `<release>`，用同样的方式重新压缩。 |
| `manifest.json` | 清单本身，原样上传：每个源码的版本、上游 URL 与该压缩包的 SHA-256、其 tar 流的 SHA-256 和大小、对于 GitHub 从 Git 生成的压缩包还有提交、文件名，以及 static-php-cli 从哪里读取它的许可证；每个平台提供的扩展；以及 `pkg-config` 的同样固定信息和构建从压缩包中取用的文件。 |
| `index.json` | 每个压缩包的名称、SHA-256 和大小，取 GitHub 报告的值。它最后上传，所以含有它的发布是完整的。 |

`<source>` 是 static-php-cli 给这个源码起的名字。第一份清单固定了 30 个源码，连同四个 `pkg-config` 压缩包约 210 MB，版本就是构建发布 `php-8.4.29-bcc2e7643de92f12` 所用的版本。

`Publish Sources` 工作流不带任何凭据下载每个上游压缩包，并用清单固定的 SHA-256 核对它。之后它重新打包，并用固定的 SHA-256 和大小核对 tar 流；对于 GitHub 从 Git 生成的压缩包，还用固定的提交核对 tar 流的 pax 头记录的提交：从上游压缩包核对一次，再从写出的 `.tar.gz` 核对一次。它在自己的文件改动合并到 `main` 时运行，也可以手动触发；改动这些文件的拉取请求会下载、重新打包并核对每个压缩包，但不发布任何东西。每个资产只发布一次，永远不会被替换或删除；如果发布中已有某个压缩包的 tar 流与记录不同，运行会在上传任何东西之前失败。

维护者用 `php sources/update.php` 修改清单，它需要 PHP 8.4、`gh` 和 `xz`。它按 static-php-cli 2.8.5 的方式解析每个源码，或者采用以 `<source>=<version>` 给出的版本；下载每个压缩包，并在上游公布了摘要时用它核对，例如 GitHub 为发布资产给出的摘要；测量其 tar 流；写出清单；并打印新旧版本。同样的版本得到逐字节相同的清单。改动通过拉取请求提交，清单的差异就是审查的内容，工作流会再次核对每个压缩包。

确实取决于 PHP 版本或所选 `swoole` 和 `redis` 版本的源码，存放在两个只增不减的发布中，使一次构建今天和一年后取到的每个这类压缩包都相同：

| 发布与资产 | 内容 |
| --- | --- |
| `sources-php-src`：`php-<version>.tar.gz` | php.net 自己的 PHP 发布源码压缩包，逐字节保留，覆盖 SuperKernel 的 PHP 范围内的每个发布。 |
| `sources-pecl`：`<extension>-<version>.tgz` | PECL 上 `swoole` 或 `redis` 在 SuperKernel 版本范围内的稳定发布的压缩包，保留首次镜像时 PECL 提供的内容。 |
| `index.json`，每个发布各一份 | 每个压缩包的名称、版本、文件名、SHA-256 和大小（取 GitHub 报告的值），以及首次镜像的日期（UTC）。 |

`Publish` 工作流在构建之前把一次构建可能取用的内容加入这两个发布：检查时找到的、SuperKernel 的 PHP 范围内的 PHP 发布，以及它所构建的项目接受的 PECL 上 `swoole` 和 `redis` 的每个稳定发布。它不带任何凭据下载每个压缩包。PHP 压缩包必须与 php.net 发布索引为该文件公布的 SHA-256 一致，否则运行失败。PECL 不公布摘要，所以 PECL 压缩包必须是只含 `package.xml` 和 `<extension>-<version>/` 的 gzip tar 包，`index.json` 记录的是它首次镜像时的 SHA-256。发布中已有的压缩包不会再次下载；之后某次下载与 `index.json` 记录的摘要不同时会报告出来，首次镜像的压缩包保持不变。压缩包永远不会被替换或删除；`index.json` 是唯一会被替换的资产，每次加入压缩包并上传完成后替换。某项核对失败，或者发布中某个压缩包的摘要与其 `index.json` 的记录不同时，运行会在上传任何东西之前失败。改动流程的拉取请求会下载并核对这些压缩包，但不发布任何东西。

SKERNEL 1.0.0-rc.30 及更高版本从这些发布、或从 `SKERNEL_PARTS_STORE` 指定的镜像取得一次构建要解开的每个源码，设置了 `"prebuilt": false` 时也是如此，并且只下载 SKERNEL 主目录中还没有保存的源码：SKERNEL 所带清单中的源码连同 `pkg-config` 来自该清单的 `sources-<digest>`；PHP 的源码来自 `sources-php-src`，该发布中没有时来自 php.net；`swoole` 和 `redis` 来自 `sources-pecl`，取其中项目接受的最新版本。每个压缩包都按 [摘要](#摘要) 一节所述核对；本仓库或镜像给不出某个源码时，构建就停止，而不是从上游下载它。除了这些发布和 php.net，构建本仓库提供的扩展只读取以下内容：PECL 的发布列表，用来提示 `swoole` 或 `redis` 有更新的版本；在用 Zig 编译的 Linux 上，SKERNEL 主目录中还没有该 Zig 时，从本仓库或镜像取得 [Zig](#zig) 一节所述的 `zig-<version>` 发布；以及 SKERNEL 主目录第一次用 SKERNEL 固定的 static-php-cli 版本构建时，从 `github.com` 上 static-php-cli 的发布下载的该版本二进制文件，它从不经由镜像，并按 SKERNEL 固定的 SHA-256 核对。构建既不需要 `curl` 和 `git`，也不需要 `api.github.com`。对于本仓库在该平台上不提供的扩展，例如 `snmp`，SKERNEL 会提示 static-php-cli 将下载清单没有固定的源码，static-php-cli 随后用 `curl` 从上游下载它们，需要克隆的源码则用 `git`，不做核对。SKERNEL 1.0.0-rc.29 及更早版本让 static-php-cli 从上游下载每个源码。

## 摘要

索引记录了每个压缩包以及其中每个文件的 SHA-256 摘要。这些摘要用来发现损坏或不完整的下载。它们与压缩包发布在同一个发布中，所以对零件的信任建立在本仓库及其工作流之上。

Zig 则按它的官方发布核对：从这里下载 Zig 的 SKERNEL 固定了每个官方压缩包及其中 tar 流的摘要，它会解压 `.tar.gz`，在解开任何东西之前核对 tar 流的 SHA-256 和大小，所以对 Zig 的信任建立在它的官方发布之上，而不是本仓库。

源码也以同样的方式由清单固定：清单记录了每个 tar 流的 SHA-256 和大小，所以持有清单副本的读取方无论从谁那里取得 `sources-<digest>` 的压缩包，都能在解开任何东西之前核对它。SKERNEL 1.0.0-rc.30 及更高版本带有这份清单，并且这样核对。

发布 `sources-php-src` 和 `sources-pecl` 在各自的 `index.json` 中记录每个压缩包的 SHA-256。PHP 压缩包无论从谁那里取得，还可以按 php.net 为它公布的 SHA-256 核对，SKERNEL 1.0.0-rc.30 及更高版本就是这样核对的。PECL 压缩包只能按本仓库首次镜像它时记录的摘要核对，所以对这些压缩包的信任建立在本仓库以及当时的 PECL 之上。

## 镜像

公司或某个地区可以为本仓库建立镜像；官方不提供镜像。SKERNEL 1.0.0-rc.23 及更高版本会从环境变量 `SKERNEL_PARTS_STORE` 指定的镜像读取索引、下载零件，它们从本仓库取得的其他内容也同样取自镜像，例如 Zig，以及从 1.0.0-rc.30 起构建所需的源码，详见 [SKERNEL 的 README](https://github.com/super-kernel-tools/skernel/blob/main/README.zh-CN.md#受管-php)。构建所运行的 static-php-cli 二进制文件不来自本仓库：无论该变量指定什么，SKERNEL 都从 `github.com` 上 static-php-cli 的发布下载它，详见 [源码](#源码) 一节，所以从源码构建的用户在每个 SKERNEL 主目录、每个 static-php-cli 版本上仍要访问一次 `github.com`。只接受 `https://` 地址。

镜像中每个发布标签对应一个目录，里面是该发布的全部文件，例如 `<address>/php-8.4.29-bcc2e7643de92f12/linux-x86_64.json` 和 `<address>/zig-0.17.1/`。在镜像的根目录中填入其用户的 SKERNEL 版本所需的每个发布：对应其 PHP 版本和配方的 `php-<version>-<recipe>` 发布，以及 SKERNEL 固定的 Zig 版本的 `zig-<version>` 发布，SKERNEL 1.0.0-rc.28 及更高版本在每个平台上都从它下载 Zig，以及下文所述的源码发布。不需要 `inputs` 这个发布：

```bash
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --skip-existing
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --pattern '*.json' --clobber
```

镜像需要保持更新。压缩包永远不会被替换，但同一配方下更新的一套零件会替换一个平台的索引，新的 PHP 版本或新的配方则以新的发布出现。第一条命令补上新增的压缩包，第二条随后替换索引，这样任何索引列出的压缩包都已在镜像中。

SKERNEL 1.0.0-rc.30 及更高版本从镜像取得每次构建的源码，设置了 `"prebuilt": false` 时也是如此，所以用户要在其上从源码构建的镜像，还要在对应标签的目录中存放其用户的每个 SKERNEL 版本所带源码清单的 `sources-<digest>` 发布，例如 SKERNEL 1.0.0-rc.30 对应的 `<address>/sources-c10d28299c059537/index.json`。这样的发布一旦有了 `index.json` 就不再改变，所以只需下载一次：

```bash
gh release download sources-<digest> -R super-kernel-tools/parts -D sources-<digest>
```

这样的镜像还要在对应标签的目录中存放 `sources-php-src` 和 `sources-pecl`，例如 `<address>/sources-pecl/index.json`。用户使用 SKERNEL 1.0.0-rc.30 及更高版本、且其项目限定了 `swoole` 或 `redis` 的版本时（`skernel new` 创建的每个项目都是如此），镜像即使不用于构建也需要 `sources-pecl`：这样的项目需要的每个运行时，包括用预构建的零件链接的和 SKERNEL 主目录中已有的，SKERNEL 都从它的索引中选出这个版本，而这份索引每天最多读取一次。这两个发布只增不减，所以要像零件的发布那样保持更新：第一条命令补上新增的压缩包，第二条随后替换索引，这样索引列出的压缩包都已在镜像中：

```bash
gh release download sources-php-src -R super-kernel-tools/parts -D sources-php-src --skip-existing
gh release download sources-php-src -R super-kernel-tools/parts -D sources-php-src --pattern index.json --clobber
gh release download sources-pecl -R super-kernel-tools/parts -D sources-pecl --skip-existing
gh release download sources-pecl -R super-kernel-tools/parts -D sources-pecl --pattern index.json --clobber
```

请像信任本仓库那样信任镜像：SKERNEL 依据镜像索引中的摘要校验零件，篡改了索引的镜像也就能篡改零件。Zig 仍然按其官方压缩包的固定摘要校验，`sources-<digest>` 的源码可以按固定它们的清单校验，每个 PHP 压缩包可以按 php.net 的摘要校验；篡改了 `sources-pecl` 索引的镜像也就能篡改其中的压缩包。

## 许可证

本仓库的脚本和工作流以 [MIT 许可证](LICENSE)发布。零件是 PHP、它的扩展以及它们所链接的库的构建结果，各自适用其许可证，每个平台的许可证压缩包中收录了这些许可证。Zig 压缩包是 Zig 的官方构建，附有 Zig 自己的许可证。源码压缩包存放的是上游发布的源码，各自适用其许可证。
