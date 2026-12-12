# Velké deníky (stovky tisíc QSO): dotazy a indexy

**Stav:** zapracováno 2026-12-01 na větvi `sqlite-schema`, zatím necommitnuto.
Podnět: uživatelé staré Windows verze mají deníky se stovkami tisíc QSO.
Týká se SQLite i MySQL, protože obě schémata mají stejné indexy (hlídá to
`IndexesMatchMySQL` v `src/core/tests/tSqliteSchema.pas`).

## Měření

Syntetický SQLite deník s 500 000 QSO (rozložení zemí, pásem a módů jako u
evropského operátora, 15 % QSO v závodech), SQLite 3.54. Dotazy přesně
tak, jak je skládá `dSqlStat` / `dSqlQso`. Skript nebyl commitnut, dá se
napsat znovu podle popisu.

| Dotaz | Kde | Dřív | Nově | Změna |
|---|---|---|---|---|
| spot: častá země, pásmo/mód ještě neudělané | `dDXCluster.pas` DXCCInfo → `dSqlStat.pas` SqlSpot* | ~20 ms | 0,005 ms | index `adif_band_mode` |
| totéž v okně QSO | `dSqlStat.pas` SqlQsoOnBandMode | ~20 ms | 0,005 ms | stejný index |
| závod: `COUNT(DISTINCT adif)` | `dSqlQso.pas` contest statistiky | 287 ms | 7,6 ms | index `contestname` |
| závod: počet QSO | totéž | 24 ms | 6,7 ms | stejný index |
| QSO rate 10/60 min | `dSqlQso.pas` SqlQsoRate10/60, `fContest` | 84 ms | 0,02 ms | podmínka `qsodate >= dnes-2` před výpočtem minut |

Velikost: `adif_band_mode` ~9 MB, `contestname` ~5 MB na 500k QSO;
vytvoření obou na 500k QSO < 1 s (SQLite).

## Co se změnilo

- `dData.lfm` (scLog) a `src/core/uSqliteSchema.pas`: indexy `adif_band_mode`
  `(adif,band,mode)` a `contestname` pro nové deníky.
- `dData.pas` `C_MAIN_INDEXES`: oba indexy přidány, takže je import s volbou
  „lot of QSO“ zahodí a znovu vytvoří jako ostatní.
- `dData.pas` `EnsureForkSafeSchema` (jen MySQL, při každém otevření deníku):
  vytvoří každý chybějící index z `C_MAIN_INDEXES`. Bez čísla verze, protože
  forky OH1KH číslují verze po svém. Vedlejší efekt: opraví deník, kterému
  import přerušený mezi PrepareImport a DoAfterImport nechal indexy smazané.
  Na velkém MySQL deníku to při prvním otevření chvíli trvá.
- `dSqlQso.pas` SqlQsoRate10/60: podmínka `qsodate >= <dnes-2>` před výpočtem
  minut; dva dny pokryjí libovolné časové pásmo i QSO přes půlnoc.
- SQLite migrace se neřeší (backend není vydaný); existující testovací
  SQLite soubory indexy dostanou po importu s „lot of QSO“, jinak je nemají.

## Změřeno a zamítnuto

- `(waz,band)`, `(itu,band)`, `(iota)`: bez indexu ~20 ms jen v případě, že
  zóna/IOTA ještě není udělaná; volá se zřídka (po zadání QSO), každý index
  5–7 MB. Nevyplatí se.
- Prohlížeč deníku (`fMain`): stránkuje po 500 přes `main_index` / `callsign`, v pořádku.
- Kontrola duplicit při importu: `callsign_qsodate_band`, v pořádku.
- Statistiky (DXCC, WAZ, lokátory, county): projdou celý deník z principu,
  jednou při otevření okna; neměřeno, kandidát na pozdější kontrolu.

## Otevřené

- **Velká/malá písmena (vyjasněno 2026-12-02, není problém):** MySQL deníky
  mají od prvního commitu collation `utf8_bin`, dnes `utf8mb4_bin`
  (`SqlCreateLogDatabase`, `collation_server` v `dData.lfm`), takže `=`,
  `ORDER BY` a `GROUP BY` rozlišují velikost písmen stejně jako SQLite.
  Jediný rozdíl je `LIKE`: na MySQL (`_bin`) rozlišuje, na SQLite ne (pro
  ASCII). SQLite je tu shovívavější, nechává se tak.
- Ověřit na skutečném velkém deníku od uživatele a na MySQL (vytvoření indexů
  při otevření, doba importu).
