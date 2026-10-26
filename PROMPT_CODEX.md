# Prompt de implementare pentru Codex

Lucrează în proiectul Flutter pentru Windows din D:\grigoras.

Analizează codul existent și documentul D:\grigoras\Grigoras_Cerinte_Functionale_V1_diagram.docx.

Implementează complet transformarea lui Grigoraș într-un companion desktop de productivitate. Nu te opri la propuneri; modifică aplicația, verifică și corectează problemele găsite. Ia singur deciziile tehnice uzuale.

## Obiectiv

Elimină meniul de selectare manuală „Expresii”. Creează un task manager cu alarme, notițe, focus și taskuri repetitive. Expresiile mascotei trebuie să se schimbe automat în funcție de activitatea utilizatorului.

Păstrează Flutter/Dart, imaginile existente ale mascotei și funcționarea offline. Chatul AI, conturile și sincronizarea online rămân în afara acestei implementări.

## 1. Interfață

Click pe mascotă deschide un panou cu Astăzi, Taskuri și Notițe.

Tragerea mascotei mută fereastra, fără să deschidă accidental panoul.

Folosește aceeași fereastră: extinsă pentru panou și restrânsă pentru mascotă. La închiderea panoului revino la poziția mascotei. Păstrează fereastra în zona vizibilă a monitorului.

Interfață modernă, întunecată, cu accente violet, texte în română, navigare prin tastatură și formulare fără overflow.

## 2. Taskuri

Implementează:
- Creare, editare, ștergere cu confirmare.
- Finalizare și redeschidere.
- Căutare și filtre active/finalizate.
- Titlu obligatoriu, descriere, prioritate, termen opțional.
- Alarmă opțională, independentă de termen.
- Repetare: fără, zilnic sau săptămânal.

La finalizarea unui task repetitiv, păstrează apariția finalizată în istoric și creează următoarea apariție viitoare. Păstrează ora locală și distanța dintre alarmă și termen. Evită generarea duplicatelor.

## 3. Astăzi

Afișează:
- Taskurile întârziate.
- Taskurile scadente astăzi.
- Următoarea alarmă.
- Progresul zilnic.

Progresul include taskurile scadente astăzi și cele finalizate astăzi, fără dublă numărare.

## 4. Notițe

Implementează creare, editare, ștergere și căutare pentru notițe independente.

Acțiunea „Transformă în task” deschide formularul precompletat cu titlul și conținutul notiței. Păstrează notița originală.

## 5. Alarme

Verifică alarmele la pornire și la fiecare 30 de secunde.

Afișează lângă mascotă notificarea taskului, cu sunet opțional și acțiuni:
- Finalizează
- Amână 10 minute
- Deschide taskul
- Închide notificarea

Folosește o coadă persistentă pentru alarme simultane. Evită repetarea continuă a alarmelor deja închise. Editarea, ștergerea și finalizarea taskurilor trebuie să actualizeze coada.

Recuperează alarmele ratate după repornire sau suspendare. Alarmele funcționează cât aplicația rulează, inclusiv cu panoul închis. Nu implementa trezirea calculatorului sau alarme după închiderea completă a procesului.

## 6. Focus

Permite selectarea unui task și pornirea unei sesiuni:
- 25 de minute de lucru.
- Pauză opțională de 5 minute.
- Pauză, reluare și oprire.
- O singură sesiune activă.

La expirare, cere separat confirmarea finalizării taskului. Salvează sesiunea; după restart oferă reluarea sau încheierea ei, fără finalizarea automată a taskului.

## 7. Mascotă

Conectează expresiile existente la evenimente:
- Pornire: salut.
- Task finalizat: celebrare timp de 4 secunde.
- Toate taskurile zilei terminate: fericit.
- Focus activ: gândește/concentrat.
- Alarmă: expresie atentă și mesaj.
- Inactivitate Windows de 5 minute: plictisit.
- În rest: cursor/neutru.

Respectă prioritatea: alarmă → celebrare → focus → salut → inactivitate → progres → cursor/neutru.

Mișcarea cursorului nu trebuie să anuleze alarma sau celebrarea.

Implementează citirea poziției globale a cursorului și a inactivității Windows printr-un canal nativ. Nu controla mouse-ul sau tastatura.

La revenirea după inactivitate afișează o singură dată un rezumat al zilei și următoarea alarmă.

## 8. Arhitectură și salvare

Separă:
- Modelele de date.
- Repository-ul local.
- Controllerul aplicației.
- Serviciile pentru alarme, focus și starea mascotei.
- Integrarea Windows.
- Widgeturile interfeței.

Injectează ceasul și accesul Windows pentru teste.

Salvează datele într-un JSON versionat în directorul de date al aplicației, cu scrieri serializate, înlocuire atomică și backup. Stochează momentele în UTC și afișează-le în ora locală.

Păstrează numele existent și preferințele simple în shared_preferences. Afișează erorile de salvare și gestionează recuperarea din backup.

Setările includ sunetul, urmărirea cursorului și închiderea explicită a aplicației.

## 9. Documentație

Actualizează cerințele DOCX și schema_grigoras.drawio pentru comportamentul implementat:
- Include notițe, focus, recurență și expresii automate.
- Corectează excluderea notițelor din cerințele vechi.
- Reflectă arhitectura reală, fără componente AI sau Rive prezentate ca deja implementate.
- Verifică vizual documentul modificat.

## 10. Verificare

Adaugă teste relevante pentru:
- CRUD, filtre, progres și conversia notițelor.
- Persistență, restart și backup.
- Alarme simultane, amânare și anulare.
- Recurență fără duplicate.
- Focus și recuperarea sesiunii.
- Prioritățile expresiilor.
- Click versus tragere și layout la dimensiuni mici.

Rulează flutter analyze, flutter test și build Windows. Corectează problemele până trec verificările.

Nu suprascrie modificările utilizatorului și nu expune conținutul .env. Nu face commit sau push fără cerere explicită.

La final raportează concis ce ai implementat, verificările efectuate, eventualele limitări și calea executabilului Windows.
