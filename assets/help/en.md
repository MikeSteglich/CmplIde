# start | First steps

With Cmpl Studio, you write and solve optimisation models in the language CMPL.

- **Create or open a model:** "New" creates an empty model, "Open" loads an existing one.
- **Write the model:** While you type, the editor suggests matching words and names.
- **Solve:** F5 or "Solve" starts the computation. The result appears below.

A complete model:

```run 1800
var:
    x[1..2]: real[0..];

obj:
    profit: 30*x[1] + 20*x[2] -> max;

con:
    machine: 2*x[1] + x[2] <= 100;
    staff:   x[1] + x[2] <= 80;
```

It consists of variables (`var`), an objective function (`obj`) and constraints (`con`). For more, see [Structure of a model](#model).

**F1** opens this help. If the cursor in the model is on a CMPL word, for example `sum`, the matching topic is shown at once.

# files | Models, folders and bundles

- **Open** shows a model with the files that belong to it. **Open folder** shows all models of the folder.
- **Files of a model** are named by the model itself: with `%data`, `%xlsdata` or `%include`. If a file is missing, it is marked at the left. With a click, you create or load it.
- **One folder per model:** All files of a model belong in its folder.
- **CMPL bundle** (`.cmplz`): one file with the model and all its files. It is created with "Save as" and is easy to pass on.
- **Export** writes the current file or all files to another place.
- **Deleting:** Right-click a file in the list, press long on a tablet, or use the menu "File". For a model you choose which of its files are deleted with it. On the computer they go to the trash, in the browser they are deleted for good.

## Types of files

| `.cmpl` | Model |
| `.cdat` | Data as text, see [CmplData](#cdat) |
| `.xdat` | Connection to an Excel file, see [Excel](#excel) |
| `.xlsx` | Excel file |
| `.cmplz` | CMPL bundle |

# web | Cmpl Studio in the browser

The web version works like the application. These points are different:

- **Computing:** The model is always solved on the CMPL server from which the page comes, with HiGHS or SCIP. At first, the page asks for your API key and stores it in this browser.
- **Your files** stay on your computer. Only the model and its data are sent to the server, never Excel files.
- **Opening:** A page cannot find the other files of a model by itself. Open a CMPL bundle or the whole folder, or drag the files into the window.
- **Keys:** The browser keeps some keys for itself. All functions are also in the menu.

## Saving

| Chrome, Edge | "Save" writes into the opened file, bundle or folder |
| Safari, Firefox, iPad | "Save" downloads the changed file or the whole bundle |

- **In Safari and Firefox**, a CMPL bundle is the easiest way: each time you save, you get one file with everything. The most recent download is the current version.
- **Copy in the browser:** All browsers also keep the files in their own storage. If you delete the data of the website, this copy is lost.

# solve | Solving and results

- **Solve (F5)** uses the model as it is in the window, even if it is not saved yet.
- **Check model (F7)** only looks for errors in the text.
- **Cancel (F6)** stops the computation.

## Results

- **Solution:** objective value, variables and constraints. Tables can be copied and pasted into Excel.
- **Messages:** errors and warnings. A click leads to the line in the model.
- **Output:** text of CMPL and the solver, also that of `echo`.

On small screens, the arrow on the right shows the results over the full height, a second click brings the model back. In the same way, the arrow on the right above the model or the data enlarges this area. The results appear again when you solve.

## Columns

| Value | Value of the variable or of the left-hand side of a constraint |
| Lower and upper bound | permitted range |
| Marginal | Change of the objective function if the bound increases by one unit. For variables, these are the reduced costs. Models with integer variables have no marginals. |

# model | Structure of a model

A model consists of sections. Each statement ends with a semicolon.

| `par:` | Parameters, that is given values and sets |
| `var:` | Decision variables |
| `obj:` | Objective function, with `-> max` or `-> min` |
| `con:` | Constraints |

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

- **Assignment:** `:=` assigns a value. The colon gives a name to objective functions and constraints.
- **Comments:** `#` or `//` up to the end of the line, `/* ... */` over several lines.
- **Settings** start with `%` at the beginning of a line, for example `%solver scip`.

## Variables

| `x: real;` | real, at least 0 |
| `x: real[..];` | real, without bounds |
| `x: real[0..100];` | real, from 0 to 100 |
| `x: integer[0..10];` | integer, from 0 to 10 |
| `x: binary;` | 0 or 1 |

# sets | Sets and parameters

| `1..5` | integers from 1 to 5 |
| `1(2)9` | 1, 3, 5, 7, 9 |
| `set("a", "b", "c")` | set of texts |
| `set([1,2], [1,3])` | set of pairs |

```
par:
    n := 3;
    items := 1..n;
    price[items] := (10, 20, 15);
    a[1..2, items] := ((8, 15, 12), (15, 10, 8));
```

## Combining sets

| `s + t` | Union |
| `s * t` | Intersection |
| `s - t` | Difference |
| `len(s)` | Number of elements |
| `defset(a)` | Index set of the array `a` |

Larger amounts of data are better kept in a file of their own, see [CmplData](#cdat) and [Excel](#excel).

# loops | Sums, loops and conditions

A block in curly brackets repeats what follows the colon.

| `sum{ i in S: x[i] }` | Sum over all elements of `S` |
| `{ i in S: x[i] <= 5; }` | one constraint for each element |
| `{ i in S, j in D: ... }` | all combinations |
| `{ i in S, i <> 2: ... }` | only elements that satisfy the condition |
| `max{ i in S: a[i] }` | largest value, likewise `min` |

```
con:
    { i in plants: supply[i]: sum{ j in centres: x[i,j] } <= s[i]; }
    { j in centres: demand[j]: sum{ i in plants: x[i,j] } = d[j]; }
```

## Distinction of cases

```
par:
    { a > b: m := a; | default: m := b; }
```

With `echo("Text", a);` you print values. They appear under "Output".

# logic | Logical and nonlinear models

## Logical constraints

`&&` means and, `||` or, `!` not. CMPL transforms such constraints with binary variables.

```run 100
var:
    x, y: real[0..100];

obj:
    x - y -> max;

con:
    x <= 20 || y <= 5;
```

Always give these variables a lower and an upper bound. Without bounds the result can be wrong, and CMPL shows a warning.

## Quadratic and nonlinear models

Products, quotients, powers and functions such as `sqrt`, `exp`, `ln` or `sin` can also be used with variables. CMPL then selects the solver SCIP. From version 14, Gurobi can also solve nonlinear models. To use it, select it with `%solver gurobi`.

```run 4
var:
    x, y: real[0..10];

obj:
    x*y -> max;

con:
    x + y <= 4;
```

Tight bounds for the variables help the solver a lot.

# cdat | CmplData

A CmplData file (`.cdat`) contains sets and parameters. The model stays the same when the data change.

```
products set < P1 P2 P3 >
machines set < 1..2 >

c[products] < 75 80 50 >
b[machines] < 1000 1000 >
a[machines, products] <
    8 15 12
   15 10  8 >
```

The model reads them in its first line:

```
%data production.cdat
```

Without a file name, `%data` reads the file with the name of the model. To read only some elements: `%data production.cdat : products set, c[products]`.

- **Table or text:** You change the view at the top right. Both show the same file.
- **Paste from Excel:** Copied cells can be pasted into the table.
- **New sets and parameters:** With +, you choose the kind and the sets. If you paste values from Excel there, the app suggests sets that fit.
- **Only a few values:** `a[S,D] = 0 indices < 1 2 5 >` sets the value for 1, 2 to 5 and all others to 0.

# excel | Data from Excel

An XlsData file (`.xdat`) connects the model with an Excel file. The model reads it with `%xlsdata`:

```
%xlsdata transport.xdat
```

In the form at the left, you specify which cells are read and written:

- **Excel file:** In the list at the top of the form, you choose a file of the folder, create a new one or load one from another place.
- **Input:** sets and parameters, for example `S set` or `a[S]`
- **Output:** results, for example `x[S,D].activity`

Add an entry with +: choose the kind, enter the name and drag over the cells in the sheet at the right. The rank of a set follows from the cells, for parameters and results the app suggests sets that fit. A set must come before the parameters that use it.

- After solving, the results are in the cells. The Excel file only changes when you save.
- Cells with formulas are not overwritten.
- Excel does not have to be installed. Close the file in Excel before you save here.

# solvers | Solvers and CMPL server

HiGHS and SCIP are part of CMPL. If nothing is specified, CMPL uses HiGHS for linear models and SCIP for quadratic and nonlinear ones.

You choose another solver at the top next to "Solve" or in the model. The choice at the top takes precedence.

| `%solver scip` | Choose the solver |
| `%opt highs time_limit=60` | compute for 60 seconds at most |
| `%opt highs mip_rel_gap=0.01` | stop when the solution is within 1 % of the optimum |
| `%display nonZeros` | show only values not equal to 0 |

- **More solvers:** You set up CBC, GLPK, CPLEX and Gurobi in the settings if they are installed on the computer. This is not possible in the web version.
- **CMPL server:** In the settings, you can choose that a server computes. For that you need its address and an API key. The web version always computes on the server.

# apart | CMPL and pyCMPL on their own

Cmpl Studio includes CMPL and the solvers, you do not have to install anything else. For the command line and for Python, there are two separate packages:

- **CMPL** solves models with the command `cmpl` in a terminal or in scripts: [github.com/MikeSteglich/Cmpl2](https://github.com/MikeSteglich/Cmpl2)
- **pyCMPL** connects Python with CMPL. You install it with `pip`, CMPL is included: [github.com/MikeSteglich/pyCmpl](https://github.com/MikeSteglich/pyCmpl)

Models, CmplData and XlsData are the same everywhere. Only Cmpl Studio can read a CMPL bundle (`.cmplz`), export the single files for the other programs.

# errors | Frequent errors

- **"symbol is not defined":** A name is not known. Check the spelling, also upper and lower case. A parameter must be defined before it is used.
- **"syntax error":** Often a semicolon or a bracket is missing in the line before.
- **No feasible solution (infeasible):** The constraints contradict each other. Switch off single ones with `#` until you have found the cause.
- **Unbounded:** The objective function can become arbitrarily good. Usually a constraint or a bound is missing.
- **The computation takes too long:** Set a time limit or accept a small gap to the optimum, see [Solvers](#solvers).
- **Warning about variables without bounds:** Give bounds to the variables in logical constraints, see [Logical models](#logic).

# keys | Keyboard shortcuts

Use Cmd on the Mac, and Ctrl on Windows and Linux.

| F1 | Short help |
| F5 | Solve |
| F6 | Cancel |
| F7 | Check model |
| Cmd/Ctrl + O | Open, with Shift a folder |
| Cmd/Ctrl + S | Save, with Shift "Save as" |
| Cmd/Ctrl + Alt + S | Save all |
| Cmd/Ctrl + F | Find |
| Cmd/Ctrl + L | Go to line |
| Cmd/Ctrl + B | Show and hide the sidebar |
| Cmd/Ctrl + E | Enlarge the results, show the model again |
| Cmd/Ctrl + Shift + E | Enlarge the model or the data, show the results again |
| Cmd/Ctrl + plus, minus, 0 | Larger, smaller, actual size |
| Cmd/Ctrl + comma | Settings |
