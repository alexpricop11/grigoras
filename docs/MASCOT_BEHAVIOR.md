# Logica mascotei și a acțiunilor

## Reacții previzibile

Mascota nu alternează aleatoriu între fericit și trist și nu simulează foame sau pedepse. Tristețea rămâne doar un asset disponibil, fără declanșare automată arbitrară.

Prioritatea expresiilor este: alarmă → celebrarea unui task (4 secunde) → focus de lucru activ → fericire după hrănire (30 de secunde) → salutul de pornire → inactivitate Windows → toate taskurile zilei finalizate → cursor/neutru. O pauză de 5 minute nu este prezentată ca muncă intensă. Hrănirea nu oprește alarma și nu marchează taskuri drept finalizate.

Mesajul compact explică starea curentă. Confirmarea hrănirii dispare după 3 secunde, dar reacția fericită continuă 30 de secunde de la ultima hrănire. În rest, clickul deschide panoul, iar tragerea mută mascota.

## Clickuri prin zona liberă

Fereastra compactă primește o regiune Windows construită din conținutul vizibil. Silueta exterioară este calculată din transparența imaginii mascotei, cu o mică marjă pentru animație; butonul de hrănire și notificările au zone proprii. Golurile transparente interioare dintre primul și ultimul pixel al unui rând rămân interactive. Nu este un test alfa exact pe fiecare pixel al fiecărui cadru animat.

Panoul și dialogurile restabilesc regiunea completă. Actualizarea ține cont de DPI. Modificarea necesită rebuild și relansarea executabilului nativ; hot reload nu actualizează codul C++.

## Taskuri și alarme

Listele pun taskurile active înaintea celor finalizate. Primul termen sau prima alarmă neînchisă determină ordinea, urmate de prioritate și un criteriu stabil. Istoricul este ordonat descrescător după finalizare. Căutarea și filtrele se aplică împreună.

Finalizarea, amânarea și închiderea alarmei folosesc taskul curent după ID, pentru a evita modificarea unei copii vechi după editare. Taskurile șterse sau deja finalizate nu pot primi o amânare. Recurența, coada de alarme și salvarea rămân gestionate de controller.

## Focus

Se poate porni o singură sesiune, pe un task existent și activ. O sesiune expiră la termenul real, inclusiv ultima fracțiune de secundă. O sesiune cu zero secunde nu poate fi reluată accidental.

Expirarea nu finalizează taskul. Utilizatorul alege: confirmă finalizarea, pornește pauza de 5 minute sau încheie sesiunea fără finalizare. Trecerea la pauză se salvează o singură dată, fără o stare intermediară fără sesiune. Confirmările repetate nu redeschid taskul și nu generează recurențe suplimentare.

Finalul lucrului și finalul pauzei emit câte un singur sunet, dacă preferința „Sunete de notificare” este activă. O alarmă simultană are prioritate față de acest sunet. Notificarea compactă de recuperare/expirare deschide direct secțiunea Focus.

## Verificări

Testele Flutter acoperă acțiunile, stările, hrănirea, prioritățile, filtrarea, persistența, focusul și layoutul. Testele native din `test/native` verifică regiunea reală Windows și resetarea ei, în ferestre ascunse, la DPI 100%, 125%, 150% și 200%; nu simulează clickuri în aplicațiile utilizatorului. Testele nu necesită Computer Use și nu modifică datele personale.

## Mers până la destinația aleasă prin tragere

Tragerea mascotei compacte afișează o previzualizare semitransparentă. La eliberare, mascota revine invizibil la punctul inițial, apoi merge spre poziția aleasă, cu balans și pași stilizați. O deplasare foarte scurtă sau anularea cu Escape nu pornește mersul. Dacă este activă reducerea animațiilor, mutarea rămâne directă.

Clickul deschide panoul și oprește deplasarea. O nouă tragere înlocuiește traseul curent. Alarmele, deschiderea panoului și închiderea aplicației anulează mersul. Cât o notificare este deja vizibilă, tragerea mută imediat fereastra, ca alarma să rămână accesibilă.

Traseul și zonele de lucru ale monitoarelor folosesc coordonate fizice Windows. La final, ancora ferestrei este sincronizată cu API-ul existent. Fiecare scriere de poziție este așteptată și serializată; anularea invalidează cadrele rămase. Coordonatele sunt limitate la zona vizibilă, inclusiv când dimensiunea ferestrei se schimbă la trecerea între scalări DPI. Previzualizarea revine la opacitate completă inclusiv după erori.

Teste: `mascot_walk_service_test.dart` pentru traseu și anulare; `walking_mascot_test.dart` pentru animație și reducerea mișcării; `drag_walk_integration_test.dart` pentru ordinea operațiilor native simulate, scalări diferite și restaurarea opacității. Acestea nu simulează tragerea reală pe desktopul utilizatorului.

## Sunetul alarmei

Alarmele folosesc acum un WAV original cu trei note, încorporat ca resursă în executabilul Windows. Este redat repetat, asincron, cât există o alarmă afișată și sunetul este activ. Finalizarea, amânarea, închiderea ultimei notificări, dezactivarea sunetului și închiderea aplicației opresc redarea. Schimbarea între taskurile din coadă nu creează redări suprapuse.

Activarea sunetului în timp ce o alarmă este deja afișată pornește alarma. Finalul focusului este un singur semnal și nu întrerupe o alarmă activă. În Setări există „Testează sunetul” pentru o previzualizare, fără a crea un task. Erorile audio rămân vizibile; un executabil nativ vechi cere repornire completă.

Generator reproductibil: `tools/generate_alarm_sound.py`. WAV: `windows/runner/resources/alarm.wav`, PCM16 mono, 44100 Hz, 3 secunde. Redarea folosește API-ul Windows PlaySound; sunetul live și ieșirea fizică a calculatorului nu au fost testate prin Computer Use.
