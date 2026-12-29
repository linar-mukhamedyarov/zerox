# 03. Контракты (API, WIT, ui-tree, конфиг)

**Версия контракта:** `v0.1-draft` (замораживается задачей `CORE-02` до `0.1.0`, затем
меняется только через ACK-процесс).
**Владелец документа:** PC1. **Соавторы разделов:** §5 — PC3, §7 — PC3 (по ACK PC2), §4 — PC2.
Код-эталон после `CORE-02` — `crates/browser-core/src/lib.rs` (константа `CONTRACT_VERSION`).

> Документ — «источник истины по стыкам» до и после заморозки. Если код и документ разошлись —
> это баг; исправляется через процесс изменения контракта. ТЗ (`00-TZ.md`) выше контракта.

---

## 1. Процесс изменения контракта

**Что считается контрактом:**
- публичные типы/трейты/функции `browser-core`, `browser-net`, `ui-tree`, `browser-render`
  (всё, что видно другим крейтам);
- `wit/browser-ui.wit` и семантика хоста для `WasmApp`;
- `config.example.toml` и структура `Config`;
- корневой `Cargo.toml` (`[workspace.dependencies]`, состав workspace), `Cargo.lock`,
  `rust-toolchain.toml`, `scripts/check.*`.

**Как менять (после заморозки `CORE-02`):**
1. Автор создаёт хендофф `docs/handoffs/NNN-from-PCn-to-...-contract-<topic>.md`: что меняется,
   зачем, какие крейты/ПК затронуты, миграция, обратная совместимость.
2. Затронутые ПК пишут ACK (или замечания) в своём `docs/status/PCN.md` и в ответе хендоффа.
3. PC1 вносит запись в `DECISIONS.md` (D-xxx), обновляет этот документ и (если нужно)
   `config.example.toml`/`wit/browser-ui.wit`.
4. В коммите контрактного изменения: `Acked-by: PCx` (все затронутые), bump `CONTRACT_VERSION`
   по semver: **MAJOR** — ломающее изменение (до приёмки MVP допустимы 0.x-minor), **MINOR** —
   обратно совместимое добавление, **PATCH** — уточнение без изменения API.
5. До `0.1.0` (День 1–2) допустимы быстрые итерации по ACK без бюрократии; после заморозки —
   только по полной процедуре.

**Правило совместимости:** добавление методов в трейты `TabEngine`/`ContentLayer` — только с
реализацией по умолчанию или одновременным обновлением всех реализаций в том же коммите
(если крейты в разных ПК — через хендофф и временный default-метод).

---

## 2. `browser-core` — базовые типы и трейт `TabEngine`

```rust
// crates/browser-core/src/lib.rs
#![forbid(unsafe_code)]

pub const CONTRACT_VERSION: &str = "0.1.0";

pub type TabId = u64;
pub type RequestId = u64;   // уникален в пределах экземпляра движка; 0 зарезервирован под документ
pub type Generation = u64;  // увеличивается при каждой новой навигации/пересоздании движка вкладки
pub const MAX_TABS: usize = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum EngineKind { NativeLight, Fallback, WasmApp }

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TabLifecycle { Idle, Loading, Active, Suspended, Crashed }

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RouteDecision {
    Use(EngineKind),
    Redirect(String),
    Reject { reason: String },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FetchKind { Document, Stylesheet, Image, Other }

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FetchRequest {
    pub request_id: RequestId,
    pub url: String,
    pub kind: FetchKind,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TabAction {
    Stay,
    Redraw,
    /// Переход на другой URL в этой же вкладке (например, клик по ссылке).
    Navigate(String),
    /// Открыть URL в новой вкладке (например, Ctrl+клик / target=_blank, если поддержано).
    OpenInNewTab(String),
    /// Запрос загрузки ресурса через хост (browser-net).
    Fetch(FetchRequest),
    /// Запрос на перевод вкладки в Fallback. Хост применяет политику auto_escalate_spa
    /// (переключить или показать баннер) и проверяет, что вкладка не была закреплена вручную.
    EscalateToFallback { url: String, reason: String },
    /// Документ не является HTML/текстом; хост предлагает «Открыть в Fallback» / «Отмена».
    UnsupportedContent { url: String, content_type: Option<String> },
    /// Несколько действий за один вызов; хост разворачивает (глубина 1).
    Batch(Vec<TabAction>),
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TabMetrics {
    pub network_ms: Option<u64>,
    pub parse_and_layout_ms: Option<u64>,
    pub first_frame_ms: Option<u64>,
    pub blocked_requests: u32,
    pub estimated_memory_bytes: usize, // заполняет app (RSS дерева процессов), не движок
    pub wasm_last_call_ms: Option<u64>, // P1: время последнего render/on-event (WasmApp)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Viewport {
    pub width: u32,   // логические пиксели
    pub height: u32,
    pub scale_factor_milli: u32, // 1000 = 1.0 (дробный scale без f32 в Eq)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyInput {
    PageUp, PageDown, Home, End, Space, // клавиши прокрутки контента; расширяется по мере надобности
}

#[derive(Debug, thiserror::Error)]
pub enum EngineError {
    #[error("network error: {0}")]
    Network(String),
    #[error("parse error: {0}")]
    Parse(String),
    #[error("render error: {0}")]
    Render(String),
    #[error("wasm trap or limit exceeded: {0}")]
    WasmTrap(String),
    #[error("fallback unavailable: {0}")]
    FallbackUnavailable(String),
    #[error("not found: {0}")]
    NotFound(String),
}

/// Базовый трейт движка вкладки. Все методы синхронные и НЕ БЛОКИРУЮТСЯ на I/O;
/// вызываются только из UI-потока. Асинхронная работа (сеть, wasm-воркер) возвращается
/// через TabAction::Fetch и последующий poll()/on_fetch_result().
pub trait TabEngine {
    fn kind(&self) -> EngineKind;
    fn lifecycle(&self) -> TabLifecycle;
    fn current_url(&self) -> Option<&str>;

    /// Начать/перезапустить навигацию. Возвращает первое действие (обычно Fetch для NativeLight,
    /// Stay/Redraw для Fallback/WasmApp) или ошибку.
    fn load(&mut self, url: &str) -> Result<TabAction, EngineError>;

    /// Прокрутка контента (дельта в логических пикселях; положительная delta_y — вниз).
    fn on_scroll(&mut self, delta_x: f32, delta_y: f32) -> TabAction;

    /// Клик в координатах контента (логические пиксели относительно левого верхнего угла
    /// viewport контента, без учёта оболочки).
    fn on_click(&mut self, x: f32, y: f32) -> TabAction;

    /// Клавиши прокрутки контента.
    fn on_key(&mut self, key: KeyInput) -> TabAction { let _ = key; TabAction::Stay }

    /// Изменение размера viewport контента (логические пиксели + scale).
    fn on_resize(&mut self, viewport: Viewport) -> TabAction { let _ = viewport; TabAction::Stay }

    /// Результат запроса, ранее возвращённого через TabAction::Fetch (совпадение по request_id).
    /// Хост гарантирует: ответ относится к текущей generation вкладки.
    fn on_fetch_result(
        &mut self,
        request_id: RequestId,
        result: Result<FetchedResource, NetError>,
    ) -> TabAction {
        let _ = (request_id, result);
        TabAction::Stay
    }

    /// Неблокирующий опрос асинхронных результатов (wasm-воркер). Хост вызывает регулярно
    /// (каждый тик цикла событий / не реже 16 мс, пока вкладка Loading/Active).
    fn poll(&mut self) -> TabAction { TabAction::Stay }

    /// Освободить тяжёлые ресурсы, сохранив минимальное состояние (URL, история — в TabManager).
    fn suspend(&mut self);

    fn metrics(&self) -> TabMetrics;
}
```

**Семантика `TabAction`:**
- `Fetch(FetchRequest)` — движок сам выделяет `request_id` (монотонный счётчик экземпляра,
  начиная с 1; `0` — документ, если хост так решит; главное — уникальность в экземпляре).
  Хост добавляет `tab_id` и `generation` и отправляет в `browser-net`. Несколько одновременных
  `Fetch` допустимы (документ + подресурсы); `Batch` может содержать несколько `Fetch`.
- `Navigate(url)` — хост выполняет `TabManager::navigate` в этой же вкладке (история — как при
  обычном переходе).
- `EscalateToFallback` — запрос, а не приказ: хост проверяет `routing.auto_escalate_spa` и
  ручной pin вкладки. Если `auto_escalate_spa=false` и вкладка не закреплена — показывает
  баннер с кнопкой «Открыть в полном режиме». Если вкладка закреплена в NativeLight — запрос
  игнорируется (движок продолжает показывать то, что отрисовал).
- `load()` для `NativeLight` по `https`/`file://` возвращает `Fetch(Document)`;
  для `Fallback` — инициирует/переинициирует WebView (`Stay` или `Redraw`);
  для `WasmApp` — запускает загрузку/компиляцию компонента в воркере и возвращает `Stay`
  (переход в `Loading`; результат придёт через `poll()`).
- Все методы движка обязаны быть устойчивы к вызовам в любом состоянии (повторный `load`,
  клик во время `Loading` и т.п.) и не паниковать на недоверенных данных.

### 2.1. Сетевые wire-типы (живут в `browser-core`, чтобы движки не зависели от `browser-net`)

```rust
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct NetTimings {
    pub connect_ms: Option<u64>,
    pub first_byte_ms: Option<u64>,
    pub total_ms: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FetchedResource {
    pub final_url: String,          // после редиректов
    pub status: u16,                // HTTP-код (для file:// — 200)
    pub content_type: Option<String>,
    pub body: Vec<u8>,              // тело, не больше лимита (см. конфиг)
    pub truncated: bool,            // true, если тело было обрезано по лимиту (не должно случаться: TooLarge)
    pub timings: NetTimings,
    pub blocked_requests: u32,      // сколько запросов было заблокировано в рамках этого запроса (обычно 0/1)
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum NetError {
    #[error("blocked by filter: {0}")]
    Blocked(String),
    #[error("invalid URL: {0}")]
    InvalidUrl(String),
    #[error("DNS error: {0}")]
    Dns(String),
    #[error("connection failed: {0}")]
    Connect(String),
    #[error("TLS error: {0}")]
    Tls(String),
    #[error("timeout: {0}")]
    Timeout(String),
    #[error("too many redirects (limit {limit})")]
    TooManyRedirects { limit: u32 },
    #[error("https -> http redirect is forbidden: {0}")]
    HttpsDowngrade(String),
    #[error("response too large (limit {limit_bytes} bytes)")]
    TooLarge { limit_bytes: usize },
    #[error("unsupported content type: {0}")]
    UnsupportedContentType(String),
    #[error("HTTP status {0}")]
    HttpStatus(u16),
    #[error("not found: {0}")]
    NotFound(String),
    #[error("cancelled")]
    Cancelled,
    #[error("network error: {0}")]
    Other(String),
}
```

### 2.2. `UrlRouter` и SPA-предикат

```rust
#[derive(Debug, Clone, Default)]
pub struct RouteContext {
    /// Ручной pin текущей вкладки (пользователь нажал «Light»/«Full»).
    pub tab_override: Option<EngineKind>,
}

pub struct UrlRouter { /* config.routing + нормализация */ }

impl UrlRouter {
    pub fn new(config: &RoutingConfig) -> Self;
    /// Чистая функция; не делает I/O.
    pub fn decide(&self, input: &str, ctx: &RouteContext) -> RouteDecision;
    /// Разрешение wasm://<name> и file://...wasm в путь к файлу (для app/engine-wasm).
    pub fn resolve_wasm_path(&self, url: &str) -> Result<std::path::PathBuf, EngineError>;
}

pub struct SpaSignals {
    pub visible_text_chars: usize,
    pub external_script_count: usize,
    pub inline_script_bytes: usize,
    pub has_spa_root_marker: bool,
    pub noscript_mentions_js: bool,
    pub parse_incompatible: bool,
    pub oversized_dom_truncated: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpaReason { ParseIncompatible, EmptySpaShell }

pub fn is_spa_stub(signals: &SpaSignals, cfg: &RoutingConfig) -> Option<SpaReason>;
```

`resolve_wasm_path`: `wasm://<name>` → `<apps_dir>/<name>.wasm` (только `[a-z0-9-]`, без
`sld`/`..`); `file:///abs/path.wasm` → путь из URL (percent-decoding); иное — `EngineError`.

### 2.3. `TabManager` (ориентир; точные сигнатуры фиксирует `CORE-04`)

```rust
pub struct TabRecord {
    pub id: TabId,
    pub kind: EngineKind,
    pub lifecycle: TabLifecycle,
    pub url: Option<String>,
    pub generation: Generation,
    pub override_mode: Option<EngineKind>,
    pub history: Vec<HistoryEntry>,
    pub history_index: usize,
    pub pending_escalation: Option<PendingEscalation>,
    pub metrics: TabMetrics,
    pub last_active_at: Option<Instant>,
    pub error: Option<UiErrorKind>,
}

pub struct HistoryEntry {
    pub url: String,
    pub engine_kind: EngineKind,
    pub scroll_y: f32, // имеет смысл для NativeLight
}

pub enum TabEffect {
    CreateEngine { tab_id: TabId, kind: EngineKind, generation: Generation, url: Option<String> },
    DestroyEngine { tab_id: TabId, generation: Generation },
    Load { tab_id: TabId, generation: Generation, url: String },
    ActivateView { tab_id: TabId },         // показать контент/окно активной вкладки
    HideView { tab_id: TabId },             // скрыть (например, отдельное окно Fallback)
    Fetch { tab_id: TabId, generation: Generation, request: FetchRequest },
    CancelRequests { tab_id: TabId, generation: Option<Generation> },
    SuspendEngine { tab_id: TabId, generation: Generation },
    ShowBanner { tab_id: TabId, kind: BannerKind },
    HideBanner { tab_id: TabId },
    CloseRequested,                          // закрыть приложение (закрыта последняя вкладка)
    Redraw,
}
```

Минимальный набор операций `TabManager` (имена уточняются в `CORE-04`):
`new(config)`, `open_tab(url, now)`, `close_tab(id, now)`, `activate_tab(id, now)`,
`navigate(id, url, now)`, `reload(id, now)`, `go_back(id, now)`, `go_forward(id, now)`,
`set_override_mode(id, kind, now)` / `toggle_mode(id, now)`, `on_action(id, generation,
action, now)` (применяет `TabAction` от движка), `on_fetch_finished(id, generation, request_id,
result, now)`, `on_engine_error(id, generation, err, now)`, `suspend_fallback(id, now)`,
`tick(now)`, `active_tab()`, `tabs()`, `record(id)`, `live_fallback_count()`.

Инварианты (покрываются unit-тестами `CORE-04`/`CORE-05`):
- `tabs.len() <= 20`; закрытие активной вкладки активирует соседнюю (предыдущую/следующую),
  закрытие последней → `CloseRequested`.
- Смена вкладки обновляет `last_active_at`; `tick` выгружает неактивные Fallback по таймауту.
- При `live_fallback > max_live_fallback_instances` выгружается самый старый неактивный Fallback.
- Ручной pin `Fallback` на вкладке: навигация по https идёт в Fallback; pin `NativeLight`
  подавляет авто-эскалацию; `wasm://`/`.wasm` всегда `WasmApp`.
- После `close_tab` все эффекты для этого `tab_id` больше не генерируются.
- `generation` увеличивается при каждой навигации/смене движка; эффекты и ответы сети с
  устаревшей `generation` игнорируются.

### 2.4. Ошибки UI (`UiErrorKind`, ориентир)

```rust
pub enum UiErrorKind {
    Network(NetError),
    Parse(String),
    UnsupportedContent { content_type: Option<String> },
    WasmCrashed(String),
    Gpu(String),
    TabLimitReached,
}
```

---

## 3. `browser-net` — публичный API (ориентир, фиксирует `NET-01`)

```rust
pub struct NetService;

pub struct NetJob {
    pub tab_id: TabId,
    pub generation: Generation,
    pub request: FetchRequest, // request_id, url, kind
}

pub enum NetEvent {
    Finished { job: NetJob, result: Result<FetchedResource, NetError> },
}

pub struct NetHandle { /* clone-able */ }

impl NetService {
    /// Запускает tokio runtime в отдельном потоке; sink вызывается из потока сети.
    pub fn start(config: NetConfig, cwd_for_paths: PathBuf,
                 sink: impl Fn(NetEvent) + Send + Sync + 'static) -> std::io::Result<NetHandle>;
}

impl NetHandle {
    pub fn fetch(&self, job: NetJob);                       // неблокирующая
    pub fn cancel(&self, tab_id: TabId, request_id: Option<RequestId>); // None = все запросы вкладки
    pub fn shutdown(&self);
}
```

Требования (FR-11, FR-12, НФТ «Сеть»):
- HTTPS через `rustls` (корневые сертификаты Mozilla/`webpki-roots` или системные — выбрать и
  зафиксировать в `DECISIONS.md`), HTTP/1.1 и HTTP/2.
- Таймауты: `connect_timeout_secs`, `request_timeout_secs` (общий на запрос).
- Редиректы: вручную (не полагаться на автополитику `reqwest`), не более `max_redirects`;
  `https:// → http://` запрещён (`HttpsDowngrade`); каждый редирект проверяется блоклистом и
  схемой; редирект на не-http(s) — `Other`/`InvalidUrl`.
- Лимит тела: `max_html_bytes` для `FetchKind::Document` и текстовых типов,
  `max_resource_bytes` для `Stylesheet`/`Image`/`Other`; чтение потоковое (не буферизовать
  тело целиком до проверки размера); при превышении — `TooLarge` (для подресурсов допустимо
  вернуть ошибку, движок пропускает ресурс).
- MIME: для документа допустимы `text/html`, `application/xhtml+xml`, `text/plain`
  (`FetchKind::Document`); иные типы → `UnsupportedContentType` (хост показывает предложение
  Fallback). Для CSS/изображений — принимать по `FetchKind`, не по строгому MIME.
- Блоклист: список доменов (формат `assets/blocklist.txt`), suffix-match; проверка до запроса
  и на каждом редиректе; при блокировке документа — `NetError::Blocked`; счётчик
  `blocked_requests` инкрементируется для каждого заблокированного запроса/редиректа и
  возвращается в `FetchedResource`.
- `file://` для `FetchKind::Document`: читать локальный файл (html/htm/xhtml/txt), лимит
  `max_html_bytes`, `content_type` по расширению; никаких сетевых запросов.
- Отмена: `cancel` прерывает in-flight запросы (abort/drop future); после отмены `NetEvent`
  может не прийти; `Cancelled` допустим как результат.
- Потокобезопасность: `NetHandle: Send + Sync + Clone`; `sink` вызывается из потока tokio.
- В `browser-net` нет `unsafe`; тесты поднимают локальный HTTP-сервер на `tokio::net::TcpListener`
  (редиректы, таймаут, слишком большое тело, блоклист, downgrade).

---

## 4. `browser-render` — шов с движками (владелец PC2, ACK PC1)

```rust
// crates/browser-render/src/layer.rs
pub struct ContentCtx<'a> {
    pub device: &'a wgpu::Device,
    pub queue: &'a wgpu::Queue,
    pub target_view: &'a wgpu::TextureView,
    pub viewport_px: (u32, u32),       // размер региона контента в физических пикселях
    pub viewport_origin_px: (u32, u32),// левый верхний угол региона на поверхности
    pub scale_factor: f32,
    pub clear: wgpu::Color,
}

/// Реализуется engine-native (NativeEngine). Вызывается только из UI-потока.
pub trait ContentLayer {
    fn resize(&mut self, viewport_px: (u32, u32), scale_factor: f32);
    fn paint(&mut self, ctx: &mut ContentCtx<'_>);
    /// true, если после последнего paint появились изменения (нужен ещё кадр).
    fn wants_redraw(&self) -> bool;
}
```

- Точный вид `ContentCtx` (какие именно ресурсы нужны blitz-рендереру: `wgpu::Device/Queue`,
  target view, scissor-регион) согласуется PC1↔PC2 в `NAT-01`/`REN-03` и фиксируется здесь
  после ACK. До этого допускается локальная договорённость в ветках.
- `browser-render` также предоставляет:
  - `Renderer::new(...)`, `Renderer::resize(...)`, `Renderer::render(&mut self, frame: &FrameInput)`;
  - `FrameInput { tabs, active_tab, address_bar_text, focus, banner, overlay, content: ContentRef }`,
    где `ContentRef::{Native, Wasm(&LaidOutTree), Error(UiErrorKind)}`;
  - `WasmUiPainter::paint(&mut self, ctx, tree: &ui_tree::LaidOutTree, scroll_y: f32)`;
  - `ChromeHit`/`hit_test(pos)` и `Renderer::chrome_rect()` (граница контента).
- `browser-render` не знает о `wry`, `wasmtime`, `blitz`; зависит от `browser-core`, `ui-tree`,
  `wgpu` (+ выбранный текстовый/UI-стек).

---

## 5. WIT-контракт и семантика `WasmApp`

### 5.1. Файл `wit/browser-ui.wit` (владелец PC3)

Содержимое — в `wit/browser-ui.wit` (совпадает с ТЗ §4.5): package `hybrid:browser-ui@0.1.0`,
world `app-guest`, экспорт `render: func() -> ui-tree`, `on-event: func(ev: ui-event) -> bool`.

### 5.2. Семантика вызовов (хост `engine-wasm`)

1. **Загрузка.** `WasmApp` создаётся для URL `wasm://<name>` или `file://…wasm`. Путь
   разрешается `UrlRouter::resolve_wasm_path` (или `engine_wasm::resolve` — единая реализация в
   `browser-core`). Хост компилирует компонент и инстанцирует его в воркере. Lifecycle:
   `Loading` → `Active` (после первого успешного `render`) либо `Crashed`.
2. **Старт.** Сразу после инстанцирования хост вызывает `render()` один раз. `ui-event::init`
   в v0.1 не отправляется (зарезервирован; гость инициализирует состояние самостоятельно).
3. **Клик.** `app` получает координаты клика в логических пикселях контента → `on_click(x,y)`
   движка → `ui_tree::LaidOutTree::hit_test(x, y + scroll_y)` → id узла. Если это кнопка
   (`node-kind::button`) — воркеру отправляется `on-event(click(id))`.
4. **Результат события.** Если `on-event` вернул `true` — хост вызывает `render()` и заменяет
   сцену; если `false` — сцена остаётся прежней. `on-event` для `click(id)` не на кнопке хост
   не отправляет. `tick(u64)` в MVP не отправляется (зарезервирован для Фазы 2).
5. **Ошибки.** Trap, превышение `fuel`, epoch-таймаут, лимит памяти, ошибка линковки/валидации
   дерева → `TabLifecycle::Crashed`, `EngineError::WasmTrap(..)`, экран «Компонент остановлен»
   + «Перезапустить». Перезапуск = новый store/инстанс в новом воркере + `render()`.
6. **Прокрутка.** `on_scroll` двигает `scroll_y` в пределах `[0, max(0, content_height -
   viewport_height)]`; painter рисует `LaidOutTree` со смещением `-scroll_y`. `hit_test`
   учитывает `scroll_y` (см. п.3). `home`/`end`/`pageup`/`pagedown` — постранично/в край.

### 5.3. Валидация `ui-tree` (до раскладки; `ui-tree`, PC3)

| Проверка | Правило | Ошибка (`UiTreeError`) |
| --- | --- | --- |
| Размер | `nodes.len() <= wasm.max_nodes` | `TooManyNodes { count, limit }` |
| Пустое дерево | `nodes` не пуст, `root < nodes.len()` | `EmptyTree` / `RootOutOfRange` |
| Уникальность id | id всех узлов уникальны | `DuplicateId(u32)` |
| Ссылки children | каждый индекс `child < nodes.len()` | `DanglingChild { parent, child }` |
| Циклы / повторные родители | граф — дерево (у узла не более одного родителя), обход от root без циклов | `Cycle` / `MultipleParents(u32)` |
| Недостижимые узлы | узлы, не достижимые из root, игнорируются (не ошибка) или ошибка — **решение: игнорировать**, попадают в `unreachable` счётчик | — |
| label | для `text` обязателен; длина в байтах UTF-8 ≤ `wasm.max_label_bytes`; для `button`/`container` — опционально | `MissingLabel(u32)` / `LabelTooLong { id, bytes, limit }` |
| Размеры style | `width`/`height`/`font-size`: конечные, `> 0`, `<= 4096` (шрифт `<= 512`); `gap`, `padding`: конечные, `>= 0`, `<= 4096` | `InvalidStyle { id, field }` |
| Глубина | ограничивается косвенно `max_nodes`; рекурсивный обход реализовать итеративно (без переполнения стека) | — |

### 5.4. Песочница и импорты гостя

- Гость (Rust `wasm32-wasip2`) может импортировать ограниченный набор WASI-интерфейсов,
  которые требует стандартная библиотека (например, `wasi:cli/environment`, `wasi:cli/exit`,
  `wasi:io/streams` для stdout/stderr). Хост **обязан** либо не удовлетворять их (ошибка
  инстанцирования → `Crashed` с понятным сообщением), либо предоставить минимальные заглушки
  без побочных эффектов. **Запрещены** любые импорты, дающие доступ к ФС (`wasi:filesystem/*`
  с preopens), сети (`wasi:sockets/*`), окружению с реальными переменными, системным часам с
  побочными эффектами (часы допустимы как заглушка, если нужны std; фиксируется в `WASM-02`).
- `DEMO-01` не должен использовать ФС/сеть/env; PC3 фиксирует точный список импортов
  собранного `demo-app.wasm` (`wasm-tools component wit` / `wasm-tools print`) в
  `examples/demo-wasm-app/README.md`; хост-линкер разрешает только этот список.
- Лимиты (значения по умолчанию): память `wasm.max_memory_mb = 32`; `wasm.fuel_per_call =
  5_000_000`; `wasm.call_timeout_ms = 500` (epoch interruption); `max_nodes = 10000`;
  `max_label_bytes = 65536`. Все настраиваются в `config.toml`.

---

## 6. Конфигурация (`Config` в `browser-core`, FR-17)

`config.example.toml` — канонический пример. Структура (serde, `#[serde(default)]` на всех
уровнях; неизвестные поля игнорируются):

| Поле | Тип | По умолчанию | Потребитель | Смысл |
| --- | --- | --- | --- | --- |
| `routing.auto_escalate_spa` | bool | `true` | TabManager / app | Авто-переключение SPA-заглушки в Fallback; `false` → баннер |
| `routing.spa_min_text_chars` | usize | `200` | browser-core (`is_spa_stub`) | Порог видимого текста |
| `routing.fallback_domains` | Vec\<String\> | `["youtube.com","figma.com","docs.google.com","web.telegram.org"]` | UrlRouter | Домены → Fallback |
| `routing.native_pin_domains` | Vec\<String\> | `[]` | UrlRouter | Домены → NativeLight (перекрывает fallback_domains) |
| `memory.max_live_fallback_instances` | usize | `2` | TabManager | Максимум живых Fallback; `0` трактуется как `1` |
| `memory.fallback_idle_timeout_secs` | u64 | `180` | TabManager | Таймаут простоя Fallback, с; `0` = не выгружать по времени |
| `memory.session_asset_cache_mb` | usize | `64` | browser-net (P2) | Лимит кеша ассетов, МБ |
| `network.connect_timeout_secs` | u64 | `10` | browser-net | Таймаут соединения |
| `network.request_timeout_secs` | u64 | `20` | browser-net | Таймаут запроса целиком |
| `network.max_redirects` | u32 | `10` | browser-net | Лимит редиректов |
| `network.max_html_bytes` | usize | `10485760` | browser-net | Лимит тела документа (10 МБ) |
| `network.max_resource_bytes` | usize | `8388608` | browser-net | Лимит подресурса (8 МБ) |
| `network.adblock_enabled` | bool | `true` | browser-net | Включить блоклист |
| `network.blocklist_path` | String | `"assets/blocklist.txt"` | browser-net | Путь к списку (от каталога конфига; если файла нет — фильтрация выключена + warning) |
| `wasm.apps_dir` | String | `"assets/wasm"` | UrlRouter/app | Каталог для `wasm://<name>` |
| `wasm.max_memory_mb` | u32 | `32` | engine-wasm | Лимит памяти гостя |
| `wasm.max_nodes` | usize | `10000` | ui-tree/engine-wasm | Лимит узлов `ui-tree` |
| `wasm.fuel_per_call` | u64 | `5000000` | engine-wasm | Бюджет инструкций на вызов |
| `wasm.max_label_bytes` | usize | `65536` | ui-tree | Лимит длины строки |
| `wasm.call_timeout_ms` | u64 | `500` | engine-wasm | Жёсткий таймаут вызова (epoch) |
| `ui.show_telemetry_overlay` | bool | `true` | app | Стартовая видимость оверлея |
| `ui.fallback_window_mode` | enum | `embedded_or_separate` | engine-fallback/app | `embedded_or_separate` (auto) / `embedded` / `separate` |

Правила загрузки:
- Порядок поиска: `--config <path>` → `./config.toml` → `<каталог exe>/config.toml` → defaults.
- Если файл найден, но TOML невалиден/не читается: предупреждение в лог и **defaults**
  (приложение не падает). Если `--config` задан явно и файл невалиден — допустимо завершиться
  с кодом 1 и понятным сообщением (фиксируется в `CORE-01`; рекомендуется именно так для
  явного пути и defaults для неявного).
- Относительные пути (`blocklist_path`, `apps_dir`) разрешаются относительно каталога файла
  конфигурации; для defaults — относительно текущего каталога (или каталога exe).
- `Config::default()` обязан совпадать с `config.example.toml` (тест `CORE-01`: распарсить
  пример и сравнить с `Config::default()`).

---

## 7. `ui-tree` — модель, валидация, раскладка (владелец PC3, ACK PC2)

```rust
// crates/ui-tree/src/lib.rs
#![forbid(unsafe_code)]

pub type NodeId = u32;

#[derive(Debug, Clone, PartialEq)]
pub struct EdgeInsets { pub top: f32, pub right: f32, pub bottom: f32, pub left: f32 }
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LayoutDir { Row, Column }
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NodeKind { Container, Text, Button }

#[derive(Debug, Clone, PartialEq)]
pub struct NodeStyle {
    pub direction: LayoutDir,
    pub gap: f32,
    pub padding: EdgeInsets,
    pub width: Option<f32>,
    pub height: Option<f32>,
    pub bg_color_rgba: Option<u32>,
    pub text_color_rgba: Option<u32>,
    pub font_size: Option<f32>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct UiNode {
    pub id: NodeId,
    pub kind: NodeKind,
    pub label: Option<String>,
    pub style: NodeStyle,
    pub children: Vec<NodeId>, // индексы в UiTree::nodes
}

#[derive(Debug, Clone, PartialEq)]
pub struct UiTree { pub root: NodeId, pub nodes: Vec<UiNode> }

pub struct ValidationLimits { pub max_nodes: usize, pub max_label_bytes: usize }

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum UiTreeError {
    #[error("empty ui-tree")] EmptyTree,
    #[error("root index {0} out of range")] RootOutOfRange(u32),
    #[error("too many nodes: {count} > {limit}")] TooManyNodes { count: usize, limit: usize },
    #[error("duplicate node id {0}")] DuplicateId(u32),
    #[error("node {parent} references missing child index {child}")] DanglingChild { parent: u32, child: u32 },
    #[error("cycle or shared child detected at node {0}")] CycleOrSharedChild(u32),
    #[error("node {0} of kind text has no label")] MissingLabel(u32),
    #[error("label of node {id} is too long: {bytes} > {limit} bytes")] LabelTooLong { id: u32, bytes: usize, limit: usize },
    #[error("invalid style field {field} on node {id}")] InvalidStyle { id: u32, field: &'static str },
}

pub fn validate(tree: &UiTree, limits: &ValidationLimits) -> Result<(), UiTreeError>;

/// Раскладка валидного дерева. root растягивается на всю ширину viewport (логические px),
/// высота — по содержимому (не меньше viewport_height). Возвращает координаты/размеры.
pub fn layout(tree: &UiTree, viewport_width: f32, viewport_height: f32) -> LaidOutTree;

pub struct LaidOutNode {
    pub id: NodeId,
    pub kind: NodeKind,
    pub rect: Rect,            // логические px, относительно (0,0) контента (без scroll)
    pub label: Option<String>, // из UiNode (painter сам решает, как рисовать)
    pub style: NodeStyle,      // цвета/размер шрифта
}

pub struct LaidOutTree {
    pub nodes: Vec<LaidOutNode>,
    pub root_index: usize,
    pub content_size: (f32, f32),
    // ... служебные данные hit-test
}

impl LaidOutTree {
    /// x, y — логические px относительно viewport контента С учётом scroll_y
    /// (т.е. вызывающий передаёт y + scroll_y или использует метод hit_test_scrolled).
    pub fn hit_test(&self, x: f32, y_content: f32) -> Option<&LaidOutNode>;
    pub fn node(&self, id: NodeId) -> Option<&LaidOutNode>;
}
```

Правила раскладки v0.1:
- `container`: flex-подобная раскладка `taffy` (`direction`, `gap`, `padding`, опциональные
  `width`/`height`); `bg_color_rgba` — фон; по умолчанию `width: 100%` для колонок? — **решение
  PC3 (UI-02)**: контейнеры растягиваются по ширине родителя в колонке, если `width=None`;
  в строке — по содержимому. Зафиксировать тестами-снапшотами.
- `text`: размер из `label` и `font-size` (по умолчанию 16 px), цвет `text_color_rgba`
  (по умолчанию чёрный/тёмный), перенос по словам в пределах доступной ширины.
- `button`: как text + отступы/фон по умолчанию (если не заданы) + кликабельная область rect.
- `root`: ширина = `viewport_width`, высота = `max(viewport_height, content_height)`.
- Цвета: `0xRRGGBBAA` (big-endian: R в старшем байте).
- `taffy`/`parley` не должны «протекать» наружу из `ui-tree` в публичный API (типы
  `LaidOutTree` — собственные).

---

## 8. Соглашение об именах и версиях

- Крейты: `browser-core`, `browser-net`, `browser-render`, `engine-native`, `engine-fallback`,
  `engine-wasm`, `ui-tree`, `app` (бинарник `hybrid-browser`). Каталоги — `crates/<name>`.
- Rust edition: `2024` (если выбранный toolchain/зависимости позволяют; иначе `2021` —
  фиксируется в `BOOT-01`). `resolver = "3"` (или `"2"` для edition 2021).
- Все версии сторонних крейтов — только в `[workspace.dependencies]` корневого `Cargo.toml`;
  в крейтах — `foo.workspace = true`.
- Общие линты workspace: `unsafe_code = "forbid"` для разрешённых крейтов (см. `AGENTS.md`),
  `clippy::all`/`clippy::pedantic` — по договорённости (минимум `-D warnings` в check).
- `examples/demo-wasm-app` и `examples/wasm-stress` — **отдельные** workspace
  (`[workspace]` в их `Cargo.toml`), исключены из корневого workspace; собираются под
  `wasm32-wasip2`. Готовые `.wasm` кладутся в `assets/wasm/` скриптом сборки и коммитятся
  (демо ≤ ~1 МБ; если больше — LFS/артефакт релиза, фиксируется в `DEMO-01`).
- Ошибки библиотек — `thiserror`; прикладной код — `anyhow`/`thiserror` на усмотрение
  владельца крейта.
- `pub` API без документации не сливается в `main` (doc-комментарий `///` обязателен).
