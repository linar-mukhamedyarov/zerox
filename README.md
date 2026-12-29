# hybrid-browser — MVP гибридного браузера (план и рабочее пространство)

Репозиторий проекта **hybrid-browser**: лёгкое нативное Rust-ядро (HTML/CSS без JS), ленивый
системный WebView как Fallback и Wasm/GPU-приложения (Component Model + WIT) поверх общего
пайплайна раскладки и отрисовки.

> **Текущее состояние репозитория:** только планирование и контрактные заготовки.
> Кода крейтов ещё нет — его создаёт PC1 на задаче `BOOT-01` (см. `docs/05-TASKS.md`).
> Полное ТЗ — [`docs/00-TZ.md`](docs/00-TZ.md).

Работа ведётся **с трёх ПК тремя разными агентами**. Чтобы не мешать друг другу, в репозитории
зафиксированы: карта владения файлами, контракты, порядок ветвления и слияния, живые файлы
статуса и протокол передачи работы.

---

## Карта документации (порядок чтения для агента)

| # | Файл | Что внутри |
| --- | --- | --- |
| 1 | [`AGENTS.md`](AGENTS.md) | **Обязательные правила для любого агента на любом ПК**: старт/конец сессии, запреты, формат отчёта |
| 2 | [`docs/00-TZ.md`](docs/00-TZ.md) | Исходное ТЗ v1.0 (источник истины по требованиям) |
| 3 | [`docs/01-PLAN.md`](docs/01-PLAN.md) | Мастер-план: цели, вехи M0–M7, календарь по дням для 3 ПК, критический путь, Go/No-Go |
| 4 | [`docs/02-ARCHITECTURE.md`](docs/02-ARCHITECTURE.md) | Архитектура: крейты, потоки, жизненные циклы, рендер-конвейер, маршрутизация, память, ошибки |
| 5 | [`docs/03-CONTRACTS.md`](docs/03-CONTRACTS.md) | Контракты API (`browser-core`), WIT, `ui-tree`, конфиг, процесс изменения контракта |
| 6 | [`docs/04-WORKSTREAMS.md`](docs/04-WORKSTREAMS.md) | Разделение на 3 рабочих потока, матрица владения путями, швы интеграции |
| 7 | [`docs/workstreams/PC1.md`](docs/workstreams/PC1.md), [`PC2.md`](docs/workstreams/PC2.md), [`PC3.md`](docs/workstreams/PC3.md) | Детальный план каждого ПК по дням и задачам |
| 8 | [`docs/05-TASKS.md`](docs/05-TASKS.md) | Реестр всех задач: ID, приоритет, владелец, зависимости, критерии приёмки |
| 9 | [`docs/06-GIT-WORKFLOW.md`](docs/06-GIT-WORKFLOW.md) | Git-протокол для 3 ПК: remote, ветки, коммиты, ревью, слияние, конфликты, релизы |
| 10 | [`docs/07-TESTING-AND-ACCEPTANCE.md`](docs/07-TESTING-AND-ACCEPTANCE.md) | Тесты по крейтам, фикстуры, сценарий ПМИ, замеры, критерии Go/No-Go |
| 11 | [`docs/08-RISKS.md`](docs/08-RISKS.md) | Реестр рисков с триггерами, владельцами и планами Б/В |
| 12 | [`docs/09-COORDINATION.md`](docs/09-COORDINATION.md) | Ежедневный регламент 3 ПК: статусы, хендоффы, блокеры, решения, эскалация |
| 13 | [`docs/DECISIONS.md`](docs/DECISIONS.md) | Журнал решений (ADR-lite), ведёт PC1; начальные решения D-001…D-012 |
| 14 | [`docs/CHECKPOINTS.md`](docs/CHECKPOINTS.md) | Чек-листы вех M0–M7 и факты их прохождения (ведёт PC1) |
| 15 | [`docs/status/PC1.md`](docs/status/PC1.md), [`PC2.md`](docs/status/PC2.md), [`PC3.md`](docs/status/PC3.md) | Живой статус каждого ПК (каждый редактирует только свой файл) |
| 16 | [`docs/handoffs/TEMPLATE.md`](docs/handoffs/TEMPLATE.md) | Шаблон хендоффа между ПК |
| 17 | [`docs/benchmark_urls.txt`](docs/benchmark_urls.txt) | Контрольный набор URL для ПМИ (владелец PC3) |
| 18 | [`docs/test_report_template.md`](docs/test_report_template.md) | Шаблон отчёта ПМИ (итог — `docs/reports/test-report.md`) |

Контрактные заготовки уже в репозитории:
[`wit/browser-ui.wit`](wit/browser-ui.wit), [`config.example.toml`](config.example.toml),
[`assets/blocklist.txt`](assets/blocklist.txt), [`scripts/check.ps1`](scripts/check.ps1),
[`scripts/check.sh`](scripts/check.sh).

---

## Три ПК — три рабочих потока

| ПК | Роль | Владеет (кратко) | Подробно |
| --- | --- | --- | --- |
| **PC1** | Интегратор · Ядро · Сеть · NativeLight | `crates/browser-core`, `crates/browser-net`, `crates/engine-native`, `assets/blocklist.txt`, корневой `Cargo.toml`/`Cargo.lock`, `DECISIONS.md`, `CHECKPOINTS.md` | [`docs/workstreams/PC1.md`](docs/workstreams/PC1.md) |
| **PC2** | Оболочка · Рендер · Fallback | `crates/browser-render`, `crates/engine-fallback`, `crates/app`, `crates/app` CLI, `README.md` (платформенный раздел) | [`docs/workstreams/PC2.md`](docs/workstreams/PC2.md) |
| **PC3** | Wasm/GPU-рантайм · `ui-tree` · Демо · ПМИ | `crates/engine-wasm`, `crates/ui-tree`, `wit/`, `examples/`, `assets/wasm/`, `scripts/bench/`, `docs/reports/`, `docs/benchmark_urls.txt`, `docs/test_report_template.md` | [`docs/workstreams/PC3.md`](docs/workstreams/PC3.md) |

Полная матрица владения и правила изменения чужих файлов — в
[`docs/04-WORKSTREAMS.md`](docs/04-WORKSTREAMS.md).

---

## Плановый результат MVP (из ТЗ)

- Нативное окно: вкладки (до 20), адресная строка, «Назад» / «Вперёд» / «Обновить» / переключатель
  режима Light ↔ Full, оверлей телеметрии.
- Три движка за одним трейтом `TabEngine`: `NativeLight` (blitz), `Fallback` (ленивый `wry`),
  `WasmApp` (`wasmtime` Component Model).
- `UrlRouter` + SPA-эвристика + ручной pin; сеть `tokio`/`reqwest`/`rustls` с лимитами и блокировкой
  трекеров; выгрузка Fallback по закрытию, простою и лимиту живых экземпляров.
- Демо `demo-wasm-app` (Rust, `wasm32-wasip2`) + негативные `.wasm`-фикстуры.
- Отчёт ПМИ с замерами против Chromium и решением **Go / Pivot / No-Go**, тег `v0.1.0-mvp`.

Календарь: 14 рабочих сессий (дней) с параллельной работой на 3 ПК, вехи M0–M7 — см.
[`docs/01-PLAN.md`](docs/01-PLAN.md).

---

## Что нужно сделать владельцу до старта (kickoff checklist)

1. ~~Подтвердить целевую ОС MVP~~ — **подтверждено: Windows 11 x64** (`DECISIONS.md`, D-001,
   статус «Принято»). Платформенно-зависимые задачи (окно, `wry`, замеры RSS, финальная
   приёмка) выполняются на ПК с Windows 11 x64; ПК на другой ОС (если есть) работают над
   переносимыми крейтами.
2. **Создать удалённый репозиторий** (private GitHub/GitLab/Gitea или bare-репозиторий в сети)
   и выполнить со стороны текущего репозитория:
   ```bash
   git remote add origin <URL>
   git push -u origin main
   ```
   Далее каждый ПК клонирует репозиторий и настраивает своё имя автора коммитов (`PC1 Agent`,
   `PC2 Agent`, `PC3 Agent`), см. [`docs/06-GIT-WORKFLOW.md`](docs/06-GIT-WORKFLOW.md).
3. **Установить на каждом ПК одинаковый Rust stable** (после `BOOT-01` версия фиксируется в
   `rust-toolchain.toml`); PC3 дополнительно: `rustup target add wasm32-wasip2`.
4. На каждом ПК дать агенту стартовый промпт: «Прочитай `AGENTS.md` и работай как PC-N по
   `docs/workstreams/PCN.md`». Заполнить `docs/status/PCN.md` при первом запуске.

---

## Отклонения/уточнения относительно ТЗ (зафиксированы в `DECISIONS.md`)

- **D-002**: добавлен крейт `crates/ui-tree` (модель WIT-типов, валидация, раскладка `taffy`,
  hit-testing) — чтобы `engine-wasm` и `browser-render` не зависели друг от друга напрямую.
- **D-006/D-007**: схема `wasm://<name>` разрешается в `<wasm.apps_dir>/<name>.wasm`
  (добавлено поле `[wasm].apps_dir`); добавлены лимиты `max_label_bytes`, `call_timeout_ms`,
  `max_resource_bytes` со значениями по умолчанию.
- **D-003**: сеть только через `browser-net`; движки не блокируют UI-поток и запрашивают
  загрузку через `TabAction::Fetch` (уточнение «справочного каркаса» из ТЗ §4.3).
- **D-005**: `fallback_window_mode`: `"embedded_or_separate"` = auto (пробуем embedded, при
  конфликте z-order — отдельное управляемое окно), плюс явные `"embedded"` / `"separate"`.

Все остальные требования ТЗ §2–§9 остаются в силе без изменений.
