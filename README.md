# culebra-nes

[Culebra](https://github.com/yhirose/culebra) で書いた NES エミュレータです。

書籍『ゼロからの NES エミュレータ自作入門 — C++ と SDL2 で作る 6502 / PPU / APU』のサンプルコード [zerobit-lab/nes-from-scratch-code](https://github.com/zerobit-lab/nes-from-scratch-code) の最終形 `chapters/ch20_super_mario`（C++17 + SDL2、コミット `24453cb`）を移植したものです。以下の「C++ 版」はこれを指します。
CPU・PPU・APU・マッパー（NROM / MMC1 / UxROM / CNROM / MMC3）・セーブステート・巻き戻し・パターンテーブル表示まで、C++ 版の機能をひと通り持っています。
SDL2 の代わりに、Culebra 標準の `Canvas` を使います。

## 動かし方

```sh
culebra tools/fetch_roms.cul             # テスト用 ROM を roms/ に取得（初回のみ。下記）
just build                               # build/nes に AOT コンパイル（1 分弱。以後は即起動・フルスピード）
./build/nes roms/spritecans.nes
```

[just](https://just.systems)が無ければ、`just build`の代わりに`mkdir -p build && culebra build main.cul -o build/nes`を実行します。

`culebra --jit main.cul <rom>` でも動きます。ただし起動のたびに JIT コンパイルが走るので、動き出すまで数十秒かかります。
`culebra main.cul <rom>`（バイトコード VM）は約 50 ms/フレームで、実速度には届きません。

| キー | 動作 |
|---|---|
| 矢印キー | 十字キー |
| Z / X | A / B |
| Enter / Space | START / SELECT（C++ 版の SELECT は右 Shift ですが、Canvas は修飾キーを取れないので Space にしています） |
| Tab（押している間） | ターボ（フレームレート上限を外す） |
| R（押している間） | 巻き戻し（最大 300 フレーム） |
| F1 | パターンテーブル表示の切り替え |
| F5 / F8 | セーブ / ロード（`<rom>.st1`） |
| F9 | リセット |
| Esc | 終了（バッテリー付きカートは `<rom>.sav` に SRAM を保存） |

ゲームパッドも使えます（左スティックも十字キー扱い）。

ウィンドウなしで動作確認するときは、次のようにします。

```sh
CULEBRA_CANVAS_HEADLESS=1 ./build/nes roms/01-basics.nes --frames 60 --shot out.png
```

## ファイル構成

| ファイル | C++ 版 | 内容 |
|---|---|---|
| `nes/cartridge.cul` | `cartridge.cpp` | iNES ローダ・ミラーリング定数 |
| `nes/mapper*.cul` | `mapper*.cpp` | マッパー 5 種と生成関数 `create` |
| `nes/bus.cul` | `bus.cpp` | CPU バス（RAM・PPU/APU レジスタ・OAM DMA・パッド）と、PPU/APU をまとめて進める catch-up |
| `nes/cpu.cul` | `cpu.cpp` `cpu_table.cpp` | 6502（非公式命令の一部を含む）と nestest 互換トレース |
| `nes/ppu.cul` `nes/ppu_bus.cul` | `ppu.cpp` `ppu_bus.cpp` | 走査線精度の PPU（loopy・sprite 0 hit・色強調） |
| `nes/palette.cul` | `ppu_palette.cpp` | 64 色パレットと色強調テーブル |
| `nes/apu.cul` | `apu.cpp` | APU（2 矩形波・三角波・ノイズ・DMC・フレームカウンタ・ミキサ） |
| `nes/controller.cul` | `controller.cpp` `buttons.hpp` | コントローラとボタンビット |
| `nes/serialize.cul` | `serialize.hpp` | セーブステートの直列化 |
| `nes/system.cul` | `system.cpp` | 全体の配線・1 フレーム実行・SRAM・セーブステート |
| `nes/audio_out.cul` | `main.cpp`（音声キュー） | 音声出力段（ブロック単位の受け渡しと、音声デバイスの時計への追従） |
| `main.cul` | `main.cpp` | Canvas フロントエンド |
| `tools/nestest_runner.cul` | `tools/nestest_runner.cpp` | nestest を走らせて `my.log` を出力 |
| `tools/frame_dump.cul` | — | ヘッドレスで N フレーム回し、フレームごとの画面ハッシュと音声サンプル数を出力（C++ 版との照合用） |
| `tools/bench.cul` | — | 速度計測 |
| `tools/fetch_roms.cul` | — | テスト用 ROM の取得 |
| `tests/test_*.cul` | — | 自動テスト（`culebra test tests`） |
| `roms/` | — | テスト用 ROM の置き場（リポジトリには含めません。下記） |

ソース中のコメントにある「docs/NN 参照」「第 N 章」は、書籍の章番号です。

## C++ 版との違い

エミュレーションの結果（CPU・PPU・APU の状態遷移）は C++ 版と同じです。違いは Culebra に合わせた実装の都合と、フロントエンドにあります。

- **PPU と APU の実行単位。** C++ 版は `Ppu::step()` / `Apu::step_cpu_cycle()` を 1 クロックずつ呼び、CPU が 1 命令進むたびに PPU と APU をそのサイクル数だけ進めます。
  Culebra ではフィールドアクセスやメソッド呼び出しが 1 回数 ns〜十数 ns かかるので、そのままでは間に合いません。
  そこで `PPU.run(n)` / `APU.run(n)` で n クロックをまとめて進めます。毎クロック変わる状態はローカル変数に持ち、最後にフィールドへ書き戻します。
  さらに `run(n)` を呼ぶのも 1 命令ごとではなく、必要になったときだけにします（catch-up。`nes/bus.cul`）。
  必要になるのは、CPU が PPU・APU のレジスタやマッパーに触る直前と、NMI・IRQ・フレームの完成が起きうるサイクルを越えたときです。
  1 命令ごとに呼んでいたときは、`run(n)` の準備（フィールドの読み書き）だけで 1 フレーム約 5 ms かかっていました。
  結果は 1 クロックずつ・1 命令ずつ進めた場合と同じです（下の照合と `tests/test_apu.cul`・`tests/test_catchup.cul` で確認）。
- **フレームバッファ。** C++ 版は ARGB を持ちます。こちらは「色番号 (0-63) | 強調ビット << 6」を持ち、表示時に 512 色のパレットで引きます（`palette.ARGB_TABLE`）。
  ARGB に直した値は C++ 版と一致します。
- **音。** APU の非線形ミキサが作る 44.1kHz のサンプル列（`apu.capture_samples = true`）を、`Audio.PCM` でそのまま流して鳴らします。
  C++ 版と同じ波形で、DMC（サンプル再生）も含めた全チャンネルが鳴ります（サンプル列はテストで C++ 版と照合しています）。
- **速さの合わせ方。** C++版は、SDLの音声キューの残量が減るのを待つことで、ループの速さを音声デバイスの時計に合わせます。
  `Audio.PCM`は残量をブロック（1024フレーム）単位でしか教えないので、こちらはtickを実機のフレームレート（約60.1fps）で自分で刻みます（`main.cul`の`wait_next_tick`）。
  `Canvas`のfps上限（`Canvas.target_fps`）は前のtickから一定時間待つ方式で、待ちすぎたぶんtickが遅れていき、60を指定しても58〜59fpsに落ちるので使いません。
  tickを刻むOSの時計と音声デバイスの時計のずれは、1フレームで作る音の量を最大±0.5%増減させて吸収します（dynamic rate control。`nes/audio_out.cul`）。
  tickが大きく遅れたとき（マシンが重いときなど）だけ、そのtickでフレームを余分に進めて追いつき、画面はそのぶんコマが飛びます。
  音を鳴らすのは窓があるときだけです。ヘッドレス実行はtickを待たずに全速で回し、1tickに1フレームずつ進めます。
  タイトルバーのfpsは画面を更新した回数（tick）です。
- **WSL での描画。** WSL（WSLg）では、窓を開く前に OpenGL をソフトウェア描画（Mesa の llvmpipe）に切り替えます（`main.cul`）。
  GPU 経路（Mesa の d3d12 ドライバ）だと、この環境では画面の更新（`Canvas.present`）1 回に約 11 ms の CPU を使い、エミュレーションと合わせると 1 フレームの 16.7 ms に収まりません。
  256x240 の画を拡大して貼るだけなので、ソフトウェア描画なら約 0.6 ms で済みます。
  `LIBGL_ALWAYS_SOFTWARE=0` を付けて起動すると GPU で描きます。
  なお WSLg では、画面にまれに黒い線がちらつきます。
  GPU 経路でもソフトウェア描画でも、Xwayland を通さず Wayland に直接描いても（`SDL_VIDEO_DRIVER=wayland`）同じように出るので、WSLg の表示経路（Windows 側への転送）の問題と考えられます。
- **パターンテーブル表示。** C++ 版は別ウィンドウに縦 2 枚で出します。Canvas はウィンドウが 1 枚なので、$0000 と $1000 を横に並べて画面上部に重ねます。
- **セーブステートの形式。** 同じ順序で状態を流しますが、C++ 版の構造体をそのまま書き出す形式とは互換性がありません。
- **ROM の大きさを超えるバンク番号。** どのマッパーも、ROM（CHR RAM 型なら RAM）の大きさで折り返します。
  2 のべきの大きさでは実機で上位ビットが配線されていないのと同じ結果になり、2 のべきでない大きさでも範囲内のバンクはそのまま読めます。
  C++ 版が折り返すのは UxROM と MMC3 の PRG だけ（`& (banks - 1)`）で、CNROM・MMC1・MMC3 の CHR は ROM の外を読みます。
  セーブステートを読むときも同じ範囲に収めます。
- **CNROM の CHR RAM。** CHR ROM の無い CNROM は、他のマッパーと同じく 8KB の CHR RAM を読み書きします。C++ 版は空の CHR ROM を読みます。
- **MMC3 の 3 点（C++ 版にある不具合を直しています）。**
  - 電源投入時から `$E000-$FFFF` を最終バンクに固定します（コンストラクタの最後で `remap()`）。C++ 版は最初に `$8000` へ書き込むまでバンク 0 が見えるため、リセットベクタを読めずに起動しない ROM があります。
  - IRQ カウンタを進める A12 の動きを、CHR の読み出しのたびではなく PPU から知らせます（`ppu_a12`）。描画中は走査線ごとのスプライトのフェッチ区間の出入り、描画していないときは `$2006` / `$2007` によるアドレスの移動です。C++ 版はスプライトが覆うピクセルでしかパターンを読まないので、スプライトのない走査線を数えません。
  - マッパーの IRQ 線を、ゲームが `$E000` に書いて応答するまで上げたままにします。C++ 版は CPU に知らせた時点で下ろすので、割り込み禁止中に起きた IRQ を取りこぼします。
  - 結果として `1-clocking.nes` が「Passed」になります。MMC3 以外のマッパーと ROM の結果は、上の 2 点（C++ 版が ROM の外を読む場合）を除いて C++ 版と同じです。

## 動作確認

このリポジトリに ROM ファイルは含まれません。テストと動作確認には、次のテスト ROM を使います。

- `nestest.nes` / `nestest.log` と、blargg の `instr_test-v5`（`01-basics` / `10-branches` / `11-stack` / `official_only`）、`sprite_hit_tests`（`01.basics`）、`mmc3_test_2`（`1-clocking`）、`full_palette`、`spritecans`。

`culebra tools/fetch_roms.cul` が、これらを [christopherpow/nes-test-roms](https://github.com/christopherpow/nes-test-roms) の固定コミットから `roms/` に取得し、SHA-256 を照合します。ROM の権利はそれぞれの作者にあります。

確認した内容は次のとおりです。

- `culebra test tests`で86件のテストが通ります（nestestログ8991行の一致、blarggテストの合格（MMC3の`1-clocking`を含む）、C++版と同じ画面ハッシュ・音声サンプル、セーブステートの往復、APU高速版と1サイクル版の一致、catch-upと1命令ずつ進めた場合の一致（MMC3・DMC・フレームカウンタのIRQを鳴らし続ける小さなROMを含む）、音声出力段の受け渡しと追従、各マッパーとコントローラ）。
- `tools/frame_dump.cul` で上記 9 本の ROM を 120〜600 フレーム回しました。すべてのフレームで、画面ハッシュと音声サンプル数が C++ 版と一致しています。
- `official_only.nes`（MMC1、1855 フレーム）は「All 16 tests passed」になります。
- AOT ビルドの速度は、この環境（WSL2、Culebra 0.7.0-234）でエミュレーション本体が約 4 ms/フレーム、巻き戻し用スナップショット・描画を含めたヘッドレス実行で約 5 ms/フレームです。
- WSLg のウィンドウでは、音声生成・スナップショット・描画・画面の更新を含めて 1 tick 約 7 ms で、`spritecans` と `official_only` が 60.1 fps で動きます（60fps の 1 フレーム 16.7 ms に収まります）。

## 既知の制限（C++ 版と共通）

C++ 版の挙動をそのまま移植しているため、次の点も同じです。

- 未定義命令の一部（`XXX`）は何もしません。DMC の DMA による CPU 停止は省略しています。
- バスはオープンバスを再現しません（未接続のアドレスは 0 を返します）。

## ライセンス

[MIT License](LICENSE) です。移植元の nes-from-scratch-code（MIT License、Copyright (c) 2026 zerobit-lab）の著作権表示を引き継いでいます。
