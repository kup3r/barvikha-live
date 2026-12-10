БАРВИХА · REVIVAL — восстановление лаунчера

СОСТОЯНИЕ
Версия 0.2.0 добавляет проверочный запуск внешнего клиента ReSA на Android
и iOS с выбранным сервером. ReSA устанавливается отдельно с официального
сайта. Совместимость с серверами Барвихи и вход в игровой мир пока НЕ
подтверждены. Встроенного игрового клиента в нашем APK/IPA нет.

Реализовано:
• Выбор шести серверов, сохранение ника и выбранного сервера.
• Получение онлайна по исходному HTTPS API. Это данные API, не проверка входа.
• Android: загрузка базового кэша, SHA-256, распаковка с ограничением размера,
  защита от выхода за папку, отмена, установка через новую папку.
• Android: minSdk 26, targetSdk 36, приватное хранилище без разрешения на
  доступ ко всем файлам. Старые 32-битные .so в новый лаунчер не включены.
• iOS: SwiftUI-интерфейс, каталог серверов и внешний запуск ReSA. Загрузка iOS-кэша отключена,
  поскольку такого пакета и игрового клиента пока нет.
• Передача выбранного сервера во внешний ReSA через официальный join-link.
  Ник задаётся в ReSA. Кэш Барвихи из этого лаунчера туда не передаётся.
• GitHub Actions: Android tests/lint/debug APK и iOS tests/unsigned IPA.
• Отдельный ручной workflow проверки внешнего запуска в Android-эмуляторе.

Сборка самого лаунчера для современного Android не означает, что старый
игровой клиент станет совместимым с 64-битными телефонами и 16-КБ страницами.
Полного совпадения всех экранов и возможностей старого лаунчера пока нет.
В частности, ещё не перенесены новости, донат, игровые настройки, установка
обновлений файлов поверх базового кэша и встроенный запуск игры.

СБОРКИ GITHUB ACTIONS
После push в main откройте Actions → Build Android and iOS launchers.
Артефакты успешного запуска:
• barvikha-android-debug — APK с отладочной подписью; устанавливается отдельно
  от оригинала, applicationId com.barvikha.revival. Ключ подписи оригинального
  лаунчера отсутствует; обновление поверх старого приложения не настроено.
• barvikha-ios-unsigned — неподписанный IPA только лаунчера.
  Для установки на iPhone его нужно подписать своей учётной записью/сертификатом
  через подходящий инструмент, например Sideloadly. Это не App Store-сборка.
• android-reports и ios-test-results — результаты проверок.

ЛОКАЛЬНО
Android: JDK 17, Android SDK 36, Build Tools 35.0.0; в android выполнить
  ./gradlew testDebugUnitTest lintDebug assembleDebug
Windows:
  gradlew.bat testDebugUnitTest lintDebug assembleDebug
iOS: Mac с Xcode и XcodeGen; в ios выполнить xcodegen generate и открыть
BarvikhaLauncher.xcodeproj. GitHub Actions предоставляет macOS-runner,
поэтому собственный Mac не обязателен для автоматической сборки.

КОНФИГУРАЦИЯ
Основной файл: config/launcher.json. Копии находятся в
android/app/src/main/assets/launcher.json и ios/Resources/launcher.json.
После изменения основного файла выполнить python sync_config.py.
Для пакета iOS требуется iosCache с platform="ios", HTTPS URL, размером,
версией и SHA-256. Android-кэш нельзя обозначать пакетом iOS.
Будущий iOS-загрузчик сохраняет проверенный архив; установка в игру должна
быть реализована вместе с нативным клиентом.

ЧТО НУЖНО ДЛЯ РЕАЛЬНОГО ВХОДА
1. Нативный клиент GTA/CRMP для iOS arm64 и подходящий клиент Android arm64.
   Его сетевой протокол/RPC и версии ресурсов должны совпадать с сервером.
   Обычный клиент SA-MP не гарантирует совместимость с Барвихой.
2. Интеграция движка, рендера, ввода, звука и голосового чата.
3. Применение обновлений поверх базового кэша, согласованные пути и настройки.
4. Реальный тест на устройстве: запуск игры → соединение → авторизация → мир.
Адрес сервера и список онлайна не заменяют эти компоненты.

ВОССТАНОВЛЕНИЕ APK
Оригинал: com.barvikha.launcher, версия 0.1.43-bh-build25.12.310445,
versionCode 10000, minSdk 16, targetSdk 24.
Сохранённые декомпилированные файлы находятся отдельно в локальной папке
barvikha-recovery. Это материал для восстановления, не собираемый исходник.
JADX завершился с 80 ошибками; часть методов требует ручного восстановления.
APK содержит libGTASA.so, libclient.so и другие библиотеки только armeabi-v7a.
Android ELF/JNI-библиотеки не являются iOS Mach-O-библиотеками.

Исходный переход к игре: Utilities.connectToServer → com.client.core.GTASA.
Intent extras: api_url, promocode, address, port, launcher_version,
modpack_version, uuid, is_uuid_changed. Ник хранится в SAMP/settings.ini,
секция [client], ключ name. GTASA передаёт адрес и порт нативным JNI-методам.

ИСТОЧНИКИ И МАТЕРИАЛЫ
Изображение launcher_art.png извлечено из предоставленного пользователем APK.
Код нового лаунчера написан отдельно; лицензия на чужие игровые материалы
данным проектом не предоставляется.

Документация сборки и совместимости:
https://developer.android.com/build/releases/agp-8-10-0-release-notes
https://developer.android.com/google/play/requirements/64-bit
https://developer.android.com/guide/practices/page-sizes
https://developer.apple.com/xcode/system-requirements
https://github.com/yonaskolb/XcodeGen
https://open.mp/docs/tutorials/QueryMechanism

Проверенные кандидаты, контракт внешнего запуска и ограничения: CLIENT-RESEARCH.txt.
