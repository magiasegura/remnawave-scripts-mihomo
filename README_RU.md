# RemnaNode с выбором ядра Xray

Эта версия основана на [скриптах DigneZzZ](https://github.com/DigneZzZ/remnawave-scripts).
Она добавляет выбор `XTLS/Xray-core` или `Jolymmiles/Xray-core` в привычное меню
`remnanode`, сохраняет источник и позволяет восстановить ядро из резервной копии.
Ветка с реализацией: `feature/jolymmiles-xray`.

## Переход с оригинального скрипта без переустановки ноды

Все команды ниже выполняйте **на сервере с установленной нодой**, подключившись
по SSH. Нужны `bash`, `curl` и `sudo` с правами root. Закройте старое меню
`remnanode`, выбрав `0`, чтобы оно не продолжало работать со старым кодом.

1. Скопируйте и выполните весь блок ниже. Для обычной установки оставьте
   `node_name=remnanode`. Если нода называется, например, `node2`, замените эту
   строку на `node_name=node2`. Файл команды должен находиться в
   `/usr/local/bin/<имя-ноды>`; проверить путь можно через `command -v remnanode`
   или `command -v node2`.

```bash
(
  set -e
  node_name=remnanode
  target="/usr/local/bin/$node_name"
  test -f "$target"
  sudo -v

  downloaded=$(mktemp)
  trap 'rm -f "$downloaded"' EXIT
  curl -fSL --connect-timeout 15 --max-time 120 \
    https://raw.githubusercontent.com/magiasegura/remnawave-scripts-mihomo/feature/jolymmiles-xray/remnanode.sh \
    -o "$downloaded"
  bash -n "$downloaded"
  grep -Eq '^SCRIPT_VERSION="[0-9]+\.[0-9]+\.[0-9]+-jm\.[0-9]+"$' "$downloaded"
  grep -Fxq 'SCRIPT_REPO="magiasegura/remnawave-scripts-mihomo"' "$downloaded"

  backup="$target.backup.$(date +%Y%m%d-%H%M%S)"
  sudo cp -a "$target" "$backup"
  sudo install -m 0755 "$downloaded" "$target"
  printf 'Previous CLI saved at: %s\n' "$backup"
  sudo "$target" version
)
```

Блок скачивает нашу версию во временный файл, проверяет синтаксис, суффикс `jm`
и источник обновлений, сохраняет старый CLI и только затем заменяет его.
При ошибке скачивания или проверки замена не выполняется. Меняется только
управляющий скрипт: контейнер, ядро Xray, ключи и настройки сохраняются;
нода при переходе не перезапускается. Не запускайте `install` для этого перехода.

2. Сохраните путь после `Previous CLI saved at`. В конце должна появиться
   версия с суффиксом `-jm.`, например `4.6.2-jm.1`.

3. Откройте уже установленное новое меню:

```bash
sudo /usr/local/bin/remnanode
```

Для имени `node2` используйте `sudo /usr/local/bin/node2`.
Теперь можно выбрать пункт `11` для обновления Xray и источник `2` для Jolymmiles.
Это отдельная операция: при замене ядра нода перезапустится, и соединения
ненадолго прервутся. Для одного лишь перехода на наш CLI обновлять ядро не нужно.

## Обновление скрипта

После перехода новые версии CLI автоматически устанавливаются из этого
репозитория при открытии меню. Для принудительного обновления только скрипта:

```bash
sudo /usr/local/bin/remnanode install-script
sudo /usr/local/bin/remnanode version
```

Закройте старое меню и запустите `sudo remnanode` снова.
Контейнеры эта команда не обновляет. Для ноды с именем `node2` явно передайте `--name`, чтобы обновить её CLI:

```bash
sudo /usr/local/bin/node2 install-script --name node2
sudo /usr/local/bin/node2 version
sudo /usr/local/bin/node2
```

Оригинальный скрипт сначала нужно заменить по инструкции выше: его команда
`install-script` по-прежнему скачивает оригинал.

## Выбор форка из меню

Запустите `sudo remnanode`, выберите **11 — Update Xray-core**, затем
**2 — Jolymmiles/Xray-core** и нужную версию. Для XTLS выберите источник **1**.
Это же меню можно открыть сразу:

```bash
sudo remnanode core-update
```

Источник сохраняется после успешного обновления. В меню доступны `P` для смены
источника, `M` для ручного тега, `A/S` для pre-release, `B` для отката последнего
снимка и `D` для возврата к встроенному ядру контейнера.

## Обновление ноды и откат

`sudo remnanode update` обновляет образ RemnaNode, а `core-update` обновляет Xray.
После обновления образа внешнее ядро останется подключённым, если его монтирование сохранено. Совместимость новой ноды с установленной версией форка проверяйте отдельно.
Наш CLI получает обновления из этого репозитория. Обновление только CLI описано
в разделе «Обновление скрипта» выше.

Для отката ядра выберите `B` в `core-update`. Перед заменой сохраняются ядро,
geodata, источник, тег и Compose. При ошибке обновления скрипт попытается автоматически восстановить прежние файлы. Чтобы вернуть старый управляющий скрипт,
подставьте путь после `Previous CLI saved at` вместо примера ниже:

```bash
sudo cp -a /usr/local/bin/remnanode.backup.YYYYMMDD-HHMMSS /usr/local/bin/remnanode
sudo /usr/local/bin/remnanode version
```

Для ноды со своим именем замените оба пути в команде отката на пути её CLI
и сохранённой копии.

## Проверки и ограничения

Пройдены 99 существующих проверок и 68 сценариев Xray. Скрипт меняет Compose
только внутри сервиса ноды; проверяются состояние контейнера, работающий процесс,
монтирование и хеш ядра. Если формат YAML не поддерживается, скрипт сообщит об ошибке и оставит файл без изменения.
Реальный Linux/Docker и клиентские соединения пока не проверены, поэтому первый
запуск выполните на тестовой ноде.

[Подробности и зависимости](README-xray-sources.md) ·
[Протокол тестирования](TESTING-xray-sources.md) · [English](README.md)

---

## Оригинальная документация DigneZzZ

Ниже сохранена документация DigneZzZ. Ссылки для RemnaNode и Selfsteal ведут на наш форк;
остальные скрипты скачиваются из upstream. Для перехода уже установленной ноды
используйте пошаговую инструкцию выше.

<div align="center">

<img src="assets/hero.svg" alt="Remnawave Scripts" width="880">

[![Лицензия MIT](https://img.shields.io/badge/Лицензия-MIT-yellow.svg)](./LICENSE)
[![Shell](https://img.shields.io/badge/Язык-Bash-blue.svg)](#)
[![remnawave.sh](https://img.shields.io/badge/remnawave.sh-6.8.1-blue.svg)](#-remnawave-panel)
[![remnanode.sh](https://img.shields.io/badge/remnanode.sh-4.6.3-jm.1-blue.svg)](#-remnanode)
[![Panel](https://img.shields.io/badge/Remnawave_Panel-3.4.x_ready-brightgreen.svg)](#)
[![Локализация](https://img.shields.io/badge/🌐-RU_|_EN-green.svg)](./README.md)

**[English](./README.md)** · **[Быстрый старт](#-быстрый-старт)** · **[Скрипты](#-скрипты)** · **[Бэкапы](#-бэкапы-и-миграция)** · **[Поддержка](https://gig.ovh/t/remnawave-managment-scripts-by-dignezzz/116)**

</div>

Однострочная установка и полноценный CLI для **Remnawave Panel**, **RemnaNode**, маскировки **Reality**, **WARP/Tor** и корпоративных бэкапов. Всё на Docker, интерфейс RU/EN, идемпотентные операции, автообновление.

> 🆕 **Remnawave Panel 3.4.x и node 3.4.x поддерживаются из коробки.** Свежие установки сразу
> получают актуальную конфигурацию — включая новый выбор `SHORT_UUID_METHOD` для ссылок подписки
> (`nanoid` / `uuid` / свой шаблон), — а `remnawave update` сам мигрирует старый `.env` с проверкой
> версии образа и бэкапом каждого изменённого файла.
>
> ⚠️ **Панель 3.3.0+ нужна только линейке нод 3.3.0 … 3.3.2** (эти релизы требуют производный SNI
> в TLS-handshake). В ноде 3.4.0 проверку сделали опциональной (`SNI_VERIFICATION`, по умолчанию
> выключена), поэтому свежая нода снова работает и со старой панелью.

## ⚡ Быстрый старт

```bash
# Панель Remnawave
bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/remnawave.sh) @ install

# Нода RemnaNode
bash <(curl -Ls https://raw.githubusercontent.com/magiasegura/remnawave-scripts-mihomo/feature/jolymmiles-xray/remnanode.sh) @ install

# Selfsteal (Caddy или Nginx — спросит при установке) — маскировка Reality
bash <(curl -Ls https://raw.githubusercontent.com/magiasegura/remnawave-scripts-mihomo/feature/jolymmiles-xray/selfsteal.sh) @ install
```

Нужен только CLI, без установки всего остального? Замените `install` на **`install-script`** — он
просто кладёт команду в `/usr/local/bin` (удобно на сервере, которым управляете удалённо, или чтобы
прямо сейчас получить свежий CLI):

```bash
sudo bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/remnawave.sh) @ install-script
```

> **GitHub заблокирован на сервере?** Каждый скрипт зеркалируется через jsDelivr — используйте вместо
> `github.com/.../raw/main/` любой из адресов вида:
> `https://cdn.jsdelivr.net/gh/DigneZzZ/remnawave-scripts@main/<скрипт>.sh`
> После установки скрипты сами переключаются на эти зеркала — в том числе при самообновлении.

После установки скрипт доступен как глобальная команда: `remnawave`, `remnanode`, `selfsteal` — без аргументов открывается интерактивное меню.

## 📦 Скрипты

| Скрипт | Версия | Что делает | Документация |
|---|---|---|---|
| 🚀 **remnawave.sh** | `6.8.1` | Панель: установка, Caddy, бэкапы, subscription-page | этот файл |
| 🛰 **remnanode.sh** | `4.6.3-jm.1` | Нода: Xray-core, логи, автоперезапуск | этот файл |
| 🎭 **selfsteal.sh** | `2.12.0-jm.1` | Caddy- или Nginx-маскировка для Reality, 11 шаблонов сайтов | [README-selfsteal](./README-selfsteal.md) |
| 🌐 **wtm.sh** | `1.6.2` | WARP + Tor: WireGuard-outbound для Xray, WARP+ | [README-warp](./README-warp.md) |
| 🐦 **netbird.sh** | `2.0.1` | NetBird mesh-VPN: CLI / cloud-init / Ansible | [README-netbird](./README-netbird.md) |

Каждый скрипт держит себя в актуальном состоянии: проверяет свою версию при `update` (и при
открытии меню), ставит более новую **без вопросов** и повторяет вашу команду. Загрузка идёт сначала
через GitHub, потом через зеркала jsDelivr. Чтобы поставить или обновить только CLI на сервере —
команда `install-script`, см. таблицы команд ниже.

---

## 🚀 Remnawave Panel

<div align="center"><img src="assets/preview-remnawave.svg" alt="Меню remnawave" width="640"></div>

- **Установка под ключ** — `.env`, секреты, порты, compose и админ создаются автоматически (креды в `admin-credentials.txt`)
- **Формат ссылки подписки** — при установке выбирается `nanoid` (16..64 символов), `uuid` или свой шаблон; `update` дописывает блок в существующий `.env` и предлагает тот же выбор. Шаблон проверяется ровно так же, как это делает панель, и сразу показывается пример (панель 3.4.0+)
- **Caddy reverse proxy** — авто-SSL, опционально портал аутентификации с MFA (Caddy Security)
- **Ваши конфиги остаются вашими** — каждый сгенерированный файл (`Caddyfile`, `.env`, `.env.subscription`, `docker-compose.yml`) помечается строкой `# managed-by: remnawave.sh v<версия>` и sha256-файлом рядом. Как только вы правите файл вручную, скрипт перестаёт его перезаписывать: новый шаблон кладётся рядом как `<file>.new-<версия>` вместе с diff. Перед любым reload Caddy конфиг проверяется через `caddy validate` внутри работающего контейнера, а после reload опрашивается каждый домен — если домен перестал отвечать, файл откатывается автоматически
- **Subscription-page** — вместе с панелью или standalone на отдельном сервере; API-токен создаётся сам, с минимальными скоупами
- **Безопасный `update`** — снапшот БД и конфигов перед обновлением + автоматические миграции (включая v2 → v3)
- **Telegram** — уведомления и доставка бэкапов, поддержка тредов, прокси и собственного адреса Bot API (свой сервер или relay)

```bash
remnawave              # интерактивное меню
remnawave update       # обновление скрипта, образов и миграции
remnawave backup       # бэкап вручную (или `schedule` — по расписанию)
```

<details>
<summary><b>📋 Команды CLI и флаги установки</b></summary>

| Команда | Описание |
|---|---|
| `install` / `uninstall` | Установка / полное удаление |
| `install --name X --dev` | Своё имя каталога, dev-образ |
| `up` / `down` / `restart` / `status` / `logs` | Управление сервисами |
| `update` | Обновление скрипта и контейнеров с миграциями |
| `backup` / `restore` / `schedule` | Бэкапы: вручную, восстановление, cron |
| `upgrade-postgres` | Опциональный апгрейд PostgreSQL 17 → 18 (дамп → новый volume → рестор, с откатом) |
| `edit` / `edit-env` / `console` | compose, .env, консоль панели |
| `subpage` / `subpage-token` / `subpage-restart` | Управление subscription-page |
| `install-subpage-standalone --with-caddy` | Subpage на отдельном сервере |
| `caddy …` | Установка и управление Caddy (`up/down/logs/edit/reset-user`) |
| `--yes` / `-y` | Не задавать вопросов; оставлять все правленые вручную конфиги как есть |
| `--strict` | Ненулевой код выхода, если конфиг был оставлен вместо обновления |
| `--catch-all` | Добавить блок `:443` catch-all в генерируемый Caddyfile |
| `install-script` / `update-script` | Установить или обновить **сам CLI** — контейнеры не трогаются |
| `uninstall-script` | Удалить CLI из `/usr/local/bin` |

> `install-script` — это не `install`. Она только ставит (или обновляет) команду `remnawave` на
> сервере: пригодится до установки панели, на машине, которой вы управляете удалённо, или чтобы
> прямо сейчас получить свежий CLI. `install` разворачивает саму панель.
> `update` и так обновляет CLI перед всем остальным, поэтому вручную это нужно редко.
> Все загрузки идут сначала через GitHub, потом через зеркала jsDelivr.

```bash
sudo bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/remnawave.sh) @ install-script
# GitHub заблокирован? то же самое через зеркало:
sudo bash <(curl -Ls https://cdn.jsdelivr.net/gh/DigneZzZ/remnawave-scripts@main/remnawave.sh) @ install-script
```

</details>

<details>
<summary><b>📂 Структура файлов</b></summary>

```text
/opt/remnawave/            # .env, docker-compose.yml, backups/, logs/
/opt/caddy-remnawave/      # Caddy (если установлен)
/usr/local/bin/remnawave   # CLI-команда
```

</details>

---

## 🛰 RemnaNode

<div align="center"><img src="assets/preview-remnanode.svg" alt="Меню remnanode" width="640"></div>

- **Xray-core** — установка и обновление из меню, включая pre-release; логи Xray в реальном времени
- **Версия ноды** — определяется из установленного приложения в старых и новых образах, независимо от кастомного Xray-core
- **Неинтерактивный режим** — `--force --secret-key="KEY"` для массового развёртывания
- **NET_ADMIN** и миграции конфигурации добавляются автоматически при `update`
- **Ротация логов** — 50 МБ × 5 файлов, без простоя; мультиарх: x86_64 / ARM64 / ARM32 / MIPS

```bash
remnanode                 # интерактивное меню
remnanode core-update     # обновить Xray-core
remnanode xray_log_err    # ошибки Xray в реальном времени
```

Стабильные версии Xray ищутся среди последних 100 релизов; если их нет,
показываются pre-release.
Обновите CLI: `sudo remnanode install-script`, затем запустите `sudo remnanode core-update`.

<details>
<summary><b>📋 Команды CLI и флаги установки</b></summary>

| Флаг установки | Описание |
|---|---|
| `--force`, `-f` | Без подтверждений (для автоматизации) |
| `--secret-key=KEY` | SECRET_KEY из панели (обязателен с `--force`) |
| `--port=PORT` / `--xtls-port=PORT` | NODE_PORT (3000) / устаревший XTLS_API_PORT (61000, игнорируется нодой 2.8.0+) |
| `--xray` / `--no-xray` | Ставить ли Xray-core |
| `--name NAME` / `--dev` | Имя каталога / dev-образ |
| `--tag VERSION` | Запинить версию образа ноды, например `--tag 3.4.1`. Только точные версии: плавающих тегов `2`/`3` у ноды нет. Запиненная нода не двигается при `update`; `update --tag VERSION` перепинивает уже установленную ноду |

> ⚠️ **Панель 3.3.0+ обязательна только для нод 3.3.0 … 3.3.2.** Эти релизы отклоняют
> TLS-handshake, если панель не предъявляет производный SNI, — такая нода на старой панели просто
> числится офлайн (`unknown sni` в логах ноды). Установщик спрашивает об этом один раз и только
> когда запрошенный тег попадает в это окно. С ноды 3.4.0 проверка спрятана за `SNI_VERIFICATION`
> (по умолчанию выключена), поэтому `latest` работает с любой панелью; включить проверку обратно
> можно строкой `SNI_VERIFICATION=true` в `.env` ноды, если панель на 3.3.0 или новее.
>
> `up` / `restart` никогда не меняют запущенный образ — это делает только `update`. А вот сам CLI
> обновляется автоматически (через зеркала jsDelivr, если GitHub недоступен).

| Команда | Описание |
|---|---|
| `install` / `uninstall` / `update` | Жизненный цикл |
| `up` / `down` / `restart` / `status` / `logs` | Управление сервисами |
| `core-update` | Обновление Xray-core |
| `xray_log_out` / `xray_log_err` | Логи Xray в реальном времени |
| `setup-logs` / `auto-restart` | Ротация логов / автоперезапуск по расписанию |
| `install-script` | Установить или обновить **сам CLI** — контейнеры не трогаются |
| `uninstall-script` | Удалить CLI из `/usr/local/bin` |

> `install-script` — это не `install`. Она только ставит (или обновляет) команду `remnanode` на
> сервере: пригодится до установки ноды или чтобы прямо сейчас получить свежий CLI. `install`
> разворачивает сам контейнер ноды. `update` и так сначала обновляет CLI, поэтому вручную это нужно
> редко.

```bash
sudo bash <(curl -Ls https://raw.githubusercontent.com/magiasegura/remnawave-scripts-mihomo/feature/jolymmiles-xray/remnanode.sh) @ install-script
# GitHub заблокирован? то же самое через зеркало:
sudo bash <(curl -Ls https://cdn.jsdelivr.net/gh/magiasegura/remnawave-scripts-mihomo@feature/jolymmiles-xray/remnanode.sh) @ install-script
```

```text
/opt/remnanode/            # .env, docker-compose.yml
/var/lib/remnanode/        # бинарник Xray
/usr/local/bin/remnanode   # CLI-команда
```

</details>

---

## 🎭 Caddy Selfsteal

<div align="center"><img src="assets/preview-selfsteal.svg" alt="Меню selfsteal" width="640"></div>

- **11 шаблонов сайтов** для камуфляжа: соцсети, конвертеры, файлообменники, спидтест и др.
- **Антифингерпринт** — каждый шаблон уникализируется при установке (нет байт-в-байт совпадений), следы происхождения вырезаются
- **Встроенный гайд** по интеграции с Reality (`selfsteal guide`)
- **Проверка сертификата** в меню и `status`: выдан ли на используемый домен, доверенный ли, сколько дней осталось (ACME-сертификат Caddy читается из Docker-тома)

```bash
selfsteal template list                 # список шаблонов
selfsteal template install converter    # установить шаблон
```

```jsonc
// Xray Reality: dest указывает на Caddy
{ "realitySettings": { "dest": "127.0.0.1:9443", "serverNames": ["your-domain.com"] } }
```

Подробности (HTTP/3, `--no-randomize`, структура): **[README-selfsteal.md](./README-selfsteal.md)**

---

## 🌐 WTM — WARP & Tor Manager

<div align="center"><img src="assets/preview-wtm.svg" alt="Меню wtm" width="640"></div>

- **WARP** как нативный WireGuard-outbound для Xray (без TUN-интерфейса) + поддержка **WARP+**
- **Tor** SOCKS5-прокси и маршрутизация `.onion` через Xray
- Тесты соединений, watchdog, готовые фрагменты конфигов Xray

```bash
sudo bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/wtm.sh) @ install-script
sudo wtm    # меню; или: wtm install-all / warp-plus / status
```

Полная документация: **[README-warp.md](./README-warp.md)**

## 🐦 NetBird

<div align="center"><img src="assets/preview-netbird.svg" alt="Меню netbird" width="640"></div>

Установщик [NetBird](https://netbird.io/) mesh-VPN: CLI, cloud-init, интерактивное меню, Ansible-режим.

```bash
bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/netbird.sh) install --key ВАШ-SETUP-KEY
```

Полная документация: **[README-netbird.md](./README-netbird.md)**

---

## 💾 Бэкапы и миграция

```bash
remnawave backup                     # полный бэкап (.tar.gz) или --data-only (только БД)
remnawave schedule                   # cron-расписание, ретеншн, доставка в Telegram
remnawave restore --file backup.tar.gz
```

Перед каждым `update` автоматически создаётся защитный снимок (дамп БД + конфиги) в `backups/pre-update-*`. При восстановлении проверяется совместимость версий панели.

<details>
<summary><b>🚚 Перенос на другой сервер и ручное восстановление</b></summary>

```bash
# 1. На старом сервере
remnawave backup
# 2. Перенесите архив (scp) на новый сервер
# 3. На новом сервере
bash <(curl -Ls https://github.com/DigneZzZ/remnawave-scripts/raw/main/remnawave.sh) @ install --name remnawave
remnawave restore --file backup.tar.gz
```

Если автоматика не сработала — ручное восстановление БД:

```bash
sudo remnawave down
cat database.sql | docker exec -i -e PGPASSWORD="пароль" remnawave-db psql -U postgres -d postgres
sudo remnawave up
```

> ⚠️ При восстановлении БД на **новую** установку не забудьте перенести секрет из старого `.env`: `APP_SECRET` (panel v3+) или `JWT_AUTH_SECRET`+`JWT_API_TOKENS_SECRET` (v2) — иначе получите 403 при входе.

</details>

---

## ⚙️ Требования и безопасность

**ОС:** Ubuntu 18.04+ / Debian 10+ / CentOS 7+ / AlmaLinux 8+ / Fedora 32+ / Arch / openSUSE 15+ · **Минимум:** 1 CPU, 512 МБ RAM · **Рекомендуется:** 2+ CPU, 2 ГБ RAM, SSD
**Зависимости** (ставятся сами): Docker + Compose v2, curl, openssl, jq

- Все сервисы слушают только `127.0.0.1`; наружу — через Caddy с авто-SSL
- Секреты, пароли БД и API-токены генерируются автоматически
- Диагностика: `remnawave status` / `logs --follow` / пункт меню «Health check»

<details>
<summary><b>🔒 Hardening для production (UFW)</b></summary>

```bash
sudo ufw default deny incoming && sudo ufw default allow outgoing
sudo ufw allow ssh && sudo ufw allow 443/tcp
sudo ufw enable
```

</details>

---

<div align="center">

**⭐ Если проект полезен — поставьте звёздочку!**

[Сообщить об ошибке](https://github.com/DigneZzZ/remnawave-scripts/issues) · [Предложить улучшение](https://github.com/DigneZzZ/remnawave-scripts/issues) · [Сообщество gig.ovh](https://gig.ovh) · [MIT License](./LICENSE)

*PR приветствуются: fork → ветка → изменения → PR. Тестируйте на нескольких дистрибутивах и запускайте `bash tests/run-tests.sh` ([tests/README](./tests/README.md)).*

</div>
