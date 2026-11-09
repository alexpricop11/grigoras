# Revizie APDesign — 9 noiembrie 2026

Aplicație Flutter pentru Windows, folosită ca mascotă desktop și panou personal de productivitate. Obiectiv: utilizatorul vede ce are de făcut și poate adăuga un task sau alege o sesiune de focus fără navigare ambiguă.

Analiza pornește de la captura Windows anterioară din `.qa/ui/panel.png` și codul integrat al celor trei colegi. Capturarea aplicației deschise a eșuat; verificările ulterioare respectă solicitarea utilizatorului de a nu folosi Computer Use. Capturile noi sunt randări Flutter cu date de test, nu capturi ale datelor personale.

## Probleme și remedieri

| Prioritate | Problemă observată | Remediere |
|---|---|---|
| P1 | Șase elemente într-o bară de 33 px: etichetele apăreau ca „As…”, „Tas…”, „No…”. | Patru destinații permanente, cu icon și etichetă întreagă, înălțime 68 px, navigabile cu tastatura. |
| P1 | „Alarme” căuta textul „alarm”, fără să filtreze taskurile cu alarmă. | Filtru separat „Cu alarmă”, combinabil cu căutarea și starea taskului. |
| P1 | Scurtăturile pentru scadențe și întârzieri deschideau aceeași listă nefiltrată. | Filtre reale „Scadente azi” și „Întârziate” în lista de taskuri. |
| P1 | „Focus” de pe pagina zilei pornea primul task activ, fără alegere; fără taskuri părea inactiv. | Alegere explicită în secțiunea Focus, căutare, explicație și mesaj pentru lista goală. |
| P2 | Opt scurtături concurau cu lista zilei; butonul „Adaugă” dubla crearea taskului. | Acțiune principală „Task nou”, secundară „Notiță”; navigarea păstrează doar destinații. |
| P2 | Câmpurile Prioritate/Repetare și Titlu/Conținut se atingeau vizual. | Spațiere consecventă între câmpuri; formulare cu scroll și acțiuni care rămân disponibile. |
| P2 | Violet, chihlimbar, albastru și suprafețe diferite fără reguli comune. | Temă comună cu suprafețe neutre și accent cald inspirat de mascotă, inclusiv pornire și alarme. |
| P2 | Timerul complet ocupa lista în fiecare secțiune. | Rezumat compact cu acces la Focus; timer complet doar în secțiunea lui. |
| P2 | Titluri/acțiuni produceau overflow în ferestre înguste cu text mărit. | Acțiuni care se rearanjează, conținut limitat la 760 px pe ferestre mari, verificare la text 150%. |
| P2 | Animațiile mascotei nu respectau reducerea animațiilor din sistem. | Mascotă statică atunci când `MediaQuery.disableAnimations` este activ. |
| P3 | Listele goale nu explicau suficient ce urmează. | Mesaje distincte pentru lipsă de date și căutare fără rezultate, secțiuni zilnice cu număr și stare goală. |

## Evaluare a versiunii inițiale (1–5)

| Dimensiune | Scor | Dovadă |
|---|---|---|
| Claritatea obiectivului | 3 | Taskurile sunt disponibile, dar opt acțiuni concurează cu ele. |
| Navigare și UX | 2 | Etichete tăiate și filtre care nu corespund acțiunii. |
| Ierarhie vizuală | 2 | Comenzile ocupă trei rânduri înaintea datelor. |
| Consistența identității | 3 | Mascota este recognoscibilă, culorile nu sunt unificate. |
| Accesibilitate | 2 | Navigare foarte mică și lipsa respectării reducerii animațiilor. |
| Adaptare la dimensiuni | 2 | Bara nu încape nici în fereastra normală de 420 px. |
| Performanță | Neevaluată | Nu s-a făcut profilare; nu se afirmă un câștig de performanță. |
| Încredere | 3 | Datele sunt locale, dar unele butoane nu fac ceea ce indică eticheta. |
| Calitatea implementării UI | 3 | Arhitectura există; componentele îmbinate aveau comportamente inconsistente. |

## Verificare

- Testele existente pentru taskuri, recurență, alarme, focus, persistență, preferințe și închidere rămân incluse.
- `test/apdesign_test.dart`: filtre combinate cu căutare, selectare explicită focus, toate cele patru secțiuni la 320/390/420/768/1024/1440 px, setări și formular task, text mărit 150%, alarmă în panou/mod compact, amânare și reducerea animațiilor.
- Capturi generate în `.qa/apdesign/`, inspectate vizual pentru pagini, setări, formular și alarmă. Directorul este ignorat de Git.
- Build Windows Release și analiză statică.
- Testele native Windows nu au fost relansate în această revizie: instanța utilizatorului a rămas deschisă, iar aplicația permite un singur proces. Randarea Flutter nu înlocuiește verificarea poziției reale a ferestrei pe monitoare.
