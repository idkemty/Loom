# main.tabbar: запись Swift для работы на Windows

Swift записан на Mac (Apple M4 Pro) на коммите Loom `b6b8de283`, страница из telegram-macos `f91cf0e7`.

## Что внутри
- `corpus/`: страница (`bundles/0`), события и ответы хоста (`projection/0`: `steps.gz`, `hosts`), строки, профиль и исходники страниц ChatListUI. `results.jsonl` указан относительно `corpus/`.
- `swift-record.tsv.gz`: ожидаемый поток шагов от Swift (`loom-runtime-record record`).
- `swift-pixels-1x.gz`: все 143 кадра Swift на 1x (формат LPX1 из `rust/runtime-proof/PIXELS.md`).
- `swift-1x/`: кадры Swift 13-17 в PNG. Это первые пять отличающихся шагов, картинка в них одна и та же.
- `pictures/`: мои образцы картинок (аватар, значки меню). Это цветные градиенты, не настоящие картинки приложения. В PR их не класть.
- `locale.cmd`, `locale.py`, `locale.json`: записанные ответы Swift на запросы чисел и символов (для Mac и Linux `locale.sh`). Без них Rust останавливается на шаге 23.
- `compare.py`: считает отличающиеся пиксели.

## Повтор значений, раскладки и списка рисования
Из корня Loom, `F` это путь к этой папке (Git Bash):

    cargo build --offline --release --manifest-path rust/Cargo.toml -p loom-runtime --example proof-session
    export TZ=UTC LC_ALL=C LOOM_PROOF_STRINGS="$F/corpus/projection/strings"
    export LOOM_PROOF_LOCALE_HOST="$(cygpath -w "$F/locale.cmd")"
    gzip -dc "$F/corpus/projection/0/steps.gz" | rust/target/release/examples/proof-session "$F/corpus/bundles/0" project "$F/corpus/projection/0/hosts"

На `b6b8de283` ответ `143 143 143 143 143`, все шаги уже равны: этот повтор подложку вкладки не видит, он нужен, чтобы правка ничего не сломала.

## Картинки

    python -B rust/runtime-proof/native/build.py "$F/native"
    export LOOM_PROOF_PICTURE_CATALOG="$F/pictures" LOOM_PROOF_SLOT_AUDIT=1 LOOM_CAPTURE_RETAIN_RESOURCES=1
    export LOOM_PROOF_SLOT_ROOT=ПУТЬ_К_TELEGRAM_MACOS/Resources/tgs
    gzip -dc "$F/corpus/projection/0/steps.gz" | "$F/native/target/release/loom-proof-pixels" "$F/corpus/bundles/0" "$F/corpus/projection/0/hosts" 1 > "$F/rust.lpx"
    python "$F/compare.py" "$F/swift-pixels-1x.gz" "$F/rust.lpx"

Проверено на Mac с этой папкой: до правки 76 отличающихся шагов, 501 293 px на 1x (на 2x 1 993 782 px).

На Windows буквы и стекло рисует другой рендер, поэтому полного равенства с кадрами Mac там не будет. Смотреть нужно на подложку: шаги 13-20 `x 4..399, y 4..43`, шаги 23-32 `x 200..375, y 290..329`, шаги 35-45 `x 24..199, y 290..329`. Цвет в Swift на шаге 13: 186 вместо 191. Окончательную проверку на 1x и 2x делает Mac.

## Где причина
- Swift: `Sources/LoomUI/Renderer/TabGroup.swift` (`drawMarker`, `drawPill`), `TabLens.swift` (`drawTabs`), `Sources/LoomCore/TabGroupSession.swift`, `TabGroupPill.swift`, `TabGroupElements.swift`.
- Rust: правила уже есть в `rust/runtime/src/controls/tab_session.rs`, `tab_elements.rs`, `tabs.rs`, но рисование их не вызывает. Стекло вкладок: `rust/glass/src/tab_lens.rs`, `tabs.rs`, `tab_ink.rs`.

`locale.cmd` на Windows я не запускал, на Mac проверен такой же `locale.sh`.
