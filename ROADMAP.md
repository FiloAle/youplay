# Roadmap: titoli originali, Cronologia e Scopri

Tre fasi, nell'ordine: ognuna usa la precedente. Un commit per fase.

- [x] Fase 1: titoli originali in tutta l'app
- [ ] Fase 2: Cronologia e Libreria
- [ ] Fase 3: Scopri

## Fase 1: titoli originali

L'app chiede tutto con `hl=it`, e YouTube traduce i titoli che hanno una traduzione (MrBeast in Home: "Ho ricreato i videogiochi nella vita reale!"). Con `hl=en` succede il contrario sui video italiani. Nessuna lingua fissa dà gli originali, e le liste (browse, search, next) non li contengono. L'audio è già quello originale ([PlayerModel.swift](YouPlay/Player/PlayerModel.swift)).

- **Cache dei titoli originali:** ricorda quelli trovati e chiede i mancanti a oEmbed (`youtube.com/oembed`), in parallelo. Sempre originale, nessuna chiave, non soggetto al blocco anti-bot: 30 titoli in 0,3 s. Se fallisce resta il titolo ricevuto.
- **Home:** se i titoli dell'RSS (gli ultimi 15) coincidono con quelli del tab, il canale non viene tradotto e non serve altro. Se ne differisce anche uno, tutti i video di quel canale passano da oEmbed, anche quelli caricati scorrendo. I titoli dell'RSS non fanno da originali: possono essere vecchi, per un video rinominato o un titolo in test A/B (succede con Linus Tech Tips, Veritasium, Mr. RIP).
- **Ricerca, pagine canale, correlati, Scopri:** oEmbed per ogni video, applicato prima di mostrare la lista, così i titoli non cambiano sotto gli occhi.
- **Player:** riceve i video dalle liste, quindi con il titolo già originale.
- **Costo misurato** su 35 canali: circa 300 richieste oEmbed al primo caricamento (canali tradotti o con titoli in test), 1 s in tutto; nessuna al refresh e scorrendo, perché i titoli restano in memoria. Limite noto: oEmbed non risponde per i video con l'incorporamento disattivato, che restano con il titolo ricevuto.

## Fase 2: Cronologia e Libreria

**Archivio** (sul modello di `SubscriptionStore`, nell'environment):
- per ogni video: il video (titolo originale), quando è stato guardato, la posizione;
- file nei Documenti, non nella cache;
- al massimo 500 video; un video rivisto torna in cima senza duplicarsi;
- comandi: rimuovi, cancella tutto, sospendi.

**Player:**
- un video entra in cronologia dopo 30 s di riproduzione effettiva, anche dalla coda o in automatico;
- la posizione si salva ogni 10 s, alla pausa, alla chiusura, al cambio di video e in background;
- riaprendo un video riparte da lì, tranne negli ultimi secondi: allora dall'inizio;
- dirette in corso: in cronologia, senza barra né ripresa. Le dirette passate come gli altri video.

**Video visti:**
- barra di avanzamento sulla miniatura;
- card leggermente attenuata dappertutto, tranne nella Cronologia;
- rimuovendo il video dalla cronologia spariscono barra, attenuazione e punto di ripresa.

**Libreria**, al posto di Seguiti (icona invariata):
- titolo "Libreria", con sotto "Seguiti" o "Cronologia", come la categoria in Home;
- primo pulsante a destra il filtro, come in Home: scelta Seguiti/Cronologia (predefinito Seguiti) e, sotto, le azioni della vista attiva;
- su Seguiti, il pulsante opzioni di oggi resta subito a sinistra del filtro;
- su Cronologia, nel filtro: "Sospendi cronologia" e "Cancella cronologia" (con conferma).

**Vista Cronologia:**
- dal più recente, per giorno: Oggi, Ieri, Questa settimana, poi la data;
- opacità piena, con la barra di avanzamento;
- menu: Aggiungi alla coda, Vai al canale, Rimuovi dalla cronologia; "Rimuovi" anche con lo swipe;
- messaggio quando è vuota.

**Backup:** l'esportazione include la cronologia; l'importazione accetta anche i backup vecchi.

## Fase 3: Scopri

**Tab** "Scopri", icona `square.grid.2x2.fill`, subito dopo Home. Il caricamento della Home passa a livello di app, così Scopri ne riusa i dati senza rifare le richieste.

**Semi** (circa 12, con un po' di casualità, così cambiano a ogni aggiornamento):
- metà dalla cronologia: video degli ultimi 30 giorni guardati per più di metà o per almeno 5 minuti, più peso ai recenti, al massimo 2 per canale;
- metà dai seguiti: video dell'ultimo mese con più visualizzazioni rispetto alla mediana del loro canale, 1 per canale;
- senza cronologia: solo i seguiti.

**Candidati:** i correlati di ogni seme dall'endpoint `next` del client WEB, in parallelo: 20 video con data, visualizzazioni e durata (il sito mobile ne dà 12 senza data). Il parser va esteso alle date abbreviate ("1 h fa", "4 gg fa").

**Punteggio e filtri:**
- somma, sui semi in cui il video compare, di un peso che premia le prime posizioni: i primi correlati sono sul tema, in fondo ci sono virali generici che compaiono sotto semi di temi diversi;
- più peso ai video recenti;
- esclusi: video già visti, canali seguiti, Short, dirette in programma;
- al massimo 2 video per canale, semi presi a turno.

**Composizione:** 3 video di canali non seguiti per ogni video di punta dei seguiti.

**Caricamento:**
- skeleton come in Home;
- calcolo alla prima apertura, poi solo se sono passati più di 30 minuti;
- il pull-to-refresh sceglie nuovi semi;
- scorrendo: gli altri correlati dei semi, poi semi nuovi.

**Costo:** circa 12 richieste `next` più le oEmbed, in circa 2 s.

## Verifiche

- Compilazione dopo ogni fase.
- Fase 1: titoli di MrBeast in inglese, canali italiani invariati.
- Fase 2: soglia dei 30 s, ripresa e ripartenza da capo, rimozione (swipe e menu), sparizione di barra e attenuazione, filtro e pulsanti della Libreria, backup.
- Fase 3: qualità dei suggerimenti su un campione, numero di richieste.
- La rete Wi-Fi di casa ha l'IP bloccato da YouTube per il `player`: dal Mac la riproduzione funziona solo sui video molto popolari. Richieste di prova al minimo.

## Da decidere più avanti

- "Continua a guardare" in cima a Scopri.
- Cerca nella cronologia.
- "Non mi interessa" su un suggerimento di Scopri, per nasconderlo e abbassare il peso del suo canale.
