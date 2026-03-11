# Инструкция по использованию

## 1. Пререквизиты

### 1.1 Docker

Проверьте, что Docker установлен:

```bash
docker --version
```

Проверьте, что Docker daemon доступен:

```bash
docker ps
```

Если команда не найдена или Docker daemon недоступен, установите Docker. Если далее возникают ошибки доступа или запуска, смотрите раздел [7. Траблшутинг](#7-траблшутинг).

### 1.2 Docker Compose

Проверьте, что Docker Compose установлен:

```bash
docker compose version
```

Если команда не работает, установите Docker Compose. Если далее возникают ошибки доступа или запуска, смотрите раздел [7. Траблшутинг](#7-траблшутинг).

### 1.3 Node.js и npm

Проверьте, что `node` и `npm` установлены:

```bash
node --version
npm --version
```

Нужен `Node.js` версии `20+`.

Если команды не найдены, установите Node.js LTS удобным для вашей системы способом.

### 1.4 Codex CLI

Проверьте, что `Codex CLI` установлен:

```bash
codex --version
codex --help
codex mcp --help
```

Если `codex` не установлен, выполните:

```bash
npm install -g @openai/codex
```

### 1.5 Аутентификация Codex

Если вы еще не входили:

```bash
codex login
```

Либо используйте `OPENAI_API_KEY`, если у вас такой режим работы.

### 1.6 Замечание про `codex`

Если на шаге `codex` что-то не поднимается, смотрите раздел [7. Траблшутинг](#7-траблшутинг).

## 2. Подготовка устройства

### 2.1 Вариант USB

1. Включите `Developer options`.
2. Включите `USB debugging`.
3. Подключите телефон по USB.
4. Подтвердите на телефоне `Allow USB debugging` для этого компьютера.
5. Если видите чекбокс `Always allow from this computer`, включите его.

Если вы запускаете проект из WSL, перед первым USB-прогоном пробросьте устройство в WSL:
1. Запустите `./scripts/wsl-usb-bind-admin.sh`.
2. Если скрипт покажет список USB-устройств, ищите строку, где `DEVICE=` совпадает с моделью телефона, и введите ее номер.
3. Подтвердите UAC-окно Windows.
4. Запустите `./scripts/wsl-usb-attach.sh`.
5. Если скрипт покажет список USB-устройств, снова выберите строку с вашим телефоном по `DEVICE=...`.

Для нового USB-устройства `bind-admin` обычно нужен один раз. `attach` может понадобиться повторять после переподключения телефона или перезапуска WSL.

### 2.2 Вариант Wireless debugging

1. Откройте `Developer options`.
2. Включите `Wireless debugging`.
3. Откройте пункт `Pair device with pairing code`.
4. Сохраните `pair IP:PORT`, `pairing code` и `connect IP:PORT`.
5. По возможности держите экран включенным.
6. По возможности держите телефон на зарядке.

Если wireless debug у вас нестабилен, для длинных прогонов лучше использовать USB.

## 3. Инструкция по применению

### 3.1 Один раз выполните bootstrap

Из корня проекта:

```bash
./scripts/bootstrap-workspace.sh
```

Повторять это каждый раз не надо.

Команда делает не только локальную инициализацию workspace:

- собирает Docker image `mobile-mcp-test/appium-mcp`;
- регистрирует или обновляет MCP server `appium-mcp-docker` в `codex mcp`;
- создает локальное состояние в `.mobile-mcp` и bootstrap-артефакты в `artifacts/`.

Имеет смысл повторить только если:

- вы заново разворачиваете машину;
- `codex mcp` перестал видеть `appium-mcp-docker`.

### 3.2 Один раз выберите target

Это нужно сделать перед первым рабочим прогоном.

Если приложение нужно найти по имени:

```bash
./scripts/set-target.sh APP_NAME
```

Если запрос слишком широкий или на устройстве несколько похожих приложений, используйте более точный query или `MATCH_MODE=exact`.

Если вы знаете точный package:

```bash
MATCH_MODE=exact ./scripts/set-target.sh com.android.settings
```

Если устройство подключается по wireless ADB:

```bash
./scripts/set-target.sh settings 192.168.1.10:36543
```

Аргументы:

- первый аргумент это package или поисковый запрос;
- второй аргумент это `android_udid` или `connect IP:PORT`;
- третий аргумент можно использовать для `connect IP:PORT`, если вторым уже передан `android_udid`.

Если телефон еще не был сопряжен с этим компьютером, сначала передайте и данные pairing:

```bash
WIRELESS_ADB_PAIR_ADDR=192.168.1.10:37099 \
WIRELESS_ADB_PAIR_CODE=123456 \
./scripts/set-target.sh settings 192.168.1.10:36543
```

После этого target считается активным и повторять этот шаг на каждый прогон не нужно.

### 3.3 На каждый новый прогон запускайте сессию

```bash
./scripts/start-session.sh smoke
```

или:

```bash
./scripts/start-session.sh login-regression
```

Этот шаг нужно повторять на каждый новый прогон, потому что он создает новую session folder с артефактами.
Если target уже был выбран через `set-target.sh`, этот шаг переиспользует сохраненные настройки.

### 3.4 После этого запустите Codex

```bash
codex
```

Дальше работайте с ним обычным языком. Если `codex` не может поднять MCP, смотрите траблшутинг.

Примеры:

- `Открой приложение и перечисли интерактивные элементы текущего экрана`
- `Проверь сценарий логина`
- `Прочитай сценарий из scenarios/<my-scenario>.md и прогони его`
- `Открой экран профиля и найди надежный способ перейти к редактированию`

## 4. Как менять приложение или устройство

Это редкий сценарий.

Если нужно сменить приложение:

```bash
./scripts/set-target.sh com.example.app
```

Если нужно явно выбрать другое Android-устройство по `udid`:

```bash
./scripts/set-target.sh com.example.app 8e0e0987
```

Если нужно сменить и устройство, и wireless ADB endpoint:

```bash
./scripts/set-target.sh com.example.app 8e0e0987 192.168.1.10:36543
```

Если нужно заново выполнить wireless pairing:

```bash
WIRELESS_ADB_PAIR_ADDR=192.168.1.10:37099 \
WIRELESS_ADB_PAIR_CODE=123456 \
./scripts/set-target.sh com.example.app 8e0e0987 192.168.1.10:36543
```

Если нужен точный package:

```bash
MATCH_MODE=exact ./scripts/set-target.sh com.example.app
```

После смены target дальше снова обычный flow:

```bash
./scripts/start-session.sh smoke
codex
```

## 5. Prompts

В обычной работе prompts выбирать вручную не обязательно, если вы уже понимаете рабочий flow. `start-session.sh` готовит session context и артефакты, а prompts в этой папке это явные runbook-шаблоны для `Codex`.
Prompts в этой папке это готовые runbook-шаблоны для случаев, когда вы хотите явно зафиксировать режим работы в сообщении `Codex`.

### 5.1 `prompts/01-discover-screen.txt`

Что это:

- режим только для разведки экрана

Зачем:

- понять, открылось ли приложение
- получить screenshot и UI-иерархию
- увидеть доступные интерактивные элементы без кликов

Когда использовать:

- первый заход в новое приложение
- экран выглядит нестабильно
- сначала нужно понять, есть ли надежные локаторы

Как использовать:

```text
Прочитай prompts/01-discover-screen.txt и выполни его.
```

### 5.2 `prompts/02-safe-smoke.txt`

Что это:

- короткий безопасный smoke prompt

Зачем:

- быстро доказать, что приложение в принципе автоматизируется
- сделать 1 обратимое действие и сохранить артефакты

Когда использовать:

- после смены приложения
- для быстрой sanity-check проверки
- перед запуском длинного сценария

Как использовать:

```text
Прочитай prompts/02-safe-smoke.txt и выполни его.
```

### 5.3 `prompts/03-run-task-from-goal.txt`

Что это:

- готовый prompt для свободной пользовательской задачи

Зачем:

- дать Codex сырую задачу и заставить его сначала коротко декомпозировать ее, а потом выполнить безопасную часть

Когда использовать:

- когда хотите явно задать такой режим одним сообщением

Как использовать:

```text
Прочитай prompts/03-run-task-from-goal.txt и выполни его.
После этого: открой приложение и найди путь к экрану настроек профиля.
```

### 5.4 `prompts/04-change-target.txt`

Что это:

- prompt для редкого сценария смены приложения или устройства

Зачем:

- если вы хотите не руками вызывать `./scripts/set-target.sh`, а попросить Codex перенастроить target

Когда использовать:

- редко, когда надо сменить приложение или устройство conversationally

Как использовать:

```text
Прочитай prompts/04-change-target.txt и смени target на com.example.app.
```

## 6. Где хранить и как запускать регресс-сценарии

### 6.1 Куда складывать сценарии

Сценарии кладите в папку:

```text
scenarios/
```

Один сценарий = один `.md` файл.

Шаблоны имен:

- `scenarios/<feature>-smoke.md`
- `scenarios/<feature>-regression.md`
- `scenarios/<feature>-safe.md`

### 6.2 Рекомендуемая структура сценария

```md
# Login Smoke

## Goal
Проверить, что пользователь может войти в приложение.

## Preconditions
- Используется тестовый аккаунт
- Приложение уже выбрано как active target

## Steps
1. Открыть приложение
2. Найти экран логина
3. Ввести логин
4. Ввести пароль
5. Нажать кнопку входа
6. Проверить, что открылся главный экран

## Stop Conditions
- Если надежного локатора нет, остановиться
- Если сценарий ведет к боевым данным, остановиться

## Expected Result
- Пользователь попадает на главный экран
```

### 6.3 Как просить Codex прогонять сценарий

Например:

```text
Прочитай сценарий из scenarios/<your-scenario>.md и прогони его.
Работай безопасно и сохрани артефакты в текущую session folder.
```

Или:

```text
Прочитай scenarios/<your-scenario>.md.
Сначала кратко разложи его в пошаговый план, потом выполни безопасную часть.
```

## 7. Траблшутинг

### 7.1 `docker: command not found`

Docker не установлен или не добавлен в `PATH`.

Проверьте:

```bash
docker --version
```

### 7.2 `docker compose version` не работает

Docker Compose не установлен или недоступен.

Проверьте:

```bash
docker compose version
```

### 7.3 `permission denied while trying to connect to the Docker daemon socket`

Docker daemon не запущен или ваш пользователь не имеет доступа к Docker.

Проверьте:

```bash
docker ps
```

### 7.4 `codex: command not found`

Codex CLI не установлен.

Установите:

```bash
npm install -g @openai/codex
```

### 7.5 `codex mcp --help` не работает

Проверьте:

```bash
codex --version
codex --help
codex mcp --help
```

Если `codex mcp` не работает, переустановите CLI или повторите bootstrap:

```bash
./scripts/bootstrap-workspace.sh
```

### 7.6 `No app query provided and no active target is configured`

Вы вызвали:

```bash
./scripts/start-session.sh smoke
```

не выбрав target заранее.

Сначала выполните:

```bash
./scripts/set-target.sh settings
```

### 7.7 `No connected Android device with status 'device' found`

Скрипт не увидел ни одного Android-устройства через `adb` внутри контейнера `appium`.
Отсутствие host-команды `adb` не является корнем этой ошибки.

Проверьте именно контейнерный `adb`:

```bash
docker compose -f docker-compose.real-device.yml exec -T appium adb devices -l
```

Что это обычно означает:

- телефон не подключен;
- для USB не подтвержден `Allow USB debugging`;
- в WSL USB-устройство не было проброшено через `wsl-usb-bind-admin.sh` и `wsl-usb-attach.sh`;
- при wireless debugging устарел `connect IP:PORT` и нужно заново выполнить `./scripts/set-target.sh ... <connect_ip:port>`;
- устройство видно, но со статусом `offline` или `unauthorized`, а не `device`.

### 7.8 `Connection refused` при wireless ADB

Старый `IP:PORT` больше неактуален.

Что делать:

1. Откройте `Wireless debugging` на телефоне.
2. Возьмите новый `connect IP:PORT`.
3. Если телефон просит выполнить сопряжение заново, возьмите еще `pair IP:PORT` и `pairing code`.
4. Повторите:

```bash
./scripts/set-target.sh settings NEW_IP:PORT
```

Либо, если нужен новый pairing:

```bash
WIRELESS_ADB_PAIR_ADDR=PAIR_IP:PORT \
WIRELESS_ADB_PAIR_CODE=123456 \
./scripts/set-target.sh settings CONNECT_IP:PORT
```

### 7.9 Телефон уходит в `offline`

Обычно это означает:

- экран погас;
- wireless debug сбросился;
- соединение нестабильно.

Что помогает:

- держать экран включенным;
- держать телефон на зарядке;
- использовать USB.

### 7.10 `capabilities.json` пустой

Это нормально после чистого состояния проекта.

Он должен заполняться автоматически через:

```bash
./scripts/set-target.sh ...
```

### 7.11 Appium session не создается

Проверьте:

```bash
docker ps
docker compose -f docker-compose.real-device.yml ps
```

Потом повторите подготовку target:

```bash
./scripts/set-target.sh settings
```

### 7.12 `appium-mcp-docker` не стартует внутри `codex`

Симптомы:

- `mcp: appium-mcp-docker failed`
- `handshaking with MCP server failed: connection closed: initialize response`
- `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock`

Что это значит:

- `codex` смог запустить bridge-процесс;
- bridge попытался сделать `docker run mobile-mcp-test/appium-mcp`;
- но уже внутри окружения самого `codex` нет доступа к Docker socket.

Что проверить:

1. В каком sandbox/runner запущен `codex`.
2. Есть ли у процесса `codex` доступ к Docker, а не только у вашего обычного shell.
3. Не ограничивает ли внешний launcher или policy доступ к `/var/run/docker.sock`.

Пока это не исправлено, user-flow останавливается именно на шаге запуска `codex`, даже если все предыдущие шаги README уже прошли успешно.

### 7.13 `Multiple Android devices are connected. Explicit device selection is required`

Передайте `udid` явно:

```bash
./scripts/set-target.sh com.example.app <android_udid>
```

### 7.14 `WSL ... UtilBindVsockAnyPort ... socket failed 1`

Это ошибка запуска Windows-команд из WSL. В таком состоянии не будут работать `wsl-usb-bind-admin.sh` и `wsl-usb-attach.sh`.

Что проверить:

- работает ли `powershell.exe` из текущей WSL-сессии;
- не отключен ли Windows interop для этой WSL-инстанции;
- не сломан ли запуск Windows-процессов после обновления WSL или перезапуска Windows.

Быстрая проверка:

```bash
powershell.exe -NoProfile -Command "$PSVersionTable.PSVersion"
```

Пока это не исправлено, USB attach через WSL-скрипты из README не пройдет.

Скрипт видит больше одного устройства и не может безопасно выбрать одно автоматически.

Что делать:

- передайте `ANDROID_UDID=<device_udid>`;
- или передайте `android_udid` вторым аргументом в `set-target.sh` / `preflight-app.sh`;
- или повторите запуск из интерактивного TTY и выберите устройство вручную.

Пример:

```bash
./scripts/set-target.sh com.example.app 8e0e0987
```

### 7.13 `Query '...' matched multiple installed packages`

Ваш query слишком широкий, и на устройстве найдено несколько подходящих package.

Что делать:

- повторите запуск с более точным query;
- или используйте точный package;
- или установите `MATCH_MODE=exact`.

Пример:

```bash
MATCH_MODE=exact ./scripts/set-target.sh com.example.app
```

### 7.14 Codex не находит надежные локаторы

Попросите его сначала не кликать, а только исследовать экран:

```text
Сначала только исследуй экран, перечисли надежные локаторы и не выполняй клики.
```

Если локаторы слабые, сценарий должен останавливаться.

## 8. Установка и полезные ссылки

### 8.1 Docker

- Docker install:
  https://docs.docker.com/engine/install/
- Docker install for Ubuntu:
  https://docs.docker.com/engine/install/ubuntu/

### 8.2 WSL USB attach

- usbipd-win:
  https://github.com/dorssel/usbipd-win

### 8.3 Codex CLI

- Codex CLI Getting Started:
  https://help.openai.com/en/articles/11096431
- Codex CLI sign-in:
  https://help.openai.com/en/articles/11381614-codex-codex-andsign-in-with-chatgpt
