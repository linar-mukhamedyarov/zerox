# 05. Реестр задач

**Статусы задач здесь не ведутся** (файл общий, чтобы не создавать конфликтов). Живой статус —
в `docs/status/PC1.md`, `PC2.md`, `PC3.md`: каждый ПК отмечает у себя `TODO / В работе /
Готово (SHA) / BLOCKED`. Изменения в сам реестр (новые ID, смена владельца) вносит только PC1
(через `DECISIONS.md`).

Обозначения: **P0** — обязательно для MVP, **P1** — входит в план (FR-15…FR-17), **P2** —
только после M4 и при отсутствии открытых P0/P1. «Дни» — целевые дни из `01-PLAN.md`.

---

## 1. Задачи PC1 (ядро, сеть, NativeLight, интеграция)

| ID | Пр. | Дни | Зависит от | Артефакт и критерии приёмки |
| --- | --- | --- | --- | --- |
| **BOOT-01** | P0 | 1 | — | Cargo workspace из 8 крейтов (`browser-core`, `browser-net`, `browser-render`, `engine-native`, `engine-fallback`, `engine-wasm`, `ui-tree`, `app`), `rust-toolchain.toml`, `Cargo.lock`, заглушки с `#![forbid(unsafe_code)]`; `cargo check --workspace`, `cargo fmt --all --check`, `clippy -D warnings` зелёные; структура `tests/fixtures/` |
| **DEP-01** | P0 | 1–2 | BOOT-01 | Согласованный набор версий в `[workspace.dependencies]` (по итогам DEP-02/03/04), записи D-02x в `DECISIONS.md`; `Cargo.lock` закоммичен; PC2 и PC3 подтвердили сборку на своих ПК |
| **DEP-03** | P0 | 1 | BOOT-01 (совместно с PC2) | Спайк `blitz` (таймбокс 1 день): минимальный пример HTML→DOM→layout (→кадр при возможности); версии `blitz-*`, `wgpu`, `vello`, `taffy`, `parley`; вердикт «штатный рендерер / план Б» в статусе и `DECISIONS.md` |
| **CORE-01** | P0 | 1 | BOOT-01 | `Config` + `Config::default()` == `config.example.toml` (тест), загрузка/поиск/относительные пути, ошибки TOML; типы из `03-CONTRACTS.md` §2; тесты конфига |
| **CORE-02** | P0 | 1–2 | CORE-01 | Контракт v0.1.0 заморожен: сигнатуры в коде, `CONTRACT_VERSION = "0.1.0"`, ACK PC2 и PC3 в статусах, `Acked-by` в коммите, хендофф о заморозке |
| **CORE-03** | P0 | 2 | CORE-02 | `UrlRouter::decide`, `resolve_wasm_path`, `is_spa_stub`; ≥15 тестов (схемы, Redirect/Reject, домены/поддомены, pin, wasm://, SPA-сигналы, порог) |
| **CORE-04** | P0 | 2, 4–6 | CORE-02 | `TabManager` + `TabEffect`: вкладки (≤20), закрытие/активация, навигация, reload, back/forward (замена engine_kind при toggle/escalate), pin, обработка `TabAction`, `on_fetch_finished`, `on_engine_error`, история; unit-тесты инвариантов из `03-CONTRACTS.md` §2.3 |
| **CORE-05** | P0 | 6–7 | CORE-04 | Политика выгрузки Fallback (idle timeout, LRU, max live) в чистом виде + подключение к `tick(now)`; тесты: лимит 2, активная не выгружается, 179/180 с, timeout=0, max_live=0→1, resume |
| **NET-01** | P0 | 2–3 | CORE-02, BOOT-01 | `NetService::start`, `NetHandle::{fetch,cancel,shutdown}`, `NetEvent`; rustls, HTTP/1.1+2, ручные редиректы ≤ лимита, https→http запрещён, таймауты, потоковый лимит тела, MIME-проверка, `file://` документ, отмена; тесты на локальном HTTP-сервере (успех, 404, редирект, >лимит редиректов, >лимит тела, таймаут, блоклист, отмена, downgrade) |
| **NET-02** | P0 | 5–6 | NET-01 | Загрузка и проверка `blocklist.txt` (suffix-match, комментарии, отсутствие файла → warning), проверка до запроса и на редиректах, счётчик `blocked_requests`; тесты; актуальный `assets/blocklist.txt` |
| **NET-03** | P0 | 4 | NET-01 | `FetchKind::Stylesheet/Image/Other` (лимит `max_resource_bytes`, без строгого MIME); локальный `file://` HTML для фикстур; тесты |
| **NAT-01** | P0 | 1, 3 | DEP-03, CORE-02 | Интеграция выбранного blitz-стека в `engine-native`: HTML-строка → DOM/стили/layout → рендер через `browser_render::ContentLayer` (согласовано с PC2, REN-03) |
| **NAT-02** | P0 | 3–4 | NAT-01, REN-03, CORE-02 | `NativeEngine` реализует `TabEngine`+`ContentLayer`: `load`→`Fetch(Document)`, `on_fetch_result`→парсинг/layout/первый кадр (метрики), `on_resize`, `on_scroll` (кламп), `on_click` (ссылки, относительные URL → `Navigate`), `suspend`; тесты на фикстурах; фикстура видна в окне `app` |
| **NAT-03** | P0 | 4 | NAT-02 | Лимиты глубины/узлов DOM, битый HTML не паникует; маппинг `NetError` → состояние ошибки; `UnsupportedContent`; тесты `broken.html`, `deep_nesting.html`, `UnsupportedContentType` |
| **NAT-04** | P0 | 4–5 | NAT-02, CORE-03 | Вычисление `SpaSignals` из DOM, вызов `is_spa_stub`, возврат `EscalateToFallback { url, reason }` (после первого кадра); тесты `spa_shell.html`, `spa_noscript.html`, `text_short_no_spa.html` |
| **NAT-05** | P0* | 5 | NAT-02, NET-03 | Внешние CSS и PNG/JPEG/WebP через `TabAction::Fetch` (≤32 подресурса на документ), относительные URL, ошибка ресурса не эскалирует; если API blitz не позволяет — зафиксировать ограничение в `DECISIONS.md` (минимум: `<style>`/inline работают). *Best-effort в объёме рендерера |
| **NAT-06** | P1 | 9 | NAT-02, NAT-04 | Профилирование release: `parse_and_layout_ms` и `first_frame_ms` на 3–5 страницах; устранены явные горячие точки; метрики не включают сеть |
| **INFRA-01** | P0 | 1, далее | BOOT-01 | `scripts/check.ps1` и `check.sh` актуальны (fmt, clippy, test/check) и используются всеми ПК; опционально (P2) CI-workflow на GitHub Actions (windows-latest) |
| **INFRA-02** | P0 | 13–14 | все P0 | Итоговый `README.md` (сборка, системные зависимости, запуск, режимы, тесты, структура), проверка сборки с нуля на чистой копии; тег `v0.1.0-mvp`; финализация `CHECKPOINTS.md`, Phase 2 backlog в `DECISIONS.md` |
| **FIX-01** | P0 | 9–12 | QA-03/04 | Все P0/P1-баги, назначенные на PC1, исправлены и перепроверены PC3 (SHA фикса в статусе) |

## 2. Задачи PC2 (оболочка, рендер, Fallback)

| ID | Пр. | Дни | Зависит от | Артефакт и критерии приёмки |
| --- | --- | --- | --- | --- |
| **DEP-02** | P0 | 1 | BOOT-01 | Спайк `tao`+`wgpu`+`wry` (таймбокс ≤0.5 дня): окно с wgpu-кадром + WebView (embedded или separate); версии и вердикт по режиму Fallback в статусе/`DECISIONS.md` |
| **REN-01** | P0 | 1–2 | DEP-02 | `browser-render`: wgpu surface/device/queue, resize/scale, обработка Lost/Outdated; выбранная техника оболочки (свой painter/egui — ADR); `Renderer::{new,resize,render}`, примитивы (прямоугольник, текст с кириллицей), `FrameInput`, `content_viewport` |
| **REN-02** | P0 | 2–3 | REN-01 | Отрисовка оболочки: вкладки (≤20, активная, крестик, «+»), кнопки Back/Forward/Reload/ToggleMode (disabled-состояния), адресная строка, баннер, статусная строка; `ChromeHit::hit_test` и rects; скриншот/лог в статусе |
| **REN-03** | P0 | 3 | REN-01, NAT-01 | `ContentLayer`/`ContentCtx` + композитинг NativeLight-контента в регион контента; шов S3 согласован с PC1; фикстура видна в окне |
| **REN-04** | P0 | 5–6 | UI-02, REN-01 | `WasmUiPainter`: отрисовка `LaidOutTree` (контейнеры/текст/кнопки/цвета/шрифты, кириллица), клиппинг по viewport, учёт `scroll_y` |
| **REN-05** | P0 | 6–7 | REN-01 | Экраны: сетевая/парсерная ошибка (причина + «Повторить» + «Открыть в Fallback»), неподдерживаемый MIME, Wasm Crashed («Компонент остановлен» + «Перезапустить»), ошибка GPU; hit-зоны кнопок |
| **REN-06** | P0 | 8 | REN-01, APP-06 | Оверлей телеметрии (компактный, все поля FR-13, переключение F12), не перекрывает кнопки оболочки |
| **APP-01** | P0 | 1–2 | BOOT-01, REN-01, CORE-01 | `app`: CLI (`--config`, `--url`, `--version`, `--help`; `--benchmark` — P2), tracing, загрузка конфига, окно `tao` 1280×800, `EventLoopProxy<UserEvent>`, цикл событий, тик 1 с, перерисовка |
| **APP-02** | P0 | 2–4 | APP-01, REN-02, CORE-04 | Управление оболочкой: фокус адресной строки, ввод текста (кириллица), Enter/Esc, клики по вкладкам/кнопкам/баннеру, горячие клавиши (Ctrl+L/T/W, F12, Alt+Left/Right, PageUp/Down/Home/End/Space/стрелки), состояния кнопок по истории; 21-я вкладка → отказ с сообщением |
| **APP-03** | P0 | 4 | APP-01, CORE-04, NET-01 | `EngineSlot`, создание/уничтожение движков по эффектам, `Fetch`→`NetHandle`, приём `NetEvent` и сверка `tab_id`+`generation`+`request_id`, отмена запросов при уходе/закрытии, единый `apply_action` для всех `TabAction` |
| **APP-04** | P0 | 4–5 | APP-03, NAT-02, REN-03 | NativeLight E2E: навигация из адресной строки/ссылок, скролл/клики/клавиши с корректными логическими координатами, resize, back/forward, метрики в `TabMetrics`; M2 достигнута |
| **FB-01** | P0 | 5 | DEP-02, CORE-02 | `engine-fallback`: `FallbackEngine` без WebView при создании; ленивое создание в первом `load`; embedded/separate/auto; `suspend()`/`Drop` уничтожают WebView и окно; `current_url`; замер RSS до/пик/после drop в статусе |
| **FB-02** | P0 | 6 | FB-01, APP-03 | Ручной toggle Light↔Full (перезагрузка URL в другом движке, индикация режима, неактивен для WasmApp); авто-эскалация при `auto_escalate_spa=true`; баннер при `false` («Открыть в полном режиме»/«Скрыть»); pin NativeLight подавляет эскалацию; Fallback не создаётся при старте |
| **APP-05** | P0 | 7 | FB-02, CORE-05 | Выгрузка Fallback: закрытие → немедленный Drop; простой → `Suspend` + перезагрузка при возврате; превышение `max_live_fallback_instances` → LRU-выгрузка неактивной; активная не выгружается; счётчик live в телеметрии; замер RSS |
| **APP-06** | P0 | 8 | APP-04, APP-05 | Телеметрия: сбор всех полей FR-13 для активной вкладки; RSS процесса + потомков (WebView2) через `sysinfo` не чаще 1/с; обновление ≤1 раза в секунду; F12 |
| **APP-07** | P0 | 8 | REN-05, APP-03 | Потоки ошибок: сеть → экран + «Повторить»/«Открыть в Fallback»; MIME → «Открыть в Fallback»/«Отмена»; Wasm Crashed → «Перезапустить» (без закрытия вкладки); ошибка GPU → сообщение; закрытие вкладки во время загрузки безопасно |
| **APP-08** | P0 | 7 | WASM-05, REN-04, APP-03 | WasmApp в `app`: `wasm://demo-app`/`file://…wasm`, `poll()`→`Redraw`, painter, клики/скролл/клавиши/resize, Crashed + рестарт; 10 кликов обновляют сцену; `stress-loop`/`stress-trap` не роняют приложение |
| **APP-09** | P2 | 13 (резерв) | QA-02, APP-06 | CLI `--benchmark <file>`: последовательное открытие URL из `docs/benchmark_urls.txt`, запись метрик в CSV/JSON в `docs/reports/raw/` (или `--out`); только после M4–M6 и при отсутствии открытых P0/P1 |
| **FIX-02** | P0 | 9–12 | QA-03/04 | Все P0/P1-баги, назначенные на PC2, исправлены и перепроверены PC3 |
| **DOC-02** | P1 | 12–13 | APP-05 | Платформенный раздел для `README.md` (системные зависимости WebView2/WebKitGTK, особенности embedded/separate, известные ограничения) — хендофф PC1 |

## 3. Задачи PC3 (Wasm/UI-tree, демо, QA/ПМИ)

| ID | Пр. | Дни | Зависит от | Артефакт и критерии приёмки |
| --- | --- | --- | --- | --- |
| **DEP-04** | P0 | 1 | BOOT-01 | Спайк: `rustup target add wasm32-wasip2`; минимальный компонент по `wit/browser-ui.wit` собирается; хост `wasmtime` вызывает `render()`, получает `UiTree`; проверены `StoreLimits` + `fuel` + epoch; список WASI-импортов гостя; версии в статусе/`DECISIONS.md` |
| **UI-01** | P0 | 1–2 | CORE-02 | `crates/ui-tree`: типы (§7), `validate` со всеми проверками §5.3 (итеративный обход), `UiTreeError`; тесты на каждое нарушение, 10 000/10 001 узлов, цикл, «ромб», label, стили, недостижимые узлы; ACK PC2 |
| **UI-02** | P0 | 2–3 | UI-01 | `layout(tree, vw, vh) -> LaidOutTree` (taffy + измерение текста, root на всю ширину), `hit_test(x, y_content)`, `node(id)`; тесты-снапшоты (колонка/строка/padding/gap/перенос/клик мимо); пример для PC2 |
| **WASM-01** | P0 | 2–4 | DEP-04, UI-01 | `engine-wasm`: `WasmEngine::new`, загрузка/компиляция компонента в воркере, `Store` с `StoreLimits` (память), линкер только с разрешёнными импортами, инстанцирование, первый `render()`, конвертация в `UiTree`; lifecycle Loading→Active/Crashed; `cargo test -p engine-wasm` без GPU |
| **WASM-02** | P0 | 3–5 | WASM-01, DEMO-02 | Песочница: `fuel_per_call`, epoch deadline + тикер (`call_timeout_ms`), лимит памяти; классификация ошибок → `WasmTrap`; воркер гарантированно умирает/освобождается; тесты на `stress-loop/trap/cycle/huge/label/memory` |
| **WASM-03** | P0 | 2 | CORE-03 | Резолвер `wasm://` + тесты (`demo-app`, `../evil`, `a/b`, `UPPER`, `file://` пути, Windows/Unix); согласован с PC1 (`UrlRouter::resolve_wasm_path`) |
| **WASM-04** | P0 | 3–5 | WASM-01, UI-02 | Событийный цикл: `on_click`→`hit_test` (с `scroll_y`)→`Click(id)` только для кнопок→`on-event`→при `true` `render()`; `poll()` отдаёт `Redraw`/ошибку; `on_scroll`/`on_key`/`on_resize`; `laid_out_tree()`, `scroll_y()`, `restart()`; метрика `wasm_last_call_ms`; тесты click→true→render, click→false, очередь кликов |
| **WASM-05** | P0 | 5–7 | WASM-04, UI-02 | Поддержка интеграции `APP-08`/`REN-04`: API-пример для PC2, ответы на вопросы, отладка `wasm://demo-app` в `app` (10 кликов, скролл, Crashed+restart); замер отклика клика (10 значений) в статусе |
| **DEMO-01** | P1 | 1–4, 5 | DEP-04, UI-01 | `examples/demo-wasm-app` (отдельный workspace, `wasm32-wasip2`, `wit-bindgen`): интерактивный трекер заметок/счётчик с фильтрами на всех видах узлов, без ФС/сети/env; `assets/wasm/demo-app.wasm`; `scripts/build-wasm.ps1/.sh`; `examples/demo-wasm-app/README.md` со списком импортов и размером; логика покрыта тестами (где возможно) |
| **DEMO-02** | P0 | 3–4 | DEP-04 | `examples/wasm-stress`: `assets/wasm/stress-{loop,trap,cycle,huge,label,memory}.wasm` (опц. `dangling`, `dup-id`), скрипт сборки; каждый файл собирается и воспроизводит ожидаемую ошибку |
| **QA-01** | P0 | 5–7 | APP-01, APP-06 | `scripts/bench/cold-start.ps1` (5 запусков, медиана), `rss.ps1` (дерево процессов), помощник сценария ТЗ §6.2; работают на release-сборке; результаты воспроизводимы |
| **QA-02** | P0 | 1, 6 | — | `docs/benchmark_urls.txt` финализирован: 18–20 URL по категориям ТЗ §6.1, формат `категория<TAB>ожидаемый_режим<TAB>URL`, мёртвые замены помечены и обоснованы |
| **QA-06** | P0 | 7–8 | M4 | Чек-лист безопасности/устойчивости (`workstreams/PC3.md` День 7): `unsafe`, дерево зависимостей, лимиты, блоклист/сеть, битый HTML, конфиг, 20 вкладок, закрытие при загрузке; таблица «проверка/ожидание/факт/баг-ID» в статусе |
| **QA-03** | P0 | 9–10 | M5 (или текущий main) | Пробный прогон сценария ТЗ §6.2 на release-сборке (SHA зафиксирован); все баги в `docs/status/PC3.md` с `BUG-NNN`, приоритетом, шагами, ожиданием/фактом, ответственным; каркас `docs/reports/test-report.md` |
| **QA-04** | P0 | 11–12 | QA-03, FIX-01/02 | Полный прогон ПМИ: холодный старт ×5, RSS (база/10 вкладок/SPA/после закрытия Fallback/Chromium), читаемость по каждому URL, тайминги, WasmApp 10 кликов + стресс, стабильность; `docs/reports/test-report.md` заполнен по шаблону с решением Go/Pivot/No-Go и Phase 2 backlog |
| **QA-05** | P0 | 12–14 | QA-04 | Перепроверка исправлений (P0 — все, P1 — по возможности), повторный прогон затронутых замеров с новым SHA, финальный отчёт, сценарий демо, проверка воспроизводимости сборки по `README.md` |
| **FIX-03** | P0 | 11–12 | QA-04 | Регрессионная перепроверка фиксов PC1/PC2, обновление статусов багов (`VERIFIED`/`REOPENED`) |

---

## 4. P2-резерв (не брать до M4 и зелёных P0/P1)

| ID | Пр. | Владелец | FR | Критерий |
| --- | --- | --- | --- | --- |
| **APP-09** | P2 | PC2 | FR-20 | `--benchmark <file>`: прогон списка URL, CSV/JSON метрик |
| **P2-CACHE** | P2 | PC1 | FR-19 | LRU-кеш CSS/изображений в памяти с лимитом `session_asset_cache_mb` (64–128 МБ), тесты вытеснения |
| **P2-SELECT** | P2 | PC2 (+PC1) | FR-18 | Выделение/копирование текста в NativeLight и поиск по странице (Ctrl+F) — минимально: копирование текущей страницы/выделенного фрагмента, поиск с подсветкой или переходом |

---

## 5. Трассировка требований ТЗ → задачи

| Требование ТЗ | Задачи |
| --- | --- |
| FR-01 Оболочка | APP-01, APP-02, REN-02, REN-05 |
| FR-02 Вкладки (≤20, освобождение) | CORE-04, APP-02, APP-05, FB-01 |
| FR-03 Роутер, ручной режим | CORE-03, CORE-04, FB-02, APP-03 |
| FR-04 NativeLight рендер | NAT-01, NAT-02, NAT-03, NAT-05, REN-03, APP-04 |
| FR-05 Скролл, клики по ссылкам | NAT-02, APP-02, APP-04 |
| FR-06 SPA-эскалация | CORE-03, NAT-04, FB-02 |
| FR-07 Ленивый Fallback | FB-01 (проверка: APP-05, QA-06) |
| FR-08 Уничтожение/выгрузка Fallback | FB-01, CORE-05, APP-05 |
| FR-09 WasmApp рендер | UI-01, UI-02, WASM-01, REN-04, APP-08 |
| FR-10 WasmApp клики/события | WASM-04, APP-08, WASM-05 |
| FR-11 Сеть | NET-01, NET-03, APP-03 |
| FR-12 Фильтрация | NET-02, APP-03, APP-06 |
| FR-13 Телеметрия | APP-06, REN-06, NAT-02, WASM-04 |
| FR-14 История (P1) | CORE-04, APP-02, APP-04 |
| FR-15 Ошибки Wasm (P1) | WASM-02, WASM-04, REN-05, APP-07, APP-08 |
| FR-16 Демо-приложение (P1) | DEMO-01 |
| FR-17 Конфиг (P1) | CORE-01, APP-01 |
| FR-18…FR-20 (P2) | P2-SELECT, P2-CACHE, APP-09 |
| §3 НФТ (производительность, память, безопасность, устойчивость) | QA-01, QA-03, QA-04, QA-06, NAT-06, DEP-04, WASM-02 |
| §5 Обработка ошибок | NAT-03, APP-07, REN-05, CORE-05, FB-01, WASM-02 |
| §6 ПМИ и Go/No-Go | QA-01…QA-05, `test_report_template.md` |
| §9 Артефакты сдачи | INFRA-02, DEMO-01, DEMO-02, QA-04/05, NET-02, CORE-02 |
