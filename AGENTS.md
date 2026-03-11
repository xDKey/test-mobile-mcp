# Mobile MCP Test Agent Guide

## Mission

Этот проект предназначен для интерактивного мобильного тестирования через `Codex` + `appium-mcp` + `Appium`.

Главная цель агента в этом репозитории:

- помочь ручному тестировщику быстро подготовить мобильную тестовую сессию;
- подключиться к Android-устройству;
- подготовить `capabilities.json` для нужного приложения;
- создать отдельную session-папку для текущего прогона;
- исследовать экран и подобрать надежные локаторы;
- выполнить только безопасный и воспроизводимый сценарий;
- сохранить артефакты и краткий отчет.

## Default workflow

1. Сначала проверить operational readiness:
   - Appium container поднят;
   - устройство видно через `adb`;
   - `capabilities.json` заполнен;
   - целевое приложение существует на устройстве.
2. Для one-time setup предпочитать `./scripts/bootstrap-workspace.sh`.
3. Для основного operator-flow предпочитать `./scripts/start-session.sh`.
4. Внешний операторский интерфейс проекта должен сводиться к двум командам:
   - `./scripts/bootstrap-workspace.sh`
   - `./scripts/start-session.sh`
5. Для редкой смены приложения или устройства использовать `./scripts/set-target.sh`.
6. Остальные скрипты в `scripts/` считать внутренними деталями, если пользователь явно не просит низкоуровневую диагностику.
7. При свободной пользовательской задаче сначала делай внутренний planning step:
   - локально или через несоревнующийся сабагент переведи задачу в 3-7 безопасных шагов;
   - только потом выполняй действия на устройстве.
8. Для основной свободной задачи использовать [prompts/03-run-task-from-goal.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/03-run-task-from-goal.txt).
9. Для разведки использовать [prompts/01-discover-screen.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/01-discover-screen.txt).
10. Для короткого безопасного smoke использовать [prompts/02-safe-smoke.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/02-safe-smoke.txt).
11. Для редкой conversational смены target использовать [prompts/04-change-target.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/04-change-target.txt).
12. Перед первым действием на экране снять screenshot и прочитать UI-иерархию.
13. Если надежного локатора нет, остановиться и объяснить проблему.

## Safety rules

- не выполнять необратимые действия без явного указания пользователя;
- не отправлять сообщения, не подтверждать платежи и не менять боевые данные без отдельной команды;
- не кликать вслепую;
- предпочитать локаторы в порядке: `accessibility id`, `resource-id`, `text`, затем устойчивый `xpath`;
- позиционные клики использовать только как явно помеченный fallback;
- не запускать параллельные действия на одном и том же устройстве.

## Key files

- [README.md](/home/vladimir/Projects/mobile-mcp-test/README.md)
- [scripts/bootstrap-workspace.sh](/home/vladimir/Projects/mobile-mcp-test/scripts/bootstrap-workspace.sh)
- [scripts/set-target.sh](/home/vladimir/Projects/mobile-mcp-test/scripts/set-target.sh)
- [scripts/start-session.sh](/home/vladimir/Projects/mobile-mcp-test/scripts/start-session.sh)
- [prompts/01-discover-screen.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/01-discover-screen.txt)
- [prompts/02-safe-smoke.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/02-safe-smoke.txt)
- [prompts/03-run-task-from-goal.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/03-run-task-from-goal.txt)
- [prompts/04-change-target.txt](/home/vladimir/Projects/mobile-mcp-test/prompts/04-change-target.txt)
