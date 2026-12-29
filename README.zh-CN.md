<p align="right">
  <a href="README.md">English</a> | <strong>中文文档</strong>
</p>

# SKERNEL 零件

为 [SKERNEL](https://github.com/super-kernel-tools/skernel) 预构建的 PHP 零件。SKERNEL 是 [SuperKernel](https://github.com/super-kernel) 的命令行项目工具，它用自己的静态 PHP 来构建、运行和打包项目。在一台机器上构建这个 PHP 时，SKERNEL 会把这次构建的目标文件保留为零件：PHP 核心、每个扩展以及它们用到的库。之后某个 PHP 的扩展如果都在其中，就用 [Zig](https://ziglang.org) 在几秒内从这些零件链接出来，而不必再构建。本仓库为它提供的每个扩展发布这样的零件，使任意组合这些扩展的 PHP 都能直接链接，不必在机器上构建。

你不需要直接使用本仓库：它是给 SKERNEL 用的。

> [!NOTE]
> 从 `1.0.0-rc.19` 起，SKERNEL 在本机没有哪套零件能用于它需要的 PHP 时读取本仓库，设置了 `"prebuilt": false` 的项目除外。SKERNEL `1.0.0-rc.18` 及更早版本不读取本仓库，而是从 [super-kernel-tools/runtimes](https://github.com/super-kernel-tools/runtimes) 下载预构建的运行时。

## 发布的内容

每个发布名为 `php-<version>-<recipe>`，存放一个 PHP 版本在一种配方下的零件。配方是 SKERNEL 构建 PHP 所用条件的哈希：零件的格式、static-php-cli 与 Zig 的版本、构建选项、SKERNEL 给 PHP 源码打的补丁，以及它为补全扩展而向 static-php-cli 要求的内容：让 `mbstring` 具备正则函数、让 `gd` 具备 JPEG、WebP 和 FreeType 的开关与库，连同构建结果必须具备的、代表每项功能的一个函数。配方由 SKERNEL 计算，所以用别的配方构建的零件永远不会和它自己的混用。每个平台在一个发布中包含：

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

`Publish` 工作流每小时检查一次 SKERNEL、PHP 或 PECL 是否有新的发布改变了 SKERNEL 要构建的内容，有变化时才在每个平台的 GitHub 托管 Runner 上运行最新发布的 SKERNEL；工作流或其脚本的改动合并到 `main` 时也会运行，还可以手动触发。在每个平台上，它用 `skernel new` 创建一个项目，要求每个提供的扩展以及 `super-kernel/redis`（它带来 SuperKernel 对 `swoole` 和 `redis` 的版本范围），把项目固定为检查时在 PECL 上看到的这两个扩展的版本，这样某个 Runner 看到的 PECL 列表较旧时，运行会失败，而不是构建出较旧的版本；然后让 SKERNEL 在一个空的 SKERNEL 主目录中像在你的机器上一样构建这个项目的 PHP。SKERNEL 用它固定版本的 static-php-cli（在 Linux 上还有固定版本的 Zig）构建，并保留零件。

在发布任何东西之前，SKERNEL 会像在你的机器上一样从这些零件链接 PHP，而且每个 PHP 都必须能运行：所有扩展一起链接，并且打包成应用；每个扩展单独链接，并且对它的一次真实调用必须成功；以及 `skernel new` 创建的项目，单独一个，或加上 `super-kernel/redis`、`super-kernel/mysql` 或两者，它们的测试必须通过，打包出的应用必须能启动。在 macOS 上，每个链接出的程序只能引用系统的库。只要 SKERNEL 改为构建而不是链接某个 PHP，这次运行就失败；失败的平台什么都不发布。

压缩包永远不会被替换或删除。一个平台的索引只会被同一配方下更新的一套零件的索引替换，例如带有更新的 `swoole` 的那一套，而且要等它列出的每个压缩包都已发布之后；之前那份索引的压缩包会保留。

## Zig

SKERNEL 用固定版本的 [Zig](https://ziglang.org) 链接 PHP，而 Zig 的官方压缩包是 `.tar.xz`。为了无法解开 `.tar.xz` 的机器，本仓库在 `zig/` 中列出的每个 Zig 版本都有一个发布 `zig-<version>`，以 `.tar.gz` 存放同样的 Zig，第一个是 `zig-0.17.1`：

| 资产 | 内容 |
| --- | --- |
| `zig-<target>-<version>.tar.gz` | 官方压缩包 `zig-<target>-<version>.tar.xz` 解压后用 `gzip -n -9` 重新压缩的结果，因此其中的 tar 流与官方的逐字节相同。 |

`<target>` 为 `x86_64-linux`、`aarch64-linux`、`x86_64-macos` 或 `aarch64-macos`。`Publish Zig` 工作流从 Zig 的社区镜像下载每个官方压缩包，没有镜像提供时从 ziglang.org 下载，并用 [ziglang.org](https://ziglang.org/download/) 公布的 SHA-256 核对它。之后它重新打包，并用 `zig/<version>.tsv` 记录的 SHA-256 和大小核对 tar 流：解压后核对一次，再从写出的 `.tar.gz` 核对一次。它在自己的文件改动合并到 `main` 时运行，也可以手动触发；改动这些文件的拉取请求会重新打包并核对每个压缩包，但不发布任何东西。每个压缩包只发布一次，永远不会被替换或删除；如果发布中已有某个压缩包的 tar 流与记录不同，运行会在上传任何东西之前失败。发布说明列出了每个 tar 流的 SHA-256 和大小。

## 摘要

索引记录了每个压缩包以及其中每个文件的 SHA-256 摘要。这些摘要用来发现损坏或不完整的下载。它们与压缩包发布在同一个发布中，所以对零件的信任建立在本仓库及其工作流之上。

Zig 则按它的官方发布核对：从这里下载 Zig 的 SKERNEL 固定了每个官方压缩包及其中 tar 流的摘要，它会解压 `.tar.gz`，在解开任何东西之前核对 tar 流的 SHA-256 和大小，所以对 Zig 的信任建立在它的官方发布之上，而不是本仓库。

## 镜像

公司或某个地区可以为本仓库建立镜像；官方不提供镜像。SKERNEL 1.0.0-rc.23 及更高版本会从环境变量 `SKERNEL_PARTS_STORE` 指定的镜像读取索引、下载零件，详见 [SKERNEL 的 README](https://github.com/super-kernel-tools/skernel/blob/main/README.zh-CN.md#受管-php)。只接受 `https://` 地址。

镜像中每个发布标签对应一个目录，里面是该发布的全部文件，例如 `<address>/php-8.4.29-bcc2e7643de92f12/linux-x86_64.json` 和 `<address>/zig-0.17.1/`。在镜像的根目录中填入其用户的 SKERNEL 版本所需的每个发布：对应其 PHP 版本和配方的 `php-<version>-<recipe>` 发布，以及 SKERNEL 固定的 Zig 版本的 `zig-<version>` 发布，供没有 `xz` 的 Linux 机器使用。不需要 `inputs` 这个发布：

```bash
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --skip-existing
gh release download php-8.4.29-bcc2e7643de92f12 -R super-kernel-tools/parts -D php-8.4.29-bcc2e7643de92f12 --pattern '*.json' --clobber
```

镜像需要保持更新。压缩包永远不会被替换，但同一配方下更新的一套零件会替换一个平台的索引，新的 PHP 版本或新的配方则以新的发布出现。第一条命令补上新增的压缩包，第二条随后替换索引，这样任何索引列出的压缩包都已在镜像中。

请像信任本仓库那样信任镜像：SKERNEL 依据镜像索引中的摘要校验零件，篡改了索引的镜像也就能篡改零件。Zig 仍然按其官方压缩包的固定摘要校验。

## 许可证

本仓库的脚本和工作流以 [MIT 许可证](LICENSE)发布。零件是 PHP、它的扩展以及它们所链接的库的构建结果，各自适用其许可证，每个平台的许可证压缩包中收录了这些许可证。Zig 压缩包是 Zig 的官方构建，附有 Zig 自己的许可证。
