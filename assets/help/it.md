# start | Primi passi

Con Cmpl Studio si scrivono e si risolvono modelli di ottimizzazione nel linguaggio CMPL.

- **Creare o aprire un modello:** «Nuovo» crea un modello vuoto, «Apri» carica un modello esistente.
- **Scrivere il modello:** Durante la digitazione l’editor propone parole e nomi adatti.
- **Risolvere:** F5 o «Risolvi» avvia il calcolo. Il risultato appare in basso.

Un modello completo:

```run 1800
var:
    x[1..2]: real[0..];

obj:
    profit: 30*x[1] + 20*x[2] -> max;

con:
    machine: 2*x[1] + x[2] <= 100;
    staff:   x[1] + x[2] <= 80;
```

È composto da variabili (`var`), una funzione obiettivo (`obj`) e vincoli (`con`). Per saperne di più, vedere [Struttura di un modello](#model).

**F1** apre questo aiuto. Se nel modello il cursore si trova su una parola di CMPL, per esempio `sum`, appare subito l’argomento corrispondente.

# files | Modelli, cartelle e pacchetti

- **Apri** mostra un modello con i file che ne fanno parte. **Apri cartella** mostra tutti i modelli della cartella.
- **I file di un modello** sono indicati dal modello stesso: con `%data`, `%xlsdata` o `%include`. Se un file manca, è segnalato a sinistra. Con un clic lo si crea o lo si carica.
- **Una cartella per modello:** Tutti i file di un modello devono trovarsi nella sua cartella.
- **Pacchetto CMPL** (`.cmplz`): un unico file con il modello e tutti i suoi file. Si crea con «Salva con nome» ed è facile da condividere.
- **Esporta** scrive il file attuale o tutti i file in un altro posto.
- **Eliminare:** Clic destro su un file dell’elenco, pressione prolungata sul tablet, oppure menu “File”. Per un modello si sceglie quali file associati eliminare insieme. Sul computer finiscono nel cestino, nel browser vengono eliminati definitivamente.

## Tipi di file

| `.cmpl` | Modello |
| `.cdat` | Dati in forma di testo, vedere [CmplData](#cdat) |
| `.xdat` | Collegamento a un file Excel, vedere [Excel](#excel) |
| `.xlsx` | File Excel |
| `.cmplz` | Pacchetto CMPL |

# web | Cmpl Studio nel browser

La versione web funziona come l’applicazione. Questi punti sono diversi:

- **Calcolo:** Il modello viene sempre risolto sul server CMPL da cui proviene la pagina, con HiGHS o SCIP. La prima volta la pagina chiede la chiave API e la salva in questo browser.
- **I file** restano sul computer. Al server vengono inviati solo il modello e i suoi dati, mai i file Excel.
- **Apertura:** Una pagina non può trovare da sola gli altri file di un modello. Aprire un pacchetto CMPL o l’intera cartella, oppure trascinare i file nella finestra.
- **Tasti:** Il browser riserva alcuni tasti per sé. Tutte le funzioni si trovano anche nel menu.

## Salvataggio

| Chrome, Edge | «Salva» scrive nel file, nel pacchetto o nella cartella aperta |
| Safari, Firefox, iPad | «Salva» scarica il file modificato o l’intero pacchetto |

- **In Safari e Firefox** un pacchetto CMPL è la soluzione più semplice: a ogni salvataggio si ottiene un unico file con tutto. Il download più recente è la versione attuale.
- **Copia nel browser:** Tutti i browser conservano i file anche nella propria memoria. Se si cancellano i dati del sito, questa copia va persa.

# solve | Soluzione e risultati

- **Risolvi (F5)** usa il modello così com’è nella finestra, anche se non è ancora salvato.
- **Verifica modello (F7)** cerca solo gli errori di scrittura.
- **Annulla (F6)** interrompe il calcolo.

## Risultati

- **Soluzione:** valore della funzione obiettivo, variabili e vincoli. Le tabelle si possono copiare e incollare in Excel.
- **Messaggi:** errori e avvisi. Un clic porta alla riga del modello.
- **Output:** testo di CMPL e del solver, anche quello di `echo`.

Sugli schermi piccoli, la freccia a destra mostra i risultati a tutta altezza, un secondo clic riporta il modello. Allo stesso modo, la freccia a destra sopra il modello o i dati ingrandisce quest’area. Quando si risolve, i risultati ricompaiono.

## Colonne

| Valore | Valore della variabile o del primo membro di un vincolo |
| Limite inferiore e superiore | intervallo ammesso |
| Valore marginale | Variazione della funzione obiettivo se il limite aumenta di un’unità. Per le variabili sono i costi ridotti. I modelli con variabili intere non hanno valori marginali. |

# model | Struttura di un modello

Un modello è composto da sezioni. Ogni istruzione termina con un punto e virgola.

| `par:` | Parametri, cioè valori dati e insiemi |
| `var:` | Variabili decisionali |
| `obj:` | Funzione obiettivo, con `-> max` o `-> min` |
| `con:` | Vincoli |

```run 1800
par:
    products := set("P1", "P2");
    c[products] := (30, 20);
    a[products] := (2, 1);

var:
    x[products]: real[0..];

obj:
    profit: sum{ j in products: c[j] * x[j] } -> max;

con:
    machine: sum{ j in products: a[j] * x[j] } <= 100;
    staff:   sum{ j in products: x[j] } <= 80;
```

- **Assegnazione:** `:=` assegna un valore. I due punti danno un nome a funzioni obiettivo e vincoli.
- **Commenti:** `#` o `//` fino alla fine della riga, `/* ... */` su più righe.
- **Le impostazioni** iniziano con `%` all’inizio di una riga, per esempio `%solver scip`.

## Variabili

| `x: real;` | reale, almeno 0 |
| `x: real[..];` | reale, senza limiti |
| `x: real[0..100];` | reale, da 0 a 100 |
| `x: integer[0..10];` | intera, da 0 a 10 |
| `x: binary;` | 0 o 1 |

# sets | Insiemi e parametri

| `1..5` | numeri interi da 1 a 5 |
| `1(2)9` | 1, 3, 5, 7, 9 |
| `set("a", "b", "c")` | insieme di testi |
| `set([1,2], [1,3])` | insieme di coppie |

```
par:
    n := 3;
    items := 1..n;
    price[items] := (10, 20, 15);
    a[1..2, items] := ((8, 15, 12), (15, 10, 8));
```

## Combinare insiemi

| `s + t` | Unione |
| `s * t` | Intersezione |
| `s - t` | Differenza |
| `len(s)` | Numero di elementi |
| `defset(a)` | Insieme degli indici dell’array `a` |

Per grandi quantità di dati è meglio un file separato, vedere [CmplData](#cdat) ed [Excel](#excel).

# loops | Somme, cicli e condizioni

Un blocco tra parentesi graffe ripete ciò che segue i due punti.

| `sum{ i in S: x[i] }` | Somma su tutti gli elementi di `S` |
| `{ i in S: x[i] <= 5; }` | un vincolo per ogni elemento |
| `{ i in S, j in D: ... }` | tutte le combinazioni |
| `{ i in S, i <> 2: ... }` | solo gli elementi che soddisfano la condizione |
| `max{ i in S: a[i] }` | valore più grande, allo stesso modo `min` |

```
con:
    { i in plants: supply[i]: sum{ j in centres: x[i,j] } <= s[i]; }
    { j in centres: demand[j]: sum{ i in plants: x[i,j] } = d[j]; }
```

## Distinzione di casi

```
par:
    { a > b: m := a; | default: m := b; }
```

Con `echo("Text", a);` si visualizzano valori. Appaiono in «Output».

# logic | Modelli logici e non lineari

## Vincoli logici

`&&` significa e, `||` o, `!` non. CMPL trasforma questi vincoli con variabili binarie.

```run 100
var:
    x, y: real[0..100];

obj:
    x - y -> max;

con:
    x <= 20 || y <= 5;
```

A queste variabili occorre sempre assegnare un limite inferiore e uno superiore. Senza limiti il risultato può essere sbagliato, e CMPL mostra un avviso.

## Modelli quadratici e non lineari

Prodotti, quozienti, potenze e funzioni come `sqrt`, `exp`, `ln` o `sin` sono possibili anche con le variabili. In questo caso CMPL sceglie il solver SCIP. Dalla versione 14 anche Gurobi può risolvere modelli non lineari. Per usarlo, sceglierlo con `%solver gurobi`.

```run 4
var:
    x, y: real[0..10];

obj:
    x*y -> max;

con:
    x + y <= 4;
```

Limiti stretti per le variabili aiutano molto il solver.

# cdat | CmplData

Un file CmplData (`.cdat`) contiene insiemi e parametri. Così il modello resta uguale quando cambiano i dati.

```
products set < P1 P2 P3 >
machines set < 1..2 >

c[products] < 75 80 50 >
b[machines] < 1000 1000 >
a[machines, products] <
    8 15 12
   15 10  8 >
```

Il modello li legge nella prima riga:

```
%data production.cdat
```

Senza nome di file, `%data` legge il file con il nome del modello. Per leggere solo alcuni elementi: `%data production.cdat : products set, c[products]`.

- **Tabella o testo:** La visualizzazione si cambia in alto a destra. Entrambe mostrano lo stesso file.
- **Incollare da Excel:** Le celle copiate si possono incollare nella tabella.
- **Nuovi insiemi e parametri:** con + si scelgono il tipo e gli insiemi. Se vi si incollano valori da Excel, l’app propone insiemi adatti.
- **Solo pochi valori:** `a[S,D] = 0 indices < 1 2 5 >` imposta il valore per 1, 2 a 5 e tutti gli altri a 0.

# excel | Dati da Excel

Un file XlsData (`.xdat`) collega il modello a un file Excel. Il modello lo legge con `%xlsdata`:

```
%xlsdata transport.xdat
```

Nel modulo a sinistra si indica quali celle vengono lette e scritte:

- **File Excel:** nell’elenco in alto nel modulo si sceglie un file della cartella, se ne crea uno nuovo o se ne carica uno da un’altra posizione.
- **Input:** insiemi e parametri, per esempio `S set` o `a[S]`
- **Output:** risultati, per esempio `x[S,D].activity`

Aggiungere una voce con +: scegliere il tipo, inserire il nome e trascinare il mouse sulle celle del foglio a destra. La dimensione di un insieme risulta dalle celle; per parametri e risultati l’app propone insiemi adatti. Un insieme deve trovarsi prima dei parametri che lo usano.

- Dopo il calcolo i risultati sono nelle celle. Il file Excel cambia solo al momento del salvataggio.
- Le celle con formule non vengono sovrascritte.
- Non è necessario che Excel sia installato. Chiudere il file in Excel prima di salvare qui.

# solvers | Solver e server CMPL

HiGHS e SCIP fanno parte di CMPL. Senza indicazioni, CMPL usa HiGHS per i modelli lineari e SCIP per quelli quadratici e non lineari.

Un altro solver si sceglie in alto accanto a «Risolvi» oppure nel modello. La scelta in alto ha la precedenza.

| `%solver scip` | Scegliere il solver |
| `%opt highs time_limit=60` | calcolare al massimo per 60 secondi |
| `%opt highs mip_rel_gap=0.01` | fermarsi quando la soluzione dista al massimo l’1 % dall’ottimo |
| `%display nonZeros` | mostrare solo i valori diversi da 0 |

- **Altri solver:** CBC, GLPK, CPLEX e Gurobi si configurano nelle impostazioni, se sono installati sul computer. Nella versione web non è possibile.
- **Server CMPL:** Nelle impostazioni si può scegliere di calcolare su un server. Servono il suo indirizzo e una chiave API. La versione web calcola sempre sul server.

# apart | CMPL e pyCMPL da soli

Cmpl Studio contiene CMPL e i solver, non occorre installare altro. Per la riga di comando e per Python ci sono due pacchetti separati:

- **CMPL** risolve modelli con il comando `cmpl` in un terminale o negli script: [github.com/MikeSteglich/Cmpl2](https://github.com/MikeSteglich/Cmpl2)
- **pyCMPL** collega Python a CMPL. Si installa con `pip` e contiene CMPL: [github.com/MikeSteglich/pyCmpl](https://github.com/MikeSteglich/pyCmpl)

Modelli, CmplData e XlsData sono uguali ovunque. Solo Cmpl Studio può leggere un pacchetto CMPL (`.cmplz`); per gli altri programmi si esportano i singoli file.

# errors | Errori frequenti

- **«symbol is not defined»:** Un nome non è conosciuto. Controllare l’ortografia, anche maiuscole e minuscole. Un parametro deve essere definito prima di essere usato.
- **«syntax error»:** Spesso manca un punto e virgola o una parentesi nella riga precedente.
- **Nessuna soluzione ammissibile (infeasible):** I vincoli si contraddicono. Disattivarne alcuni con `#` fino a trovare la causa.
- **Illimitato (unbounded):** La funzione obiettivo può migliorare senza limite. Di solito manca un vincolo o un limite.
- **Il calcolo dura troppo:** Impostare un limite di tempo o accettare una piccola distanza dall’ottimo, vedere [Solver](#solvers).
- **Avviso su variabili senza limiti:** Assegnare limiti alle variabili nei vincoli logici, vedere [Modelli logici](#logic).

# keys | Scorciatoie da tastiera

Su Mac si usa Cmd, su Windows e Linux Ctrl.

| F1 | Aiuto rapido |
| F5 | Risolvi |
| F6 | Annulla |
| F7 | Verifica modello |
| Cmd/Ctrl + O | Apri, con Maiusc una cartella |
| Cmd/Ctrl + S | Salva, con Maiusc «Salva con nome» |
| Cmd/Ctrl + Alt + S | Salva tutto |
| Cmd/Ctrl + F | Cerca |
| Cmd/Ctrl + L | Vai alla riga |
| Cmd/Ctrl + B | Mostrare e nascondere la barra laterale |
| Cmd/Ctrl + E | Ingrandire i risultati, mostrare di nuovo il modello |
| Cmd/Ctrl + Maiusc + E | Ingrandire il modello o i dati, mostrare di nuovo i risultati |
| Cmd/Ctrl + più, meno, 0 | Ingrandire, ridurre, dimensioni effettive |
| Cmd/Ctrl + virgola | Impostazioni |
