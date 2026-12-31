# Shell Gate 0.3.0 · 31 декабря 2026

**41 тест Swift прошёл.** Из них 32 проверяют модель и поведение ранней демонстрации. Девять проверяют новые правила доступа, формат профиля, ключи и принятие решений. Не следует воспринимать их как 41 испытание Claude. Отдельно проверены реальные сокеты macOS, 21 условие стенда SSH и три исхода HTTP. Подробности в конце страницы.

## Среда и состав

На этом Mac с Apple Silicon и macOS 27.3.1 собран исполняемый файл arm64 с минимальной версией системы 14.0. Совместимость с предыдущими выпусками macOS и Mac отца не проверялась. Для сборки использован Swift 6. Файл `Shell-Gate-0.3.0.dmg` содержит приложение, памятку и ссылку на «Программы». В нём нет учётных данных, дампов, тестовых серверов и чужих программ.

SHA-256 образа — `ae1c61880c8c6209046791bcf8da6cb9f6cca8f53bfb4ce2c5c9182188652b28`. Образ проверен через hdiutil, смонтирован только для чтения, сверены профиль ограничений, Info.plist и памятка. Внутри прошли codesign --verify --strict и встроенная проверка --check-mac. Образ извлечён. Подпись локальная, нет нотариальной проверки и сертификата Developer ID.

[Первый запуск](../README.md) · [Настройка](ADMIN.md) · [Границы](BOUNDARIES.md) · [Журнал](LOG.md)

## Подтверждено экспериментально

- Тест W без ограничений сначала провалился. После подключения профиля клиент и потомок успешно открыли один разрешённый порт. На другом порту TCP и UDP по IPv4 и IPv6 получили EPERM. Соседний процесс сохранил доступ.
- Вначале на пяти новых контрактах Swift зарегистрирована 21 ошибка. Последующие дополнительные проверки ловили ошибки выбора действия, ограничения по имени и преждевременного признания соединения успешным. После исправлений тесты повторены.
- На локальном стенде под обычным пользователем кратковременно работал OpenSSH с одноразовыми ключами и единственным разрешённым назначением 127.0.0.1. Оболочки входа отключены. Временный sshd сообщил об отсутствии доступа к системному аудиту BSM. Системные настройки аудита не менялись.
- При подмене ключа сервера клиент отказался подключаться. Стандартный curl под ограничениями не смог открыть прямой сокет, получил ответ через SSH, отказал при недоверенном сертификате и принял доверенный тестовый сертификат. После отзыва допуска действующий поток прервался, новый запрос прошёл только после восстановления. Старый поток не ожил.
- В первом варианте интерфейса открыли само окно оболочки, проверили отсутствие профиля и повторную диагностику из меню. После обнаружения неудачного порядка действий исправили главную кнопку, повторили тесты и сверили отрисовки. Ключ для владельца в ходе проверки не создавался. Приложение не установлено.
- Установленный консольный Claude Code 2.1.218 ответил на --version в полностью отключённой сети. Проверена его подпись. В «Программах» нет Claude Desktop. Найден подписанный установочный образ версии 1.9659.2, требуемая этой сборкой версия новее. Образ извлечён без установки.

## Что не пройдено

Не пройдены проверка на настоящем сервере, запуск реального Desktop в этом профиле, вход в аккаунт и вкладка Code. Не проверены прямой запуск из Dock, все помощники, автоперезапуски, сон и смена физической сети под нагрузкой, энергопотребление на M2, исходящие DNS-запросы и все маршруты сторонних приложений. Нет оснований обещать полную сетевую изоляцию или защиту учётной записи. Условия доступности сервиса изложены в [памятке](../Resources/FirstRun.txt).

## Повторение на Mac разработчика

Для тестов необходимы инструменты Apple, Python 3, OpenSSH, LibreSSL или OpenSSL, curl и разрешение приложению тестов использовать адреса loopback. В обычной среде из корня проекта выполните следующие команды.

```sh
RUN_REAL_TIME=1 bash Scripts/package.sh --gate
python3 -IB Tests/Transport/test_loopback.py
python3 -IB Tests/Transport/isolation.py Resources/PortGuard.sb
BIN="$(bash Scripts/swift-local.sh build -c release --show-bin-path | tail -1)"
python3 -IB Tests/Transport/relay.py "$BIN/GateLab"
```

Результаты по умолчанию пишутся в `.scratch/dist`. В этой среде применялся [ранее описанный профиль контейнера](RESULTS.md). Из-за ограничений контейнера системная проверка профиля и сборка DMG выполнялись отдельно от компиляции. Никакие системные службы не устанавливались. Изменения установленного SSH-сервиса и обращение к VDS не требуются.

## Выдержка из журналов

```text
✔ Test run with 32 tests in 5 suites passed after 24.621 seconds.
✔ Test "Z · При переподключении не запускаем второй экземпляр" passed after 0.001 seconds.
✔ Test "Z · Чужие имена, похожие на разрешённые, отклоняются" passed after 0.001 seconds.
✔ Test "Y · Поколения допуска не пересекаются, позднее подтверждение ничего не открывает" passed after 0.001 seconds.
✔ Test "X · У подключения нет запасного маршрута при пропаже управляющего сокета" passed after 0.001 seconds.
✔ Test "Z · Единственное следующее действие для первого запуска и выхода" passed after 0.001 seconds.
✔ Test "Z · Ни один пропуск проверки не разрешает запуск" with 32 test cases passed after 0.001 seconds.
✔ Test "X · Точный адрес HTTPS и одна согласованная строка Host" passed after 0.001 seconds.
✔ Test "X · Принимаем только строгий формат узла и имени" passed after 0.002 seconds.
✔ Test "Z · Локальное сопряжение сохраняет прежний ключ и профиль" passed after 0.027 seconds.
✔ Test run with 9 tests in 1 suite passed after 0.028 seconds.
client ['allowed', 'errno=1', 'errno=1', 'errno=1', 'errno=1']
descendant ['allowed', 'errno=1', 'errno=1', 'errno=1', 'errno=1']
W: control works before and after the isolated processes.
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
test_closed_after_accept (__main__.LoopbackTests) ... ok
test_complete (__main__.LoopbackTests) ... ok
test_silent_after_accept (__main__.LoopbackTests) ... ok

----------------------------------------------------------------------
Ran 3 tests in 2.073s

OK
```
