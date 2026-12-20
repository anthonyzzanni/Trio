# Trio AZ · Copilot

Apri **Impostazioni → Funzioni → Copilot**. Il modulo tiene un diario a parte. Aggiungere un pasto qui non registra i carboidrati in Trattamenti, non calcola un bolo e non cambia i target. Il pulsante di conferma della routine registra soltanto una risposta. Non modifica l’erogazione.

## Prima prova

1. Scegli **Prova martedì e giovedì · Tennis**, imposta l’ora e controlla i giorni evidenziati. Se vuoi, attiva un promemoria e scegli l’anticipo. Salva. Per rimuoverlo scorri a sinistra sulla routine.
2. Il giorno dell’appuntamento, apri Copilot e scegli **Conferma** o **Oggi no**. Puoi correggere la risposta in giornata. **+15 min** aggiunge un avviso fra 15 minuti. L’orario settimanale rimane invariato. Le conferme non cancellano i promemoria settimanali.
3. In **Salute e Apple Watch**, scegli 7, 30 o 90 giorni e tocca **Leggi da Salute**. Seleziona i permessi che desideri concedere. Le sessioni di tennis registrate nello stesso giorno della settimana e nella stessa ora in almeno tre date diverse producono una proposta. Toccala, rivedi la bozza e salva solo se corrisponde alla tua routine.
4. Per mostrare l’orario della prossima routine nelle due ore precedenti, attiva la relativa opzione con l’attività in tempo reale di Trio già abilitata. L’orario compare al successivo aggiornamento nella Dynamic Island espansa sui dispositivi compatibili. Può non aggiornarsi a telefono bloccato. Non è un allarme.
5. Il pulsante Calendario legge gli appuntamenti delle prossime 24 ore su richiesta. Copilot mostra fino a 12 eventi e non li modifica.

## Pasti

- Cerca un alimento scrivendo o dettando il nome nella tastiera di iOS. I dati sono riferiti a 100 g. Verifica sempre crudo o cotto e peso effettivo. Il catalogo è un estratto in italiano di [USDA FoodData Central SR Legacy](https://fdc.nal.usda.gov/). Le voci riportano l’ID FDC. Per stimare i carboidrati disponibili è stata sottratta la fibra dai carboidrati totali. La margherita è un esempio illustrativo, non una scheda USDA.
- **Analizza una foto** usa Vision sul dispositivo. Può suggerire un alimento tra un numero limitato di categorie, leggere un codice o mostrare il testo dell’etichetta. Verifica sempre il suggerimento. Una foto non determina peso, condimenti o nutrienti esatti.
- Per un codice a barre puoi interrogare [Open Food Facts](https://world.openfoodfacts.org/data) (ODbL). La richiesta HTTPS invia il codice al servizio, che può vedere l’indirizzo IP. Non vengono inviati foto, diario o dati di Salute. Controlla le informazioni della comunità sull’etichetta. Non usare dati per 100 ml nel campo per 100 g.
- Per una pizza da 350 g mangiata a metà inserisci 350 e scegli ½. Se pesi direttamente la fetta, usa il suo peso e **Intera**. Non applicare due volte la frazione.
- Per una ricetta aggiungi gli ingredienti pesati, inserisci il nome e il peso dell’intero piatto dopo la cottura e converti la bozza. Inserisci il peso della porzione consumata. La conversione sostituisce la lista in bozza. Le calorie sono una stima semplificata 4/4/9 per carboidrati, proteine e grassi.
- Scegli ora ed eventuale promemoria, quindi conferma nel diario. Per eliminare una voce scorri a sinistra. Un promemoria già consegnato può restare nel Centro notifiche.

## Interpretare i confronti

Le finestre di 7, 30 e 90 giorni dipendono dai dati disponibili. I pasti con gli stessi nomi vengono raggruppati anche se le porzioni sono diverse. L’abitudine del momento considera almeno tre giorni distinti entro un’ora dall’orario corrente, distinguendo giorni feriali e fine settimana.

Per ogni confronto si cerca la lettura di Trio più vicina all’orario richiesto entro dieci minuti, escludendo le letture manuali. Nessuna interpolazione. Per i pasti scegli da una a cinque ore. Per lo sport sono indicati inizio, fine e un’ora dopo. La media richiede almeno tre coppie. I dati di Trio possono essere simulati. Salute può includere fonti diverse o doppioni.

Queste associazioni non stabiliscono cause, non prevedono la glicemia futura e non devono guidare dosi o cambi di terapia. Sonno, attività, altri pasti e insulina possono cambiare il risultato. Gli avvisi facoltativi di Copilot non sostituiscono quelli di Trio o del CGM.

## Verifiche prima dell’uso

In simulazione controlla una porzione intera e dimezzata, la rimozione delle voci, il riavvio dell’app, la negazione dei permessi, l’assenza di rete, l’eventuale duplicazione delle letture e un promemoria che attraversa la mezzanotte. Verifica che il diario non generi eventi di trattamento. Usa dati fittizi per queste prove.

## Profili sportivi e fine allenamento

1. In **Impostazioni → Funzioni → Copilot**, apri **Sport e preset** sulla routine già salvata. Seleziona sport, durata prevista, intensità e, se vuoi, un preset già presente in Trio. Salva l’associazione. Verifica di nuovo la scelta se cambi sport. Le vecchie routine contenenti la parola Tennis sono riconosciute per nome. La durata iniziale di 90 minuti è modificabile e riguarda soltanto l’agenda.
2. **Apri regolazioni di Trio** porta ai controlli originali. Il preset associato è un riferimento e non indica quale profilo è attivo. Un override può modificare più parametri. La percentuale visualizzata non descrive necessariamente la basale erogata. L’obiettivo è indicato in mg/dL. Se il preset è stato eliminato o ricreato, selezionalo di nuovo.
3. Per il riconoscimento attiva **Rileva da Salute** e autorizza la lettura degli allenamenti. Avvia la registrazione su Watch e terminala quando hai finito. Il riconoscimento dipende dall’arrivo di un allenamento concluso in Salute, anche da altre sorgenti. Non si basa sull’inattività o sulla sola frequenza cardiaca.
4. Serve un’unica sessione dello stesso sport iniziata entro 60 minuti dall’orario della routine. Le registrazioni contrassegnate come manuali sono escluse. Per la palestra valgono gli allenamenti di forza tradizionali o funzionali. I dati recenti vengono riletti all’apertura di Trio. Il riepilogo è temporaneo. La fine inserita manualmente viene salvata nel diario della routine e può essere annullata.
5. Se hai autorizzato le notifiche, Copilot può inviare un avviso discreto per un allenamento concluso nelle ultime due ore dopo l’attivazione. iOS può ritardare la consegna o limitarla a quando riapri Trio. In caso di dati mancanti o ambigui usa **Ho finito · solo diario**.
6. La settimana continua normalmente. La fine della sessione non interrompe né prolunga l’override o l’obiettivo temporaneo e non ripristina la basale. Controlla in Trio l’eventuale regolazione attiva e la scadenza. La gestione resta quella originale di Trio. Non usare l’avviso come conferma del ripristino della terapia.

### Prove con microinfusore simulato

- Verifica che la routine già salvata conservi orario e giorni dopo l’aggiornamento.
- Associa e scollega un preset. Nessuna delle due azioni deve attivarlo.
- Prova un allenamento compatibile, uno sport diverso, due sessioni sovrapposte e la negazione dei permessi.
- Controlla la fine manuale, l’annullamento e la visualizzazione del profilo nelle regolazioni. Lo stato terapeutico non deve cambiare per effetto di Copilot.
