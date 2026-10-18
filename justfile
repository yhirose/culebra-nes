# culebra-nes のタスクランナー（https://just.systems）

# レシピ一覧
default:
    @just --list

# main.cul を AOT コンパイルして build/nes を作る
build:
    mkdir -p build
    culebra build main.cul -o build/nes
