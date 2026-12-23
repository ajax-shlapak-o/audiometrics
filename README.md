# AudioMetrics

Скрипт для REAPER: рівні й динаміка вибраних на таймлайні кліпів — таблиця та CSV.

**Статус:** 1.0.0. Перевірено власником у REAPER 7.86 на macOS (аналіз, режим As on timeline, кнопка тулбара,
вигляд). DSP і логіка покриті тестами. Решта пунктів `docs/REAPER_CHECKLIST.md`, Linux і Windows — ще не перевірені.

## Встановлення (macOS / Linux)
1. REAPER → Extensions → ReaPack → Browse packages → **ReaImGui** → Install, перезапустити REAPER.
2. Actions → Show action list → New action → Load ReaScript → `AudioMetrics.lua`
   (папка `lib/` має лежати поряд).

## Кнопка на тулбарі
1. Options → Show REAPER resource path → `Data/toolbar_icons/`. Скопіювати туди `icons/toolbar_icons/audiometrics.png`,
   а файли з `150/` та `200/` — в однойменні папки (копіювати файли, не замінювати папки).
2. Правий клік по тулбару → Customize toolbar... → Add... → `AudioMetrics.lua`.
3. Виділити додану кнопку → Icon... → `audiometrics`.

Кнопка світиться, поки вікно відкрите; повторний клік закриває його (REAPER 7.03+).

## Використання
1. Виділити кліпи на таймлайні, натиснути кнопку AudioMetrics: вікно відкривається й одразу аналізує їх\n   у режимі **As on timeline**. Після зміни виділення чи режиму — **Analyze selected**.
2. Режими:
   - **Source file** — аудіо take без гучності item/take, фейдів і FX треку.
   - **As on timeline** — те, що трек відтворює на відрізку кліпу, до FX треку та фейдера.
     Якщо кліпи перекриваються (кросфейд), сусідній теж входить у вимір (позначено в Notes).
3. Таблиця (сортування за заголовком; правий клік по заголовку ховає колонки, Option/Alt+click\n   по галочці вмикає чи вимикає всі (Item лишається завжди);
   наведення на назву показує значення по каналах; клік переносить курсор).
4. **Export CSV...** — `,` з крапкою або `;` з комою для Excel з українською локаллю.

## Метрики
| Колонка | Значення |
|---|---|
| Peak L/R | sample peak, dBFS (не true peak) |
| RMS L/R | як Audacity > Analyze > Measure RMS |
| RMS Total | Audacity «Stereo»: `sqrt((L² + R²) / 2)` |
| LUFS-I | ITU-R BS.1770-4, mono/stereo, від 400 мс |
| Crest | peak − RMS, менший із каналів |
| Silence % | частка кадрів, де всі канали нижче порога (-60 dBFS) |
| ZCR | частота переходів через нуль, більша з каналів |

Швидкість: близько 1 с на хвилину стерео 48 кГц (замір DSP поза REAPER, без читання диска).

## Тести
```sh
pip install lupa && python3 tests/run.py     # або: lua tests/run.lua
```
Інструкції для агентів — `AGENTS.md`, аналіз попередньої версії — `docs/ANALYSIS.md`.
