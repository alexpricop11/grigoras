from pathlib import Path
import shutil
import xml.etree.ElementTree as ET
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from PIL import Image,ImageDraw,ImageFont
root=Path(__file__).resolve().parents[1]
qa=root/'.qa'
for name in ['Grigoras_Cerinte_Functionale_V1_diagram.docx','schema_grigoras.drawio']:
    target=qa/'source'/name
    if not target.exists(): shutil.copy2(root/name,target)
# Both the editable diagram and the illustration share exactly the same nodes.
nodes=[('user','Utilizator',520,20,360,65),('ui','Flutter UI\nAstăzi • Taskuri • Notițe\nMascotă și formulare',440,135,520,100),('controller','AppController\nCRUD • progres • recurență',440,290,520,85),('alarms','AlarmService\nCoadă • amânare • anulare',30,440,390,85),('focus','FocusService\n25 min • pauză 5 min\nRecuperare după restart',505,440,390,95),('mood','MascotStateService\nPriorități automate\nImaginile PNG existente',980,440,390,95),('repo','LocalRepository\nJSON v1 • UTC • backup\nScrieri serializate și înlocuire atomică',30,620,540,100),('windows','Integrare Windows\nMethodChannel • GetCursorPos\nGetLastInputInfo • DesktopWindowService\nwindow_manager • screen_retriever',790,620,580,125)]
edges=[('user','ui'),('ui','controller'),('controller','alarms'),('controller','focus'),('controller','mood'),('controller','repo'),('controller','windows'),('ui','windows')]
mx=ET.Element('mxfile',host='app.diagrams.net',version='24.7.17',type='device')
diagram=ET.SubElement(mx,'diagram',id='grigoras-local',name='Arhitectură offline Grigoraș')
model=ET.SubElement(diagram,'mxGraphModel',dx='1400',dy='780',grid='1',gridSize='10',page='1',pageScale='1',pageWidth='1400',pageHeight='780')
r=ET.SubElement(model,'root');ET.SubElement(r,'mxCell',id='0');ET.SubElement(r,'mxCell',id='1',parent='0')
image=Image.new('RGB',(1400,780),'white');draw=ImageDraw.Draw(image)
font=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',24)
positions={n[0]:n for n in nodes}
routes={
 ('user','ui'):[(700,85),(700,135)],
 ('ui','controller'):[(700,235),(700,290)],
 ('controller','alarms'):[(700,375),(700,405),(225,405),(225,440)],
 ('controller','focus'):[(700,375),(700,440)],
 ('controller','mood'):[(700,375),(700,405),(1175,405),(1175,440)],
 ('controller','repo'):[(440,332),(10,332),(10,670),(30,670)],
 ('controller','windows'):[(960,332),(1380,332),(1380,682),(1370,682)],
 ('ui','windows'):[(960,185),(1395,185),(1395,710),(1370,710)],
}
for i,(a,b) in enumerate(edges):
    route=routes[(a,b)]
    draw.line(route,fill='#817a99',width=3)
    end,previous=route[-1],route[-2]
    if end[1]>previous[1]: arrow=[(end[0]-6,end[1]-10),(end[0]+6,end[1]-10),end]
    elif end[0]>previous[0]: arrow=[(end[0]-10,end[1]-6),(end[0]-10,end[1]+6),end]
    else: arrow=[(end[0]+10,end[1]-6),(end[0]+10,end[1]+6),end]
    draw.polygon(arrow,fill='#817a99')
    ports='exitX=0.5;exitY=1;entryX=0.5;entryY=0;'
    if (a,b)==('controller','repo'): ports='exitX=0;exitY=0.5;entryX=0;entryY=0.5;'
    elif b=='windows': ports='exitX=1;exitY=0.5;entryX=1;entryY=0.5;'
    cell=ET.SubElement(r,'mxCell',id=f'edge{i}',edge='1',parent='1',source=a,target=b,style='endArrow=classic;html=1;strokeColor=#817a99;'+ports)
    geometry=ET.SubElement(cell,'mxGeometry',relative='1',attrib={'as':'geometry'})
    points=ET.SubElement(geometry,'Array',attrib={'as':'points'})
    for x,y in route[1:-1]: ET.SubElement(points,'mxPoint',x=str(x),y=str(y))
for id,label,x,y,w,h in nodes:
    cell=ET.SubElement(r,'mxCell',id=id,value=label,vertex='1',parent='1',style='rounded=1;whiteSpace=wrap;html=0;fillColor=#f1edff;strokeColor=#7c6bb0;fontColor=#191329;fontSize=20;')
    ET.SubElement(cell,'mxGeometry',x=str(x),y=str(y),width=str(w),height=str(h),attrib={'as':'geometry'})
    draw.rounded_rectangle((x,y,x+w,y+h),radius=14,fill='#f1edff',outline='#7c6bb0',width=2)
    draw.multiline_text((x+w/2,y+h/2),label,font=font,fill='#191329',anchor='mm',align='center',spacing=3)
ET.indent(mx)
ET.ElementTree(mx).write(root/'schema_grigoras.drawio',encoding='utf-8',xml_declaration=True)
image.save(qa/'docx'/'architecture.png')
# Preserve the original as a source; replace obsolete AI requirements with the current specification.
d=Document()
section=d.sections[0];section.page_width=Inches(8.27);section.page_height=Inches(11.69)
section.top_margin=section.bottom_margin=Inches(.8);section.left_margin=section.right_margin=Inches(.85)
normal=d.styles['Normal'];normal.font.name='Calibri';normal.font.size=Pt(11);normal.paragraph_format.space_after=Pt(7)
for name in ['Title','Heading 1','Heading 2']:
    d.styles[name].font.name='Calibri';d.styles[name].font.color.rgb=RGBColor(0,0,0)
    d.styles[name].paragraph_format.keep_with_next=True
    d.styles[name].paragraph_format.space_after=Pt(8)
d.styles['Title'].font.size=Pt(25)
d.styles['Heading 1'].font.size=Pt(17)
d.styles['Heading 2'].font.size=Pt(13)
def p(text):d.add_paragraph(text)
def h(text):d.add_heading(text,level=2)
def page(title):d.add_page_break();d.add_heading(title,level=1)
d.add_paragraph('Cerințe funcționale pentru Grigoraș',style='Title')
p('Companion desktop de productivitate pentru Windows\nVersiunea locală offline • 12 octombrie 2026')
p('Grigoraș gestionează taskuri, alarme, notițe și sesiuni de focus într-o singură fereastră. Mascota reacționează automat la evenimente și la activitatea Windows. Documentul descrie comportamentul versiunii implementate și criteriile de verificare.')
h('Contextul proiectului')
p('Universitatea Tehnică a Moldovei\nFacultatea Calculatoare Informatică și Microelectronică\nDepartamentul Informatică și Ingineria Sistemelor\nDisciplina Ingineria Programării')
p('Executanți: Pricop Alexandru, Zaharenco Mihail, Malețchi Mirela, Pavalache Victor.\nChișinău, 2026')
mascot=root/'Grigoras Mascota/assets/grigoras_hi_no.bg.png'
if mascot.exists():
    d.add_picture(str(mascot),width=Inches(1.65));d.paragraphs[-1].alignment=WD_ALIGN_PARAGRAPH.CENTER
h('Domeniul versiunii')
p('Sunt incluse notițele independente, focusul, recurența și expresiile automate. Chatul AI, conturile, sincronizarea online, Rive și un serviciu API separat nu fac parte din implementarea curentă. Aplicația folosește Flutter, Dart și imaginile PNG existente.')
page('Interfață și gestionarea taskurilor')
h('Pornire și acces la panou')
p('Utilizatorul introduce un nume și pornește sesiunea. Numele rămâne în shared_preferences. Mascota apare în zona dreapta jos a monitorului. Clickul deschide panoul Astăzi, Taskuri și Notițe; tragerea mută fereastra fără deschiderea panoului. Butonul Deschide panoul permite accesul prin tastatură.')
p('Se folosește aceeași fereastră, extinsă pentru panou și restrânsă pentru mascotă. La revenire se păstrează poziția mascotei; dimensiunea și poziția sunt limitate la zona de lucru a monitorului. Notificările extind temporar fereastra. Formularele și listele se derulează la dimensiuni mici.')
h('Taskuri și câmpuri')
p('Un task are identificator stabil, titlu obligatoriu, descriere, prioritate scăzută, normală sau ridicată, termen opțional, alarmă opțională și repetare fără, zilnic sau săptămânal. Alarma este independentă de termen. Momentele sunt salvate în UTC și afișate în ora locală.')
p('Utilizatorul poate crea, edita, șterge cu confirmare, finaliza și redeschide taskuri. Lista permite căutare în titlu și descriere și filtre pentru active, finalizate sau toate. Editările actualizează imediat coada alarmelor; ștergerea sau finalizarea elimină alarma activă și încheie focusul asociat.')
h('Recurență și istoric')
p('Finalizarea păstrează apariția în istoric și creează următoarea apariție viitoare. Se avansează cu zile calendaristice locale, zilnic sau săptămânal; ora termenului rămâne aceeași. Diferența dintre alarmă și termen este păstrată. Legătura nextId împiedică generarea unei copii suplimentare la redeschidere și refinalizare.')
h('Criterii de verificare')
p('Titlul gol este respins. Editarea, filtrele și căutarea reflectă datele curente. Ștergerea cere confirmare. Recurența sare peste aparițiile vechi, păstrează ora locală și nu produce duplicate. Clickul și tragerea sunt verificate separat în teste de widget.')
page('Astăzi notițe și alarme')
h('Rezumatul zilei')
p('Astăzi afișează taskurile întârziate, taskurile scadente astăzi, următoarea alarmă și progresul zilnic. Progresul folosește reuniunea taskurilor scadente astăzi și a celor finalizate astăzi. Fiecare identificator contribuie o singură dată.')
h('Notițe independente')
p('Notițele au identificator, titlu obligatoriu și conținut. Pot fi create, editate, căutate și șterse cu confirmare. Transformă în task deschide formularul cu titlul și conținutul copiate. Taskul este creat numai la salvare; notița originală rămâne disponibilă.')
h('Programarea alarmelor')
p('Alarmele sunt verificate la pornire și la fiecare 30 de secunde. După o pauză de execuție sunt recuperate alarmele ratate. Verificarea continuă și cu panoul închis. Alarmele simultane intră într-o coadă persistentă ordonată după momentul programat.')
p('Notificarea afișează taskul și oferă Finalizează, Amână 10 minute, Deschide taskul și Închide notificarea. Amânarea reprogramează alarma relativ la ora curentă. Închiderea marchează alarma ca tratată, astfel încât să nu reapară la fiecare verificare sau restart. Editarea momentului poate rearma alarma.')
p('Sunetul este opțional. Mascota are expresie atentă cât există alarme în coadă. Editarea, finalizarea și ștergerea unui task sincronizează coada, fără pierderea celorlalte alarme.')
h('Limite de execuție')
p('Alarmele funcționează cât procesul rulează. Aplicația nu trezește calculatorul și nu notifică după închiderea completă. La repornire sunt recuperate alarmele rămase netratate. Nu sunt necesare servicii online.')
h('Criterii de verificare')
p('Testele acoperă progresul fără dublă numărare, conversia notiței cu păstrarea originalului, alarme simultane, amânare, anulare prin editare sau ștergere, închidere persistentă și recuperarea alarmelor după restart.')
page('Focus și comportamentul mascotei')
h('Sesiuni de focus')
p('Un task activ poate porni o sesiune de lucru de 25 de minute. Există cel mult o sesiune activă. Utilizatorul o poate pune în pauză, relua sau opri. Durata este calculată dintr-un moment de sfârșit, pentru a rămâne corectă după suspendare.')
p('La expirarea lucrului, utilizatorul confirmă separat finalizarea taskului sau pornește o pauză opțională de 5 minute. Expirarea nu finalizează automat taskul. Starea focusului este salvată; după restart sesiunea este oprită temporar și sunt oferite reluarea sau încheierea ei. Pentru o sesiune deja expirată rămâne disponibilă confirmarea explicită.')
h('Expresii automate')
p('Prioritatea stărilor este: alarmă, celebrare, focus, salut, inactivitate, progres și cursor sau neutru. Finalizarea unui task produce celebrare timp de 4 secunde. Finalizarea tuturor taskurilor zilei produce expresia fericită. Focusul activ folosește expresia concentrată, iar pornirea produce salut.')
p('După 5 minute fără intrare Windows, mascota devine plictisită. La revenire afișează o singură dată progresul zilei și următoarea alarmă. Mișcarea cursorului nu anulează alarma sau celebrarea. Setarea Urmărește cursorul afectează numai reacția la cursor.')
h('Accesul la Windows')
p('Canalul grigoras/windows citește poziția globală prin GetCursorPos și inactivitatea prin GetLastInputInfo. Aplicația nu mută cursorul, nu execută clickuri și nu controlează tastatura. window_manager și screen_retriever gestionează fereastra și zona vizibilă a monitoarelor.')
h('Criterii de verificare')
p('Ceasul și accesul Windows sunt injectabile. Testele folosesc timp controlat pentru pauză, reluare, expirare și restart; verifică faptul că taskul rămâne activ până la confirmare. Testele stărilor verifică întreaga ordine de prioritate și rezumatul unic după inactivitate.')
page('Arhitectură persistență și verificare')
h('Componentele implementate')
d.add_picture(str(qa/'docx'/'architecture.png'),width=Inches(6.55))
p('Figura 1. Arhitectura aplicației locale. schema_grigoras.drawio este sursa editabilă a diagramei.')
p('Modelele Task, Note, FocusSession și AppData sunt separate de LocalRepository, AppController și serviciile AlarmService, FocusService, MascotStateService și integrarea Windows. Interfața este alcătuită din ecranul de pornire, panoul companionului și widgetul imaginii mascotei.')
h('Salvare și recuperare')
p('Datele sunt păstrate în %APPDATA%\\Grigoras\\grigoras.json, cu schema versionată v1. Scrierile sunt serializate: se scrie un fișier temporar, se păstrează generația precedentă în grigoras.backup.json, apoi se înlocuiește atomic fișierul principal. La citire se încearcă backupul dacă principalul este corupt. Recuperarea și erorile de salvare sunt afișate; dacă ambele fișiere sunt invalide, editarea este blocată pentru protejarea datelor.')
p('Numele, sunetul și urmărirea cursorului rămân în shared_preferences. Setările oferă închiderea explicită a aplicației. Fișierele locale nu sunt trimise către un serviciu extern.')
h('Verificare tehnică')
p('Verificările automate includ CRUD, căutare, progres, notițe, persistență, backup, alarme, recurență, focus, inactivitate, priorități vizuale și interacțiuni în ferestre mici. Comenzile de validare sunt flutter analyze, flutter test și flutter build windows. Executabilul este produs în build\\windows\\x64\\runner\\Release\\grigoras.exe; distribuirea necesită întregul director Release.')
for container in [d.styles.element,d.element]:
    for border in list(container.xpath('.//w:pBdr')): border.getparent().remove(border)
d.core_properties.title='Cerințe funcționale pentru Grigoraș'
d.core_properties.subject='Companion desktop offline pentru Windows'
d.save(root/'Grigoras_Cerinte_Functionale_V1_diagram.docx')
print('Updated DOCX and editable architecture diagram')
