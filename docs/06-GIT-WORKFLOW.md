# 06. Git-протокол для 3 ПК

Цель — чтобы три агента на разных машинах могли работать параллельно, не ломая `main`, не
теряя работу и не воюя с конфликтами. Схема простая: **trunk-based, короткие ветки, линейная
история, один интегратор контрактов**.

---

## 1. Первичная настройка (один раз на каждом ПК)

### 1.1. Владелец: публикация репозитория (один раз)

Репозиторий уже инициализирован локально (`main`, первый коммит). Нужен общий remote —
рекомендуется **private** репозиторий на GitHub/GitLab/Gitea (или bare-репозиторий на сетевом
диске/сервере):

```bash
# GitHub/GitLab: создать пустой private repo, затем:
git remote add origin <URL>
git push -u origin main
```

> Если репозиторий уже создан с другим именем remote — используйте его. Если remote
> недоступен (ПК в изолированной сети) — см. §9 «Офлайн-режим».

### 1.2. Каждый ПК: клонирование и личность

```bash
git clone <URL> zerox
cd zerox
git config user.name "PC1 Agent"                 # PC1 Agent / PC2 Agent / PC3 Agent
git config user.email "pc1@hybrid-browser.local" # любой уникальный адрес на ПК
git config core.autocrlf false                   # переводы строк — через .gitattributes
git config pull.ff only                          # защита от случайных merge-коммитов в pull
git config rerere.enabled true                   # запоминать разрешения конфликтов
```

- **Имя автора коммитов обязательно отличается по ПК** — по нему видно, кто автор, и PC1
  проверяет `Acked-by`/ответственность.
- Не используйте общий аккаунт git; не коммитьте с `--no-verify` (хуков нет, но правило).
- Windows: при желании `git config --system core.longpaths true` (длинные пути сборки).

### 1.3. Проверка окружения перед первой задачей

```bash
git fetch origin
git switch main && git pull --ff-only
rustc --version && cargo --version     # должно совпадать с rust-toolchain.toml после BOOT-01
pwsh scripts/check.ps1 -Quick          # или bash scripts/check.sh --quick
```

Если версия Rust отличается от `rust-toolchain.toml` — `rustup update` / `rustup toolchain
install <channel>`; PC3: `rustup target add wasm32-wasip2`.

---

## 2. Модель ветвления

- `main` — единственная долгоживущая ветка; всегда зелёная и готова к сборке.
- Рабочие ветки — **короткие** (одна задача, обычно < 1 дня):
  `pcN/<TASK-ID>-<kebab-slug>`, например `pc1/NAT-04-spa-heuristic`,
  `pc2/APP-05-fallback-eviction`, `pc3/WASM-02-sandbox-limits`.
- Долгие ветки запрещены: если задача не влезает в день — делите на подзадачи или
  сливайте частично готовое, не ломающее сборку (за флагом/заглушкой), либо держите WIP в
  ветке и не сливайте до готовности.
- Никаких `develop`/`release` веток. Релиз — тег на `main`.
- После слияния ветку можно удалить (`git branch -d ...`, `git push origin --delete ...`).

---

## 3. Формат коммитов

```
<type>(<scope>): <краткое описание в императиве> [TASK-ID]

<тело: что и почему, 1–5 строк; ограничения/решения; ссылки на хендоффы>

Acked-by: PC2          # только для контрактных изменений, по одному на строку
```

- `type`: `feat`, `fix`, `docs`, `test`, `refactor`, `perf`, `build`, `chore`, `ci`.
- `scope`: имя крейта/зоны (`core`, `net`, `native`, `render`, `fallback`, `wasm`,
  `ui-tree`, `app`, `docs`, `infra`).
- Язык сообщений — **английский**; тело можно коротко по-английски (документация/статусы —
  русский).
- Один коммит = одно логическое изменение; не смешивайте fmt-правки чужих файлов с фичей.
- `TASK-ID` обязателен (кроме `docs`-правок вне задач).
- Примеры:
  ```
  feat(core): add UrlRouter with domain pins and SPA predicate [CORE-03]
  fix(app): drop stale net responses by generation [APP-03]
  feat(wasm): enforce fuel and epoch limits per call [WASM-02]
  docs(handoffs): add contract freeze handoff 002 [CORE-02]
  ```

---

## 4. Рабочий цикл задачи (пошагово)

```bash
# 1. Синхронизация
git fetch origin
git switch main && git pull --ff-only

# 2. Ветка
git switch -c pc2/APP-05-fallback-eviction origin/main

# 3. Работа: коммиты по мере готовности (можно несколько)
git add <files> && git commit

# 4. Перед слиянием: подтянуть свежий main
git fetch origin
git rebase origin/main
#   при конфликтах — см. §6; после rebase обязательно перезапустить проверки

# 5. Проверки
pwsh scripts/check.ps1            # или точечно: cargo test -p <crate> + cargo clippy ...
cargo check --workspace           # обязательно, если менялись публичные API/зависимости

# 6. Если задача контрактная — получить ACK (см. §5) и добавить трейлеры
#    (amend/reset + commit заново, пока ветка не слита)

# 7. Слияние в main (fast-forward, линейная история)
git switch main && git pull --ff-only
git merge --ff-only pc2/APP-05-fallback-eviction
git push origin main
#   если push отклонён (кто-то успел запушить) — вернуться на ветку и повторить с шага 4
git branch -d pc2/APP-05-fallback-eviction
git push origin --delete pc2/APP-05-fallback-eviction   # если ветка пушилась
```

- Промежуточные WIP-коммиты в ветке не возбраняются; перед слиянием историю ветки можно
  «причесать» интерактивным rebase (`git rebase -i origin/main`), **если ветка ещё не
  разделяется с другими ПК**. Если ветку уже кто-то забрал для ревью — не переписывайте её
  без предупреждения (лучше добавить коммит `fixup`/новый коммит).
- Если ветка пушится на remote для ревью:
  `git push -u origin pc2/APP-05-fallback-eviction`; после ревью и rebase — `git push
  --force-with-lease origin pc2/APP-05-fallback-eviction` (только свою ветку!).

---

## 5. Ревью и ACK контрактных изменений

**Когда нужно ACK** (см. `03-CONTRACTS.md` §1):
- изменение публичного API `browser-core`, `browser-net`, `ui-tree`, `browser-render`;
- изменение `wit/**`, `config.example.toml`, корневого `Cargo.toml`/`Cargo.lock`,
  `scripts/check.*`;
- изменение поведения, на которое опирается другой ПК (например, семантика `TabAction`).

**Процедура (асинхронная, без созвонов):**
1. Автор пушит ветку на remote (`git push -u origin pc2/APP-05-...`).
2. Автор создаёт хендофф `docs/handoffs/NNN-from-PC2-to-PC1-contract-<topic>.md` по шаблону:
   что меняется, diff/команда `git diff main...pc2/...`, зачем, миграция для PC1/PC3.
3. Автор пишет в своём статусе: `Ожидает ACK: pc2/APP-05 (PC1, PC3)`.
4. Ревьюер(ы): `git fetch origin`, смотрит `git diff origin/main...origin/pc2/APP-05-...`,
   при необходимости собирает ветку локально (`git switch --detach origin/pc2/...` и
   `cargo check`, затем возвращается на `main`). Пишет в своём статусе и в секции «Ответ»
   хендоффа: `ACK: <branch> @ <sha> — проверено, замечаний нет` или список замечаний.
5. Автор после ACK всех затронутых ПК добавляет в коммит трейлеры (`git commit --amend`
   с `Acked-by: PC1`, `Acked-by: PC3` или отдельным пустым коммитом-фиксацией, если amend
   уже неудобен), ребейзит на `main`, проходит проверки, сливает.
6. Для **срочных** фиксов сломанного `main** ACK не нужен (минимальный фикс), но владелец
   контракта уведомляется в статусе/хендоффе сразу после.

**Кто ревьюит что:**
- `browser-core`/`browser-net`/конфиг: PC2 + PC3 (оба ACK).
- `browser-render` (публичный API/`ContentLayer`): PC1 (+ PC3, если затрагивает `LaidOutTree`).
- `ui-tree`/`wit`: PC2 + PC1.
- `Cargo.toml`/`Cargo.lock`: PC2 + PC3 подтверждают сборку у себя (или достаточно ACK PC2,
  если изменения только wasm-зависимости — решает PC1).

---

## 6. Разрешение конфликтов

Общие правила:
- Всегда сначала `git fetch origin`; ребейзим **свою** ветку на `origin/main`, не мержим
  `main` в ветку (иначе рвётся линейная история).
- Конфликт в **своём** файле — решаешь сам; в **чужом** — не «угадываешь», а смотришь
  статус/хендофф автора; если смысл неясен — пишешь в хендофф и берёшь другую задачу.
- После разрешения конфликта — обязательно пересобрать/прогнать тесты (`cargo check
  --workspace` + `cargo test` затронутых крейтов) и `git add` только реально изменённые файлы.
- `git rerere` включён — повторные конфликты при rebase разрешатся автоматически.

### 6.1. `Cargo.lock`
- Никогда не разрешайте конфликт `Cargo.lock` вручную.
- Практика: при rebase/merge взять версию из `main` и перегенерировать:
  ```bash
  git checkout --ours Cargo.lock 2>/dev/null || git checkout origin/main -- Cargo.lock
  cargo check --workspace          # перегенерирует lock под актуальные зависимости
  git add Cargo.lock
  git rebase --continue            # или git commit
  ```
  (при rebase «наши» и «их» стороны перепутаны: надёжнее `git checkout origin/main -- Cargo.lock`
  и затем `cargo check`.)
- Если у вас в ветке добавлена зависимость, которой нет в `main`, после `cargo check` она
  появится в lock — убедитесь, что версия совпадает с `[workspace.dependencies]`, и что
  `git diff origin/main -- Cargo.lock` содержит только ожидаемые пакеты.
- Массовое обновление lock (`cargo update`) — только через PC1 и только по задаче `DEP-01`.

### 6.2. Корневой `Cargo.toml`
- Его меняет только PC1. Если вашей задаче нужна новая зависимость — хендофф PC1 с
  точным именем/версией/фичами/зачем; PC1 добавляет в `[workspace.dependencies]` и (если
  нужно) в `crates/<...>/Cargo.toml` владельца.

### 6.3. Общие документы (`docs/DECISIONS.md`, `CHECKPOINTS.md`, `05-TASKS.md`, план-доки)
- Их редактирует только PC1; остальные присылают текст хендоффом/в статусе.
- Если конфликт всё же возник (например, PC1 забыл): PC1 берёт `origin/main` как основу и
  вручную переносит свою запись в конец.

### 6.4. Файлы статусов и хендоффы
- `docs/status/PCN.md` — только владелец, конфликтов не бывает.
- `docs/handoffs/*` — новый файл на каждый хендофф (уникальное имя с номером
  `NNN-from-PCn-to-PCm-<topic>.md`); номер = следующий свободный (см. список файлов в
  каталоге после `git fetch`). Ответы дописывает только получатель в секцию «Ответ» в конце
  файла. Если два ПК одновременно заняли номер — побеждает меньший, второй переименовывает
  свой файл (`git mv`) и дописывает фактический номер в статус.

### 6.5. Код в общем крейте
- Одновременная правка одного крейта разными ПК — исключение (только через хендофф). Если
  случилось: ребейзимся, сохраняем **оба** намерения (читаем коммиты обеих сторон
  `git log origin/main..HEAD -- <file>` и `git log HEAD..origin/main -- <file>`), при
  смысловой несовместимости — эскалация владельцу крейта/PC1.

---

## 7. Если `main` сломан

1. Кто первый заметил (упал `check`/`build`/`test` на чистом `main`) — **сразу** пишет в
   свой статус `INCIDENT: main красный @ <sha>, симптом ...` и не сливает новые ветки.
2. Автор последнего коммита (или PC1, если автор недоступен) обязан в течение сессии:
   - либо исправить (ветка `pcN/hotfix-<sha>-<slug>`, минимальный фикс, проверки, слияние),
   - либо откатить: `git revert <sha>` (не `reset --hard`!), проверить `check`, запушить.
3. Если причина неясна — PC1 делает `git bisect` (или временный revert подозрительных
   коммитов) и фиксирует итог в статусе.
4. После восстановления — запись в `DECISIONS.md` (если инцидент показал проблему процесса)
   и в `CHECKPOINTS.md` при необходимости.

---

## 8. Теги, релизы, артефакты

- Тег приёмки: `v0.1.0-mvp` (аннотированный) на коммите M7, пушится `git push origin v0.1.0-mvp`.
- Промежуточные теги по вехам не обязательны; при желании PC1 ставит
  `m0`…`m6` (лёгкие) для удобства отката/сравнения.
- Собранные `.wasm` (`assets/wasm/*.wasm`) коммитятся (небольшие бинарники). Тяжёлые
  артефакты (`target/`, видео-демо, сырые CSV) в git не кладутся: видео — ссылка/файл рядом,
  CSV — `docs/reports/raw/` (в `.gitignore`), сводные таблицы — в `docs/reports/test-report.md`.
- `Cargo.lock` коммитится всегда. `config.toml`, `.env`, токены — никогда.

---

## 9. Офлайн-режим (если нет общего remote)

Если ПК не могут использовать общий сервер:
- Основной носитель синхронизации — **bare-репозиторий на сетевом диске** (если ПК в одной
  сети): `git clone --bare . Z:\git\hybrid-browser.git`, затем `git remote add origin
  Z:/git/hybrid-browser.git` на каждом ПК.
- Либо обмен через `git bundle` (файл на USB/облако):
  ```bash
  # отправитель (со своей веткой/ main)
  git bundle create hybrid-pc2-<date>.bundle main pc2/APP-05-fallback-eviction
  # получатель
  git fetch /path/to/hybrid-pc2-<date>.bundle 'refs/heads/*:refs/remotes/pc2/*'
  ```
  Владелец/PC1 импортирует изменения в `main` вручную (fast-forward/cherry-pick), как в §4.
- В офлайн-режиме ACK-ревью и хендоффы передаются вместе с bundle; статусы обновляются в
  каждом bundle. Ветки не удаляются до подтверждения получения.
- **Не** используйте «копирование папки с файлами» как синхронизацию — теряется история и
  возникают неотслеживаемые конфликты.

---

## 10. Полезные команды

```bash
# Что я сделал за сессию
git log --oneline origin/main@{1}..HEAD

# Чужие изменения с прошлой синхронизации
git log --oneline --stat HEAD@{1}..origin/main

# Посмотреть ветку коллеги без переключения
git fetch origin && git log --oneline --stat main..origin/pc1/NAT-04-spa-heuristic
git diff main...origin/pc1/NAT-04-spa-heuristic

# Отменить незакоммиченное в одном файле
git restore path/to/file

# Исправить сообщение последнего коммита (ветка не слита)
git commit --amend

# Добавить ACK-трейлеры к последнему коммиту
git commit --amend --no-edit --trailer "Acked-by: PC2" --trailer "Acked-by: PC3"

# Кто автор строки/коммита
git blame path/to/file
git show <sha>

# Безопасно откатить опубликованный коммит в main
git revert <sha>
```

---

## 11. Ежедневная синхронизация (ритуал)

1. **Начало сессии:** `git fetch origin && git switch main && git pull --ff-only`; прочитать
   статусы всех ПК и новые `DECISIONS.md`; обновить свой статус («Текущий фокус»).
2. **В течение сессии:** коммитить часто в свою ветку; пушить ветку, если она нужна для
   ревью/хендоффа; при блокировке — сразу статус + хендофф.
3. **Конец сессии:** убедиться, что всё ценное закоммичено и (если задача завершена) слито в
   `main`; обновить `docs/status/PCN.md` (Готово с SHA, В работе, Блокеры, Следующие шаги,
   Входящие/исходящие хендоффы); `git add docs/status/PCN.md && git commit -m "docs(status):
   update PCN status [STATUS]" && git push origin main` (статус — единственный допустимый
   прямой коммит в `main`, кроме экстренных фиксов; он не контрактный и не ломает сборку).
4. **PC1** дополнительно обновляет `CHECKPOINTS.md` при прохождении вехи, проверяет, что
   `main` собирается, и при необходимости инициирует перепланирование.

> Коммит статуса в `main` делайте сразу после `git pull --ff-only`; если push отклонён —
> `git pull --rebase` и снова `git push`. Это единственный вид «прямого» коммита в `main`;
> всё остальное — только через ветки.
