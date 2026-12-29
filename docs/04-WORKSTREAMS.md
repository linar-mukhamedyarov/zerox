# 04. Рабочие потоки и матрица владения

Здесь — «кто чем владеет» и «как потоки стыкуются». Детальные планы по дням — в
`docs/workstreams/PC1.md`, `PC2.md`, `PC3.md`. Реестр задач — `docs/05-TASKS.md`.

---

## 1. Матрица владения путями

Статус: **В** — владелец (может менять напрямую, ревьюит чужие запросы); **Ч** — читает и
использует, меняет только через хендофф владельцу; **—** — не трогает.

| Путь | PC1 | PC2 | PC3 | Примечание |
| --- | --- | --- | --- | --- |
| `AGENTS.md` | В | Ч | Ч | Правила; меняет PC1 по согласованию |
| `README.md` | В | Ч | Ч | Итог — `INFRA-02` (PC1); PC2 даёт платформенный раздел хендоффом |
| `.gitignore`, `.gitattributes` | В | Ч | Ч | Меняет PC1 |
| `Cargo.toml` (корень), `Cargo.lock`, `rust-toolchain.toml`, `.cargo/config.toml` | В | — | — | Только PC1; запросы зависимостей — хендоффом |
| `config.example.toml` | В | Ч | Ч | Контракт; изменения через ACK |
| `scripts/check.ps1`, `scripts/check.sh` | В | Ч | Ч | Локальный quality gate |
| `crates/browser-core/**` | В | Ч | Ч | Контракт; чужие правки — только хендофф + ACK |
| `crates/browser-net/**` | В | Ч | — | API для app; wire-типы — в `browser-core` |
| `crates/engine-native/**` | В | Ч | — | Реализует `browser_render::ContentLayer` |
| `assets/blocklist.txt` | В | — | Ч | Формат доменов — в шапке файла |
| `tests/fixtures/html/**`, `tests/fixtures/css/**`, `tests/fixtures/images/**` | В | Ч | Ч | HTML/CSS/картинки для NativeLight; PC3 использует в ПМИ |
| `crates/browser-render/**` | Ч | В | Ч | Контракт `ContentLayer`, `FrameInput`, `WasmUiPainter`, `ChromeHit` |
| `crates/engine-fallback/**` | Ч | В | — | `wry` |
| `crates/app/**` | Ч | В | Ч | Точка сборки всего; интеграционные правки — только PC2 |
| `crates/ui-tree/**` | Ч | Ч | В | Модель/валидация/раскладка/hit-test; публичный API — контракт |
| `crates/engine-wasm/**` | Ч | Ч | В | `wasmtime`, воркер, лимиты |
| `wit/**` | Ч | Ч | В | Изменения WIT — только через ACK PC1+PC2 |
| `examples/**` | — | — | В | `demo-wasm-app`, `wasm-stress` (отдельные workspace) |
| `assets/wasm/**` | Ч | Ч | В | Собранные `.wasm` (демо + стресс-фикстуры), коммитятся |
| `scripts/build-wasm*.ps1/.sh`, `scripts/bench/**` | Ч | Ч | В | Сборка гостей и замеры |
| `docs/00-TZ.md`, `docs/01-PLAN.md`, `docs/02-ARCHITECTURE.md`, `docs/03-CONTRACTS.md`, `docs/04-WORKSTREAMS.md`, `docs/05-TASKS.md`, `docs/06-GIT-WORKFLOW.md`, `docs/07-TESTING-AND-ACCEPTANCE.md`, `docs/08-RISKS.md`, `docs/09-COORDINATION.md` | В | Ч | Ч | План и регламенты; PC1 вносит правки, остальные предлагают хендоффом |
| `docs/workstreams/PC1.md` | В | Ч | Ч | Свой план |
| `docs/workstreams/PC2.md` | Ч | В | Ч | Свой план |
| `docs/workstreams/PC3.md` | Ч | Ч | В | Свой план |
| `docs/status/PC1.md` | В | Ч | Ч | Живой статус, только владелец |
| `docs/status/PC2.md` | Ч | В | Ч | Живой статус, только владелец |
| `docs/status/PC3.md` | Ч | Ч | В | Живой статус, только владелец |
| `docs/DECISIONS.md` | В | Ч | Ч | ADR-lite; предложения — хендоффом PC1 |
| `docs/CHECKPOINTS.md` | В | Ч | Ч | Факты прохождения вех |
| `docs/handoffs/**` | В+Ч | В+Ч | В+Ч | Каждый создаёт новые файлы; ответы — только получатель |
| `docs/benchmark_urls.txt`, `docs/test_report_template.md` | Ч | Ч | В | Созданы на этапе планирования, далее владелец PC3 |
| `docs/reports/**` | Ч | Ч | В | `test-report.md`, `checkpoints`-выдержки, сырые CSV (raw — в `.gitignore`) |
| `scripts/bench/**` | Ч | Ч | В | Замеры RSS/времени/холодного старта |

**Правило сомнения:** если задача требует правки файла из чужой колонки — остановись,
создай хендофф с точным описанием (что, где, зачем, предлагаемый diff/сигнатура) и
продолжай другой задачей. Исключение: срочное исправление сломанного `main` — любой ПК может
сделать минимальный фикс, но обязан сразу уведомить владельца в статусе/хендоффе.

---

## 2. Три потока: миссия, границы, главные результаты

### PC1 — «Ядро · Сеть · NativeLight» (интегратор)

**Миссия:** дать остальным стабильные контракты и ядро, загрузить и отрисоватьNativeLight,
обеспечить безопасную сеть и фильтрацию, интегрировать `main` и провести проект через вехи.

**Ключевые результаты:**
- `browser-core`: типы, `Config`, `UrlRouter`, `is_spa_stub`, `TabManager` (вкладки, история,
  пины, эскалация, выгрузка Fallback).
- `browser-net`: `NetService`/`NetHandle`, HTTPS/редиректы/лимиты/отмена, блоклист.
- `engine-native`: `NativeEngine` (blitz) + `ContentLayer`, скролл/клики/ссылки, лимиты HTML,
  SPA-сигналы, подресурсы (best-effort).
- `Cargo.toml`/`Cargo.lock`/`rust-toolchain.toml`; `DECISIONS.md`; `CHECKPOINTS.md`;
  `docs/06`/`07`/`08`/`09` при необходимости; финальный `README.md`.

**Не делает:** окно, ввод, оболочку, `wgpu`-поверхность (PC2); `wry` (PC2); `wasmtime` (PC3).

### PC2 — «Оболочка · Рендер · Fallback»

**Миссия:** превратить крейты в работающее приложение: окно, ввод, оболочка, композиция
контента на GPU, ленивый Fallback с выгрузкой памяти, телеметрия и экраны ошибок.

**Ключевые результаты:**
- `browser-render`: `Renderer` (wgpu), оболочка (вкладки/кнопки/адресная строка/оверлей/
  баннер), `ContentLayer`, `WasmUiPainter`, экраны ошибок/crash, hit-testing.
- `engine-fallback`: `FallbackEngine` (ленивый `wry`, embedded/separate, destroy/suspend).
- `app`: цикл событий `tao`, CLI/конфиг/логи, `AppState`, слоты движков, `TabManager`-
  интеграция, сетевые события, таймер простоя, телеметрия RSS.
- Платформенный раздел для `README.md` (хендофф PC1).

**Не делает:** контракты `browser-core`, сеть, blitz, wasm-рантайм.

### PC3 — «Wasm/GPU-рантайм · ui-tree · Демо · ПМИ»

**Миссия:** дать песочницу Wasm-приложений с общим пайплайном раскладки, эталонное демо и
негативные фикстуры, а затем объективно измерить MVP и оформить отчёт ПМИ.

**Ключевые результаты:**
- `ui-tree`: типы, валидация (лимиты/циклы/индексы), раскладка `taffy`, `LaidOutTree`,
  `hit_test`, тесты-снапшоты.
- `engine-wasm`: загрузка компонента, воркер, лимиты памяти/`fuel`/epoch, события, рестарт.
- `examples/demo-wasm-app` (интерактивное приложение) + `examples/wasm-stress` (loop/trap/
  cycle/huge/memory) → `assets/wasm/*.wasm` + скрипты сборки.
- `scripts/bench/**` (RSS, холодный старт, тайминги), `docs/benchmark_urls.txt`,
  `docs/reports/test-report.md`, финальное решение Go/Pivot/No-Go.

**Не делает:** `browser-core`/`browser-net`/`app`/`browser-render` (только хендоффы и
интеграционная поддержка через PC2).

---

## 3. Швы интеграции (где встречаются ПК)

| Шов | Кто | Что должно быть согласовано | Когда | Артефакт |
| --- | --- | --- | --- | --- |
| **S1. Контракт `browser-core`** | PC1 → PC2, PC3 | Типы, `TabEngine`, `TabAction`, `FetchRequest`, `FetchedResource`, `NetError`, `Config`, `TabManager` effects | День 1–2, `CORE-02` | `03-CONTRACTS.md` §2–3, ACK в статусах PC2/PC3 |
| **S2. `browser-net` ↔ `app`** | PC1 → PC2 | `NetService::start`, `NetHandle::fetch/cancel`, `NetEvent`, как app доставляет события в цикл (`EventLoopProxy`) | День 2–3, `NET-01` | `03-CONTRACTS.md` §3 + пример в `crates/browser-net/examples/` или doc-тест |
| **S3. `engine-native` ↔ `browser-render`** | PC1 ⇄ PC2 | `ContentLayer`, `ContentCtx`, порядок вызовов `resize`/`paint`, scissor/viewport, кто владеет текстурой/девice | День 3, `NAT-01`/`REN-03` | `03-CONTRACTS.md` §4, демо-фикстура в окне |
| **S4. `engine-wasm`/`ui-tree` ↔ `app`/`browser-render`** | PC3 ⇄ PC2 | API `WasmEngine` (`load`, `poll`, `laid_out_tree`, `scroll_y`, `restart`), `WasmUiPainter`, `hit_test` с учётом scroll, кто хранит `LaidOutTree` | День 5–7, `WASM-04`/`WASM-05`/`REN-04`/`APP-08` | `03-CONTRACTS.md` §5, §7; демо `wasm://demo-app` в `app` |
| **S5. `engine-fallback` ↔ `app`** | PC2 (внутренний) | Как app передаёт окно/`HasWindowHandle`, режим `embedded`/`separate`, кто показывает/скрывает окно | День 5–6, `FB-01`/`FB-02` | `engine-fallback` README/док-комментарии |
| **S6. События ввода/координаты** | PC2 (внутренний) + PC1/PC3 | Логические пиксели контента, `scale_factor`, `Viewport`, `scroll_y`, координаты клика | День 3–4 (`NAT-02`), День 7 (`APP-08`) | `03-CONTRACTS.md` §2 (`on_click`, `Viewport`) |
| **S7. ПМИ и баг-репорты** | PC3 → PC1, PC2 | Формат баг-репорта, приоритеты, кто чинит; единая release-сборка | День 9–12 | `docs/status/PC3.md` (раздел «Баги»), `docs/reports/test-report.md` |

**Правило шва:** прежде чем писать код на своей стороне шва, стороны обмениваются коротким
хендоффом с точным примером вызова (5–15 строк кода). После интеграции шва пример
вносится в `03-CONTRACTS.md` (или в doc-комментарий крейта-владельца).

---

## 4. Временная шкала потоков (сводно, по дням)

| День | PC1 | PC2 | PC3 |
| --- | --- | --- | --- |
| 1 | BOOT-01, DEP-01/03, CORE-01, CORE-02 draft | DEP-02, REN-01, APP-01 | DEP-04, UI-01, DEMO-01 каркас, QA-02 |
| 2 | CORE-02 freeze, CORE-03, CORE-04, NET-01 | REN-01/02, APP-01 | UI-01/02, WASM-01, WASM-03 |
| 3 | NET-01, NAT-01/02 | REN-02/03, APP-02 | UI-02, WASM-01/02/04, DEMO-01/02 |
| 4 | NAT-02/03/04, NET-03 | APP-02/03/04 | WASM-01…04, DEMO-01 |
| 5 | NAT-04/05, NET-02, CORE-04 | FB-01, APP-04, REN-04 | WASM-02/04/05, DEMO-01, QA-01 |
| 6 | CORE-04, NET-02 | FB-02, REN-04/05 | WASM-05, DEMO-02, QA-01/02 |
| 7 | CORE-05 | APP-05, APP-08, REN-05 | WASM-05, QA-06, QA-01 |
| 8 | стабилизация, ADR, mid-point | APP-06, APP-07, REN-06 | QA-06, QA-03 подготовка |
| 9 | NAT-06, багфиксы | багфиксы, полировка | QA-03 пробный прогон |
| 10 | триаж, P0/P1 | P0/P1 | QA-03 завершение, баг-лист |
| 11–12 | P0/P1 фиксы, ревью | P0/P1 фиксы | QA-04/05 ПМИ, отчёт |
| 13 | INFRA-02 README, чистая сборка | P2/багфиксы | QA-05 перепрогон, демо |
| 14 | тег `v0.1.0-mvp`, Phase 2 backlog | демо-запись | финальный отчёт, решение |

---

## 5. Что каждый ПК обязан и не имеет права делать

**Все:**
- Обязаны: вести свой статус, синхронизировать `main` перед задачей, писать тесты, читать
  `DECISIONS.md`, следовать `06-GIT-WORKFLOW.md`.
- Не имеют права: править чужое без хендоффа; менять контракт без ACK; пушить в `main`
  сломанную сборку; брать P2 при открытых P0/P1; выходить за рамки ТЗ.

**PC1 дополнительно:**
- Обязан: поддерживать `main` зелёным, вносить ACK-изменения в контракты и `DECISIONS.md`,
  обновлять `CHECKPOINTS.md` после каждой вехи, инициировать перепланирование при срыве.
- Не имеет права: единолично менять WIT или API `browser-render`/`ui-tree` без ACK владельцев.

**PC2 дополнительно:**
- Обязан: держать `app` собираемым с актуальными версиями крейтов из `main`, обеспечивать
  видимость прогресса (скриншоты/логи в статусе), измерять RSS Fallback на целевой ОС.
- Не имеет права: встраивать сеть/бизнес-логику в обход `browser-core`/`browser-net`; тащить
  `wry`/`wasmtime`/`blitz` в `browser-render`.

**PC3 дополнительно:**
- Обязан: держать `engine-wasm` свободным от сети/ФС-доступа гостя, фиксировать импорты
  `demo-app.wasm`, проводить замеры на **release**-сборке целевой ОС, хранить сырые данные в
  `docs/reports/raw/` (в git не коммитятся) и сводные — в `docs/reports/test-report.md`.
- Не имеет права: подгонять методику ПМИ под результат; менять критерии Go/No-Go без
  решения владельца; отключать лимиты песочницы ради «чтобы демо работало».

---

## 6. Резерв и взаимопомощь

- Если свой поток заблокирован или закончился раньше срока — ПК берёт задачи из **своего**
  резерва (Дни 13–14), либо по хендоффу помогает другому ПК в рамках его владения (например,
  PC3 пишет тесты для `browser-net` в ветке PC1? — **нет**: тесты живут в крейте владельца;
  помощь оформляется как хендофф с patch-файлом или парным выполнением через статус).
- Проще всего помогает **PC3** (QA/тесты/скрипты/документация) и **PC1** (интеграция,
  фиксы ядра).
- Переброска задач фиксируется в `docs/status/PCN.md` обоих ПК и (если меняется план) в
  `docs/DECISIONS.md` PC1.
