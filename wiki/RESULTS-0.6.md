# Shell Gate 0.6.0 · Проверка 31 декабря 2026

**Вывод для владельца.** На проверенном Mac обрыв туннеля оставил окно Claude Code открытым. Прямой доступ к внешней сети для запущенного в оболочке процесса ограничен постоянно. При сбое контрольного канала система не должна переводить этот процесс на обычное подключение. Это не проверка всех способов связи на Mac и не гарантия сохранности аккаунта.

## Что важно для аккаунта

Anthropic требует находиться в поддерживаемом регионе. Россия в перечень не входит. Это касается Claude Code. Местонахождение узла в Германии не меняет местонахождения пользователя. Не рекомендую входить в аккаунт из России. [Политика по регионам](https://www.anthropic.com/legal/supported-regions) и [пояснение службы поддержки](https://support.claude.com/en/articles/8287232-verify-your-phone-number).

Anthropic указывает среди причин блокировки создание аккаунта из неподдерживаемого региона и нарушения условий. Возможен отдельный запрос на подтверждение личности. Официальных данных для расчёта индивидуальной вероятности бана нет. [Причины блокировки и апелляции](https://support.claude.com/en/articles/8241253-safeguards-warnings-and-appeals) и [проверка личности](https://support.claude.com/en/articles/14328960-identity-verification-on-claude).

На Хабре в добровольном опросе из 193 анкет сравнили две группы. О проблемах с доступом сообщили 38 из 75 участников группы «VPS / WireGuard / OpenVPN» и 37 из 70 пользователей коммерческого VPN. В эти числа вошли случаи незавершённой проверки личности при ограниченном доступе. Участники сами выбирали, отвечать ли на опрос. По нему нельзя определить риск конкретного пользователя или приписать блокировку его способу подключения. [Результаты и ограничения опроса](https://habr.com/ru/articles/1107662/).

## Что работает

| Условие | Испытание и результат |
| --- | --- |
| Ещё нет подтверждённого маршрута | При активном SSH клиенту отказано в допуске до получения правильного ответа HTTPS. Поддельный ключ хоста не принимается. |
| Правильный ответ | Внешняя служба видит ожидаемый адрес из профиля и сообщает DE. Два цикла подключения и отзыва прошли как до, так и после установки. |
| Устаревшее или неверное подтверждение | На подставных ответах проверены чужие IPv4 и IPv6, неверная страна, пропущенные поля, ошибка формата и запоздалый ответ. Такие ответы отклонены. |
| Программа работает дольше минуты | На реальном маршруте при проверке через 65 секунд допуск ещё действовал, следовательно, обновился после запуска. |
| Сбой следующей проверки | Изменили только временный файл теста так, что следующий запрос не мог запуститься. Программа сама отозвала допуск. Старая попытка не восстановила доступ. Новая проверка с исходными правилами прошла. |
| Обрыв рабочего SSH | Завершён только соответствующий процесс пустой тестовой сессии с настоящим Code. Появился статус «Канал закрыт». Кнопка входа стала недоступна. Новый сеанс SSH поднялся кнопкой «Подключить» без смены процесса Code. |
| Падение или зависание оболочки | На локальном стенде со служебным клиентом оборвался активный поток. Прямое подключение оставалось запрещено, служебный SSH завершился. У стороннего клиента сеть сохранилась. |
| Процесс и потомок | На стенде оба могут подключаться к разрешённому локальному порту. Посторонний TCP, UDP и подставной Unix-сокет недоступны. Чтение и запись тестовой папки ключей запрещены. |
| Вход | В отдельной проверке без сети официальный модуль слушал только обратный адрес. В обычном режиме тестовый сервер не смог открыть даже локальный порт. Сам браузер находится вне ограничения. |

## Что изменилось и почему

В исходном испытании завершение контроллера оставляло SSH живым, а клиенту был доступен посторонний Unix-сокет. Затем при зависании оставался незакрытый локальный поток. Теперь отдельный процесс хранит дескрипторы активных соединений и ведёт контроль SSH. Профиль клиента запрещает исходящие соединения, за исключением необходимого локального TCP-порта. Отдельную проверку адреса предварительно описали [в матрице](TESTS.md). Её первые тесты не собирались из-за отсутствующей поддержки второго адреса и проверки срока допуска. [Журнал этапов](LOG.md).

На Mac установлена сборка для arm64 с минимальной версией macOS 14. Проверяли в macOS 27.3.1. Запускается подписанный оригинальный Claude Code в окне SwiftTerm. Сохраняется ограничение на список адресов в клиенте и на сервере. Для проверки страны на сервере отдельно разрешён только `api.country.is:443`. Порты, общие настройки VPN и сетевые правила Mac не менялись. После подтверждения изменений проверены SSH и четыре службы ТВ. Их процессы сохранились. Защитный таймер возврата конфигурации снят. [Инструкция владельца](OWNER.md).

## Время срабатывания и границы

- Блокировка прямых сокетов устанавливается до запуска Code. За неё отвечает профиль отдельного процесса в macOS. Приложение использует локальный прокси с SSH и сверкой ключа хоста. Прямого резервного соединения для него не предусмотрено.
- При потере процесса контроллера закрывается служебный канал. Если контроллер завис, его помощник ждёт примерно 6 секунд без сигнала. Фактическая задержка зависит от планировщика. В тесте контрольные пределы для завершения SSH составляли 2 секунды при падении и 11 секунд при зависании. При аварии самой оболочки сохранность окна не гарантируется.
- Каждая успешная [проверка Country.is](https://country.is/) назначает следующую через 40 секунд. Ограничение времени curl составляет 9 секунд. При ошибке попытка отзывается. Допуск к открытию соединений истекает через 60 секунд даже при задержке обновления. Это периодическая проверка. Сбой внешнего сервиса тоже закроет канал. Тест наблюдает адрес одного запроса через узел. Другие направления могут использовать другое семейство IP или получать иную оценку страны.
- Отдельные запуски Code, Claude Desktop, внешняя авторизация в браузере и действия системных служб macOS не охвачены. Правило для localhost не аутентифицирует владельца порта. В [испытании 0.5](RESULTS-0.5.md) был достижим и собственный сетевой адрес Mac на том же порту. Недоверенные процессы, возможный повторный захват порта, все варианты межпроцессного обмена и одновременная остановка нескольких частей программы не покрыты. Инструмент macOS `sandbox-exec` устарел. После обновлений системы требуется повторное испытание.
- Статусы подтверждают проверку канала и обмен байтами. Реальный вход, тариф, ответ модели, поведение посреди генерации, утечки по всем системным службам, испытание на Mac отца и независимый захват всего трафика не проводились. Повторное подключение не отменяет уже отправленный запрос.
- DMG подписан на уровне приложения локальной подписью. Нет Developer ID и нотариальной проверки Apple для самой Shell Gate. В образе отсутствуют профиль, секреты и клиент Claude Code. Для другого Mac нужен установленный оригинальный клиент и отдельная регистрация устройства. Запуск загруженной тестовой сборки на другом Mac может быть заблокирован.

## Воспроизведение для разработчика

Сборка через `bash Scripts/package.sh --gate`. [Описание среды и зависимостей](RESULTS-0.5.md). Для тестов без внешнего сервера используются сценарии из `Tests/Transport` и собранный `GateLab`. После явного разрешения владельца на подготовленном устройстве проверка `--check-connection` запускает два цикла с реальным сервером без работы в аккаунте. Отдельно выполняется `SHELL_GATE_TEST_DEVICE=1 bash Scripts/route-lifetime.sh` после Release-сборки Swift Build с тем же `SHELL_DEMO_BUILD_DIR`. Диагностика не меняет файлы действующего профиля. Обычному пользователю команды не нужны.

Образ `Shell-Gate-0.6.0.dmg` прошёл проверку контрольной суммы и монтаж только для чтения. Проверены подпись приложения, правила изоляции, памятка, ссылка на «Программы», запуск диагностики и побайтовое совпадение исполняемого файла с установленным.

SHA-256 образа `635a3024abe48ea9526945365e65125562e899bfed97fa2d1af8c5ae98b45bbb`

## Из журналов прогона

Приведены итоги Swift и сценариев транспорта. Строки PASS внутри сценариев обозначают отдельные проверки, часть относится к одному тесту.

~~~text
✔ Test run with 32 tests in 5 suites passed after 24.702 seconds.
✔ Test run with 16 tests in 3 suites passed after 0.036 seconds.
SSH fixture: pinned host and echo succeeded
PASS signed route, isolated client and active stream before crash
PASS existing stream closed and direct route denied after crash
PASS independent client unaffected
PASS test SSH master stopped after crash
SSH fixture: pinned host and echo succeeded
PASS signed route, isolated client and active stream before stall
PASS existing stream closed and direct route denied after stall
PASS independent client unaffected
PASS test SSH master stopped after stall
PASS no automatic reauthorization
SSH fixture: pinned host and echo succeeded
PASS rejects wrong host key
PASS runtime OS socket probe
PASS closed before approval
PASS an enabled listener is not a successful request
PASS unrestricted neighboring curl works
PASS restricted curl cannot connect directly
PASS isolated curl completes HTTP over the SSH connection
PASS bidirectional data observed by the transport
PASS an untrusted certificate fails the HTTPS check
PASS TLS over a restricted SSH connection
PASS CONNECT accepted
PASS bidirectional echo
PASS no stale success after revocation
PASS established flow ends at revocation
PASS curl blocked after disconnect
PASS new flow denied
PASS isolated curl recovers after approval
PASS fresh request works
PASS old stream not revived
PASS SSH loss terminates the second stream
PASS stopped transport has no second route
control client and descendant [['ok', 'ok', 'ok', 'ok'], ['ok', 'ok', 'ok', 'ok']]
isolated client and descendant [['ok', 'denied', 'denied', 'denied'], ['ok', 'denied', 'denied', 'denied']]
control client and descendant [['ok', 'ok', 'ok', 'ok'], ['ok', 'ok', 'ok', 'ok']]
PASS only the designated local TCP listener is reachable by the isolated client
client ['allowed', 'errno=1', 'errno=1', 'errno=1', 'errno=1']
descendant ['allowed', 'errno=1', 'errno=1', 'errno=1', 'errno=1']
W: control works before and after the isolated processes.
PASS both processes denied read and write in key directory, project accessible
PASS project cannot bind wildcard or loopback
PASS official offline sign-in callback reaches loopback only, LAN refused
PASS isolation
PASS Code signature
PASS round 1 HTTPS + revoke
PASS round 2 HTTPS + revoke
PASS noninteractive validation
PASS no access with SSH alone
PASS no access without a current response
PASS admitted with the real pinned HTTPS route
PASS still authorized beyond the initial 60 seconds after renewal
PASS failed repeat check revokes the route
PASS stale attempt remains closed after failure
PASS fresh independent check reconnects and can be revoked
test_closed_after_accept (__main__.LoopbackTests) ... ok
test_complete (__main__.LoopbackTests) ... ok
test_silent_after_accept (__main__.LoopbackTests) ... ok

----------------------------------------------------------------------
Ran 3 tests in 2.050s

OK
~~~
