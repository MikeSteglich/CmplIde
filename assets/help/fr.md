# start | Premiers pas

Avec Cmpl Studio, vous écrivez et résolvez des modèles d’optimisation dans le langage CMPL.

- **Créer ou ouvrir un modèle :** « Nouveau » crée un modèle vide, « Ouvrir » charge un modèle existant.
- **Écrire le modèle :** Pendant la saisie, l’éditeur propose les mots et les noms qui conviennent.
- **Résoudre :** F5 ou « Résoudre » lance le calcul. Le résultat apparaît en bas.

Un modèle complet :

```run 1800
var:
    x[1..2]: real[0..];

obj:
    profit: 30*x[1] + 20*x[2] -> max;

con:
    machine: 2*x[1] + x[2] <= 100;
    staff:   x[1] + x[2] <= 80;
```

Il se compose de variables (`var`), d’une fonction objectif (`obj`) et de contraintes (`con`). Pour en savoir plus, voir [Structure d’un modèle](#model).

**F1** ouvre cette aide. Si le curseur se trouve dans le modèle sur un mot de CMPL, par exemple `sum`, le thème correspondant s’affiche directement.

# files | Modèles, dossiers et paquets

- **Ouvrir** affiche un modèle avec les fichiers qui en font partie. **Ouvrir un dossier** affiche tous les modèles du dossier.
- **Les fichiers d’un modèle** sont nommés par le modèle lui-même : avec `%data`, `%xlsdata` ou `%include`. Si un fichier manque, il est marqué à gauche. D’un clic, vous le créez ou le chargez.
- **Un dossier par modèle :** Tous les fichiers d’un modèle doivent se trouver dans son dossier.
- **Paquet CMPL** (`.cmplz`) : un seul fichier avec le modèle et tous ses fichiers. Il est créé avec « Enregistrer sous » et se transmet facilement.
- **Exporter** écrit le fichier actuel ou tous les fichiers à un autre endroit.
- **Supprimer :** Clic droit sur un fichier de la liste, appui long sur une tablette, ou menu « Fichier ». Pour un modèle, vous choisissez les fichiers associés à supprimer avec lui. Sur l’ordinateur, ils vont dans la corbeille ; dans le navigateur, ils sont supprimés définitivement.

## Types de fichiers

| `.cmpl` | Modèle |
| `.cdat` | Données sous forme de texte, voir [CmplData](#cdat) |
| `.xdat` | Lien avec un fichier Excel, voir [Excel](#excel) |
| `.xlsx` | Fichier Excel |
| `.cmplz` | Paquet CMPL |

# web | Cmpl Studio dans le navigateur

La version web fonctionne comme l’application. Ces points sont différents :

- **Calcul :** Le modèle est toujours résolu sur le serveur CMPL d’où vient la page, avec HiGHS ou SCIP. La première fois, la page demande votre clé API et l’enregistre dans ce navigateur.
- **Vos fichiers** restent sur votre ordinateur. Seuls le modèle et ses données sont envoyés au serveur, jamais les fichiers Excel.
- **Ouverture :** Une page ne peut pas trouver elle-même les autres fichiers d’un modèle. Ouvrez un paquet CMPL ou le dossier entier, ou faites glisser les fichiers dans la fenêtre.
- **Touches :** Le navigateur garde certaines touches pour lui. Toutes les fonctions se trouvent aussi dans le menu.

## Enregistrement

| Chrome, Edge | « Enregistrer » écrit dans le fichier, le paquet ou le dossier ouvert |
| Safari, Firefox, iPad | « Enregistrer » télécharge le fichier modifié ou le paquet entier |

- **Dans Safari et Firefox**, un paquet CMPL est le plus simple : à chaque enregistrement, vous obtenez un seul fichier avec tout le contenu. Le téléchargement le plus récent est la version actuelle.
- **Copie dans le navigateur :** Tous les navigateurs conservent aussi les fichiers dans leur propre stockage. Si vous supprimez les données du site, cette copie est perdue.

# solve | Résolution et résultats

- **Résoudre (F5)** utilise le modèle tel qu’il est dans la fenêtre, même s’il n’est pas encore enregistré.
- **Vérifier le modèle (F7)** cherche seulement les erreurs d’écriture.
- **Annuler (F6)** arrête le calcul.

## Résultats

- **Solution :** valeur de la fonction objectif, variables et contraintes. Les tableaux peuvent être copiés et collés dans Excel.
- **Messages :** erreurs et avertissements. Un clic mène à la ligne du modèle.
- **Sortie :** texte de CMPL et du solveur, y compris celui de `echo`.

Sur les petits écrans, la flèche à droite affiche les résultats sur toute la hauteur, un second clic fait revenir le modèle. De même, la flèche à droite au-dessus du modèle ou des données agrandit cette zone. Les résultats réapparaissent lors de la résolution.

## Colonnes

| Valeur | Valeur de la variable ou du membre gauche d’une contrainte |
| Bornes inférieure et supérieure | intervalle autorisé |
| Valeur marginale | Variation de la fonction objectif si la borne augmente d’une unité. Pour les variables, ce sont les coûts réduits. Les modèles avec des variables entières n’ont pas de valeurs marginales. |

# model | Structure d’un modèle

Un modèle se compose de sections. Chaque instruction se termine par un point-virgule.

| `par:` | Paramètres, c’est-à-dire valeurs données et ensembles |
| `var:` | Variables de décision |
| `obj:` | Fonction objectif, avec `-> max` ou `-> min` |
| `con:` | Contraintes |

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

- **Affectation :** `:=` affecte une valeur. Les deux-points donnent un nom aux fonctions objectif et aux contraintes.
- **Commentaires :** `#` ou `//` jusqu’à la fin de la ligne, `/* ... */` sur plusieurs lignes.
- **Les réglages** commencent par `%` au début d’une ligne, par exemple `%solver scip`.

## Variables

| `x: real;` | réelle, au moins 0 |
| `x: real[..];` | réelle, sans bornes |
| `x: real[0..100];` | réelle, de 0 à 100 |
| `x: integer[0..10];` | entière, de 0 à 10 |
| `x: binary;` | 0 ou 1 |

# sets | Ensembles et paramètres

| `1..5` | nombres entiers de 1 à 5 |
| `1(2)9` | 1, 3, 5, 7, 9 |
| `set("a", "b", "c")` | ensemble de textes |
| `set([1,2], [1,3])` | ensemble de paires |

```
par:
    n := 3;
    items := 1..n;
    price[items] := (10, 20, 15);
    a[1..2, items] := ((8, 15, 12), (15, 10, 8));
```

## Combiner des ensembles

| `s + t` | Union |
| `s * t` | Intersection |
| `s - t` | Différence |
| `len(s)` | Nombre d’éléments |
| `defset(a)` | Ensemble des indices du tableau `a` |

Pour de grandes quantités de données, mieux vaut un fichier séparé, voir [CmplData](#cdat) et [Excel](#excel).

# loops | Sommes, boucles et conditions

Un bloc entre accolades répète ce qui suit les deux-points.

| `sum{ i in S: x[i] }` | Somme sur tous les éléments de `S` |
| `{ i in S: x[i] <= 5; }` | une contrainte par élément |
| `{ i in S, j in D: ... }` | toutes les combinaisons |
| `{ i in S, i <> 2: ... }` | seulement les éléments qui remplissent la condition |
| `max{ i in S: a[i] }` | plus grande valeur, de même `min` |

```
con:
    { i in plants: supply[i]: sum{ j in centres: x[i,j] } <= s[i]; }
    { j in centres: demand[j]: sum{ i in plants: x[i,j] } = d[j]; }
```

## Distinction de cas

```
par:
    { a > b: m := a; | default: m := b; }
```

Avec `echo("Text", a);`, vous affichez des valeurs. Elles apparaissent sous « Sortie ».

# logic | Modèles logiques et non linéaires

## Contraintes logiques

`&&` signifie et, `||` ou, `!` non. CMPL transforme ces contraintes à l’aide de variables binaires.

```run 100
var:
    x, y: real[0..100];

obj:
    x - y -> max;

con:
    x <= 20 || y <= 5;
```

Donnez toujours à ces variables une borne inférieure et une borne supérieure. Sans bornes, le résultat peut être faux, et CMPL affiche un avertissement.

## Modèles quadratiques et non linéaires

Les produits, les quotients, les puissances et les fonctions comme `sqrt`, `exp`, `ln` ou `sin` sont aussi possibles avec des variables. CMPL choisit alors le solveur SCIP. À partir de la version 14, Gurobi peut aussi résoudre des modèles non linéaires. Choisissez-le pour cela avec `%solver gurobi`.

```run 4
var:
    x, y: real[0..10];

obj:
    x*y -> max;

con:
    x + y <= 4;
```

Des bornes serrées pour les variables aident beaucoup le solveur.

# cdat | CmplData

Un fichier CmplData (`.cdat`) contient des ensembles et des paramètres. Le modèle reste ainsi le même quand les données changent.

```
products set < P1 P2 P3 >
machines set < 1..2 >

c[products] < 75 80 50 >
b[machines] < 1000 1000 >
a[machines, products] <
    8 15 12
   15 10  8 >
```

Le modèle les lit dans sa première ligne :

```
%data production.cdat
```

Sans nom de fichier, `%data` lit le fichier qui porte le nom du modèle. Pour ne lire que certains éléments : `%data production.cdat : products set, c[products]`.

- **Tableau ou texte :** Vous changez d’affichage en haut à droite. Les deux montrent le même fichier.
- **Coller depuis Excel :** Les cellules copiées peuvent être collées dans le tableau.
- **Nouveaux ensembles et paramètres :** avec +, vous choisissez le type et les ensembles. Si vous y collez des valeurs d’Excel, l’application propose des ensembles qui conviennent.
- **Peu de valeurs :** `a[S,D] = 0 indices < 1 2 5 >` met la valeur pour 1, 2 à 5 et toutes les autres à 0.

# excel | Données d’Excel

Un fichier XlsData (`.xdat`) relie le modèle à un fichier Excel. Le modèle le lit avec `%xlsdata` :

```
%xlsdata transport.xdat
```

Dans le formulaire à gauche, vous indiquez quelles cellules sont lues et écrites :

- **Fichier Excel :** dans la liste en haut du formulaire, vous choisissez un fichier du dossier, en créez un nouveau ou en chargez un depuis un autre endroit.
- **Entrée :** ensembles et paramètres, par exemple `S set` ou `a[S]`
- **Sortie :** résultats, par exemple `x[S,D].activity`

Ajoutez une entrée avec + : choisissez le type, saisissez le nom et faites glisser la souris sur les cellules de la feuille à droite. La dimension d’un ensemble résulte des cellules ; pour les paramètres et les résultats, l’application propose des ensembles qui conviennent. Un ensemble doit se trouver avant les paramètres qui l’utilisent.

- Après la résolution, les résultats sont dans les cellules. Le fichier Excel ne change qu’à l’enregistrement.
- Les cellules qui contiennent des formules ne sont pas remplacées.
- Excel n’a pas besoin d’être installé. Fermez le fichier dans Excel avant d’enregistrer ici.

# solvers | Solveurs et serveur CMPL

HiGHS et SCIP font partie de CMPL. Sans indication, CMPL utilise HiGHS pour les modèles linéaires et SCIP pour les modèles quadratiques et non linéaires.

Vous choisissez un autre solveur en haut, à côté de « Résoudre », ou dans le modèle. Le choix en haut est prioritaire.

| `%solver scip` | Choisir le solveur |
| `%opt highs time_limit=60` | calculer au plus 60 secondes |
| `%opt highs mip_rel_gap=0.01` | s’arrêter quand la solution est à 1 % au plus de l’optimum |
| `%display nonZeros` | n’afficher que les valeurs différentes de 0 |

- **Autres solveurs :** Vous configurez CBC, GLPK, CPLEX et Gurobi dans les paramètres s’ils sont installés sur l’ordinateur. Ce n’est pas possible dans la version web.
- **Serveur CMPL :** Dans les paramètres, vous pouvez choisir de calculer sur un serveur. Il vous faut pour cela son adresse et une clé API. La version web calcule toujours sur le serveur.

# apart | CMPL et pyCMPL séparément

Cmpl Studio contient CMPL et les solveurs, vous n’avez rien d’autre à installer. Pour la ligne de commande et pour Python, il existe deux paquets séparés :

- **CMPL** résout des modèles avec la commande `cmpl` dans un terminal ou dans des scripts : [github.com/MikeSteglich/Cmpl2](https://github.com/MikeSteglich/Cmpl2)
- **pyCMPL** relie Python à CMPL. Vous l’installez avec `pip`, CMPL y est inclus : [github.com/MikeSteglich/pyCmpl](https://github.com/MikeSteglich/pyCmpl)

Les modèles, CmplData et XlsData sont partout les mêmes. Seul Cmpl Studio peut lire un paquet CMPL (`.cmplz`) ; pour les autres programmes, exportez les fichiers un par un.

# errors | Erreurs fréquentes

- **« symbol is not defined » :** Un nom n’est pas connu. Vérifiez l’orthographe, y compris les majuscules et les minuscules. Un paramètre doit être défini avant d’être utilisé.
- **« syntax error » :** Souvent, il manque un point-virgule ou une parenthèse dans la ligne précédente.
- **Aucune solution réalisable (infeasible) :** Les contraintes se contredisent. Désactivez-en une à la fois avec `#` jusqu’à trouver la cause.
- **Non borné (unbounded) :** La fonction objectif peut s’améliorer sans limite. Il manque le plus souvent une contrainte ou une borne.
- **Le calcul dure trop longtemps :** Fixez une limite de temps ou acceptez un petit écart à l’optimum, voir [Solveurs](#solvers).
- **Avertissement sur des variables sans bornes :** Donnez des bornes aux variables des contraintes logiques, voir [Modèles logiques](#logic).

# keys | Raccourcis clavier

Utilisez Cmd sur Mac, et Ctrl sous Windows et Linux.

| F1 | Aide rapide |
| F5 | Résoudre |
| F6 | Annuler |
| F7 | Vérifier le modèle |
| Cmd/Ctrl + O | Ouvrir, avec Maj un dossier |
| Cmd/Ctrl + S | Enregistrer, avec Maj « Enregistrer sous » |
| Cmd/Ctrl + Alt + S | Tout enregistrer |
| Cmd/Ctrl + F | Rechercher |
| Cmd/Ctrl + L | Aller à la ligne |
| Cmd/Ctrl + B | Afficher et masquer la barre latérale |
| Cmd/Ctrl + E | Agrandir les résultats, afficher à nouveau le modèle |
| Cmd/Ctrl + Maj + E | Agrandir le modèle ou les données, afficher à nouveau les résultats |
| Cmd/Ctrl + plus, moins, 0 | Agrandir, réduire, taille réelle |
| Cmd/Ctrl + virgule | Paramètres |
