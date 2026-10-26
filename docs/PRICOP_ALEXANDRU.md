# Pricop Alexandru — pornire, alarme, salvare și setări

Acest modul acoperă partea lui Pricop Alexandru din împărțirea proiectului. Folosește modelele și formularele existente pentru taskuri, notițe și focus; animațiile mascotei rămân în sarcina Mirelei.

## Pornire

Utilizatorul introduce numele și pornește sesiunea prin buton sau Enter. Numele gol produce un mesaj lângă câmp. Numele este salvat și reîncărcat la pornirile următoare. În timpul pornirii, o nouă cerere este blocată. Dacă salvarea sau pregătirea ferestrei eșuează, formularul rămâne disponibil pentru reîncercare.

Fișiere: `lib/screens/start_screen.dart`, `lib/services/user_preferences_services.dart`.

## Alarme

Alarmele sunt independente de termen. Sunt verificate la încărcarea datelor, apoi la fiecare 30 de secunde efective. După suspendare sunt recuperate alarmele ratate. Coada persistentă este ordonată după ora alarmei și nu conține duplicate.

Notificarea oferă Finalizează, Amână 10 minute, Deschide taskul și Închide notificarea. Editarea momentului rearmează alarma; finalizarea sau ștergerea elimină notificarea. Închiderea notificării rămâne memorată după restart. Preferința de sunet este încărcată înainte de afișarea alarmelor și sunetul este emis o singură dată pentru notificarea afișată.

Fișiere: `lib/services/productivity_services.dart`, `lib/controllers/app_controller.dart`, secțiunea notificărilor din `lib/widgets/companion.dart`.

## Salvare și recuperare

Taskurile, notițele, coada alarmelor și sesiunea focus sunt salvate automat în `%APPDATA%\Grigoras\grigoras.json`. Scrierile sunt serializate; atât fișierul principal, cât și backupul se înlocuiesc prin fișiere temporare.

La recuperarea din backup, fișierul principal corupt este păstrat în `grigoras.corrupt.json`. Se verifică și validitatea datelor taskurilor și notițelor. Dacă principalul și backupul nu pot fi citite, sursele sunt păstrate și editarea este oprită. Aplicația poate fi închisă în această stare fără a rescrie fișierele.

Erorile sunt afișate, iar utilizatorul are acțiunea Reîncearcă salvarea. Închiderea prin Setări sau prin comenzile Windows verifică salvarea înainte de ieșire. O eroare de scriere lasă aplicația deschisă.

Fișiere: `lib/repositories/local_repository.dart`, `lib/controllers/app_controller.dart`, integrarea închiderii din `lib/widgets/companion.dart`.

## Setări

Sunetul și urmărirea cursorului pot fi activate sau dezactivate. Valorile sunt păstrate între porniri. Dacă o setare nu poate fi salvată, este afișat un mesaj și controlul păstrează valoarea anterioară. Închiderea panoului lasă procesul și alarmele active; Închide aplicația oprește procesul după verificarea salvării.

Fișiere: `lib/widgets/settings_dialog.dart`, `lib/services/user_preferences_services.dart`.

## Verificare

```powershell
flutter analyze
flutter test
flutter test integration_test/windows_test.dart -d windows
flutter build windows
```

Testele specifice sunt în `test/startup_alexandru_test.dart`, `test/settings_alexandru_test.dart` și `test/alarm_storage_alexandru_test.dart`. Testul Windows folosește date temporare și verifică inclusiv interceptarea închiderii când salvarea eșuează.

## Corecții după review

Închiderea blochează modificările, așteaptă încărcarea și verificarea în curs, apoi salvează ultima stare după scrierile deja programate. La o eroare, editarea este reactivată. Sunt așteptate și preferințele aflate în curs de salvare.

Scrierile preferințelor sunt serializate între instanțele serviciului. La eroare se restaurează valoarea precedentă din cache. O salvare reușită actualizează aplicația inclusiv dacă dialogul a fost închis prin Escape sau click în exterior.

Scenariile de regresie se află în `test/review_fixes_test.dart`.

## Protecții suplimentare

Pe Windows este permisă o singură instanță Grigoraș în sesiunea desktop. O nouă lansare aduce în față fereastra existentă și se încheie înainte de încărcarea datelor. Înainte de testele de integrare, închide instanțele Grigoraș deja pornite.

Formularele deschise sunt protejate pe durata închiderii. Dacă salvarea finală eșuează, formularul și conținutul său rămân disponibile. O editare acceptată înainte de animația de închidere a formularului este inclusă în ultima salvare.

Dialogurile de setări afișează starea curentă salvată, inclusiv când o operație pornită într-un dialog anterior se termină mai târziu. Citirile și scrierile preferințelor sunt serializate. Scenariile suplimentare se verifică în `test/critical_fixes_test.dart` și în testul Windows de lansare a unei a doua instanțe.
