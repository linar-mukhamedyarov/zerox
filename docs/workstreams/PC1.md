# PC1 — Ядро, сеть, NativeLight, интеграция

**Ты:** агент PC1 (Интегратор). **Твой статус:** `docs/status/PC1.md`. **Твой план — этот файл.**
Читай `AGENTS.md` §1 перед каждой сессией. Задачи и критерии приёмки — в `docs/05-TASKS.md`.

**Зона владения:** `crates/browser-core`, `crates/browser-net`, `crates/engine-native`,
`assets/blocklist.txt`, `tests/fixtures/{html,css,images}`, корневые `Cargo.toml`, `Cargo.lock`,
`rust-toolchain.toml`, `scripts/check.*`, `docs/DECISIONS.md`, `docs/CHECKPOINTS.md`,
итоговый `README.md`.

**Не трогаешь:** `crates/browser-render`, `crates/engine-fallback`, `crates/app`,
`crates/engine-wasm`, `crates/ui-tree`, `wit/`, `examples/` — только хендоффы владельцам.

---

## 0. Что ты должен понимать про продукт (кратко)

- `browser-core` — «мозг без рук»: типы, конфиг, роутер, `TabManager` (чистый автомат,
  возвращает `Vec<TabEffect>`). Его тесты идут без окна/сети.
- `browser-net` — единственный, кто ходит в сеть; общается с `app` через `NetEvent`.
- `engine-native` — адаптер `blitz`: получает HTML от хоста (`on_fetch_result`), строит
  DOM/стили/layout, отдаёт кадр через `browser_render::ContentLayer` (реализуешь трейт PC2),
  обрабатывает скролл/клики/ссылки, считает SPA-сигналы.
- Ты — интегратор: следишь, чтобы `main` был зелёным, фиксируешь решения в `DECISIONS.md`,
  отмечаешь вехи в `CHECKPOINTS.md`, помогаешь PC2/PC3 на швах.

---

## День 1 — `BOOT-01`, `DEP-01`, `DEP-03`, `CORE-01`, черновик `CORE-02`

### 1. `BOOT-01` — Cargo workspace (P0, ветка `pc1/BOOT-01-workspace`)

1. Проверь `rustc --version`/`cargo --version`; создай `rust-toolchain.toml`:
   ```toml
   [toolchain]
   channel = "<единый stable для всех ПК>"
   components = ["rustfmt", "clippy"]
   ```
   Версию согласуй с PC2/PC3 (запиши в статус/хендофф); все ПК должны обновиться до неё.
2. Корневой `Cargo.toml`:
   ```toml
   [workspace]
   resolver = "3"            # или "2" для edition 2021
   members = [
     "crates/browser-core", "crates/browser-net", "crates/browser-render",
     "crates/engine-native", "crates/engine-fallback", "crates/engine-wasm",
     "crates/ui-tree", "crates/app",
   ]
   exclude = ["examples/demo-wasm-app", "examples/wasm-stress"]

   [workspace.package]
   version = "0.1.0"
   edition = "2024"          # если toolchain/зависимости не позволяют — "2021"
   license = "MIT OR Apache-2.0"   # или "proprietary", согласуй с владельцем
   rust-version = "<MSRV>"

   [workspace.dependencies]
   # сюда — все общие версии (serde, toml, thiserror, tracing, url, tokio, reqwest,
   # wgpu, tao, wry, blitz-*, wasmtime, wit-bindgen, taffy, parley, sysinfo, ...)

   [workspace.lints.rust]
   unsafe_code = "forbid"    # при необходимости ослабить точечно в app/render/fallback

   [workspace.lints.clippy]
   all = "warn"
   ```
   В каждом крейте — `Cargo.toml` с `[lints] workspace = true`, `src/lib.rs` (или `main.rs`
   для `app`) с минимальной заглушкой и `#![forbid(unsafe_code)]` (где положено).
   `app`: `[[bin]] name = "hybrid-browser"`.
3. Убедись: `cargo check --workspace`, `cargo fmt --all --check`, `cargo clippy --workspace
   --all-targets -- -D warnings` проходят на заглушках. Закоммить `Cargo.lock`.
4. Добавь `tests/fixtures/` скелет каталогов (файлы появятся в День 3–4).

### 2. `DEP-01` (координация) и `DEP-03` — спайк blitz (таймбокс 1 день)

- Изучи актуальный репозиторий/релизы `blitz` (crates.io/docs.rs/GitHub): какие крейты
  (`blitz-dom`, `blitz-html`, `blitz-net`?, рендерер), какие версии `wgpu`/`vello`/`taffy`/
  `parley`/`stylo` они тянут. **Стартуй от Cargo.lock/примеров самого blitz**, не подбирай
  вслепую.
- Цель спайка: минимальный пример (можно `examples/`-бинарь или тест в `engine-native`),
  который из HTML-строки строит документ и делает layout; в идеале — отрисовывает кадр
  (offscreen-текстура или в окне). Зафиксируй: точные версии, способ рендера, ограничения,
  объём кода для `ContentLayer`.
- Результат в `docs/DECISIONS.md` (D-020…): выбранные версии `blitz-*` и совместимых
  `wgpu`/`vello`/`taffy`/`parley`, вывод «идём через штатный рендерер blitz» или «план Б».
- Если за день рабочей связки нет — **не досиживай**: зафиксируй проблему, согласуй с PC2
  (у него `DEP-02` по `tao`+`wgpu`+`wry`) и активируй план Б (`docs/08-RISKS.md`, риск R2).

### 3. `CORE-01` — типы, `Config`, defaults (P0)

- Создай модули `browser-core`: `types.rs`/`lib.rs`, `config.rs`, `routing.rs`, `heuristic.rs`,
  `tab.rs`/`manager.rs`, `error.rs` — по `03-CONTRACTS.md` §2.
- `Config`: serde-структуры по §6, `#[serde(default)]`, значения по умолчанию = `config.example.toml`.
- Функция загрузки конфига (`Config::load(path)`, `Config::discover(cli_path, exe_dir, cwd)`)
  и разрешение относительных путей (`ResolvedPaths`) — по §6.
- Тесты: парсинг `config.example.toml` == `Config::default()`; отсутствие файла → defaults;
  битый TOML → ошибка/предупреждение; неизвестные поля игнорируются; частичный конфиг
  заполняется defaults.

### 4. Черновик `CORE-02` — контракт v0.1

- Перенеси в код сигнатуры из `03-CONTRACTS.md` §2 (типы, `TabEngine`, `NetError`,
  `FetchedResource`, `TabMetrics`, `TabAction`, `RouteDecision`, `TabLifecycle`).
- В `browser-core/src/lib.rs`: `pub const CONTRACT_VERSION: &str = "0.1.0-draft";`.
- В конце дня отправь PC2 и PC3 хендофф `001-from-PC1-to-PC2-PC3-contract-v0.1.md` с
  перечнем сигнатур и просьбой подтвердить/оспорить до конца Дня 2.

**Итог Дня 1 (вклад в M0):** `BOOT-01` в `main`; спайк `DEP-03` с вердиктом; `CORE-01` с
тестами; черновик `CORE-02` у PC2/PC3.

---

## День 2 — `CORE-02` (заморозка), `CORE-03`, старт `CORE-04` и `NET-01`

### `CORE-02` — заморозка контракта v0.1.0 (P0, ветка `pc1/CORE-02-contract-freeze`)
- Учти замечания PC2/PC3, финализируй сигнатуры, подними `CONTRACT_VERSION = "0.1.0"`.
- Добейся ACK от PC2 и PC3 (записи в их статусах + ответы в хендоффе). В коммит:
  ```
  feat(core): freeze browser-core contract v0.1.0 [CORE-02]

  Acked-by: PC2
  Acked-by: PC3
  ```
- После слияния — хендофф `002-from-PC1-to-PC2-PC3-contract-frozen.md`: «контракт заморожен,
  дальнейшие изменения — только через процесс §1 `03-CONTRACTS.md`».
- Дальше все правки публичного API `browser-core` — через ACK.

### `CORE-03` — `UrlRouter` + `is_spa_stub` (P0)
- Реализуй `UrlRouter::decide` по `02-ARCHITECTURE.md` §5 и `03-CONTRACTS.md` §2.2.
  Используй крейт `url` для разбора; аккуратно с «голым хостом» (`example.com`,
  `localhost:8080/x`): эвристика — нет схемы и первая метка похожа на хост.
- `resolve_wasm_path` (см. §2.2) — с защитой от `..`, абсолютных путей, недопустимых имён.
- `is_spa_stub` — точное правило из `02-ARCHITECTURE.md` §5.1.
- Таблица тестов (минимум 15): `wasm://demo-app`, `wasm://Bad/Name` (Reject), `file:///x/app.wasm`,
  `file:///x/article.html`, `https://youtube.com/watch?v=1`, `https://www.youtube.com/`,
  `https://notyoutube.com/`, `http://example.com` → Redirect https, `example.com` → Redirect,
  `localhost:3000/x` → Redirect, `javascript:alert(1)` → Reject, `ftp://…` → Reject, пустая
  строка → Reject, pin вкладки перекрывает списки, `native_pin_domains` перекрывает
  `fallback_domains`, `wasm://` игнорирует pin; SPA-сигналы: пустой текст + скрипт → escalate,
  текст 500 символов + скрипт → нет, короткий текст без скриптов/маркеров → нет,
  `noscript_mentions_js` → escalate, `parse_incompatible` → escalate, порог `spa_min_text_chars`
  учитывается.

### Старт `CORE-04` — `TabManager` (P0)
- Скелет: `open_tab/close_tab/activate_tab/navigate/toggle_mode/go_back/go_forward/tick`,
  `Vec<TabEffect>` (см. `03-CONTRACTS.md` §2.3). Не обязательно закончить в День 2 — завершишь
  к Дню 5–6 (см. ниже).

### Старт `NET-01` — `browser-net` (P0)
- Подними `tokio` runtime в отдельном потоке, `NetHandle`, канал `NetEvent` через `sink`.
- Каркас `reqwest::Client` с `rustls` и HTTP/2; ручные редиректы, лимиты — см. День 3.

**Итог Дня 2 (вклад в M1):** контракт v0.1.0 заморожен с ACK; `CORE-03` в `main` с тестами.

---

## День 3 — `NET-01` (завершение) и `NAT-01`/`NAT-02` (шов с PC2)

### `NET-01` — завершить (P0)
- Реализуй всё из `03-CONTRACTS.md` §3:
  - потоковая загрузка тела через `response.chunk().await`/`bytes_stream()` с подсчётом
    байт и лимитом `max_html_bytes`/`max_resource_bytes` → `TooLarge { limit_bytes }`;
  - редиректы вручную (клиент с `redirect::Policy::none()`), до `max_redirects`, проверка
    схемы (https→http запрещён), блоклиста и лимита на каждом шаге; относительные `Location`
    разрешай через `url::Url::join`;
  - таймауты: `connect_timeout_secs` (в билдере клиента) и общий `request_timeout_secs`
    (обернуть весь запрос в `tokio::time::timeout`);
  - маппинг ошибок `reqwest` → `NetError` (`Dns/Connect/Tls/Timeout/HttpStatus/…`), без
    паник и без логов тел;
  - отмена: `HashMap<(TabId, RequestId), AbortHandle/CancellationToken>`; `cancel(tab_id,
    None)` отменяет все запросы вкладки; `cancel(tab_id, Some(id))` — один; после отмены
    допускается `NetEvent` с `Cancelled` или отсутствие события;
  - `FetchKind::Document` с `file://`: читать локальный файл, лимит, content-type по
    расширению (`.html/.htm/.xhtml` → `text/html`, `.txt` → `text/plain`), без сети;
  - MIME-проверка документа: `text/html`, `application/xhtml+xml`, `text/plain` — иначе
    `UnsupportedContentType`; отсутствие заголовка — попробовать определить по первым байтам
    (начинается с `<`/`<!doctype` → HTML), иначе ошибка.
- Тесты (локальный HTTP-сервер на `tokio::net::TcpListener`, без внешней сети):
  успешный HTML (200, content-type, тело, `timings.total_ms` > 0), 404 → `HttpStatus(404)`,
  редирект 302 на тот же хост (2 шага) → `final_url`, цепочка > `max_redirects` →
  `TooManyRedirects`, редирект `https→http` (можно проверить на уровне функции разбора
  редиректа, без реального TLS) → `HttpsDowngrade`, тело > лимита → `TooLarge` (сервер шлёт
  бесконечный/большой поток), зависший сервер → `Timeout` (уменьшить таймаут в тесте),
  блоклист → `Blocked`, отмена → `Cancelled`/нет события, `file://` фикстура → Ok.
- Пример использования для PC2 (doc-тест или `examples/net_smoke.rs`): как встроить
  `NetService::start` в `tao` через `EventLoopProxy`.
- Хендофф `003-from-PC1-to-PC2-net-api-ready.md` с примером.

### `NAT-01` + `NAT-02` — NativeLight на фикстурах (P0, шов S3)
- Ветка `pc1/NAT-01-native-blitz`. По результату `DEP-03`:
  - `NativeEngine::new(config/limits)` → `impl TabEngine`;
  - `load(url)` → `TabAction::Fetch(FetchRequest { request_id: 0, url, kind: Document })`,
    lifecycle `Loading`;
  - `on_fetch_result(0, Ok(resource))` → парсинг HTML (blitz), построение/обновление DOM,
    вычисление стилей/layout (на UI-потоке; замер `parse_and_layout_ms`), отдача
    `ContentLayer` (реализуй `browser_render::ContentLayer` для `NativeEngine` по §4
    контракта), `first_frame_ms` — время от получения HTML до готовности первого кадра;
    lifecycle `Active`;
  - `on_resize` → пересчитать layout под `Viewport` (логические px + scale);
  - `on_scroll(dx, dy)` → изменить `scroll_y` с клампом `[0, max(0, content_height - viewport_h)]`,
    `TabAction::Redraw`;
  - `on_click(x, y)` → hit-test по DOM-элементам: если под точкой ссылка `a[href]` —
    разрешить относительный URL относительно `final_url` (url::Url::join) и вернуть
    `TabAction::Navigate(abs_url)`; иначе `Stay`;
  - `suspend()` — освободить тяжёлые GPU-текстуры/кэши (DOM можно оставить или очистить —
    решить по результату замеров; для NativeLight вкладка не выгружается по таймеру).
- Согласуй с PC2 (REN-03) точный вид `ContentCtx`/порядок вызовов; зафиксируй в
  `03-CONTRACTS.md` §4 после ACK.
- Фикстуры `tests/fixtures/html/`: `article.html` + `article.css` (h1/h2, абзацы, ul/ol,
  ссылки относительные и абсолютные, таблица, `<pre><code>`, `<img src="…png">`, inline-стили),
  `broken.html` (незакрытые теги), `spa_shell.html` (`<div id="root"></div><script src="app.js">`),
  `spa_noscript.html` (`<noscript>Please enable JavaScript</noscript>`),
  `text_short_no_spa.html` (короткий текст без скриптов), `deep_nesting.html` (очень глубокая
  вложенность), `plain.txt`; маленькие `tests/fixtures/images/pixel.png` (и jpeg/webp, если
  рендерер поддерживает).
- Интеграционный тест без окна: `NativeEngine::load` → вручную скормить содержимое фикстуры
  в `on_fetch_result` → проверить lifecycle/метрики/наличие layout-узлов/результат `on_click`
  по известной ссылке.
- **Шов S3 считается закрытым, когда PC2 может вызвать `paint` и увидеть фикстуру в окне.**

---

## День 4 — `NAT-02` (финал), `NAT-03`, `NAT-04`, `NET-03`, `CORE-04` (продолжение)

### `NAT-03` — ошибки и лимиты HTML (P0)
- Лимиты парсинга: максимальная глубина DOM (например, 256) и число узлов (например, 50 000)
  — константы в `engine-native`; при превышении — не паниковать, выставить
  `oversized_dom_truncated`/`parse_incompatible` в `SpaSignals` (см. `NAT-04`).
- `on_fetch_result(_, Err(err))` → lifecycle `Active` (или `Crashed`? — решение: движок
  остаётся `Active` с состоянием ошибки, которое хост рисует по `TabEffect`/`UiErrorKind`;
  согласуй с PC2, зафиксируй в контракте) и возврат `Stay`; повтор — через `load(url)`.
- Битый HTML не должен паниковать/зависать; `broken.html`, `deep_nesting.html` — тесты.
- Неподдерживаемый MIME: `on_fetch_result(_, Err(NetError::UnsupportedContentType(ct)))`
  → `TabAction::UnsupportedContent { url, content_type: Some(ct) }`.

### `NAT-04` — SPA-сигналы и эскалация (P0)
- После парсинга DOM вычисли `SpaSignals` (см. `02-ARCHITECTURE.md` §5.1): видимый текст
  `body` (без `script/style/noscript/template`, схлопывание пробелов), число внешних
  скриптов, суммарные байты inline-скриптов, маркеры `#root/#app/#__next/#__nuxt/#svelte/
  [data-reactroot]`, `noscript` с упоминанием JS, флаги парсера.
- Вызови `is_spa_stub`; при `Some(reason)` верни `TabAction::EscalateToFallback { url,
  reason: format!("{reason:?}") }` вместо/после первого кадра (решение: **после** успешной
  отрисовки, чтобы при `auto_escalate_spa=false` пользователь видел страницу и баннер).
- Тесты на фикстурах `spa_shell.html`, `spa_noscript.html`, `text_short_no_spa.html`.

### `NET-03` — подресурсы и `file://` (P0/P1)
- `FetchKind::Stylesheet`/`Image`/`Other`: те же лимиты/редиректы, лимит `max_resource_bytes`;
  для CSS/картинок `content_type` не обязателен.
- `FetchKind::Document` `file://` — уже в `NET-01`; убедись, что `article.html` грузится
  локально без сети (включая относительный `article.css` при поддержке).
- Если `blitz` сам умеет грузить внешние CSS/картинки через свой `blitz-net` — **не
  используй** его сеть (иначе нет лимитов/блоклиста); подресурсы идут только через
  `browser-net` (`NAT-05`).

### `CORE-04` — `TabManager` (продолжение, P0)
- Полная реализация состояний/эффектов (§2.3 контракта): 20 вкладок, закрытие/активация,
  навигация, reload, back/forward (с заменой `engine_kind` при toggle/escalate), pin
  вкладки, обработка `TabAction` (`Navigate`, `Fetch`, `EscalateToFallback`,
  `UnsupportedContent`, `Batch`), `on_fetch_finished`, `on_engine_error`, `tick`.
- Политику выгрузки Fallback (idle timeout, LRU, max live) вынеси в `CORE-05` (День 6–7),
  но поля `last_active_at`/`live_fallback` заложи сейчас.
- Тесты: лимит вкладок; закрытие активной/последней; история (back/forward/обрезка forward);
  toggle заменяет запись; escalate при `auto_escalate_spa=true/false`; pin подавляет
  escalate; `wasm://` всегда WasmApp; `generation` растёт; закрытая вкладка не даёт эффектов.

---

## День 5 — `NAT-04`/`NAT-05` (финал), `NET-02`, `CORE-04` (финал)

### `NAT-05` — внешние CSS и изображения (best-effort, P0 в объёме, допускаемом рендерером)
- После парсинга документа: найди `<link rel="stylesheet" href>` и `<img src>` (в пределах
  разумного лимита, например 32 подресурса на документ), разреши относительные URL от
  `final_url`, верни `TabAction::Batch` из `Fetch` с уникальными `request_id` (1, 2, …).
- В `on_fetch_result(request_id != 0)`: CSS → применить к документу и пересчитать layout;
  изображение → декодировать (PNG/JPEG/WebP — если поддерживает blitz/выбранный декодер) и
  подставить в layout; ошибка подресурса — пропустить и продолжить (не эскалировать).
- Если API blitz не позволяет подменить источник ресурсов/применить CSS после загрузки —
  зафиксируй ограничение в статусе и `DECISIONS.md`; в этом случае минимум: `<style>` и
  inline-стили работают, внешний CSS/картинки — только если получится безопасно (без
  `blitz-net`). Не трать больше половины дня на обход API — это best-effort.
- Тест: `article.html` с `<style>`/инлайном; если внешние ресурсы поддержаны — с `article.css`
  и `pixel.png` через локальный сервер/`file://`.

### `NET-02` — блоклист (P0)
- Загрузка `assets/blocklist.txt` (формат в шапке файла): комментарии `#`, пустые строки,
  домены в нижнем регистре; храни в `HashSet<String>` + проверка по хосту и его родительским
  суффиксам (или эффективный реверс-по-меткам). `blocklist_path` отсутствует/не читается →
  фильтрация выключена, warning в лог (не падать).
- Проверка до запроса и на каждом редиректе; счётчик `blocked_requests`.
- Курируй `assets/blocklist.txt` (стартовый список уже в репозитории; можно дополнить
  известными трекерами, не ломая полезные сайты — не блокируй целые CDN/домены вроде
  `google.com`, `cloudflare.com`).
- Тесты: `doubleclick.net` и `ad.doubleclick.net` блокируются, `notdoubleclick.net` — нет;
  редирект на заблокированный домен → `Blocked`; счётчик; выключенный `adblock_enabled`.

### `CORE-04` — завершение и слияние
- Добить тесты, слить; хендофф PC2: «TabManager API стабилен, эффекты такие-то; пример
  обработки эффектов — в тесте `manager_effects_smoke`».

---

## День 6 — `CORE-04` (поддержка), `CORE-05` (старт), `NET-02` (финал)

- Заверши `NET-02` (если не вчера), помоги PC2 с эскалацией/пинами (ответы на вопросы в
  статусе/хендоффе, без правки его кода).
- Начни `CORE-05`: выдели в `browser-core` чистую политику выгрузки Fallback:
  - вход: список Fallback-вкладок `{id, active, last_active_at, lifecycle}`, `now`, конфиг;
  - выход: список `TabId` к `Suspend` + инвариант `live_fallback <= max_live_fallback_instances`;
  - правила: не выгружать активную вкладку; при превышении лимита — самый старый неактивный;
    idle timeout `fallback_idle_timeout_secs` (0 = отключён); выгруженная вкладка не
    участвует в подсчёте; при возврате на `Suspended` — `Load(url)`.
- Форма: чистая функция/структура без `Instant::now()` внутри (время передаётся) — чтобы
  тестировать детерминированно.

---

## День 7 — `CORE-05` (финал), ревью контрактов

- Заверши `CORE-05` и подключи к `TabManager::tick(now)`; тесты:
  - 3 Fallback-вкладки, лимит 2 → самая старая неактивная выгружается при создании третьей;
  - активная не выгружается даже при превышении;
  - простой 180 с → `Suspend`, 179 с → нет;
  - `fallback_idle_timeout_secs = 0` → нет выгрузки по времени;
  - `max_live_fallback_instances = 0` трактуется как 1;
  - `Suspended` + активация → эффект `Load(url)`/`CreateEngine`.
- Слияние; хендофф PC2 с описанием, как вызывать `tick` и применять эффекты.
- Ревью открытых контрактных запросов (ACK или замечания).

---

## День 8 — стабилизация, ADR, mid-point risk review

- Пройди по своему `docs/status/PC1.md` и `05-TASKS.md`: всё ли P0/P1 по твоим крейтам
  слито; закрой хвосты.
- Проверь `docs/DECISIONS.md`: все спайки/выборы версий/режим Fallback/план Б зафиксированы.
- **Mid-point risk review** (см. `01-PLAN.md` §6): собери у PC2/PC3 фактические цифры
  (читаемость, RSS, wasm-отклик), сверь с критериями Go/No-Go, запиши вывод в
  `docs/CHECKPOINTS.md` и `DECISIONS.md`. При провале гипотезы — инициируй план Б/сужение.
- Прогони `scripts/check` на своей машине; если у PC2/PC3 `main` красный — помоги локализовать.

---

## День 9 — `NAT-06` (профилирование), багфиксы

- `NAT-06`: измерь на release-сборке `parse_and_layout_ms` и `first_frame_ms` на 3–5
  фикстурах/реальных страницах; убедись, что метрики заполняются корректно (не включают
  сеть); при явных горячих точках в своём коде оптимизируй (лишние клоны HTML, повторный
  парсинг, пересчёт стилей). Цель — первый кадр текстовой страницы ~15–60 мс (ТЗ §3).
- Багфиксы по отчётам PC3 (приоритет P0 → P1). Каждый фикс — отдельная ветка/коммит.

---

## Дни 10–12 — feature freeze и ПМИ

- День 10: триаж багов из `docs/status/PC3.md`; распредели, что чинит PC1/PC2; своё — чини.
- Дни 11–12: исправление P0/P1 из ПМИ; после каждого фикса — пересборка release и сообщение
  PC3 в статусе (чтобы он перепроверил). Ревью `docs/reports/test-report.md` на достоверность
  методики (не подгонять цифры).

---

## День 13 — `INFRA-02` README и чистая сборка

- Финализируй `README.md`: что это, требования (Rust toolchain, системные зависимости
  WebView2/WebKitGTK), команды сборки (`cargo build --release`, сборка wasm-демо), запуск
  (`--config`, `--url`), переключение режимов, тесты, структура репозитория, ссылки на
  отчёт ПМИ. Платформенный раздел получи от PC2 хендоффом.
- Проверь сборку **с нуля**: свежий клон во временный каталог → `cargo build --release` →
  `cargo test --workspace` → запуск. Результат — в статус.
- Убедись, что артефакты ТЗ §9 в репозитории (кроме отчёта, его финализирует PC3).

---

## День 14 — приёмка

- Финальная чистая сборка/тесты на целевом ПК, проверка сценария ТЗ §6.2 по чек-листу
  `docs/CHECKPOINTS.md` (M7).
- Тег:
  ```bash
  git tag -a v0.1.0-mvp -m "hybrid-browser MVP: accepted ($(date +%F))"
  git push origin v0.1.0-mvp
  ```
- Впиши в `docs/CHECKPOINTS.md` факты M7, в `DECISIONS.md` — финальное решение и Phase 2
  backlog (из отчёта PC3). Финальный отчёт владельцу по `AGENTS.md` §4.

---

## Типичные ошибки и как их избежать (PC1)

- **Слишком поздно замораживать контракт.** PC2/PC3 не должны ждать: `CORE-02` должен быть
  слит к концу Дня 2, даже если какие-то сигнатуры придётся потом расширять через ACK.
- **Паника/зависание на недоверенном HTML.** Никаких `unwrap()` на данных страницы; лимиты
  глубины/узлов; тесты `broken.html`, `deep_nesting.html`.
- **Сеть внутри движка.** Никакого `reqwest`/`blitz-net` в `engine-native`; только
  `TabAction::Fetch`.
- **Забыть `generation`.** Любой ответ сети/эффект должен сверяться с текущей generation;
  иначе закрытая вкладка «оживёт» или старая навигация перетрёт новую.
- **Забыть ACK.** Контрактные коммиты без `Acked-by` PC2/PC3 не сливать (кроме первичного
  `BOOT-01` до заморозки).
- **Затянуть спайк blitz.** Таймбокс жёсткий; план Б лучше, чем сорванная веха M2.
