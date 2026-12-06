# ZCU104 で JFive のハードウェアマルチスレッドを動かすサンプル

## 概要

ZCU104 の PL 上で JFive (RISC-V 風の独自プロセッサ) を動かすサンプルです。
Block RAM を使ったレジスタファイルと複数のプログラムカウンタにより、
ハードウェアマルチスレッドを実現しています。

このプロジェクトでは 4 スレッドを有効にし、乗算・除算命令も有効にしています。
JFive 上のサンプルプログラムは、各スレッドで LED を点滅させ、
スレッド 2 から UART にメッセージを出力します。

![jfive_multithread](../../../docs/source/images/jfive_multithread.png)

## 必要な環境

- PC: Vivado 2024.2 と ZCU104 のボード定義
- ZCU104: Linux が起動し、FPGA Manager、Device Tree Overlay、UIO が利用できる環境
- JFive プログラムのビルド: Rust、`riscv32i-unknown-none-elf` ターゲット、
  `riscv64-unknown-elf-objdump`、`riscv64-unknown-elf-objcopy`、Python 3
- ZCU104 での実行: `make`、`g++`、`dtc`、`bootgen`、sudo 権限

Device Tree Overlay は `fpga_full`、`amba`、`zynqmp_clk` を参照し、
`generic-uio` と `ikwzm,fclkcfg-0.10.a` を使用します。
使用する Linux イメージに対応するシンボルとドライバが必要です。
特定の ZCU104 Linux イメージでの動作はここでは確認していません。

Rust と RISC-V 用ツールが未導入の場合の例:

```bash
sudo apt update
sudo apt install gcc-riscv64-unknown-elf
rustup target add riscv32i-unknown-none-elf
```

### LED と UART

LED と UART のピン割り当ては [top.xdc](constrain/top.xdc) を参照してください。
LED は D5、D6、A5、B5、UART TX/RX はそれぞれ C19、A20 です。
UART の I/O 規格は LVCMOS18 です。ボードの回路図を確認し、
接続先の電圧に注意してください。

## 動かし方

### ソースコードの取得

```bash
git clone https://github.com/ryuz/jelly.git
cd jelly/projects/zcu104/zcu104_jfive_sample
```

以下のコマンドは、特に記載がなければこのプロジェクトディレクトリで実行します。
PC と ZCU104 の両方でビルドする場合は、それぞれにリポジトリを用意してください。
`app` だけでなく `jfive` や共通ヘッダも使用するため、ディレクトリ構成を保ってください。

### JFive プログラムの作成

```bash
make -C jfive
```

`jfive/jfive_sample.bin` と `jfive/jfive_mem.hex` が生成されます。
PL の初期メモリにも `jfive_mem.hex` を使用するため、bit ファイルの生成前に作成してください。

### PC で bit ファイルを作成

Vivado 2024.2 を使用できる環境で、バッチビルドを実行します。

```bash
make -C syn/tcl build
make -C syn/tcl bit_cp
```

`syn/tcl/zcu104_jfive_sample_tcl.runs/impl_1/zcu104_jfive_sample.bit` が生成され、
`bit_cp` により `app/zcu104_jfive_sample.bit` にコピーされます。
ビルド時には `syn/tcl` 内の生成済み Block Design が再作成されます。
Block Design の元になる Tcl は [design_1.tcl](syn/vivado2024.2/design_1.tcl) です。

生成した `app/zcu104_jfive_sample.bit` を ZCU104 側の同じ `app` ディレクトリにコピーします。

### ZCU104 で実行

ZCU104 側でも JFive プログラムをビルドできる環境を準備し、
プロジェクトディレクトリから次を実行します。

```bash
cd app
make run_cpp
```

このコマンドは JFive プログラムをビルドし、Device Tree Overlay と bitstream をロードしてから、
C++ アプリケーションをビルド・実行します。アプリケーションは UIO 経由で
JFive のメモリにプログラムを書き込み、コアを起動します。
成功すると `CORE_ID` と `CORE_VER` が表示され、LED の点滅と UART 出力を確認できます。

`app` ディレクトリでは、次の操作もできます。

```bash
make all     # dtbo と bit.bin を生成
make load    # Overlay をロード
make unload  # Overlay をアンロード
```

`make all` は PS アプリケーションのビルドではありません。
`make load` は既存の `full` Overlay と、存在する場合は
`k26-starter-kits_image_1` を削除し、`/dev/uio*` の権限を変更します。
他のアプリケーションが使っている環境では注意してください。

### Rust 版 PS アプリケーション

ZCU104 上に Rust の `aarch64-unknown-linux-gnu` ターゲットを用意し、
`app` ディレクトリから以下のように実行できます。

```bash
make load
make -C rust jfive
cd rust
cargo run --release
```

`make -C rust jfive` は JFive プログラムをビルドし、
Rust アプリケーションに組み込むバイナリをコピーします。
なお `make run` / `make run_rust` は、上記のローカル Overlay ロードに加え、
`jelly-fpga-loader` とそのサーバーも使用します。
