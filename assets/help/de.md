# start | Erste Schritte

Mit Cmpl Studio schreiben und lösen Sie Optimierungsmodelle in der Sprache CMPL.

- **Modell anlegen oder öffnen:** „Neu“ legt ein leeres Modell an, „Öffnen“ lädt ein vorhandenes.
- **Modell schreiben:** Beim Tippen schlägt der Editor passende Wörter und Namen vor.
- **Lösen:** Mit F5 oder „Lösen“ startet die Berechnung. Das Ergebnis erscheint unten.

Ein vollständiges Modell:

```run 1800
var:
    x[1..2]: real[0..];

obj:
    profit: 30*x[1] + 20*x[2] -> max;

con:
    machine: 2*x[1] + x[2] <= 100;
    staff:   x[1] + x[2] <= 80;
```

Es besteht aus Variablen (`var`), einer Zielfunktion (`obj`) und Nebenbedingungen (`con`). Mehr dazu unter [Aufbau eines Modells](#model).

**F1** öffnet diese Hilfe. Steht die Schreibmarke im Modell auf einem CMPL-Wort, zum Beispiel `sum`, erscheint gleich das passende Thema.

# files | Modelle, Ordner und Mappen

- **Öffnen** zeigt ein Modell mit den Dateien, die dazugehören. **Ordner öffnen** zeigt alle Modelle des Ordners.
- **Zugehörige Dateien** nennt das Modell selbst: mit `%data`, `%xlsdata` oder `%include`. Fehlt eine Datei, ist sie links markiert. Mit einem Klick erzeugen oder laden Sie sie.
- **Ein Ordner je Modell:** Alle Dateien eines Modells gehören in seinen Ordner.
- **CMPL-Mappe** (`.cmplz`): eine Datei mit dem Modell und allen seinen Dateien. Sie entsteht mit „Speichern unter“ und lässt sich leicht weitergeben.
- **Exportieren** schreibt die aktuelle Datei oder alle Dateien an einen anderen Ort.
- **Löschen:** Rechtsklick auf eine Datei in der Liste, auf dem Tablet lange drücken, oder Menü „Ablage“. Bei einem Modell wählen Sie, welche zugehörigen Dateien mit gelöscht werden. Am Computer kommen sie in den Papierkorb, im Browser werden sie endgültig gelöscht.

## Dateiarten

| `.cmpl` | Modell |
| `.cdat` | Daten als Text, siehe [CmplData](#cdat) |
| `.xdat` | Verbindung zu einer Excel-Datei, siehe [Excel](#excel) |
| `.xlsx` | Excel-Datei |
| `.cmplz` | CMPL-Mappe |

# web | Cmpl Studio im Browser

Die Web-Version funktioniert wie das Programm. Diese Punkte sind anders:

- **Rechnen:** Das Modell wird immer auf dem CMPL-Server gelöst, von dem die Seite kommt, mit HiGHS oder SCIP. Beim ersten Mal fragt die Seite nach Ihrem API-Key und speichert ihn in diesem Browser.
- **Ihre Dateien** bleiben auf Ihrem Computer. Zum Server gehen nur das Modell und seine Daten, nie Excel-Dateien.
- **Öffnen:** Eine Seite kann die anderen Dateien eines Modells nicht selbst finden. Öffnen Sie eine CMPL-Mappe oder den ganzen Ordner, oder ziehen Sie die Dateien in das Fenster.
- **Tasten:** Einige Tasten behält der Browser für sich. Alle Funktionen stehen auch im Menü.

## Speichern

| Chrome, Edge | „Speichern“ schreibt in die geöffnete Datei, Mappe oder den Ordner |
| Safari, Firefox, iPad | „Speichern“ lädt die geänderte Datei oder die ganze Mappe herunter |

- **In Safari und Firefox** ist eine CMPL-Mappe am einfachsten: Bei jedem Speichern erhalten Sie eine Datei mit allem. Der neueste Download ist der aktuelle Stand.
- **Kopie im Browser:** Alle Browser bewahren die Dateien auch in ihrem eigenen Speicher auf. Wenn Sie die Daten der Website löschen, geht diese Kopie verloren.

# solve | Lösen und Ergebnisse

- **Lösen (F5)** rechnet mit dem Stand im Fenster, auch wenn er noch nicht gespeichert ist.
- **Modell prüfen (F7)** sucht nur nach Schreibfehlern.
- **Abbrechen (F6)** beendet die Berechnung.

## Ergebnisse

- **Lösung:** Zielfunktionswert, Variablen und Nebenbedingungen. Tabellen lassen sich kopieren und in Excel einfügen.
- **Meldungen:** Fehler und Warnungen. Ein Klick führt zur Zeile im Modell.
- **Ausgabe:** Text von CMPL und dem Solver, auch der von `echo`.

Auf kleinen Displays zeigt der Pfeil rechts die Ergebnisse über die ganze Höhe, ein zweiter Klick holt das Modell zurück. Ebenso vergrößert der Pfeil rechts über dem Modell oder den Daten diesen Bereich. Beim Lösen erscheinen die Ergebnisse wieder.

## Spalten

| Wert | Wert der Variablen oder der linken Seite einer Nebenbedingung |
| Untere und obere Grenze | erlaubter Bereich |
| Schattenpreis | Änderung der Zielfunktion, wenn die Grenze um eine Einheit steigt. Bei Variablen sind es die reduzierten Kosten. Modelle mit ganzzahligen Variablen haben keine Schattenpreise. |

# model | Aufbau eines Modells

Ein Modell besteht aus Abschnitten. Jede Anweisung endet mit einem Semikolon.

| `par:` | Parameter, also gegebene Werte und Mengen |
| `var:` | Entscheidungsvariablen |
| `obj:` | Zielfunktion, mit `-> max` oder `-> min` |
| `con:` | Nebenbedingungen |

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

- **Zuweisung:** `:=` weist einen Wert zu. Der Doppelpunkt gibt Zielfunktionen und Nebenbedingungen einen Namen.
- **Kommentare:** `#` oder `//` bis zum Zeilenende, `/* ... */` über mehrere Zeilen.
- **Einstellungen** beginnen mit `%` am Zeilenanfang, zum Beispiel `%solver scip`.

## Variablen

| `x: real;` | reell, mindestens 0 |
| `x: real[..];` | reell, ohne Grenzen |
| `x: real[0..100];` | reell, von 0 bis 100 |
| `x: integer[0..10];` | ganzzahlig, von 0 bis 10 |
| `x: binary;` | 0 oder 1 |

# sets | Mengen und Parameter

| `1..5` | ganze Zahlen von 1 bis 5 |
| `1(2)9` | 1, 3, 5, 7, 9 |
| `set("a", "b", "c")` | Menge aus Texten |
| `set([1,2], [1,3])` | Menge aus Paaren |

```
par:
    n := 3;
    items := 1..n;
    price[items] := (10, 20, 15);
    a[1..2, items] := ((8, 15, 12), (15, 10, 8));
```

## Mengen verknüpfen

| `s + t` | Vereinigung |
| `s * t` | Schnittmenge |
| `s - t` | Differenz |
| `len(s)` | Anzahl der Elemente |
| `defset(a)` | Indexmenge des Feldes `a` |

Größere Datenmengen gehören besser in eine eigene Datei, siehe [CmplData](#cdat) und [Excel](#excel).

# loops | Summen, Schleifen und Bedingungen

Ein Block in geschweiften Klammern wiederholt, was hinter dem Doppelpunkt steht.

| `sum{ i in S: x[i] }` | Summe über alle Elemente von `S` |
| `{ i in S: x[i] <= 5; }` | eine Nebenbedingung je Element |
| `{ i in S, j in D: ... }` | alle Kombinationen |
| `{ i in S, i <> 2: ... }` | nur Elemente, die die Bedingung erfüllen |
| `max{ i in S: a[i] }` | größter Wert, ebenso `min` |

```
con:
    { i in plants: supply[i]: sum{ j in centres: x[i,j] } <= s[i]; }
    { j in centres: demand[j]: sum{ i in plants: x[i,j] } = d[j]; }
```

## Fallunterscheidung

```
par:
    { a > b: m := a; | default: m := b; }
```

Mit `echo("Text", a);` geben Sie Werte aus. Sie erscheinen unter „Ausgabe“.

# logic | Logische und nichtlineare Modelle

## Logische Nebenbedingungen

`&&` bedeutet und, `||` oder, `!` nicht. CMPL formt solche Nebenbedingungen mit Binärvariablen um.

```run 100
var:
    x, y: real[0..100];

obj:
    x - y -> max;

con:
    x <= 20 || y <= 5;
```

Geben Sie den Variablen dabei immer eine untere und eine obere Grenze. Ohne Grenzen kann das Ergebnis falsch sein, und CMPL warnt.

## Quadratische und nichtlineare Modelle

Produkte, Quotienten, Potenzen und Funktionen wie `sqrt`, `exp`, `ln` oder `sin` sind auch mit Variablen möglich. CMPL wählt dafür den Solver SCIP. Gurobi kann ab Version 14 ebenfalls nichtlineare Modelle lösen. Wählen Sie es dafür mit `%solver gurobi` aus.

```run 4
var:
    x, y: real[0..10];

obj:
    x*y -> max;

con:
    x + y <= 4;
```

Enge Grenzen für die Variablen helfen dem Solver sehr.

# cdat | CmplData

Eine CmplData-Datei (`.cdat`) enthält Mengen und Parameter. So bleibt das Modell gleich, wenn sich die Daten ändern.

```
products set < P1 P2 P3 >
machines set < 1..2 >

c[products] < 75 80 50 >
b[machines] < 1000 1000 >
a[machines, products] <
    8 15 12
   15 10  8 >
```

Das Modell liest sie in seiner ersten Zeile:

```
%data production.cdat
```

Ohne Dateinamen liest `%data` die Datei mit dem Namen des Modells. Nur einzelne Elemente lesen Sie so: `%data production.cdat : products set, c[products]`.

- **Tabelle oder Text:** Oben rechts wechseln Sie die Ansicht. Beide zeigen dieselbe Datei.
- **Aus Excel einfügen:** Kopierte Zellen lassen sich in die Tabelle einfügen.
- **Neue Mengen und Parameter:** Mit + wählen Sie die Art und die Mengen. Fügen Sie dabei Werte aus Excel ein, schlägt die App passende Mengen vor.
- **Nur wenige Werte:** `a[S,D] = 0 indices < 1 2 5 >` setzt den Wert für 1, 2 auf 5 und alle anderen auf 0.

# excel | Daten aus Excel

Eine XlsData-Datei (`.xdat`) verbindet das Modell mit einer Excel-Datei. Das Modell liest sie mit `%xlsdata`:

```
%xlsdata transport.xdat
```

Im Formular links legen Sie fest, welche Zellen gelesen und beschrieben werden:

- **Excel-Datei:** In der Liste oben im Formular wählen Sie eine Datei des Ordners, erzeugen eine neue oder laden eine von einem anderen Ort.
- **Eingabe:** Mengen und Parameter, zum Beispiel `S set` oder `a[S]`
- **Ausgabe:** Ergebnisse, zum Beispiel `x[S,D].activity`

Mit + legen Sie einen Eintrag an: Art wählen, Name eintragen und rechts im Blatt über die Zellen ziehen. Die Dimension einer Menge folgt aus den Zellen, für Parameter und Ergebnisse schlägt die App passende Mengen vor. Eine Menge muss vor den Parametern stehen, die sie benutzen.

- Nach dem Lösen stehen die Ergebnisse in den Zellen. Die Excel-Datei ändert sich erst beim Speichern.
- Zellen mit Formeln werden nicht überschrieben.
- Excel muss nicht installiert sein. Schließen Sie die Datei in Excel, bevor Sie hier speichern.

# solvers | Solver und CMPL-Server

HiGHS und SCIP gehören zu CMPL. Ohne Angabe nimmt CMPL für lineare Modelle HiGHS, für quadratische und nichtlineare SCIP.

Einen anderen Solver wählen Sie oben neben „Lösen“ oder im Modell. Die Auswahl oben geht vor.

| `%solver scip` | Solver wählen |
| `%opt highs time_limit=60` | höchstens 60 Sekunden rechnen |
| `%opt highs mip_rel_gap=0.01` | aufhören, wenn höchstens 1 % zum Optimum fehlt |
| `%display nonZeros` | nur Werte ungleich 0 zeigen |

- **Weitere Solver:** CBC, GLPK, CPLEX und Gurobi richten Sie in den Einstellungen ein, wenn sie auf dem Computer installiert sind. In der Web-Version geht das nicht.
- **CMPL-Server:** In den Einstellungen können Sie festlegen, dass ein Server rechnet. Dafür brauchen Sie seine Adresse und einen API-Key. Die Web-Version rechnet immer auf dem Server.

# apart | CMPL und pyCMPL einzeln

Cmpl Studio enthält CMPL und die Solver, Sie müssen nichts weiter installieren. Für die Kommandozeile und für Python gibt es zwei eigene Pakete:

- **CMPL** löst Modelle mit dem Befehl `cmpl` in einem Terminal oder in Skripten: [github.com/MikeSteglich/Cmpl2](https://github.com/MikeSteglich/Cmpl2)
- **pyCMPL** verbindet Python mit CMPL. Sie installieren es mit `pip`, CMPL ist darin enthalten: [github.com/MikeSteglich/pyCmpl](https://github.com/MikeSteglich/pyCmpl)

Modelle, CmplData und XlsData sind überall gleich. Eine CMPL-Mappe (`.cmplz`) kann nur Cmpl Studio lesen, exportieren Sie für die anderen Programme die einzelnen Dateien.

# errors | Häufige Fehler

- **„symbol is not defined“:** Ein Name ist nicht bekannt. Prüfen Sie die Schreibweise, auch Groß- und Kleinbuchstaben. Ein Parameter muss vor seiner Verwendung stehen.
- **„syntax error“:** Oft fehlt in der Zeile davor ein Semikolon oder eine Klammer.
- **Keine zulässige Lösung (infeasible):** Die Nebenbedingungen widersprechen sich. Schalten Sie einzelne mit `#` ab, bis Sie die Ursache gefunden haben.
- **Unbeschränkt (unbounded):** Die Zielfunktion kann beliebig gut werden. Meist fehlt eine Nebenbedingung oder eine Grenze.
- **Die Berechnung dauert zu lange:** Setzen Sie ein Zeitlimit oder erlauben Sie einen kleinen Abstand zum Optimum, siehe [Solver](#solvers).
- **Warnung zu Variablen ohne Grenzen:** Geben Sie den Variablen in logischen Nebenbedingungen Grenzen, siehe [Logische Modelle](#logic).

# keys | Tastenkürzel

Auf dem Mac gilt Cmd, unter Windows und Linux Ctrl (Strg).

| F1 | Kurzhilfe |
| F5 | Lösen |
| F6 | Abbrechen |
| F7 | Modell prüfen |
| Cmd/Ctrl + O | Öffnen, mit Shift einen Ordner |
| Cmd/Ctrl + S | Speichern, mit Shift „Speichern unter“ |
| Cmd/Ctrl + Alt + S | Alles speichern |
| Cmd/Ctrl + F | Suchen |
| Cmd/Ctrl + L | Gehe zu Zeile |
| Cmd/Ctrl + B | Seitenleiste ein- und ausblenden |
| Cmd/Ctrl + E | Ergebnisse groß anzeigen, Modell wieder anzeigen |
| Cmd/Ctrl + Shift + E | Modell oder Daten groß anzeigen, Ergebnisse wieder anzeigen |
| Cmd/Ctrl + Plus, Minus, 0 | Größer, kleiner, Originalgröße |
| Cmd/Ctrl + Komma | Einstellungen |
