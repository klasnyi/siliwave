// Перевод как gui/english.py: русская строка — ключ, английская — значение.
// {имя} — сюда программа подставит своё; имена одинаковы на двух языках.
import Foundation

let english: [String: String] = [
    "Рыбалка": "Fishing",
    "Ловля": "Fish",
    "Настройка": "Setup",
    "Подготовка": "Get ready",
    "Клавиши": "Keys",
    "Параметры": "Options",
    "Программа": "App",
    "Вид": "View",
    "Правка": "Edit",
    "Вырезать": "Cut",
    "Скопировать": "Copy",
    "Вставить": "Paste",
    "Выбрать все": "Select All",
    "Закрыть окно": "Close Window",
    "Язык": "Language",
    "Оформление": "Appearance",
    "Как в системе": "Same as system",
    "Светлое": "Light",
    "Тёмное": "Dark",
    "Забрасывает": "Casting",
    "Ждёт поклёвку": "Waiting for a bite",
    "На паузе": "Paused",
    "Старт": "Start",
    "Стоп": "Stop",
    "Пауза": "Pause",
    "Продолжить": "Resume",
    "Пока без приманок и еды": "Skip lures and food for now",
    "Поймано": "Caught",
    "Упущено": "Missed",
    "Поклёвок": "Bites",
    "Журнал": "Log",
    "Окно игры глазами бота": "The game window as the bot sees it",
    "Здесь появится картинка из игры": "The picture from the game will be here",
    "Зона поиска": "Search zone",
    "Ищу шестерёнку в зоне: {scan}": "Looking for the gear in the zone: {scan}",
    "Насколько звук похож на всплеск": "How much the sound is like a splash",
    "График появится, когда бот найдёт поплавок": "The graph starts once the bot finds the bobber",
    "{t} с": "{t} s",
    "порог {threshold}": "threshold {threshold}",
    "поклёвка {score} {clip}": "bite {score} {clip}",
    "всплеска не было {span} с": "no splash in {span} s",
    "Где игра?": "Which one is the game?",
    "Выберите окно World of Warcraft.": "Pick the World of Warcraft window.",
    "Похоже на игру": "Looks like the game",
    "Выбрать": "Choose",
    "Отмена": "Cancel",
    "Обновить": "Refresh",
    "Окон не видно. Запустите игру и нажмите «Обновить».": "No windows to show. Start the game and press Refresh.",
    "Это нужно сделать один раз.": "This is done once.",
    "Поставьте Fishing на панель действий": "Put Fishing on the action bar",
    "Её клавишу укажите на странице «Клавиши».": "Enter its key on the Keys page.",
    "Назначьте клавишу Interact With Target": "Give Interact With Target a key",
    "Включите Auto Loot": "Turn on Auto Loot",
    "В игре: Options → Controls.": "In the game: Options → Controls.",
    "Включите значок над поплавком": "Turn on the icon over the bobber",
    "Один раз введите в чат игры: {command}": "Type this in the game's chat once: {command}",
    "Копировать": "Copy",
    "Скопировано": "Copied",
    "Изменения сохраняются сразу и действуют со следующего старта.": "Changes are saved at once and used from the next Start.",
    "Не сохранено: {why}": "Not saved: {why}",
    "Заброс": "Cast",
    "Клавиша с Fishing.": "The key with Fishing.",
    "Взаимодействие": "Interact",
    "Клавиша Interact With Target.": "The Interact With Target key.",
    "Выход из игры": "Quit the game",
    "Необязательно. Клавиша с макросом /quit: бот нажмёт её, когда выйдет время ловли.": "Optional. A key with a /quit macro: the bot presses it when the fishing time is up.",
    "Приманки и еда": "Lures and food",
    "Бот нажимает эти клавиши между забросами и ждёт, пока действие закончится.": "The bot presses these keys between casts and waits for the action to finish.",
    "Клавиша": "Key",
    "Каждые, мин": "Every, min",
    "Ждать, с": "Wait, s",
    "каждые": "every",
    "мин, ждать": "min, wait",
    "с": "s",
    "Убрать": "Remove",
    "Добавить приманку": "Add a lure",
    "Добавить еду": "Add food",
    "Готовые макросы для приманок": "Ready-made lure macros",
    "Вставьте макрос в игре через /macro и поставьте на панель действий.": "Paste a macro in the game with /macro and put it on the action bar.",
    "+{bonus} к рыбалке на {min} мин": "+{bonus} fishing for {min} min",
    "Время ловли, мин": "Fishing time, min",
    "Потом бот остановится сам. 0 — без ограничения.": "Then the bot stops by itself. 0 means no limit.",
    "время ловли — целое число минут, 0 — без ограничения": "the fishing time is a whole number of minutes, 0 means no limit",
    "Ловить, пока я в других окнах": "Fish while I use other windows",
    "На каждую рыбу бот на несколько секунд выводит игру вперёд; всё, что вы наберёте в это время, уйдёт в неё. Включите в игре Sound in Background и не сворачивайте её окно. Если выключено, бот ждёт, пока вы вернётесь в игру.": "For each fish the bot brings the game to the front for a few seconds; anything you type then goes to the game. Turn on Sound in Background in the game and do not minimize its window. When this is off, the bot waits until you come back to the game.",
    "Звук": "Sound",
    "Откуда бот слышит игру": "Where the bot hears the game",
    "Из того окна, которое вы выберете.": "From the window you pick.",
    "Здесь нужен BlackHole 2ch, а не микрофон.": "This has to be BlackHole 2ch, not a microphone.",
    "{device} (не подключено)": "{device} (not connected)",
    "Подключить": "Connect",
    "Файл настроек повреждён": "The settings file is damaged",
    "Можно начать с обычных настроек. Прежние останутся в {file}.": "You can start with the usual settings. The old ones will stay in {file}.",
    "Начать заново": "Start Anew",
    "Закрыть": "Close",
    "Не выбрано": "Not chosen",
    "Порог поклёвки": "Bite threshold",
    "Насколько звук должен быть похож на всплеск. Бот пропускает поклёвки — уменьшите, дёргает зря — увеличьте.": "How much the sound has to be like a splash. Lower it if the bot misses bites, raise it if it reels in for nothing.",
    "О программе {name}": "About {name}",
    "Скрыть {name}": "Hide {name}",
    "Показать все": "Show All",
    "Завершить {name}": "Quit {name}",
    "Старт или пауза": "Start or Pause",
    "Страницы": "Pages",
    "Окно": "Window",
    "Свернуть": "Minimize",
    "Меняется сразу и на саму ловлю не влияет.": "Applies at once and does not affect the fishing.",
    "Поверх других окон": "Above other windows",
    "Удобно следить за ловлей, пока открыта игра.": "Handy for keeping an eye on it while the game is open.",
    "О программе": "About",
    "Бот для рыбалки в World of Warcraft. Основан на WoW Fishing Forever, MIT.": "A fishing bot for World of Warcraft. Based on WoW Fishing Forever, MIT.",
    "Файл журнала": "Log file",
    "Пригодится, если что-то пошло не так.": "Useful when something has gone wrong.",
    "Показать": "Show",
    "Можно ловить": "Ready to fish",
    "Встаньте у воды и нажмите «Старт»": "Stand at the water and press Start",
    "Пока не готово": "Not ready yet",
    "Осталось закончить подготовку": "A few things are left to set up",
    "Ищу поплавок на воде": "Looking for the bobber on the water",
    "Поплавок найден, слушаю всплеск": "The bobber is found, listening for the splash",
    "Вытаскивает": "Reeling in",
    "Забираю добычу": "Taking the loot",
    "Ловля закончена": "Finished",
    "Между забросами": "Between casts",
    "Не хватает: ": "Missing: ",
    "Не хватает: {names}": "Missing: {names}",
    "К подготовке": "Fix",
    "Подробности": "Details",
    "забросов: {casts}": "casts: {casts}",
    "В час": "Per hour",
    "Время": "Time",
    "Бот ищет поплавок только внутри жёлтой рамки: чем она меньше, тем быстрее. Рамка запоминается. Камеру в игре не двигайте. Прямо из игры: ⌥⌘P – пауза, ⌥⌘S – стоп.": "The bot looks for the bobber only inside the yellow frame: the smaller it is, the faster. The frame is remembered. Do not move the camera in the game. From inside the game: ⌥⌘P pauses, ⌥⌘S stops.",
    "Ловля остановилась": "Fishing has stopped",
    "Поймано {n} за {time}": "Caught {n} in {time}",
    "Искать везде": "Search everywhere",
    "Потяните за углы: оставьте место, куда падает поплавок": "Drag the corners: leave the place where the bobber lands",
    "Разрешения": "Permissions",
    "Разрешить": "Allow",
    "Запись экрана": "Screen Recording",
    "Чтобы видеть поплавок и слышать игру. После разрешения откройте программу заново.": "To see the bobber and hear the game. Open the app again after allowing it.",
    "Универсальный доступ": "Accessibility",
    "Чтобы нажимать клавиши в игре.": "To press keys in the game.",
    "Микрофон": "Microphone",
    "Так macOS называет доступ к звуку игры. Сам микрофон не слушается.": "This is what macOS calls access to the game's sound. The microphone itself is not listened to.",
    "Бесплатная программа, которая передаёт звук игры. Нужна версия 2ch.": "A free program that passes the game's sound on. Get the 2ch version.",
    "Скачать": "Download",
    "Звук и игра": "Sound and the game",
    "Готово {n} из {all}": "{n} of {all} done",
    "Открыть": "Open",
    "Создайте общий выход звука": "Make a shared sound output",
    "В «Настройке Audio-MIDI»: «+» → «Создать многовыходное устройство», отметьте свои динамики и BlackHole 2ch. Так звук слышите и вы, и бот.": "In Audio MIDI Setup: + → Create Multi-Output Device, tick your speakers and BlackHole 2ch. Then both you and the bot hear the sound.",
    "Убавьте музыку в игре": "Turn the music down",
    "В игре: Options → Audio. Music и Ambience убавьте до нуля, Output Device оставьте по умолчанию.": "In the game: Options → Audio. Set Music and Ambience to zero, leave Output Device at the default.",
    "Направьте в него звук игры": "Send the game's sound there",
    "В игре: Options → Audio → Output Device → это устройство. Music и Ambience убавьте до нуля.": "In the game: Options → Audio → Output Device → this device. Set Music and Ambience to zero.",
    "В игре: Options → Keybindings → Targeting. Её тоже укажите в «Клавишах».": "In the game: Options → Keybindings → Targeting. Enter it on the Keys page too.",
    "{time}  {text}": "{time}  {text}",
    "{did}. {next}.": "{did}. {next}.",
    "Не запущено": "Not started",
    "Нажмите «Старт», когда персонаж стоит у воды": "Press Start when the character is at the water",
    "Запущено": "Started",
    "Забрасываю леску": "Casting",
    "Ожидание": "Waiting",
    "Простой": "Idle",
    "Продолжено": "Resumed",
    "Продолжаю": "Carrying on",
    "Пауза: {reason}": "Paused: {reason}",
    "Пауза; нажмите «Продолжить», чтобы рыбачить дальше": "Paused; press Resume to carry on",
    "Остановлено ({reason})": "Stopped ({reason})",
    "вами": "by you",
    "вышло время ловли": "session limit",
    "ошибка": "error",
    "Ошибка: {message}": "Error: {message}",
    "Не удалось запустить: {why}": "Cannot start: {why}",
    "забросов {casts}, поймано {catches}, упущено {misses}, поклёвок {bites}, {time}": "casts {casts}, catches {catches}, misses {misses}, bites {bites}, {time}",
    "Иконка-шестерёнка найдена в ({x}, {y}), оценка {score}": "Gear icon detected at ({x}, {y}), score {score}",
    "Иконка-шестерёнка найдена в ({x}, {y})": "Gear icon detected at ({x}, {y})",
    "Измерен размер шестерёнки: {size} пикс (оценка {score})": "Measured the gear icon at {size} px (score {score})",
    "Окно игры изменилось, улов не засчитан": "The game window has changed, the catch is not counted",
    "Шестерёнка потеряна из виду": "Lost sight of the gear icon",
    "Шестерёнка потеряна: оценки {scores} при пороге {least}, золотистость {golds} при пороге {gold}": "Gear icon lost: scores {scores}, threshold {least}; gold {golds}, threshold {gold}",
    "Слышу всплеск ({score}, {clip})": "Heard the splash ({score}, {clip})",
    "Слышу всплеск ({score}), нажата {key}": "Heard the splash ({score}), pressed {key}",
    "Нажата клавиша {key} для заброса": "Pressed {key} to cast",
    "Нажата {key} для заброса": "Pressed {key} to cast",
    "Нажата {key}: прыжок": "Pressed {key} to jump",
    "Нажата {key} для выхода из игры": "Pressed {key} to quit the game",
    "Нажата {key}: обновление баффа или приманки": "Pressed {key} to renew a buff or lure",
    "Нажата {key}: обновляю бафф или приманку": "Pressed {key} to renew a buff or lure",
    "Нажата {key} для взаимодействия": "Pressed {key} to interact",
    "Поплавок исчез — что-то поймано": "Caught something; the bobber is gone",
    "Что-то поймано; поплавок исчез": "Caught something; the bobber is gone",
    "Нет иконки-шестерёнки за {s} с: {detail}; забрасываю заново": "No gear icon within {s} s: {detail}; recasting",
    "Нет иконки-шестерёнки за {s} с; забрасываю заново": "No gear icon within {s} s; recasting",
    "Нет всплеска за {s} с: {detail}; забрасываю заново": "No splash within {s} s: {detail}; recasting",
    "Нет всплеска за {s} с; забрасываю заново": "No splash within {s} s; recasting",
    "Лучшее совпадение пока {score}; порог {threshold}": "Best match so far {score}; threshold {threshold}",
    "Поплавок не исчез за {s} с после Interact; забрасываю заново": "Bobber still there {s} s after Interact; recasting",
    "вы поставили на паузу; бот ничего не нажимает, пока вы не нажмёте «Продолжить»": "paused by you; nothing is pressed until Resume",
    "{window} не в фокусе; кликните в игру": "{window} is not the focused window; click into the game",
    "Ищу иконку-шестерёнку над поплавком до {limit} с": "Looking for the gear icon over the bobber for up to {limit} s",
    "лучшее измерение ({size} пикс, оценка {score})": "the best measurement ({size} px, score {score})",
    "{what} отклонено: {why}": "{what} was rejected: {why}",
    "{what} уже было на экране до заброса": "{what} was already on screen before the cast",
    "размер шестерёнки определился только через {s} с после заброса, а отведено {limit} с; уменьшите зону поиска": "the scan for the gear's size ended {s} s after the cast, past the {limit} s allowed; shrink the search zone",
    "Нет иконки-шестерёнки: {detail}": "No gear icon: {detail}",
    "Нет иконки-шестерёнки над поплавком": "No gear icon over the bobber",
    "Жду всплеск; нажму {key}, когда услышу": "Waiting for a splash; will press {key} when I hear one",
    "Эта поклёвка пропущена намеренно": "Let this bite go on purpose",
    "Жду, пока поплавок исчезнет: дальше сработает Auto Loot": "Waiting for the bobber to go away so Auto Loot can finish",
    "лучшее совпадение {score} ({clip})": "best match {score} ({clip})",
    "игра молчит; проверьте звук в ней и доступ в системных настройках «Конфиденциальность и безопасность» → «Запись экрана и системного звука»": "the game is silent; check its sound and the access in System Settings → Privacy & Security → Screen & System Audio Recording",
    "Всплеска не слышно": "No splash heard",
    "Поплавок не исчез после Interact": "The bobber did not go away after Interact",
    "Заброс через {s} с; обновление каждые {min} мин": "Casting in {s} s; it is renewed every {min} min",
    "Заброс через {s} с": "Casting again in {s} s",
    "Перерыв {min} мин, потом новый заброс": "Taking a {min} min break, then casting again",
    "время вышло, но игра не в фокусе; оставил её работать": "time is up, but the game is not focused; left it running",
    "Время вышло; нажата {key} для выхода из игры": "Time is up; pressed {key} to quit the game",
    "Время вышло; закрываю игру": "Time is up; quitting the game",
    "Время вышло": "Time is up",
    "Жду закрытия игры до {s} с": "Waiting up to {s} s for the game to close",
    "Игра закрылась": "The game closed",
    "Останавливаюсь": "Stopping",
    "клавиша {key} нажата {n} раза, но игра всё ещё открыта; проверьте, стоит ли /quit-макрос на этой клавише": "pressed {key} {n} times, but the game is still open; is the /quit macro on that key?",
    "не удалось закрыть игру: {why}": "could not quit the game: {why}",
    "окно «{window}» закрыто; выберите окно заново": "“{window}” is no longer open; pick it again",
    "DISPLAY не задан; боту нужны X11, Xwayland или Hyprland (войдите в сессию с одним из них)": "DISPLAY is not set; the bot needs X11, Xwayland, or Hyprland (log into a session with one)",
    "эта платформа пока не поддерживается (только Linux X11/Xwayland/Hyprland, Windows и macOS)": "the bot is not supported yet on this platform (Linux X11/Xwayland/Hyprland, Windows, and macOS only)",
    "захват звука остановился: {why}": "audio capture stopped: {why}",
    "звук одной программы доступен с macOS 14.2": "the sound of one app needs macOS 14.2",
    "не удалось подключиться к звуку игры: {what}, код {status}": "cannot connect to the game's sound: {what}, code {status}",
    "поиск программы": "looking for the app",
    "захват": "capture",
    "устройство": "device",
    "игра ещё не играла звук; включите в ней звук и попробуйте снова": "the game has not played any sound yet; turn its sound on and try again",
    "не найден BlackHole или другое виртуальное аудиоустройство; установите BlackHole и направьте через него звук игры (см. README)": "no BlackHole or other virtual audio device found; install BlackHole and route the game's sound through it (see the README)",
    "звуковая библиотека soundcard недоступна: {why}": "soundcard backend unavailable: {why}",
    "не удалось получить список аудиоустройств: {why}": "cannot list audio devices: {why}",
    "нет аудиоустройства, подходящего под {name}; выберите его на странице «Параметры»": "no input device matches {name}; pick one on the Options page",
    "сначала выберите окно игры": "pick the game window first",
    "не удалось прочитать окно «{window}»; разрешена ли запись экрана для {app}?": "cannot read the screen at “{window}”; is Screen Recording allowed for {app}?",
    "приложения, из которого запущен wowfish": "the app you started wowfish from",
    "захват экрана (на этой macOS разрешение не нужно)": "screen capture (no permission needed on this macOS)",
    "Запись экрана разрешена": "Screen Recording allowed",
    "macOS запрещает запись экрана для {app}: включите её в системных настройках «Конфиденциальность и безопасность» → «Запись экрана и системного звука», затем закройте и снова откройте программу": "macOS Screen Recording is off for {app}: turn it on in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen it",
    "ввод через Quartz (Универсальный доступ разрешён)": "Quartz key events (Accessibility allowed)",
    "ввод через Quartz (CGEventCreateKeyboardEvent не сработал)": "Quartz key events (CGEventCreateKeyboardEvent failed)",
    "ввод через Quartz ({why})": "Quartz key events ({why})",
    "Универсальный доступ выключен для {app}: включите его в системных настройках «Конфиденциальность и безопасность» → «Универсальный доступ»": "macOS Accessibility is off for {app}: turn it on in System Settings → Privacy & Security → Accessibility",
    "золотистость {a} ниже {b}": "gold {a} is below {b}",
    "оценка {a} ниже {b}": "score {a} is below {b}",
    "выраженность {a} ниже {b}": "prominence {a} is below {b}",
    "не удалось закодировать кадр": "cannot encode the frame",
    "кадр должен быть HxWx3 BGR": "frame must be HxWx3 BGR",
    "строка {n}: {problem}": "row {n}: {problem}",
    "строка {n}: «каждые» и «ждать после» должны быть числами": "row {n}: every and wait must be numbers",
    "неподдерживаемая клавиша {key}: подойдёт буква, цифра, F1–F12 или пробел": "unsupported key {key}: use a letter, digit, F1–F12, or space",
    "лимит времени: 0 (без ограничения) или целое число минут": "the time limit must be 0 (forever) or whole minutes",
    "{value} — не число": "{value} is not a number",
    "пусто": "empty",
    "порог должен быть больше 0 и не больше 1": "the threshold must be more than 0 and at most 1",
    "клавиша не подходит: нужна буква, цифра, F1–F12 или пробел": "the key must be a letter, digit, F1–F12, or space",
    "клавиша уже встречается выше": "the key is already used by an earlier row",
    "интервал «каждые» должен быть положительным числом": "every must be positive",
    "«ждать после» должно быть 0 или положительным числом": "wait after must be 0 or positive",
    "Ошибка в настройках ({where}): {message}": "Config error in {where}: {message}",
    "{key} должно быть таблицей": "{key} must be a table",
    "{key} должно быть списком таблиц": "{key} must be a list of tables",
    "{key} должно быть строкой, получено {got}": "{key} must be str, got {got}",
    "{key} должно быть {kind}, получено {got}": "{key} must be {kind}, got {got}",
    "{key}: обязательное поле": "{key} is required",
    "{key} должно быть 0 (бесконечно) или положительным": "{key} must be 0 (forever) or positive",
    "{key} должно быть пустым или поддерживаемым именем клавиши": "{key} must be empty or a supported key name",
    "{key} должно быть поддерживаемым именем клавиши": "{key} must be a supported key name",
    "{key} должно быть не меньше 320": "{key} must be at least 320",
    "{key} должно быть больше 0 и не больше 1": "{key} must be in (0, 1]",
    "{key} должно быть 0 или положительным": "{key} must be 0 or positive",
    "{key} должно быть положительным": "{key} must be positive",
    "{key} не должно превышать {other}": "{key} must not exceed {other}",
    "{key} должно быть от 10 до 500": "{key} must be between 10 and 500",
    "{key} должно быть от 0 (включая) до 1 (не включая)": "{key} must be in [0, 1)",
    "{key} должно быть от 0 до 1": "{key} must be in [0, 1]",
    "{key} должно быть 0 или положительным, а run.key_hold_ms минус разброс — не меньше 10": "{key} must be 0 or positive and leave run.key_hold_ms - jitter at 10 or more",
    "формат": "format",
    "чтение": "reading",
    "старт": "start",
    "не удалось подключиться к звуку игры: формат не разобран": "cannot connect to the game's sound: unknown format",
    "окно не найдено в ScreenCaptureKit": "macOS does not show the game window; is it closed or minimized?",
    "окно игры за краем экрана": "the game window is off the screen",
    "таймаут ожидания async": "macOS did not give the picture in time",
    "таймаут снимка": "macOS did not give the picture in time",
    "окно закрыто": "the window is closed",
    "macOS не даёт снимок окна игры ({why}); верните окно на экран и нажмите «Старт»": "macOS gives no picture of the game window ({why}); bring it back on screen and press Start",
    "неподдерживаемая клавиша {key}": "unsupported key {key}",
    "Универсальный доступ выключен для Siliwave: включите его в системных настройках": "Accessibility is off for Siliwave: turn it on in System Settings",
    "Ошибка в настройках ({path} строка {line}): {why}": "Config error in {path}, line {line}: {why}",
    "незакрытая строка": "a string is not closed",
    "незакрытый массив": "a list is not closed",
    "незакрытая таблица": "a table is not closed",
    "ожидался key = value": "key = value was expected",
    "не разобрал значение «{value}»": "cannot read the value {value}",
    "файл не читается": "the file cannot be read",
    "{key} должно быть строкой": "{key} must be a string",
    "{key} должно быть числом": "{key} must be a number",
    "{key} должно быть целым": "{key} must be a whole number",
    "{key} должно быть true/false": "{key} must be true or false",
    "{key} должно быть не меньше {least}": "{key} must be at least {least}",
    "{key} должно быть от {least} до {most}": "{key} must be from {least} to {most}",
]

// Как gui/i18n.py: русский текст — ключ; tr берёт готовую строку, не шаблон.
var uiLanguage = "ru"

func systemLanguage() -> String {
    let first = Locale.preferredLanguages.first ?? "en"
    return first.hasPrefix("ru") ? "ru" : "en"
}

func setLanguage(_ choice: String) {
    uiLanguage = choice == "system" ? systemLanguage() : choice
}

let cyrillicRE = try! NSRegularExpression(pattern: "[А-Яа-яЁё]")
let fieldRE = try! NSRegularExpression(pattern: #"\{(\w+)\}"#)

func hasCyrillic(_ s: String) -> Bool {
    let ns = s as NSString
    return cyrillicRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) != nil
}

func regexEscape(_ s: String) -> String {
    var out = ""
    for ch in s {
        if "\\.^$|*+?()[]{}".contains(ch) { out += "\\" }
        out += String(ch)
    }
    return out
}

struct RuPattern { let regex: NSRegularExpression; let names: [String] }

func makeRuPattern(_ template: String) -> RuPattern? {
    let ns = template as NSString
    let matches = fieldRE.matches(in: template, range: NSRange(location: 0, length: ns.length))
    guard !matches.isEmpty else { return nil }
    var pattern = "^"
    var names: [String] = []
    var prev = 0
    for m in matches {
        pattern += regexEscape(ns.substring(with: NSRange(location: prev, length: m.range.location - prev)))
        names.append(ns.substring(with: NSRange(location: m.range.location + 1, length: m.range.length - 2)))
        pattern += "(.*?)"
        prev = m.range.location + m.range.length
    }
    pattern += regexEscape(ns.substring(with: NSRange(location: prev, length: ns.length - prev))) + "$"
    return RuPattern(regex: try! NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]), names: names)
}

func ownText(_ template: String) -> Int {
    template.replacingOccurrences(of: #"\{\w+\}"#, with: "", options: .regularExpression).count
}

/// Шаблоны с наибольшим собственным текстом — первыми, как в Python.
let ruPatterns: [(RuPattern, String)] = english
    .filter { $0.key.contains("{") }
    .sorted { ownText($0.key) > ownText($1.key) }
    .compactMap { ru, en in makeRuPattern(ru).map { ($0, en) } }

func tr(_ text: String) -> String {
    if uiLanguage == "ru" || !hasCyrillic(text) { return text }
    if let en = english[text] { return en }
    let ns = text as NSString
    for (pattern, en) in ruPatterns {
        guard let m = pattern.regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.range.location == 0, m.range.length == ns.length else { continue }
        var values: [String: String] = [:]
        for (i, name) in pattern.names.enumerated() { values[name] = tr(ns.substring(with: m.range(at: i + 1))) }
        let template = en as NSString
        var result = ""
        var prev = 0
        for f in fieldRE.matches(in: en, range: NSRange(location: 0, length: template.length)) {
            result += template.substring(with: NSRange(location: prev, length: f.range.location - prev))
            result += values[template.substring(with: f.range(at: 1))] ?? ""
            prev = f.range.location + f.range.length
        }
        return result + template.substring(from: prev)
    }
    return text
}
