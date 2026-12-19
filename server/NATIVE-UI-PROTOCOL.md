# Native UI v2

Наше расширение использует строковые сообщения сервера RPC93 с префиксом `~BVU2~`; клиент включает его командой `/bvui2` после спавна. Старые клиенты без этой команды получают обычные серверные диалоги инвентаря/GPS. Расширение не выдаёт права и не является подтверждением операции само по себе.

| Сообщение после префикса | Значение |
|---|---|
| `B\|token\|capacity\|count\|open` | Начало снимка инвентаря; open 1 открывает окно, 0 только обновляет существующее |
| `I\|token\|slot\|itemID\|quantity\|nameHex` | Предмет, имя — hex байтов CP1251 |
| `E\|token` | Завершение снимка; публикация только при всех уникальных слотах/предметах |
| `NB\|token\|count` | Начало каталога мест |
| `N\|token\|placeID\|category\|x\|y\|z\|nameHex` | Цель GPS, категории 0–4 |
| `NE\|token\|open` | Завершение каталога; open 1 открывает карту |
| `W\|placeID` | Подтверждение выбранной цели; 0 снимает GPS |

Команды: `/inv`, `/useitem TOKEN ITEM_ID`, `/gps`, `/gps PLACE_ID`. Сервер заново проверяет аккаунт, текущий token и его срок, предмет и количество, здоровье и состояние. Использование потребляет token, подтверждается новым снимком с open 0. Смена слота игрока/соединения очищает клиентские состояния. Прерванный снимок не стирает подтверждённый инвентарь. Ни количество, ни деньги клиент не выдаёт локально.

Контрольные сообщения распознаются только в серверном RPC93. Текст игрока RPC101, даже начинающийся тем же префиксом, остаётся текстом чата. Цель, права администратора и членство организаций подтверждает сервер. Локальная метка карты не является доказательством прибытия и не выдаёт наград. Сервер сам проверяет прибытие в GPS, поскольку этот клиент не реализует полный набор штатных checkpoint RPC.

Остальные диалоги по-прежнему используют RPC61/62. Общий UIKit renderer меняет оформление, сохраняя стиль, ID, исходный индекс строки, кодировку и однократный ответ. Регистрационные и административные пароли вводятся в secure UITextField, передаются обычным DialogResponse и хешируются сервером; отдельный криптографически защищённый транспорт здесь не добавлен.

Баланс передаётся стандартными RPC18 (знаковое изменение int32) и RPC20 (сброс). Проверяется размер и переполнение, затем обновляются serverCash → сетевой адаптер → текущая строка HUD. Источник формата: [open.mp core.hpp](https://github.com/openmultiplayer/open.mp/blob/master/Shared/NetCode/core.hpp). Для входов используются RPC95/63 (создать/уничтожить пикап) и RPC131 (подобрать); формат сверен с [open.mp pickup.hpp](https://github.com/openmultiplayer/open.mp/blob/master/Shared/NetCode/pickup.hpp). Реализовано независимым Swift-кодом; сторонние серверные исходники в клиент не копировались.


## Map-close intent (iOS0.22 / server0.8)

The map sends `/gps ID` when selecting a catalogue entry as before. Only a changed selection on this visit produces a close intent, after UIKit dismissal completes: `/bvmapclosed ID` for GPS or `/bvmapclosed 0 X Y Z` for a personal marker. Decimal coordinates use en_US_POSIX, three decimals, bounded XY±3000/Z-50..1500. Personal height is read from a verified installed SCL2 blob via a background reader; no floor means no request. This private command grants no authority. Server requires fresh authenticated staff3+, alive/on-foot/public-world/fresh sync, verifies GPS ID against current selection, stores destination and staff session for30s and opens a standard server dialog. Cancellation, timeout, session/rank revocation and replay never move the actor. No custom response bypasses standard DialogResponse. Old clients keep their regular map and GPS navigation but cannot produce the new close event.
