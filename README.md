# Grigoraș

Companion desktop offline pentru Windows, realizat în Flutter și Dart.

Click pe mascotă deschide panoul **Astăzi**, **Taskuri** și **Notițe**. Tragerea mută fereastra. Expresiile sunt automate: alarmă, celebrare, focus, salut, inactivitate, progres și cursor, în această ordine.

Taskurile au descriere, prioritate, termen și alarmă independente, plus repetare zilnică sau săptămânală. Finalizarea păstrează istoricul și generează următoarea apariție viitoare. Notițele pot precompleta formularul unui task fără a fi șterse. Focusul durează 25 de minute, cu pauză opțională de 5 minute și confirmarea separată a finalizării.

## Date locale

Datele JSON v1 sunt în `%APPDATA%\Grigoras\grigoras.json`, cu generația anterioară în `grigoras.backup.json`. Scrierile sunt serializate și folosesc fișier temporar și înlocuire atomică. Datele calendaristice sunt salvate în UTC și afișate local. Numele, sunetul și urmărirea cursorului sunt în `shared_preferences`.

La coruperea fișierului principal se încearcă backupul. Dacă ambele fișiere sunt invalide, aplicația le păstrează și oprește editarea. Erorile de salvare sunt afișate și închiderea explicită a aplicației este oprită dacă datele nu pot fi salvate.

Alarmele sunt verificate la pornire și la fiecare 30 de secunde. Windows Task Scheduler programează și redeschiderea automată a aplicației la următoarea alarmă, chiar dacă procesul a fost închis. Pornirea de alarmă sare peste formularul de bun venit și încarcă datele și preferințele existente. Calculatorul trebuie să fie pornit, contul conectat, iar aplicația să rămână în folderul din care a fost programată. Nu trezește calculatorul din repaus și nu poate suna cu PC-ul oprit. Programarea ratată poate fi recuperată cu întârziere de Windows sau la următoarea deschidere a aplicației. Erorile programării sunt afișate separat de erorile de salvare. Focusul recuperat cere alegerea utilizatorului. Aplicația nu include chat AI, conturi sau sincronizare.

## Dezvoltare și verificare

```powershell
flutter pub get
flutter analyze
flutter test
flutter test integration_test/windows_test.dart -d windows
flutter build windows
```

Testele unitare și de widget folosesc ceas și acces Windows injectabile. Testul de integrare verifică pe Windows canalul nativ, dimensiunile panoului și restaurarea poziției; scrie captura în `.qa/ui/panel.png`, folosind date temporare separate de cele personale.

Executabilul: `build\windows\x64\runner\Release\grigoras.exe`. Pentru distribuire se copiază **întregul director Release**, inclusiv bibliotecile și directorul `data`.

Cerințele sunt în `Grigoras_Cerinte_Functionale_V1_diagram.docx`, iar arhitectura editabilă în `schema_grigoras.drawio`. Scriptul `tools/update_documentation.py` reproduce documentația și păstrează prima versiune sursă în `.qa/source`.
# grigoras

Partea lui Pricop Alexandru (pornire, alarme, salvare și setări) este descrisă în [docs/PRICOP_ALEXANDRU.md](docs/PRICOP_ALEXANDRU.md).
