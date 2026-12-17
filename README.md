# OPP Asystent

Lekka aplikacja na Androida (bez reklam i kont), która głosowo prowadzi przez odcinkowe pomiary prędkości.

**Komunikaty:**
- wjazd: „Odcinkowy pomiar prędkości. Ograniczenie do 120. Długość 8,5 kilometra.”
- połowa: „Połowa odcinka. Zostało 4,2 kilometra. Średnia 114. Jest dobrze.” albo „…Zwolnij, do końca jedź maksymalnie 108.”
- w dowolnym momencie, gdy prognoza pokazuje przekroczenie: „Uwaga. Średnia 126. Zwolnij, do końca jedź maksymalnie 108.”
- koniec (można wyłączyć): „Koniec odcinka. Średnia 117. W porządku.”

## Instalacja

Zakładka **Releases** → „OPP Asystent – najnowsza wersja” → pobierz `OPP-Asystent.apk` na telefonie i otwórz.
Za pierwszym razem Android zapyta o zgodę na instalację z tego źródła.

## Jak to działa

- Przed jazdą naciśnij **Start**. Aplikacja działa w tle (widać powiadomienie), ekran można zablokować.
  Nie zamykaj jej przez „wyczyść wszystko” w ostatnich aplikacjach.
- Wjazd wykrywany jest przy przejeździe obok bramki początkowej **w kierunku odcinka** (przeciwny pas i drogi obok są ignorowane).
- Średnia liczona jest z przejechanej drogi (GPS) i czasu od bramki. Prognoza zakłada, że resztę pojedziesz obecną prędkością.
- **Margines** (domyślnie 3 km/h): aplikacja pilnuje średniej o tyle niższej od limitu.
- Licznik w aucie zwykle pokazuje trochę więcej niż GPS – to normalne.

## Dane

Lista odcinków pochodzi z OpenStreetMap (© OpenStreetMap contributors, ODbL) i odświeża się automatycznie co tydzień
(oraz przy każdym budowaniu). W aplikacji: **Aktualizuj listę**. Raport z brakami: `data/report.md`.
Ręczne poprawki: `data/manual_sections.json`.

Aplikacja pomaga, ale nie gwarantuje braku mandatu – decyduje oznakowanie i oficjalny pomiar.
