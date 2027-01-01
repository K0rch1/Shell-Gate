import Foundation
import Darwin

enum Stage: String, CaseIterable {
    case pairing, verify, expand, createVM, boot, packages, desktop, check, download, install, open, running, offline, stopping, stopped
    var info:(Int,String,String,Int?,Problem?) {
        switch self {
        case .pairing: return (0,"Первое подключение","Ожидаем настройки этого Mac.",nil,nil)
        case .verify: return (1,"Проверяем файлы","Проверяем место, установочный образ и настройки этого Mac.",90,.files)
        case .expand: return (1,"Распаковываем систему","Создаём рабочий диск. Эта операция нужна только при первой установке.",300,.disk)
        case .createVM: return (2,"Включаем виртуальную машину","Ждём, когда macOS выделит ресурсы для запуска.",45,.vmStart)
        case .boot: return (2,"Загружаем Debian","Нажмите «Экран Debian», чтобы посмотреть загрузку. Интернет пока не нужен.",300,.noGuest)
        case .packages: return (3,"Готовим рабочий стол","Устанавливаем компоненты с локального диска. Оставьте Mac включённым.",600,.packages)
        case .desktop: return (3,"Готовим графическое окно","Проверяем компоненты и запускаем рабочий стол.",120,.graphics)
        case .check: return (4,"Проверяем соединение","Подтверждаем доступ к серверу. Интернет в рабочей среде пока закрыт.",60,.verifyTimeout)
        case .download: return (5,"Загружаем Claude","Клиент загружается внутри рабочей среды. Файл займёт около 191 МБ.",120,.downloadSlow)
        case .install: return (5,"Устанавливаем Claude","Проверяем загруженный пакет и устанавливаем приложение.",240,.install)
        case .open: return (5,"Открываем Claude","Ожидаем появления окна приложения.",100,.client)
        case .running: return (5,"Рабочий стол открыт","Подготовка завершена.",nil,nil)
        case .offline: return (0,"Сеть закрыта","Доступ остановлен. Для продолжения нужна новая проверка.",nil,nil)
        case .stopping: return (0,"Завершаем работу","Ждём штатного завершения рабочей среды.",35,.shutdown)
        case .stopped: return (0,"Работа завершена","",nil,nil)
        }
    }
    var title:String {info.1}
    var limit:Int? {info.3}
}
enum Problem: String {
    case files="F01", disk="F02", space="F03", busy="F04", diskAccess="F05"
    case vmStart="V01", noGuest="V02", panic="V03", vmStopped="V04", shutdown="V05", isolation="V06"
    case compatibility="V07"
    case packages="D01", graphics="D02", setup="D03", signals="D04", keyring="D05", filesystem="D06"
    case profile="P01", key="P02", save="P03"
    case verifyTimeout="N01", server="N02", proof="N03", connection="N04", networkChange="N05"
    case downloadSlow="C01", download="C02", install="C03", client="C04", checksum="C05"
    var info:(String,String) {
        switch self {
        case .files: return ("Не удалось проверить файлы","Откройте программу из «Программ». Если ошибка повторится, агенту нужно сверить исходный DMG.")
        case .disk: return ("Не удалось подготовить диск","Проверьте свободное место. Не удаляйте рабочий диск. При повторении покажите журнал агенту.")
        case .space: return ("Мало места на Mac","Освободите место на Mac и откройте программу снова. Для первой установки рекомендуем 12–15 ГБ.")
        case .busy: return ("Диск уже используется","Закройте второе окно Shell Gate VM и дождитесь завершения его работы.")
        case .diskAccess: return ("Рабочий диск недоступен","Агенту нужно проверить владельца и целостность диска. Не удаляйте файлы виртуальной машины.")
        case .compatibility: return ("Проверка Mac не пройдена","Для запуска нужны Apple Silicon, macOS 14 или новее и поддержка виртуализации. Подробности есть в журнале.")
        case .vmStart: return ("macOS не запустила машину","Закройте лишние приложения и повторите запуск. При повторении передайте агенту код и журнал.")
        case .noGuest: return ("Нет ответа от Debian","За пять минут служба не ответила. Посмотрите последнюю отметку в журнале. Менять профиль не нужно.")
        case .panic: return ("Система внутри окна остановилась","Зафиксирована ошибка ядра Linux. Оставьте диск на месте и покажите журнал агенту.")
        case .vmStopped: return ("Машина остановилась","Загрузка прервалась. Попробуйте ещё раз после штатного закрытия. Данные диска не удаляйте.")
        case .shutdown: return ("Завершение задержалось","Debian пока не подтвердил выключение. Диск занят. Можно снова запросить штатную остановку. Автоматический повтор отменён.")
        case .isolation: return ("Проверка изоляции не пройдена","Сеть остаётся закрытой. Покажите журнал агенту. Не меняйте настройки безопасности.")
        case .packages: return ("Установка не завершилась","Проверьте место на диске. Не удаляйте частично установленную систему. Покажите агенту последний этап.")
        case .graphics: return ("Рабочий стол не открылся","Debian уже ответил. Проверьте в журнале, дошёл ли запуск до графики и хранилища паролей.")
        case .setup: return ("Не удалось настроить Debian","Посмотрите последний успешный шаг в журнале. Не удаляйте диск, ключи или проекты.")
        case .filesystem: return ("Ошибка файловой системы Debian","Сеть закрыта. Не запускайте среду повторно. Сохраните отчёт и передайте агенту код D06.")
        case .signals: return ("Среда перестала отвечать","Связь с машиной пропала. Сеть закрыта. Сохраните доступную работу и покажите отчёт агенту.")
        case .keyring: return ("Хранилище недоступно","Агенту нужно проверить наличие локального файла хранилища. Не создавайте новый ключ и не удаляйте диск.")
        case .profile: return ("Файл подключения не принят","Выберите исходный JSON от владельца сервера. Ключи не нужно вставлять в этот файл.")
        case .key: return ("Нет доступа к ключу Mac","Для нового Mac сначала скопируйте открытый ключ. Если ключ уже создавали, попросите агента проверить его наличие и права.")
        case .save: return ("Профиль не сохранился","Файл прочитан. Агенту нужно проверить локальную папку и права устройства. Не меняйте ключ.")
        case .verifyTimeout: return ("Проверка затянулась","Проверьте доступность интернета на Mac. Затем нажмите «Подключиться».")
        case .server: return ("Сервер не подтвердил доступ","Проверьте интернет. Если ошибка повторяется, владелец сервера может проверить регистрацию устройства.")
        case .proof: return ("Не подтверждён маршрут","Подождите немного и повторите проверку. Если она снова не пройдёт, покажите отчёт владельцу сервера.")
        case .connection: return ("Связь прервалась","Проверьте интернет на Mac. Затем нажмите «Подключиться».")
        case .networkChange: return ("Сеть изменилась","После сна или смены сети нажмите «Подключиться» для новой проверки.")
        case .downloadSlow: return ("Загрузка остановилась","Нет прогресса или превышено время загрузки. Повторите подключение. Уже загруженная часть файла останется на диске.")
        case .download: return ("Не удалось загрузить клиент","Проверьте подключение и нажмите «Подключиться». Полученный файл проверяется перед установкой.")
        case .install: return ("Установка клиента прервалась","Проверьте свободное место и покажите агенту отчёт. Повторная регистрация устройства не нужна.")
        case .client: return ("Окно клиента не открылось","Рабочая среда запустилась. Покажите отчёт агенту для проверки клиента.")
        case .checksum: return ("Проверка пакета не пройдена","Установка заблокирована. Не отключайте проверку. Передайте агенту отчёт.")
        }
    }
}
struct LaunchWatch {
    private(set) var step=Stage.pairing
    private(set) var since:Double=0
    private(set) var lastProgress:Double=0
    private(set) var percent:Int?
    static func spaceOK(bytes:Int64,fresh:Bool)->Bool {
        // Reserve installation headroom; the disk is sparse and existing projects must remain accessible.
        bytes >= (fresh ? 5_000_000_000 : 750_000_000)
    }
    mutating func enter(_ next:Stage,at now:Double) {
        guard next != step else {return}
        step=next
        since=now
        lastProgress=now
        percent=nil
    }
    mutating func progress(_ amount:Int,at now:Double) {
        guard step == .download, (0...100).contains(amount),amount>(percent ?? -1) else {return}
        lastProgress=now
        percent=amount
    }
    func timeout(at now:Double)->Problem? {
        guard let limit=step.limit else{return nil}
        if step == .download && now-since >= 2400 {return .downloadSlow}
        return now-lastProgress >= Double(limit) ? step.info.4 : nil
    }
}
enum Milestone:String,CaseIterable {
    case diskActivity="Зафиксирована запись на виртуальный диск"
    case firmware="Прошивка передала управление загрузчику"
    case kernel="Ядро Linux запустилось"
    case initrd="Запущена начальная система Linux"
    case rootDisk="Linux подключил системный раздел"
    case deviceWait="Linux ждёт появления устройства"
    case diskError="Linux сообщил об ошибке файловой системы"
    case emergency="Debian перешёл в аварийный режим"
    case cloud="Начата подготовка Debian"
    case initSystem="Запущены системные службы"
    case seed="Установочный носитель найден"
    case service="Запущена служба рабочей среды"
    case packages="Начата установка пакетов Debian"
    case unpacked="Архив пакетов распакован"
    case verified="Проверены контрольные суммы пакетов"
    case base="Компоненты Debian готовы"
    case metadata="Проверена подпись источника"
    case graphics="Графическая среда запущена"
    case secrets="Хранилище рабочего стола готово"
    case installer="Клиент загружен и проверен"
    case installed="Установка клиента завершена"
    case panic="Ошибка ядра Linux, категория не определена"
    case panicExt4="Ядро остановлено после ошибки ext4"
    case panicMemory="Ядро сообщило о нехватке памяти в гостевой системе"
    case panicInit="Завершился основной процесс Linux"
    case panicRoot="Linux не смог подключить корневую файловую систему"
    case panicSError="Аппаратное исключение SError в гостевой системе"
    case panicException="Критическое исключение ядра Linux"
    case panicLockup="Ядро сообщило о зависании"
    var isPanic:Bool {
        switch self {
        case .panic,.panicExt4,.panicMemory,.panicInit,.panicRoot,.panicSError,.panicException,.panicLockup:return true
        default:return false
        }
    }
    case mediaError="Носитель не удалось подключить"
}
// Raw Linux output can include private information. Only these fixed observations leave the reader.
struct BootDecoder {
    private var line=[UInt8]()
    private var discard=false
    private var sent=Set<Milestone>()
    private static let markers:[String:Milestone]=[
        "FIRST_BOOT":.seed, "ROOM_BOOT":.service, "INSTALL_BASE":.packages,
        "SG_UNPACKED":.unpacked, "SG_VERIFIED":.verified, "BASE_READY":.base,
        "METADATA_OK":.metadata, "DISPLAY_OK":.graphics, "SG_KEYRING_READY":.secrets,
        "CHECKED_PACKAGE":.installer, "INSTALLED_PACKAGE":.installed, "SG_MEDIA_ERROR":.mediaError
    ]
    // Only a printk header or its closing banner can signal a panic.
    // Ignore arbitrary quotes from tools. No reason string is ever retained.
    private func panic(_ line:String)->Milestone? {
        guard line.contains("Kernel panic - not syncing:"),
              let header=line.range(of:#"^\s*(?:<[0-7]>)?(?:\[\s*\d+(?:\.\d+)?\]\s*)?(?:\[\s*[CT]\d+\]\s*)?(?:---\[ end )?Kernel panic - not syncing:\s*"#,options:.regularExpression) else{return nil}
        let detail=line[header.upperBound...]
        if detail.hasPrefix("EXT4-fs (device ") && detail.contains("panic forced after error") {return .panicExt4}
        if detail.hasPrefix("Out of memory") || detail.hasPrefix("System is deadlocked on memory") {return .panicMemory}
        if detail.hasPrefix("Attempted to kill init!") {return .panicInit}
        if detail.hasPrefix("VFS: Unable to mount root fs") {return .panicRoot}
        if detail.hasPrefix("Asynchronous SError") {return .panicSError}
        if detail.contains("Fatal exception") {return .panicException}
        if detail.hasPrefix("softlockup:") || detail.hasPrefix("hard LOCKUP") || detail.hasPrefix("hung_task:") {return .panicLockup}
        return .panic
    }
    private func decode(_ s:String)->Milestone? {
        if let event=Self.markers[s] {return event}
        if let issue=panic(s) {return issue}
        if s.contains("EFI stub: Booting Linux") {return .firmware}
        if s.contains("Linux version ") || s.contains("Booting Linux on physical CPU") {return .kernel}
        if s.contains("Run /init as init process") || s.contains("Trying to unpack rootfs") {return .initrd}
        if s.contains("EXT4-fs (vda1): mounted filesystem") {return .rootDisk}
        if s.contains("EXT4-fs") || s.contains("Aborting journal") || s.contains("VFS: Unable") {
            let prefix = #"^\s*(?:<[0-7]>)?(?:\[\s*\d+(?:\.\d+)?\]\s*)?(?:\[\s*[CT]\d+\]\s*)?"#
            let error = #"(?:EXT4-fs error\b|EXT4-fs \(vda1\): Remounting filesystem read-only|Aborting journal on device vda1\b|VFS: Unable to mount root fs)"#
            if s.range(of:prefix+error,options:.regularExpression) != nil {return .diskError}
        }
        if s.contains("Timed out waiting for device") || s.contains("Waiting for root device") {return .deviceWait}
        if s.contains("emergency mode") || s.contains("Emergency Mode") {return .emergency}
        if s.contains("systemd[1]:") && s.contains("cloud-init") {return .cloud}
        if s.contains("systemd[1]:") || s.contains("Welcome to Debian") {return .initSystem}
        return nil
    }
    mutating func consume(_ data:Data)->[Milestone] {
        var result=[Milestone]()
        for b in data {
            if b==10 || b==13 {
                if !discard && !line.isEmpty,let item=decode(String(decoding:line,as:UTF8.self)),
                   (!item.isPanic || !sent.contains(where: { $0.isPanic })),sent.insert(item).inserted {
                    result.append(item)
                }
                line.removeAll(keepingCapacity:true)
                discard=false
            } else if line.count<1024 {line.append(b)}
            else {discard=true}
        }
        return result
    }
}
final class BootReader: @unchecked Sendable {
    private let pipe=Pipe()
    private let lock=NSLock()
    private var decoder=BootDecoder()
    private var seen=false
    var endpoint:FileHandle {pipe.fileHandleForWriting}
    init(first:@escaping ()->Void = {},_ notify:@escaping (Milestone)->Void) {
        pipe.fileHandleForReading.readabilityHandler={ [weak self] h in
            guard let self else{return}
            let data=h.availableData
            if data.isEmpty {h.readabilityHandler=nil;return}
            let items=self.lock.withLock { () -> [Milestone] in
                if !self.seen {self.seen=true;DispatchQueue.main.async {first()}}
                return self.decoder.consume(data)
            }
            if !items.isEmpty {DispatchQueue.main.async { for item in items {notify(item)} }}
        }
    }
    deinit {pipe.fileHandleForReading.readabilityHandler=nil}
}

// The only writer for reports. No log files are read back or interpolated.
final class ReportStore {
    let directory:URL
    private var fd:Int32 = -1
    var available:Bool {fd>=0}
    static var standard:URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ShellGateVM")
    }
    init(_ folder:URL) {
        directory=folder
        do {try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
        catch {return}
        let f=open(folder.path,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW)
        guard f>=0 else{return}
        var st=stat()
        guard fstat(f,&st)==0,st.st_uid==getuid(),st.st_mode&0o077==0 else {close(f);return}
        fd=f
        if fstatat(fd,"Latest.txt",&st,AT_SYMLINK_NOFOLLOW)==0,st.st_uid==getuid(),
           st.st_mode&S_IFMT==S_IFREG,st.st_nlink==1,st.st_size<32768,st.st_mode&0o077==0 {
            _=renameat(fd,"Latest.txt",fd,"Previous.txt")
        }
    }
    deinit {if fd>=0 {close(fd)}}
    func save(_ text:String,failure:Bool=false)->Bool {
        let bytes=Data(text.utf8)
        guard available,bytes.count<32768 else{return false}
        let name=UUID().uuidString
        let f=openat(fd,name,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard f>=0 else{return false}
        defer {close(f);unlinkat(fd,name,0)}
        guard bytes.withUnsafeBytes({Darwin.write(f,$0.baseAddress,bytes.count)})==bytes.count else{return false}
        return renameat(fd,name,fd,failure ? "LastFailure.txt":"Latest.txt")==0
    }
}
final class StartupLog {
    let store:ReportStore
    private(set) var watch=LaunchWatch()
    private(set) var problem:Problem?
    private(set) var saved=false
    private(set) var latestMark:Milestone?
    private var prePanicMark:Milestone?
    private var beforeDelay:Problem?
    private(set) var space:Int64?
    private(set) var fresh:Bool?
    private(set) var attempt=1
    private var events=[String]()
    private var hostSummary="Проверка Mac ещё не начата"
    private var observations=Set<HostEvent>()
    private var route="не выбрана"
    func host(_ caps:HostCheck,guest:Int){
        hostSummary=caps.description+"  ·  запрос 2 ядра, \(guest) ГиБ"
        if caps.accepts(guestGiB:guest) {event(.checked)} else {persist()}
    }
    func event(_ e:HostEvent) {
        if e == .efi || e == .direct {route=e == .efi ? "EFI":"ядро Debian"}
        guard observations.insert(e).inserted || [.requestStop,.repeatStop,.waiting,.rejected].contains(e) else{return}
        add(e.rawValue)
        persist()
    }
    private var lastWrite:Double=0
    private let now:()->Double
    private let start:Double
    private let startDate=ISO8601DateFormatter().string(from:Date())
    var uptime:Double {now()-start}
    var elapsed:Int {max(0,Int(uptime-watch.since))}
    var step:Stage {watch.step}
    var online=false
    var lastEvent:String {events.last ?? ""}
    init(store:ReportStore,now:@escaping ()->Double={ProcessInfo.processInfo.systemUptime}) {
        self.store=store
        self.now=now
        start=now()
        add("Открыта Shell Gate VM")
        persist()
    }
    static func clock(_ seconds:Int)->String {
        String(format:"%02d:%02d",seconds/60,seconds%60)
    }
    private func add(_ text:String) {
        events.append(Self.clock(Int(uptime))+"  "+text)
        if events.count>48 {events.removeFirst(events.count-48)}
    }
    func storage(free:Int64?,new:Bool) {
        space=free
        fresh=new
        add(new ? "Первичная установка":"Найден существующий диск")
        persist()
    }
    func newAttempt() {
        attempt+=1
        observations.removeAll()
        route="не выбрана"
        problem=nil
        beforeDelay=nil
        latestMark=nil
        prePanicMark=nil
        online=false
        watch=LaunchWatch()
        add("Повторный запуск · \(attempt)")
        persist()
    }
    func move(_ step:Stage) {
        guard watch.step != step || problem != nil else{return}
        problem=nil
        beforeDelay=nil
        watch.enter(step,at:uptime)
        add(step.title)
        persist()
    }
    func mark(_ mark:Milestone) {
        guard problem==nil,latestMark != mark else{return}
        if mark.isPanic {prePanicMark=latestMark}
        latestMark=mark
        add(mark.rawValue)
        persist()
    }
    func download(_ percent:Int) {
        guard (0...100).contains(percent) else{return}
        move(.download)
        let old=watch.percent
        watch.progress(percent,at:uptime)
        if watch.percent != old,old == nil || old!/10 != percent/10 {
            add("Получено \(percent) %")
            persist()
        }
    }
    func fail(_ failure:Problem) {
        guard problem != failure else{return}
        online=false
        if failure == .shutdown {beforeDelay=problem}
        problem=failure
        add(failure.rawValue+" · "+failure.info.0)
        persist()
        let written=store.save(text(),failure:true)
        saved=saved && written
    }
    func poll()->Problem? {
        guard problem==nil,step.limit != nil else{return nil}
        if uptime-lastWrite>=15 {persist()}
        return watch.timeout(at:uptime)
    }
    func persist() {
        saved=store.save(text())
        lastWrite=uptime
    }
    func text()->String {
        let os=ProcessInfo.processInfo.operatingSystemVersion
        let ram=ProcessInfo.processInfo.physicalMemory/(1024*1024*1024)
        let avail=space.map{String(format:"%.1f ГБ",Double($0)/1e9)} ?? "нет замера"
        let storage=fresh.map{$0 ? "новый":"существующий"} ?? "не проверен"
        var lines=[
            "Shell Gate VM 0.9.2   ·   Диагностика запуска",
            "Начало UTC   "+startDate,
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)   ·   Apple Silicon   ·   \(ram) ГБ ОЗУ",
            hostSummary,
            "Загрузка   \(route)   ·   Консоль   "+(observations.contains(.console) ? "есть данные":"нет данных"),
            "Диск   \(storage)   ·   Свободно при проверке   \(avail)",
            "Попытка \(attempt)   ·   \(Self.clock(Int(uptime))) с открытия",
            "Этап   \(step.title)   ·   \(Self.clock(elapsed))",
            "Сеть при записи   "+(online ? "проверена":"закрыта")
        ]
        if let percent=watch.percent {lines.append("Загружено   \(percent) %")}
        if let mark=latestMark {lines.append("Отметка системы   "+mark.rawValue)}
        if let prior=prePanicMark {lines.append("До V03   "+prior.rawValue)}
        if let prior=beforeDelay,problem == .shutdown {lines.append("До V05   "+prior.rawValue+" · "+prior.info.0)}
        if let p=problem {
            lines+=["","\(p.rawValue)   \(p.info.0)",p.info.1]
        } else if step.limit != nil {lines.append(step.info.2)}
        lines+=["","События с открытия"]+events
        lines+=["","Локальный отчёт. Ничего не отправлено. Не пересылайте диск, ключи и профиль."]
        return lines.joined(separator:"\n")+"\n"
    }
}

// Read-only capability snapshot. Limits are supplied by Virtualization.framework.
struct HostCheck {
    let supported:Bool
    let cpus:ClosedRange<Int>
    let ram:ClosedRange<Int>
    func accepts(guestGiB:Int)->Bool {
        supported && cpus.contains(2) && ram.contains(guestGiB)
    }
    var description:String {
        "Виртуализация " + (supported ? "доступна" : "недоступна") +
        "  ·  лимиты ВМ до \(cpus.upperBound) ядер и \(ram.upperBound) ГиБ"
    }
}

// Retain the disk until Virtualization confirms the old VM really stopped.
// A delayed shutdown disables automation. Only an explicit action can retry it.
struct StopPlan {
    enum Decision { case none, request, confirm, delayed }
    private(set) var active=false
    private(set) var delayed=false
    private(set) var requests=0
    private var retry=false
    private var startTime=0.0
    private var lastRequest=0.0
    static func retryAllowed(attempt:Int,ready:Bool)->Bool {attempt == 1 && !ready}
    mutating func start(at time:Double,retry:Bool){
        self=StopPlan()
        active=true
        self.retry=retry
        startTime=time
    }
    mutating func cancelRetry(){retry=false}
    mutating func poll(at time:Double,stopped:Bool,allowed:Bool)->Decision {
        guard active else{return .none}
        if time-startTime>=30 {
            retry=false
            if stopped {return .confirm}
            if !delayed {delayed=true;return .delayed}
        }
        if stopped {return .confirm}
        if !delayed && allowed && (requests==0 || requests==1 && time-lastRequest>=10) {
            requests+=1
            lastRequest=time
            return .request
        }
        return .none
    }
    mutating func finish(at now:Double?=nil)->Bool {
        let timely=now.map{$0-startTime<30} ?? true
        let restart=active && retry && !delayed && timely
        self=StopPlan()
        return restart
    }
}

enum HostEvent:String {
    case checked="Проверка Mac пройдена"
    case direct="Загрузка ядра Debian из проверенного образа"
    case efi="Резервная загрузка через EFI"
    case start="В macOS отправлен запрос запуска"
    case active="Машина запущена"
    case console="Получены первые данные консоли"
    case disk="Зафиксирована запись на виртуальный диск"
    case first="Получен первый ответ службы Debian"
    case requestStop="Запрошена штатная остановка"
    case repeatStop="Запрос остановки повторён"
    case rejected="macOS не приняла запрос остановки"
    case waiting="Ждём подтверждения выключения"
    case delayed="Автоматический повтор отменён. Диск всё ещё занят"
    case confirmed="Выключение подтверждено"
    case stopError="Виртуальная машина завершилась с ошибкой"
    case forced="Пользователь подтвердил принудительную остановку"
    case holdFailed="Не удалось подтвердить сохранение запрета запуска. Не открывайте диск повторно."
    case forceFailed="Не удалось подтвердить принудительную остановку"
}
