# 02. Архитектура MVP

Документ описывает целевую архитектуру и швы между крейтами. Точные сигнатуры — в
`03-CONTRACTS.md`; здесь — картина целиком, чтобы каждый ПК понимал, куда встраивается его код.

---

## 1. Принципы

1. **Ядро без I/O и UI.** `browser-core` — чистые типы, конфиг, роутер, состояние вкладок и
   политики. Его можно тестировать без окна, сети и GPU.
2. **Один UI-поток.** Окно, ввод, `wgpu`-поверхность, все экземпляры движков и `TabManager`
   живут в UI-потоке (`tao` event loop). Движки не блокируют UI-поток на I/O.
3. **Сеть — только через `browser-net`.** Движки не зависят от `reqwest`/`tokio`; они просят
   хост загрузить ресурс (`TabAction::Fetch`) и получают результат через `on_fetch_result`.
4. **Изоляция движков.** `engine-native` не зависит от `wry`; `engine-wasm` не зависит от сети
   и GPU-окна; `browser-core` не зависит ни от чего из перечисленного.
5. **Ленивость.** `Fallback` (`wry`) создаётся только при первом реальном переходе вкладки в
   Fallback. `WasmApp` компилируется/инстанцируется только при открытии `wasm://`.
6. **`unsafe` запрещён** в `browser-core`, `browser-net`, `ui-tree`, `engine-native`,
   `engine-wasm`. В `app`, `browser-render`, `engine-fallback` — только вынужденно, с
   `// SAFETY:` и записью в `DECISIONS.md`.
7. **Контракт — закон.** Всё, что пересекает границу крейтов, описано в `03-CONTRACTS.md` и
   меняется только через ACK-процесс.

---

## 2. Крейты и зависимости

```text
                         ┌──────────────────────────────┐
                         │           app (PC2)          │
                         │ окно tao, ввод, цикл событий │
                         │ слоты движков, CLI, оверлей  │
                         └───┬───────┬───────┬───────┬──┘
                             │       │       │       │
              ┌──────────────┘       │       │       └────────────────┐
              ▼                      ▼       ▼                        ▼
   ┌────────────────────┐  ┌──────────────────┐  ┌───────────────────────┐
   │ browser-render(PC2)│  │ engine-fallback  │  │ engine-wasm (PC3)     │
   │ wgpu surface,      │  │ (PC2) wry, lazy  │  │ wasmtime, worker,     │
   │ оболочка, painter  │  │ create/destroy   │  │ fuel/epoch/limits     │
   └───┬──────────┬─────┘  └────────┬─────────┘  └──────────┬────────────┘
       │          │                 │                       │
       │          ▼                 │                       ▼
       │   ┌─────────────┐          │            ┌────────────────────┐
       │   │ ui-tree(PC3)│◄─────────┼────────────│ ui-tree (layout,   │
       │   │ taffy, hit- │          │            │ validation, rects) │
       │   │ testing     │          │            └─────────┬──────────┘
       │   └──────┬──────┘          │                      │
       │          │                 │                      │
       ▼          ▼                 ▼                      ▼
   ┌───────────────────────────────────────────────────────────────────┐
   │                        browser-core (PC1)                         │
   │ TabId, EngineKind, TabLifecycle, RouteDecision, TabAction,        │
   │ TabEngine, TabManager, UrlRouter, Config, метрики, NetError,      │
   │ FetchedResource (wire-типы), SPA-предикат                          │
   └───────────────▲───────────────────────────────▲───────────────────┘
                   │                               │
        ┌──────────┴──────────┐         ┌──────────┴───────────┐
        │  browser-net (PC1)  │         │ engine-native (PC1)  │
        │  tokio, reqwest,    │         │ blitz (HTML/CSS/     │
        │  rustls, blocklist  │         │ layout), SPA-сигналы │
        └─────────────────────┘         └──────────────────────┘

   app также зависит от: browser-core, browser-net, engine-native, engine-fallback,
   engine-wasm, ui-tree, browser-render.  engine-native зависит от browser-core и
   browser-render (реализует ContentLayer).  browser-render зависит от browser-core,
   ui-tree.  engine-fallback зависит от browser-core (+ wry, tao для окна).
   Ни одна стрелка не идёт «вверх»/«вбок» от core.
```

Правила зависимостей (проверяются на ревью):
- `browser-core` не зависит от `wgpu`, `wry`, `reqwest`, `tokio`, `wasmtime`, `blitz`, `tao`.
- `engine-wasm` не зависит от `browser-net`, `browser-render`, `wry`, `tao`.
- `engine-native` не зависит от `wry`, `tao`, `app`; `engine-fallback` не зависит от `blitz`.
- `browser-render` не зависит от движков (`engine-*`), только от `browser-core` и `ui-tree`.
- Циклов зависимостей нет. `cargo tree -p <crate>` — инструмент проверки.

---

## 3. Потоки и владение данными

### 3.1. UI-поток (`app`, PC2)

Владеет:
- окном `tao` и `wgpu`-поверхностью (через `browser-render::Renderer`);
- `Config`, `UrlRouter`/`TabManager` (из `browser-core`);
- `AppState`: вкладки, `HashMap<TabId, EngineSlot>`, активная вкладка, фокус ввода
  (адресная строка / контент / кнопки), состояние оверлея и баннера;
- конкретными экземплярами движков в `EngineSlot`:
  ```rust
  enum EngineSlot {
      Native(engine_native::NativeEngine),
      Fallback(engine_fallback::FallbackEngine),
      Wasm(engine_wasm::WasmEngine),
  }
  ```
  `TabEngine` используется для общих операций, а рендер/ввод конкретного движка app вызывает
  через его типизированный API (например, `NativeEngine::content_layer_mut()`).

Цикл событий:
1. `tao` доставляет `WindowEvent` / `UserEvent` (события от сетевого потока и wasm-воркеров).
2. `app` преобразует ввод в действия над `TabManager` (`navigate`, `activate_tab`, `go_back`,
   `toggle_mode`, `toggle_overlay`, …) и получает `Vec<TabEffect>`.
3. `app` исполняет эффекты: создать/уничтожить движок, вызвать `load`, отправить `Fetch` в
   `browser-net`, переключить видимость Fallback-окна, запросить перерисовку.
4. `app` вызывает `poll()` у движков, у которых есть асинхронная работа (wasm-воркер), и
   обрабатывает возвращённые `TabAction`.
5. Если есть изменения — `Renderer::render(...)` рисует оболочку и контент активной вкладки.
6. Тик ~1 раз в секунду: `TabManager::tick(now)` → эффекты выгрузки Fallback, обновление
   телеметрии.

`TabAction::Batch(Vec<TabAction>)` разворачивается хостом в плоский список (глубина 1).

### 3.2. Сетевой поток (`browser-net`, PC1)

- `NetService::start(config, event_sink) -> NetHandle` поднимает `tokio` multi-thread runtime
  на отдельном OS-потоке; `event_sink` — callback `Fn(NetEvent) + Send + 'static`, который app
  оборачивает в `EventLoopProxy::send_event(UserEvent::Net(..))` (или кладёт в канал и будит
  цикл).
- `NetHandle::fetch(NetJob)` — неблокирующая отправка задания; `NetHandle::cancel(tab_id,
  request_id)` — отмена in-flight запроса (и всех запросов вкладки при закрытии).
- Внутри: проверка блоклиста → `reqwest` запрос с `rustls`, ручной обработкой редиректов,
  таймаутами, потоковым чтением тела с лимитом → `NetEvent::Finished { job, result }`.
- Все ошибки нормализуются в `browser_core::NetError` (см. `03-CONTRACTS.md`).
- Запоздалые ответы после закрытия вкладки/смены поколения отбрасывает **app** (сверяет
  `TabId` + `generation` + `request_id`), а не сеть.

### 3.3. Wasm-воркер (`engine-wasm`, PC3)

- `WasmEngine` живёт в UI-потоке, но экземпляр `wasmtime::Store`/компонента, компиляция и
  вызовы `render()`/`on-event()` выполняются в отдельном OS-потоке воркера, которым владеет
  движок.
- Обмен: UI → воркер команды (`Render`, `Event(UiEvent)`, `Shutdown`) через `std::sync::mpsc`;
  воркер → UI результаты (`Tree(UiTree)`, `EventDone { redraw: bool }`, `Failed(EngineError)`)
  через второй канал. `WasmEngine::poll()` неблокирующе забирает готовые результаты и
  возвращает `TabAction` (`Redraw`, `Stay`, …).
- На один вызов: `store.set_fuel(fuel_per_call)`, `epoch_deadline = current + call_timeout_ms`
  (тикер эпох в `engine-wasm`), лимит памяти `ResourceLimiter`/`StoreLimits` = `max_memory_mb`.
- Любой trap/fuel/epoch/лимит/невалидное дерево → воркер уничтожается, движок переходит в
  `TabLifecycle::Crashed` с `EngineError::WasmTrap(..)`; хост показывает экран «Компонент
  остановлен» с кнопкой «Перезапустить» (создаёт новый воркер и вызывает `render()` заново).
- Гость не получает ФС, сеть и переменные окружения: линкуются только разрешённые импорты
  (см. `03-CONTRACTS.md`, §5.4); всё остальное — ошибка линковки/инстанцирования.

### 3.4. Fallback (`engine-fallback`, PC2)

- `wry::WebView` создаётся лениво в `FallbackEngine::load(url)` при первом вызове; хранится
  внутри `Option<FallbackInner>`.
- Два режима (`config.ui.fallback_window_mode`):
  - `separate` — отдельное управляемое окно `tao`, привязанное к вкладке; показывается только
    когда вкладка активна. Режим по умолчанию при конфликте z-order.
  - `embedded` — дочерний WebView в окне приложения (если ОС/связка `tao`+`wgpu`+`wry`
    позволяют без конфликтов; проверяется в `DEP-02`/`FB-01`).
  - `embedded_or_separate` (auto) — пробуем `embedded`; при невозможности/конфликте
    переключаемся на `separate` и фиксируем в `DECISIONS.md`.
- `suspend()` / `destroy()` (Drop) уничтожают `WebView` и связанное окно (если отдельное),
  сохраняя только URL и метаданные вкладки. Возврат на вкладку → повторный `load(url)`.
- В MVP Fallback не синхронизирует куки/localStorage с NativeLight. Домены с логином
  рекомендуется держать в `fallback_domains`.

---

## 4. Жизненный цикл вкладки и состояние

### 4.1. Состояния (`TabLifecycle`)

```text
          open_tab / navigate
   Idle ───────────────────────► Loading ──(on_fetch_result/on_click/…)──► Active
     ▲                             │  ▲                                      │
     │                             │  └──────────── Redraw/loading ──────────┘
     │                        escalate/switch/toggle
     │                             ▼
     │                         Loading (другой движок)
     │
  Suspended ◄── suspend() (idle timeout / LRU / неактивная Fallback-вкладка)
     │  ▲
     │  └── ошибка/закрытие/рестарт
     ▼
  Crashed (Wasm trap, ошибка рендера) ──restart──► Loading
```

- `Idle` — вкладка создана, движок ещё не загружал URL.
- `Loading` — идёт навигация/загрузка/компиляция wasm.
- `Active` — движок готов принимать ввод и отдавать кадр.
- `Suspended` — экземпляр тяжёлого движка уничтожен (Fallback), сохранён `url`; при активации
  вкладки движок создаётся заново и загружает `url`.
- `Crashed` — движок аварийно завершил работу (Wasm trap/лимит, ошибка GPU/рендера);
  показывается экран ошибки с «Перезапустить»/«Повторить».

### 4.2. `TabManager` (в `browser-core`, PC1)

`TabManager` — чистый автомат без I/O и без владения движками. Хранит записи вкладок:
`id`, `kind`, `lifecycle`, `url`, `title`, `generation`, `history` (стек назад/вперёд с
`engine_kind` и `scroll_y` для NativeLight), `override_mode: Option<EngineKind>` (ручной pin
вкладки), `pending_escalation`, `metrics`, `last_active_at`, `error_state`.

Методы принимают время `now: Instant` (для тестируемости) и возвращают `Vec<TabEffect>` —
что хосту нужно сделать (создать/уничтожить движок, выполнить fetch, переключить окно, …).
Точный перечень эффектов фиксируется в `CORE-04`/`03-CONTRACTS.md`.

Правила:
- Максимум **20 вкладок** (`MAX_TABS = 20`); попытка создать 21-ю → отказ, статус-сообщение.
- Закрытие вкладки → `DestroyEngine` (для Fallback — снять WebView), отмена запросов,
  освобождение истории/буфера; если это была последняя вкладка — приложение закрывается или
  создаёт пустую (решение: приложение закрывается, как в обычном браузере; фиксируется в APP-02).
- Переключение вкладки: активная Fallback-вкладка может оставаться живой до таймаута; при
  превышении `max_live_fallback_instances` выгружается самый старый **неактивный** Fallback.
- Таймер простоя: неактивный Fallback с `now - last_active_at >= fallback_idle_timeout_secs`
  → `Suspend`. Тик приходит из app раз в секунду.
- `UrlRouter` вызывается при каждой навигации; ручной pin вкладки имеет приоритет над
  доменными списками (кроме `wasm://`/`.wasm`).

### 4.3. Навигация: последовательность (NativeLight)

```text
Пользователь ввёл URL / кликнул ссылку / нажал «Назад»
  │
  ▼
app → TabManager::navigate(tab, url) ──► RouteDecision = Use(NativeLight)
  │        (новая generation; история обновляется по правилам §4.4)
  ▼
TabEffect::CreateEngine/EnsureEngine(NativeLight, generation) → NativeEngine::load(url)
  │
  ▼
NativeEngine::load → TabAction::Fetch(FetchRequest { request_id, url, kind: Document })
  │
  ▼
app: NetHandle::fetch(NetJob { tab_id, generation, request_id, url, kind })
  │   (UI-поток свободен)
  ▼
browser-net (tokio): blocklist → reqwest(rustls) → лимиты/редиректы → NetEvent::Finished
  │  proxy/callback → UserEvent::Net → UI-поток
  ▼
app сверяет (tab_id, generation, request_id) и наличие вкладки → устаревшее отбрасывает
  │
  ▼
NativeEngine::on_fetch_result(request_id, result)
  ├─ Err(NetError) → конечный автомат вкладки: экран ошибки (ErrorState), lifecycle Active/Crashed
  ├─ Ok(resource): parse → style → layout → первый кадр → TabAction::Stay/Redraw/Batch(Fetch CSS/IMG)
  │        └─ SPA-эвристика сработала → TabAction::EscalateToFallback { url, reason }
  └─ Ok(не HTML) → TabAction::UnsupportedContent { url, content_type } (хост предлагает Fallback)
  │
  ▼
app применяет политику: auto_escalate_spa ? переключить движок : показать баннер
```

### 4.4. История вкладки (FR-14, P1)

- `HistoryEntry { url, engine_kind, scroll_y, title }`; хранится `Vec` + индекс текущей записи.
- Новый переход (ввод URL, клик по ссылке, `Navigate`) обрезает forward-часть и добавляет
  запись с движком из `RouteDecision`.
- **Ручное переключение режима** (кнопка «Полный режим» / `toggle_mode`) и **авто-эскалация**
  перезагружают текущий URL в другом движке и **заменяют** `engine_kind` текущей записи (новая
  запись не создаётся, `scroll_y` сбрасывается в 0).
- Назад/Вперёд: переход к соседней записи; если её `engine_kind` отличается от текущего —
  движок пересоздаётся/загружается в нужном режиме; для NativeLight восстанавливается
  `scroll_y`.
- Переход `NativeLight → Fallback` по кнопке «Назад» разрешён и не считается ошибкой.

---

## 5. Маршрутизация (`UrlRouter`, FR-03, FR-06)

Порядок решения (`UrlRouter::decide(url, ctx)`):

1. **Нормализация/схема.**
   - `wasm://<name>` (где `<name>` соответствует `^[a-z0-9][a-z0-9-]{0,62}$`) → `Use(WasmApp)`.
   - `file://…` с расширением `.wasm` (без учёта регистра) → `Use(WasmApp)`.
   - `file://…` с расширением `.html/.htm/.xhtml/.txt` → `Use(NativeLight)` (локальные
     фикстуры; читает `browser-net` как локальный файл).
   - `https://…` → к шагу 2.
   - `http://…` → `Redirect("https://…")` (авто-апгрейд; https→http при редиректах запрещён).
   - Похоже на голый хост (`example.com`, `localhost:8080/x`) → `Redirect("https://…")`.
   - Иные схемы (`ftp:`, `javascript:`, `data:`, `mailto:` и т.п.) или невалидный URL →
     `Reject { reason }`.
2. **Ручной pin вкладки** (`tab_override = Some(kind)`): для `wasm://`/`.wasm` игнорируется
   (всегда `WasmApp`); иначе `Use(kind)`.
3. **`native_pin_domains`** (suffix-match по хосту) → `Use(NativeLight)`.
4. **`fallback_domains`** (suffix-match по хосту) → `Use(Fallback)`.
5. Иначе → `Use(NativeLight)`.
6. **Пост-загрузочная SPA-эвристика** (только NativeLight, см. §5.1): движок возвращает
   `EscalateToFallback { url, reason }`; хост решает автоматически или баннером.

Suffix-match: `youtube.com` матчит `youtube.com` и `a.youtube.com`, не матчит `notyoutube.com`;
хосты сравниваются в нижнем регистре, порт отбрасывается.

### 5.1. SPA-эвристика (чистая функция в `browser-core`)

`engine-native` после парсинга/построения DOM вычисляет `SpaSignals` и вызывает
`browser_core::routing::is_spa_stub(&signals, &config.routing) -> Option<SpaReason>`:

```rust
pub struct SpaSignals {
    pub visible_text_chars: usize,        // видимый текст body после схлопывания пробелов, без script/style/noscript
    pub external_script_count: usize,     // <script src=...>
    pub inline_script_bytes: usize,       // суммарный размер inline <script>
    pub has_spa_root_marker: bool,        // #root, #app, #__next, #__nuxt, #svelte, [data-reactroot]
    pub noscript_mentions_js: bool,       // <noscript> упоминает javascript / "включите javascript"
    pub parse_incompatible: bool,         // парсер вернул несовместимость/сработал лимит глубины
    pub oversized_dom_truncated: bool,    // DOM обрезан лимитом узлов/глубины
}
```

Правило (значения по умолчанию): эскалация, если `parse_incompatible` ИЛИ
(`visible_text_chars < spa_min_text_chars` И ( `external_script_count >= 1` ИЛИ
`inline_script_bytes >= 4096` ИЛИ `has_spa_root_marker` ИЛИ `noscript_mentions_js` )).

Порог `spa_min_text_chars` (по умолчанию 200) настраивается в `config.toml`. Все сигналы и
правило покрываются unit-тестами в `browser-core` (без blitz) и интеграционными фикстурами
в `engine-native` (`spa_shell.html`, `spa_noscript.html`, `text_short_no_spa.html`).

---

## 6. Рендер-конвейер (`browser-render`, PC2)

### 6.1. Поверхность и оболочка

- `Renderer::new(window, surface…)` создаёт `wgpu::Instance`/`Adapter`/`Device`/`Queue`/`Surface`
  для окна `tao`. Обрабатывает resize, scale factor, потерю поверхности (`SurfaceError::Lost`
  → пересоздать; `Outdated` → reconfigure; фатальная ошибка → экран ошибки GPU, см. §8).
- Оболочка (chrome) рисуется в верхней части окна: полоса вкладок (до 20 вкладок, кнопка «+»,
  крестик закрытия), кнопки «◀ Назад», «▶ Вперёд», «⟳ Обновить», переключатель «Light/Full»,
  адресная строка, баннер эскалации/ошибок, оверлей телеметрии, экраны ошибок/crash.
- **Решение по технике отрисовки оболочки** (REN-01, таймбокс 1 день): либо собственные
  примитивы `wgpu`/`vello` + текст через `parley`, либо `egui`+`egui-wgpu`, совместимый с
  выбранной версией `wgpu`. Выбор и версии фиксируются в `DECISIONS.md` (D-02x). Критерий:
  кнопки/текст/hit-testing работают, версия `wgpu` едина в workspace.
- `browser-render` отдаёт `Rect`-хит-боксы оболочки (в логических пикселях) и API hit-testing
  `hit_test(pos) -> ChromeHit`; `app` связывает попадания с действиями.

### 6.2. Контент NativeLight — шов `ContentLayer`

- `browser-render` определяет трейт `ContentLayer` (в `browser-render::layer`):
  - `resize(viewport: PhysicalSize, scale: f32)`;
  - `paint(&mut self, ctx: &mut ContentCtx<'_>)` — нарисовать контент в viewport-регион
    (передан `wgpu` device/queue и target view; регион задаётся в `ContentCtx`);
  - `wants_redraw() -> bool` — есть ли изменения с прошлого кадра.
- `engine-native` реализует `ContentLayer` для `NativeEngine` (через штатный рендерер `blitz`
  либо собственный проход по layout blitz — что решит `NAT-01`/`DEP-03`). Единственное место
  связи PC1↔PC2 — этот трейт; изменения — через ACK.
- `app`/`Renderer` компонует кадр: фон → `ContentLayer::paint` активной NativeLight-вкладки
  (в прямоугольник viewport) → оболочка/оверлей/баннер сверху.
- **План Б** (если blitz-рендерер не стыкуется с общим `wgpu` за 1 день после M2-старта):
  `engine-native` строит упрощённый layout (html5ever DOM → ограниченный CSS → taffy → parley)
  и отдаёт `Scene`/`ContentLayer` в `browser-render`; фиксируется в `DECISIONS.md`.

### 6.3. Контент WasmApp — `LaidOutTree`

- `ui-tree` (PC3) валидирует `UiTree` и строит `LaidOutTree` через `taffy` (раскладка) и
  `parley`/метрики шрифта (измерение текста), с координатами/размерами каждого узла и
  `hit_test(x, y) -> Option<NodeId>` (логические пиксели относительно viewport контента).
- `browser-render` содержит `WasmUiPainter`, который рисует `&LaidOutTree` (фон/рамки/текст/
  кнопки) в том же viewport. `app` берёт `LaidOutTree` у `WasmEngine` и передаёт painter'у.
- WasmApp-контент поддерживает вертикальную прокрутку: `app` передаёт `on_scroll` в движок;
  `engine-wasm` смещает viewport-смещение при раскладке/отрисовке (по согласованию UI-02/APP-08).

### 6.4. Ошибки и служебные экраны

`browser-render`/`app` рисуют встроенные экраны (простые текстовые сцены с кнопками):
- **Сетевая/парсерная ошибка**: заголовок, причина (`NetError`/`EngineError`), кнопки
  «Повторить» и (если применимо) «Открыть в Fallback».
- **Неподдерживаемый MIME**: сообщение + «Открыть в Fallback» / «Отмена».
- **Wasm Crashed**: «Компонент остановлен», причина (trap/fuel/epoch/limits), «Перезапустить».
- **Ошибка GPU**: понятное сообщение, опционально программный fallback (если включён); при
  невозможности — фатальное окно с текстом (без паники).

---

## 7. Память и выгрузка (FR-08, §4.4 ТЗ)

| Объект | Когда освобождается | Что сохраняется |
| --- | --- | --- |
| `Fallback` при закрытии вкладки | `Drop(FallbackEngine)` / `destroy()` сразу | ничего (вкладка удалена) |
| `Fallback` по простою | `now - last_active_at >= fallback_idle_timeout_secs` → `suspend()` | `url`, история, метрики |
| `Fallback` при превышении лимита | при создании/активации нового Fallback, если живых > `max_live_fallback_instances` → самый старый **неактивный** `suspend()` | `url`, история |
| `NativeLight` при уходе с вкладки | временные крупные GPU-текстуры могут освобождаться (`suspend`); DOM/текст остаются для быстрого возврата | DOM, scroll, история |
| `WasmApp` при закрытии | воркер останавливается, компонент/store уничтожаются | — |
| Запросы `browser-net` | при закрытии вкладки/новой навигации: `cancel(tab_id, …)`; ответы с устаревшей `generation` игнорируются | — |

`TabManager` ведёт учёт `live_fallback: usize`; в телеметрии — поле «активных Fallback».
Фактический RSS (включая дочерние процессы WebView2 `msedgewebview2.exe` и т.п.) снимает
`app` через `sysinfo` (сумма RSS текущего процесса и его потомков).

---

## 8. Обработка ошибок и граничные случаи (ТЗ §5)

| Сценарий | Поведение |
| --- | --- |
| DNS/TLS/таймаут/отказ соединения | `NetError` → экран ошибки во вкладке с причиной и «Повторить»; TLS-сертификат не игнорируется; https→http редирект запрещён |
| Ответ > `max_html_bytes` | чтение тела прерывается, `NetError::TooLarge` → экран ошибки; для подресурсов > `max_resource_bytes` — ресурс пропускается с записью в лог |
| Не HTML/текст (MIME) | `NetEvent` с `content_type`; `engine-native` → `TabAction::UnsupportedContent` → предложение «Открыть в Fallback» / «Отмена» |
| Битый/глубоко вложенный HTML | лимиты глубины/узлов в `engine-native`; при несовместимости — `EscalateToFallback` (или экран ошибки, если эскалация недоступна) |
| Ошибка `wgpu` | лог с описанием; пересоздание поверхности; при неудаче — экран ошибки GPU |
| Z-order конфликт `wgpu` ↔ `wry` | перевод на `fallback_window_mode = "separate"` (или auto → separate) с записью в `DECISIONS.md` |
| `drop(wry)` не возвращает RAM | зафиксировать в отчёте ПМИ; Фаза 2 — процесс-хост Fallback |
| Wasm trap / бесконечный цикл / цикличный `ui-tree` | `engine-wasm` → `Crashed`, экран «Компонент остановлен» + «Перезапустить»; остальные вкладки живы |
| Закрытие вкладки во время загрузки | `cancel` запросов; поздние `NetEvent` отбрасываются по `TabId`/`generation`/`request_id` |
| Создание > 20 вкладок | отказ, сообщение в статус-строке/баннере; без паники |
| Паника в движке (не была перехвачена) | изолировать (`catch_unwind` на границе вызова движка в `app` — только UI-поток), перевести вкладку в `Crashed` с кнопкой перезапуска; запись в лог |

---

## 9. Безопасность

- **Сеть**: TLS только `rustls` с проверкой сертификатов; редиректы вручную, максимум
  `max_redirects`; запрет downgrade `https→http`; лимиты размера тела; User-Agent по умолчанию
  `hybrid-browser/<version>`; блоклист до выполнения запроса и на каждом редиректе.
- **Wasm**: только компонентная модель; никаких WASI preopens/сокетов/env; лимиты памяти,
  `fuel`, epoch-таймаут; валидация `ui-tree` до раскладки (циклы, висячие индексы, лимиты
  узлов/строк, конечность/неотрицательность размеров); падение гостя не роняет хост.
- **HTML/CSS**: запрет `unsafe` в парсере/лейауте; лимиты глубины/числа узлов; никакого
  исполнения JS в NativeLight (`<script>` игнорируется); внешние ссылки только http/https/
  wasm/file по роутеру.
- **Файловая система**: `wasm://<name>` не допускает `..`/слэшей/абсолютных путей; `file://`
  читает только локальные файлы, разрешённые схемой (html/txt/wasm) — без выхода за пределы
  не требуется, т.к. это явный ввод пользователя.
- **Конфиг**: при отсутствии/ошибке файла — значения по умолчанию + предупреждение в лог,
  без паники. `config.toml` не коммитится.
- **Логи**: не писать тела страниц/куки/токены; только URL (без query-секретов? допустимо
  логировать host+path), тайминги, коды ошибок.

---

## 10. Телеметрия и наблюдаемость (FR-13)

Оверлей (клавиша `F12`, стартовое состояние = `ui.show_telemetry_overlay`) показывает:
`EngineKind`, `network_ms`, `parse_and_layout_ms`, `first_frame_ms`,
`blocked_requests`, `estimated_memory_bytes` (RSS процесса + потомков), `live_fallback_instances`.
Также в статусной строке/оверлее — `lifecycle`, `generation`, причина последней эскалации.

- `tracing` + `tracing-subscriber` (env-filter через `RUST_LOG`, по умолчанию `info`); каждый
  лог ключевых стадий — с полем `tab_id` и `generation`.
- Метрики вкладки хранятся в `TabMetrics` (`browser-core`); `engine-native` заполняет
  `network_ms` (из `NetTimings.total_ms`), `parse_and_layout_ms`, `first_frame_ms`;
  `engine-wasm` — время вызова `render`/`on-event`; `browser-net` — `blocked_requests`.

---

## 11. Конфигурация (FR-17)

Полный справочник полей и значений по умолчанию — в `03-CONTRACTS.md` §6. Кратко:
- поиск файла: `--config <path>` → `./config.toml` → `<exe_dir>/config.toml` → значения по
  умолчанию; первый найденный используется;
- относительные пути (`blocklist_path`, `apps_dir`) разрешаются от каталога конфига;
- ошибки парсинга TOML → предупреждение и значения по умолчанию (либо отказ запуска с
  понятным сообщением — фиксируется в CORE-01; рекомендуется fallback на defaults + warning);
- неизвестные поля игнорируются (`#[serde(default)]`, без `deny_unknown_fields`), чтобы
  разные версии ПК не ломали конфиг друг друга.

---

## 12. CLI (ориентир, фиксируется в APP-01)

```text
hybrid-browser [--config <path>] [--url <url>] [--benchmark <file>] [--version] [--help]
```

- `--url <url>` — открыть URL в первой вкладке при старте (иначе стартовая страница-подсказка
  или пустая вкладка).
- `--benchmark <file>` — P2 (`APP-09`): последовательно открыть URL из файла (формат
  `docs/benchmark_urls.txt`), записать метрики в CSV/JSON в `docs/reports/` (или указанный
  `--out`).
- Коды возврата: `0` — нормальное завершение, `1` — ошибка запуска (конфиг/GPU/окно).

---

## 13. Что сознательно упрощено в MVP (и почему это допустимо)

- Только один документ + CSS/изображения в NativeLight; вложенные iframe, WebFonts, сложный
  CSS (grid/subgrid/animations) — best-effort средствами blitz. SPA → Fallback.
- Нет JS в NativeLight и нет синхронизации сессий с Fallback.
- Нет вкладок-«дерева», закладок, загрузок, PDF, DevTools.
- WasmApp: три вида узлов (`container`, `text`, `button`), плоская арена, без изображений и
  ввода текста; вертикальный скролл — простой сдвиг сцены.
- Сеть: один тип запроса (GET), без куки-банка и кеша (P2), без HTTP-кеша.
- Оболочка: системные примитивы, без анимаций и кастомных тем.
