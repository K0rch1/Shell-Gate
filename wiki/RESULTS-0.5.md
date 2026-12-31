# Shell Gate 0.5.0 · Протокол 31 декабря 2026

На проверенном Mac запущен подписанный оригинальный Claude Code 2.1.218 внутри Shell Gate. Увидели первый экран и двусторонний сетевой обмен. Вход, тариф, ответ модели и результат прерывания настоящей задачи остаются непроверенными.

## Почему изменён клиент

При запуске Claude Desktop 20.10192.1 процессы Electron не смогли создать вложенную изоляцию. Системный журнал сообщил об отказе. Отключать штатную защиту не стали. В новой сборке есть окно [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm/releases/tag/v1.99.7) и непосредственный запуск оригинального Code без изменения его бинарника. Вход выполняет сам официальный клиент. [Условия Anthropic](https://code.claude.com/docs/en/legal-and-compliance).

Сначала проверка хранения профиля дала четыре ошибки, ещё четыре проверки выявили отсутствие запрета на файлы подключения у дочернего процесса. После добавления защиты первоначальный тест точного текста профиля отклонил новые правила. Теперь сверяются все семь позиций команды и полная строка правил. В рабочем режиме запрещено прослушивание портов. Возможность принять локальный ответ браузера есть только у команды входа. Эта версия модуля входа в отдельном испытании открыла один сокет на 127.0.0.1 и не принимала соединение через сетевой адрес Mac.

## Реальный маршрут

- Ubuntu 24.04.5. Адрес и ключ совпали с прежним сервером проекта ТВ. Второй узел не менялся. Проверены SSH и четыре службы телевизоров. Права администратора и идентификаторы всех пяти процессов сохранились. Новых портов на сервере нет.
- Сервер отклонил новый ключ до регистрации, исполнение команды, обратную переадресацию, посторонний адрес и порт 80. Клиент отклонил неверный ключ хоста. После повторного административного входа и проверок сняли таймер автоматического отката.
- Установленная программа дважды проверила адрес Apple через изолированный curl, закрытие и отказ старой сессии. Отдельно проверены TLS для api.anthropic.com и platform.claude.com через этот сервер. Пустой HEAD к /api/hello без данных аккаунта получил HTTP 200. [Сетевые требования](https://code.claude.com/docs/en/network-config).
- Ручное отключение и восстановление не изменили идентификатор Code. Затем завершён только проверенный тестовый дочерний процесс SSH. Окно сохранилось, кнопка входа отключилась, появился статус «Канал закрыт». После нажатия «Подключить» канал восстановился. В итоговой установке видно «Есть обмен» и выбрана папка «Проверка Code».
- Прямая попытка соединения с собственным удалённым сервером в обход канала получила отказ даже при совпадении номера порта. На собственном сетевом адресе того же Mac доступ по этому номеру порта возможен. На машине с недоверенными локальными программами такая защита недостаточна.

## Что ещё важно знать

Ограничение обычных IP-сокетов относится к запущенной копии Code и процессам, которые унаследовали настройки. Оно не охватывает сторонний браузер, отдельные запуски или сетевые действия системных служб. Смена Wi-Fi, сон, длительное зависание маршрута и обрыв во время настоящего ответа модели на этом Mac не испытывались. Сам Code может повторить запрос. Служебные проверки SSH действуют при отсутствии данных. Обнаружение потерь не мгновенно. Зелёная отметка показывает состоявшийся обмен в текущей попытке. Доступность модели в каждый момент она не подтверждает.

Приложение использует устаревший sandbox-exec, который может измениться в будущей macOS. Подпись Shell Gate локальная. Для передачи на другой Mac без предупреждений требуется отдельная подпись и нотариальная проверка. Учитывайте [правила доступности Anthropic](https://www.anthropic.com/legal/supported-regions).

## Воспроизведение

В каталоге проекта используйте `bash Scripts/package.sh --gate` с актуальными инструментами Swift. В уже ограниченном контейнере на тестовом Mac использовали переменную SHELL_DEMO_NESTED=1 для сборщика. Для прогонов с реальным ожиданием использовали RUN_REAL_TIME=1. Сборка выполнена с отдельным каталогом кэша. В исходники включены Swift-файлы библиотеки SwiftTerm 1.99.7 для macOS, лицензия, локальная отметка версии и сгенерированная из опубликованного swifterm-terminfo таблица команд терминала. SHA-256 архива поставщика — 11a2f443fe0bdef7508c368dc03b75f836b9a0f13fd1ac1ca5532afd41939f9e.

Локальные сценарии находятся в Tests/Transport. Для callback.py с параметром --offline-login требуется установленный Code и активный адрес en0. Для device.py задают SHELL_GATE_TEST_DEVICE=1 только на настроенном Mac. Это два реальных выхода к контрольной странице без открытия интерфейса.

Образ проверен в режиме чтения. Исполняемый файл в нём побайтно совпал с установленным. Личных файлов подключения нет. SHA-256 образа — a0b460e2c2ad1df689177ea382aef1b4050281b4dbd67f1e618f91cd4717f17f

## Извлечение из журналов тестирования

~~~text
✔ Test run with 32 tests in 5 suites passed after 24.761 seconds.
✔ Test run with 14 tests in 2 suites passed after 0.033 seconds.
PASS both processes denied read and write in key directory, project accessible
PASS project cannot bind wildcard or loopback
PASS official offline sign-in callback reaches loopback only, LAN refused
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
Ran 3 tests in 2.052s

OK
~~~
